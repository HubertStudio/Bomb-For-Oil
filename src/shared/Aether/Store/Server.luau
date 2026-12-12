--[[
	Aether.Store (Server authority)  — monetization core

	Registry + crash-safe ProcessReceipt + the unified entitlement model. Access
	with shared("Store") on the server.

	Registry (builders auto-register and chain):
	  Store.product(id)
	    :grant(fn)         — fn(user) applies the reward (dev product / consumable)
	    :tags({...})
	    :giftable(giftId)  — id of the paired gift dev product (delivery = Phase 5b)
	  Store.gamepass(id)
	    :entitlement(name) — the entitlement this pass grants
	    :benefits({...})   — table exposed via Store.benefits(user)
	    :onOwned(fn)       — fn(user) when ownership is confirmed
	    :giftable(giftId)

	Entitlements (Roblox ownership OR a data-granted entitlement):
	  Store.owns(user, name)            → boolean
	  Store.entitlementExpiry(user,name)→ number? (nil = permanent / none)
	  Store.requires(user, name)        → (ok, reason)   reason: "expired" | "never"
	  Store.observe(user, name, fn)     → disconnect; fn(active)
	  Store.grantEntitlement(user, name, opts?) — opts.days for a timed grant

	Purchases:
	  Store.promptFor()  — see Store (client) for prompting; the server owns granting.
]]

local RunService = game:GetService("RunService")
local MarketplaceService = game:GetService("MarketplaceService")

assert(RunService:IsServer(), "Aether.Store (server) can only be used on the server")

local MessagingService: any = nil
do
	local ok, service = pcall(game.GetService, game, "MessagingService")
	if ok then
		MessagingService = service
	end
end

local NAMESPACE = "AetherStore"
local RECEIPTS_KEY = "__receipts"
local ENTITLEMENTS_KEY = "__entitlements"
local INTENT_KEY = "__giftIntent"
local CLAIMED_KEY = "__claimedGifts"
local GIFT_QUEUE_STORE = "AetherGiftQueue"
local GIFT_NUDGE_TOPIC = "AetherGiftNudge"
local MAX_RECEIPTS = 100
local MAX_CLAIMED = 100

-- ── state ────────────────────────────────────────────────────────

local _products: { [number]: any } = {} -- ProductId → def
local _gamepasses: { [number]: any } = {} -- GamePassId → def
local _giftProducts: { [number]: any } = {} -- gift ProductId → source def
local _entitlementGamepass: { [string]: number } = {} -- entitlement name → gamepass id
local _passCache: { [number]: { [number]: boolean } } = {} -- userId → passId → owned
local _entObservers: { [number]: { [string]: { (active: boolean) -> () } } } = {}

local _subscriptions: { [string]: any } = {} -- subscriptionId → def

local _Data: any = nil
local _Chrono: any = nil
local _Stores: any = nil
local _purchasedEvent: any = nil
local _giftReceivedEvent: any = nil
local _giftQueue: any = nil -- Stores.data handle

-- ── entitlement resolution ───────────────────────────────────────

local function now(): number
	return if _Chrono then _Chrono.now() else os.time()
end

local function ownsGamepass(userId: number, passId: number): boolean
	local perUser = _passCache[userId]
	if perUser and perUser[passId] ~= nil then
		return perUser[passId]
	end
	local ok, owned = pcall(function()
		return MarketplaceService:UserOwnsGamePassAsync(userId, passId)
	end)
	local result = ok and owned == true
	if not perUser then
		perUser = {}
		_passCache[userId] = perUser
	end
	perUser[passId] = result
	return result
end

local Store = {}

function Store.owns(user: any, entitlement: string): boolean
	if not user then
		return false
	end
	-- 1. data-granted entitlement (gift / compensation / timed)
	local ents = user:get(ENTITLEMENTS_KEY)
	local ent = ents and ents[entitlement]
	if ent then
		if ent.expiresAt == nil then
			return true
		elseif ent.expiresAt > now() then
			return true
		end
	end
	-- 2. real Roblox gamepass ownership
	local passId = _entitlementGamepass[entitlement]
	if passId and ownsGamepass(user.UserId, passId) then
		return true
	end
	return false
end

