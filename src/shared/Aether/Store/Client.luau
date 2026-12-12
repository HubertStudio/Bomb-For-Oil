--[[
	Aether.Store (Client)  — prompting + purchase-flow feedback

	Access with shared("Store") on the client.

	  Store:promptProduct(productId)   — open a dev-product prompt
	  Store:promptGamepass(passId)     — open a gamepass prompt
	  Store:observeFlow(fn)            — fn(state, info); state is one of:
	        "idle" | "prompting" | "processing" | "success" | "declined" | "failed" | "pending"
	     returns a disconnect function

	The flow holds "processing" after the prompt is confirmed until the SERVER
	confirms the grant is delivered (PromptProductPurchaseFinished fires before the
	receipt is processed). If the confirmation is slow it resolves to "pending" — the
	item still arrives when the receipt is granted; the flow just stops spinning.
]]

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")

assert(not RunService:IsServer(), "Aether.Store (client) can only be used on the client")

local NAMESPACE = "AetherStore"
local PROCESSING_TIMEOUT = 12 -- seconds before "processing" resolves to "pending"

local LocalPlayer = Players.LocalPlayer

type FlowState = "idle" | "prompting" | "processing" | "success" | "declined" | "failed" | "pending"

local _flow: FlowState = "idle"
local _pendingProductId: number? = nil
local _processingToken = 0
local _observers: { (state: FlowState, info: { productId: number? }) -> () } = {}
local _giftObservers: { (info: { productId: number, from: string }) -> () } = {}
local _ns: any = nil

local Store = {}

local function setFlow(state: FlowState, productId: number?)
	_flow = state
	local info = { productId = productId }
	for _, fn in _observers do
		task.spawn(fn, state, info)
	end
end

function Store:observeFlow(fn: (state: FlowState, info: { productId: number? }) -> ()): () -> ()
	table.insert(_observers, fn)
	task.spawn(fn, _flow, { productId = _pendingProductId })
	return function()
		local index = table.find(_observers, fn)
		if index then
			table.remove(_observers, index)
		end
	end
end

function Store:getFlow(): FlowState
	return _flow
end

function Store:promptProduct(productId: number)
	_pendingProductId = productId
	setFlow("prompting", productId)
	MarketplaceService:PromptProductPurchase(LocalPlayer, productId)
end

function Store:promptGamepass(passId: number)
	setFlow("prompting", passId)
	MarketplaceService:PromptGamePassPurchase(LocalPlayer, passId)
end

-- Gift `giftProductId` to `recipientUserId`: record the recipient on the server
-- first, then open the prompt (so ProcessReceipt knows who to deliver to).
function Store:promptGift(giftProductId: number, recipientUserId: number)
	setFlow("prompting", giftProductId)
	_ns:Rpc("intendGift"):Request({ productId = giftProductId, recipientId = recipientUserId })
		:andThen(function(result)
			if result and result.ok then
				_pendingProductId = giftProductId
				MarketplaceService:PromptProductPurchase(LocalPlayer, giftProductId)
			else
				setFlow("failed", giftProductId)
			end
		end)
		:catch(function()
			setFlow("failed", giftProductId)
		end)
end

-- Notified when THIS player receives a gift (on join drain or live delivery).
function Store:onGiftReceived(fn: (info: { productId: number, from: string }) -> ()): () -> ()
	table.insert(_giftObservers, fn)
	return function()
		local index = table.find(_giftObservers, fn)
		if index then
			table.remove(_giftObservers, index)
		end
	end
end

function Store._setup(net: any)
	local ns = net.Client(NAMESPACE)
	_ns = ns

	ns:Event("giftReceived"):On(function(payload: { productId: number, from: string })
		for _, fn in _giftObservers do
			task.spawn(fn, payload)
		end
	end)

	-- Server confirms a dev-product grant was delivered.
	ns:Event("purchased"):On(function(payload: { productId: number })
		if _pendingProductId == nil or payload.productId == _pendingProductId then
			_pendingProductId = nil
			_processingToken += 1 -- cancel any pending-timeout
			setFlow("success", payload.productId)
		end
	end)

	-- Dev-product prompt finished. `isPurchased == false` is the decline signal;
	-- `true` means the receipt is now being processed server-side (hold "processing").
	MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId, productId, isPurchased)
		if userId ~= LocalPlayer.UserId then
			return
		end
		if not isPurchased then
			_pendingProductId = nil
			setFlow("declined", productId)
			return
		end
		-- confirmed: await server grant confirmation, with a graceful timeout
		setFlow("processing", productId)
		_processingToken += 1
		local token = _processingToken
		task.delay(PROCESSING_TIMEOUT, function()
			if _flow == "processing" and _processingToken == token then
				setFlow("pending", productId)
			end
		end)
	end)

	-- Gamepass prompt finished — ownership is authoritative, so success/decline map
	-- directly to wasPurchased.
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, wasPurchased)
		if player ~= LocalPlayer then
			return
		end
		setFlow(if wasPurchased then "success" else "declined", passId)
	end)
end

return Store