function Store.entitlementExpiry(user: any, entitlement: string): number?
	local ents = user and user:get(ENTITLEMENTS_KEY)
	local ent = ents and ents[entitlement]
	return ent and ent.expiresAt or nil
end

function Store.requires(user: any, entitlement: string): (boolean, string?)
	if Store.owns(user, entitlement) then
		return true
	end
	local ents = user and user:get(ENTITLEMENTS_KEY)
	if ents and ents[entitlement] then
		return false, "expired"
	end
	return false, "never"
end

local function fireEntObservers(userId: number, entitlement: string, active: boolean)
	local byEnt = _entObservers[userId]
	local list = byEnt and byEnt[entitlement]
	if list then
		for _, fn in list do
			task.spawn(fn, active)
		end
	end
end

function Store.observe(user: any, entitlement: string, fn: (active: boolean) -> ()): () -> ()
	local userId = user.UserId
	local byEnt = _entObservers[userId]
	if not byEnt then
		byEnt = {}
		_entObservers[userId] = byEnt
	end
	local list = byEnt[entitlement]
	if not list then
		list = {}
		byEnt[entitlement] = list
	end
	table.insert(list, fn)
	task.spawn(fn, Store.owns(user, entitlement))

	-- if timed, schedule a transition to fire observers when it expires
	local expiry = Store.entitlementExpiry(user, entitlement)
	if expiry then
		local delay = expiry - now()
		if delay > 0 then
			task.delay(delay, function()
				if _Data:get(userId) == user then
					fireEntObservers(userId, entitlement, Store.owns(user, entitlement))
				end
			end)
		end
	end

	return function()
		local index = table.find(list, fn)
		if index then
			table.remove(list, index)
		end
	end
end

function Store.grantEntitlement(user: any, entitlement: string, opts: { days: number? }?): boolean
	local ents = user:get(ENTITLEMENTS_KEY)
	local copy = if type(ents) == "table" then table.clone(ents) else {}
	local expiresAt: number? = nil
	if opts and opts.days then
		local base = math.max(now(), (copy[entitlement] and copy[entitlement].expiresAt) or 0)
		expiresAt = base + opts.days * 86400 -- stack onto existing time
	end
	copy[entitlement] = { grantedAt = now(), expiresAt = expiresAt }
	local ok = user:set(ENTITLEMENTS_KEY, copy)
	if ok then
		user:save()
		fireEntObservers(user.UserId, entitlement, true)
	end
	return ok
end

function Store.benefits(user: any, entitlement: string): any
	local passId = _entitlementGamepass[entitlement]
	local def = passId and _gamepasses[passId]
	return def and def._benefits or nil
end

-- ── registry builders ────────────────────────────────────────────

local ProductMeta = {}
ProductMeta.__index = ProductMeta
function ProductMeta:grant(fn: (user: any) -> ())
	self._grant = fn
	return self
end
function ProductMeta:tags(tags: { string })
	self._tags = tags
	return self
end
function ProductMeta:giftable(giftId: number)
	self._giftId = giftId
	_giftProducts[giftId] = self
	return self
end

function Store.product(id: number)
	local def = setmetatable({ _kind = "product", _id = id }, ProductMeta)
	_products[id] = def
	return def
end

local GamepassMeta = {}
GamepassMeta.__index = GamepassMeta
function GamepassMeta:entitlement(name: string)
	self._entitlement = name
	_entitlementGamepass[name] = self._id
	return self
end
function GamepassMeta:benefits(t: { [string]: any })
	self._benefits = t
	return self
end
function GamepassMeta:onOwned(fn: (user: any) -> ())
	self._onOwned = fn
	return self
end
function GamepassMeta:giftable(giftId: number)
	self._giftId = giftId
	_giftProducts[giftId] = self
	return self
end

function Store.gamepass(id: number)
	local def = setmetatable({ _kind = "gamepass", _id = id }, GamepassMeta)
	_gamepasses[id] = def
	return def
end

-- ── subscriptions ────────────────────────────────────────────────

local SubscriptionMeta = {}
SubscriptionMeta.__index = SubscriptionMeta
function SubscriptionMeta:entitlement(name: string)
	self._entitlement = name
	return self
end
function SubscriptionMeta:onActive(fn: (user: any) -> ())
	self._onActive = fn
	return self
end
function SubscriptionMeta:onExpired(fn: (user: any) -> ())
	self._onExpired = fn
	return self
end
function SubscriptionMeta:giftable(giftId: number, opts: { days: number }?)
	self._giftId = giftId
	self._giftDays = (opts and opts.days) or 30
	_giftProducts[giftId] = self
	return self
end

function Store.subscription(id: string)
	local def = setmetatable({ _kind = "subscription", _id = id }, SubscriptionMeta)
	_subscriptions[id] = def
	return def
end

-- Check a real Roblox subscription's active state (defensive: the API is newer).
local function subscriptionActive(player: Player, subscriptionId: string): boolean
	local ok, status = pcall(function()
		return MarketplaceService:GetUserSubscriptionStatusAsync(player, subscriptionId)
	end)
	return ok and status ~= nil and status.IsSubscribed == true
end

-- ── grant application (shared by purchases + gifts) ──────────────

local function applyGrant(def: any, user: any)
	if def._grant then
		def._grant(user)
	elseif def._entitlement then
		Store.grantEntitlement(user, def._entitlement, if def._giftDays then { days = def._giftDays } else nil)
	end
end

-- ── bounded id sets (receipts, claimed gifts) ────────────────────

local function hasId(user: any, key: string, id: string): boolean
	local list = user:get(key)
	return type(list) == "table" and table.find(list, id) ~= nil
end

local function pushId(user: any, key: string, id: string, max: number)
	local existing = user:get(key)
	local list = if type(existing) == "table" then table.clone(existing) else {}
	table.insert(list, id)
	while #list > max do
		table.remove(list, 1)
	end
	user:set(key, list)
end

-- ── gifting ──────────────────────────────────────────────────────

local function setGiftIntent(buyer: any, productId: number, recipientId: number)
	local existing = buyer:get(INTENT_KEY)
	local map = if type(existing) == "table" then table.clone(existing) else {}
	map[tostring(productId)] = recipientId
	buyer:set(INTENT_KEY, map)
	buyer:save()
end

local function getGiftIntent(buyer: any, productId: number): number?
	local existing = buyer:get(INTENT_KEY)
	if type(existing) ~= "table" then
		return nil
	end
	return existing[tostring(productId)]
end

-- Clear the intent only AFTER the receipt is durably saved, so a save-failure +
-- re-delivery still finds the recipient (never falls back to granting the buyer).
local function clearGiftIntent(buyer: any, productId: number)
	local existing = buyer:get(INTENT_KEY)
	if type(existing) ~= "table" or existing[tostring(productId)] == nil then
		return
	end
	local map = table.clone(existing)
	map[tostring(productId)] = nil
	buyer:set(INTENT_KEY, map)
end

local function notifyGiftReceived(user: any, sourceProductId: number, fromName: string)
	if _giftReceivedEvent then
		_giftReceivedEvent:Fire(user, { productId = sourceProductId, from = fromName })
	end
end

-- Grant a gift to an online recipient, idempotently by gift id (the buyer's PurchaseId).
local function grantGiftDirect(recipient: any, sourceDef: any, giftId: string, fromName: string)
	if hasId(recipient, CLAIMED_KEY, giftId) then
		return
	end
	applyGrant(sourceDef, recipient)
	pushId(recipient, CLAIMED_KEY, giftId, MAX_CLAIMED)
	recipient:save()
	notifyGiftReceived(recipient, sourceDef._id, fromName)
end

-- Drain any queued gifts for a now-online recipient. Idempotent via CLAIMED_KEY.
local function drainGifts(recipient: any)
	if not _giftQueue then
		return
	end
	local userId = recipient.UserId
	local queue = _giftQueue:get(tostring(userId))
	if type(queue) ~= "table" or #queue == 0 then
		return
	end

	local processed: { string } = {}
	for _, entry in queue do
		if not hasId(recipient, CLAIMED_KEY, entry.id) then
			local def = _products[entry.product] or _gamepasses[entry.product] or _subscriptions[entry.product]
			if def then
				applyGrant(def, recipient)
				pushId(recipient, CLAIMED_KEY, entry.id, MAX_CLAIMED)
				notifyGiftReceived(recipient, entry.product, entry.fromName or "Someone")
			end
		end
		table.insert(processed, entry.id)
	end
	recipient:save()

	-- remove the processed entries from the shared queue
	_giftQueue:update(tostring(userId), function(current)
		if type(current) ~= "table" then
			return {}
		end
		local remaining = {}
		for _, entry in current do
			if not table.find(processed, entry.id) then
				table.insert(remaining, entry)
			end
		end
		return remaining
	end)
end

local function enqueueGift(recipientId: number, sourceDef: any, giftId: string, fromUser: any)
	if not _giftQueue then
		return
	end
	local entry = {
		id = giftId,
		product = sourceDef._id,
		from = fromUser.UserId,
		fromName = fromUser.Name,
		at = now(),
	}
	_giftQueue:update(tostring(recipientId), function(current)
		local list = if type(current) == "table" then current else {}
		for _, existing in list do
			if existing.id == giftId then
				return list -- dedupe: already queued
			end
		end
		table.insert(list, entry)
		return list
	end)
	-- nudge whatever server the recipient is on to drain now
	if MessagingService then
		pcall(function()
			MessagingService:PublishAsync(GIFT_NUDGE_TOPIC, recipientId)
		end)
	end
end

-- Deliver a gift to `recipientId` (idempotent by `giftId`): direct if online here,
-- otherwise queued for their next join to any server.
local function deliverGift(recipientId: number, sourceDef: any, giftId: string, fromUser: any)
	local recipient = _Data:get(recipientId)
	if recipient then
		grantGiftDirect(recipient, sourceDef, giftId, fromUser.Name)
	else
		enqueueGift(recipientId, sourceDef, giftId, fromUser)
	end
end

-- ── receipt log (idempotency, bounded to last 100) ───────────────

local function hasReceipt(user: any, purchaseId: string): boolean
	local receipts = user:get(RECEIPTS_KEY)
	return type(receipts) == "table" and table.find(receipts, purchaseId) ~= nil
end

local function recordReceipt(user: any, purchaseId: string)
	local receipts = user:get(RECEIPTS_KEY)
	local list = if type(receipts) == "table" then table.clone(receipts) else {}
	table.insert(list, purchaseId)
	while #list > MAX_RECEIPTS do
		table.remove(list, 1)
	end
	user:set(RECEIPTS_KEY, list)
end

-- ── ProcessReceipt ───────────────────────────────────────────────

local GRANTED = Enum.ProductPurchaseDecision.PurchaseGranted
local NOT_YET = Enum.ProductPurchaseDecision.NotProcessedYet

local function processReceipt(receiptInfo: any): Enum.ProductPurchaseDecision
	local buyer = _Data:get(receiptInfo.PlayerId)
	if not buyer then
		-- Data not loaded yet — let Roblox re-deliver once the profile is ready.
		return NOT_YET
	end

	local purchaseId = tostring(receiptInfo.PurchaseId)

	-- Idempotent replay: already granted/delivered this exact purchase.
	if hasReceipt(buyer, purchaseId) then
		return GRANTED
	end

	local giftSource = _giftProducts[receiptInfo.ProductId]
	local isGift = giftSource ~= nil
	local recipientId: number? = if isGift then getGiftIntent(buyer, receiptInfo.ProductId) else nil

	local ok, err = pcall(function()
		if isGift then
			if recipientId then
				-- deliver to the recipient (idempotent by purchaseId)
				deliverGift(recipientId, giftSource, purchaseId, buyer)
			else
				-- no recipient recorded (buyer never chose one / lost it) — grant the
				-- buyer so the paid purchase is never left unresolved
				applyGrant(giftSource, buyer)
			end
		else
			local product = _products[receiptInfo.ProductId]
			if not product then
				error("unknown product") -- becomes NOT_YET below
			end
			applyGrant(product, buyer)
		end
	end)
	if not ok then
		warn(("Aether.Store: receipt for product %d failed — %s"):format(receiptInfo.ProductId, tostring(err)))
		return NOT_YET
	end

	-- Record the receipt on the buyer and force-save. Only report granted once the
	-- data is persisted (M2); otherwise re-deliver (the recorded receipt + idempotent
	-- gift delivery prevent any double effect on retry).
	recordReceipt(buyer, purchaseId)
	if not pcall(function()
		buyer:save()
	end) then
		return NOT_YET
	end

	-- Persisted: safe to clear the gift intent now.
	if isGift and recipientId then
		clearGiftIntent(buyer, receiptInfo.ProductId)
	end

	if _purchasedEvent then
		_purchasedEvent:Fire(buyer, { productId = receiptInfo.ProductId })
	end
	return GRANTED
end

-- ── setup (called by Aether.Launch) ──────────────────────────────

function Store._setup(net: any, Data: any, Chrono: any)
	_Data = Data
	_Chrono = Chrono
	_Stores = require(script.Parent.Parent.Stores)
	_giftQueue = _Stores.data(GIFT_QUEUE_STORE)

	local ns = net.Server(NAMESPACE)
	_purchasedEvent = ns:Event("purchased")
	_giftReceivedEvent = ns:Event("giftReceived")

	-- Buyer records a gift's recipient before opening the prompt. Persisted so a
	-- mid-flow disconnect can't lose it; ProcessReceipt reads it to deliver.
	ns:Rpc("intendGift"):OnRequest(function(buyer: any, args: { productId: number, recipientId: number })
		if type(args) ~= "table" then
			return { ok = false, reason = "bad args" }
		end
		local productId, recipientId = args.productId, args.recipientId
		if _giftProducts[productId] == nil then
			return { ok = false, reason = "not a gift product" }
		end
		if type(recipientId) ~= "number" or recipientId <= 0 or recipientId == buyer.UserId then
			return { ok = false, reason = "invalid recipient" }
		end
		setGiftIntent(buyer, productId, recipientId)
		return { ok = true }
	end)

	-- Initialize reserved keys, apply gamepass/subscription ownership, drain gifts.
	Data:onReady(function(user)
		if user:get(RECEIPTS_KEY) == nil then
			user:set(RECEIPTS_KEY, {})
		end
		if user:get(ENTITLEMENTS_KEY) == nil then
			user:set(ENTITLEMENTS_KEY, {})
		end
		for _, def in _gamepasses do
			if ownsGamepass(user.UserId, def._id) then
				if def._entitlement then
					fireEntObservers(user.UserId, def._entitlement, true)
				end
				if def._onOwned then
					task.spawn(def._onOwned, user)
				end
			end
		end
		for _, def in _subscriptions do
			if subscriptionActive(user:getInstance(), def._id) then
				if def._entitlement then
					Store.grantEntitlement(user, def._entitlement, { days = 32 }) -- covers a billing cycle
				end
				if def._onActive then
					task.spawn(def._onActive, user)
				end
			end
		end
		task.spawn(drainGifts, user)
	end)

	Data:onLeaving(function(user)
		_passCache[user.UserId] = nil
		_entObservers[user.UserId] = nil
	end)

	-- Cross-server nudge: if the nudged recipient is on THIS server, drain now.
	if MessagingService then
		task.spawn(function()
			pcall(function()
				MessagingService:SubscribeAsync(GIFT_NUDGE_TOPIC, function(message)
					local recipientId = message.Data
					local user = _Data:get(recipientId)
					if user then
						drainGifts(user)
					end
				end)
			end)
		end)
	end

	-- Refresh the ownership cache when a gamepass prompt finishes (so a just-bought
	-- pass is recognized without a rejoin).
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, wasPurchased)
		if wasPurchased then
			local perUser = _passCache[player.UserId]
			if not perUser then
				perUser = {}
				_passCache[player.UserId] = perUser
			end
			perUser[passId] = true
			local def = _gamepasses[passId]
			local user = _Data:get(player.UserId)
			if def and user then
				if def._entitlement then
					fireEntObservers(player.UserId, def._entitlement, true)
				end
				if def._onOwned then
					task.spawn(def._onOwned, user)
				end
			end
		end
	end)

	-- RoLearn analytics: wrap the handler so granted dev-product purchases are reported.
	-- The wrapper returns our decision unchanged. If RoLearn is missing or fails, keep the plain handler.
	local handler = processReceipt
	local rolearnModule = game:GetService("ReplicatedStorage"):FindFirstChild("RoLearn")
	if rolearnModule then
		local ok, wrapped = pcall(function()
			return require(rolearnModule).wrapReceipt(processReceipt)
		end)
		if ok and type(wrapped) == "function" then
			handler = wrapped
		else
			warn("Aether.Store: RoLearn receipt tracking off: " .. tostring(wrapped))
		end
	end
	MarketplaceService.ProcessReceipt = handler
end

return Store
