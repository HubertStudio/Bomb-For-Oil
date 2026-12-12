--!nonstrict

--[=[
	The tesla tower's stand on the map, and the prompt that sells it.

	The tesla tower is the one defence the tycoon does not unlock, so there is
	no upgrade button for it. This is what stands in for one: a model in the
	world tagged TeslaTower, with a prompt that opens the Robux purchase.

	Buying is all that happens here. The server's grant is what actually adds a
	tower to the base, and it counts them on workspace, so every client sees the
	same number whoever paid.

	It is sold from a sign as well (the user, 12-03: "UpgradeTeslaTower ... a
	panel (same as the tycoon system) but ... not green, but yellow (goldish)
	and with robux sign instead of dollar, pressing it, instantly prompts the
	buy prompt"): on every marker named UpgradeTeslaTower in workspace.Buttons,
	the tycoon's sign (UpgradePanel) -- TESLA TOWER, NEW, its stats on the card
	walked up to -- with a gold button, the Robux sign and its price in Robux.
	Its button opens the purchase, as the stand's prompt does; no tag is needed.
	The card walked up to shows the tower's video on its left
	(TeslaTowerVideo, the lobby's Tesla video's way; the user, 12-03).
]=]

local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Observers = shared("Observers")
local notifyError = shared("notifyError")
local PromptSetup = shared("PromptSetup")
local alignModelToMarker = shared("alignModelToMarker")
local Trove = shared("Trove")
local Net = shared("Net")
local Players = shared("Players")
local Store = shared("Store")
local DefenceController = shared("DefenceController")
local pickupStands = shared("pickupStands")
local ignorePlayerCollisions = shared("ignorePlayerCollisions")
local UpgradePanel = shared("UpgradePanel")
local upgradeBenefits = shared("upgradeBenefits")
local TeslaTowerConfig = shared("TeslaTowerConfig")
local TeslaTowerVideo = shared("TeslaTowerVideo")

local LocalPlayer = Players.LocalPlayer

local ns = Net.Client("Defence")
local pickupDefence = ns:Rpc("PickupDefence")

-- Where the count of bought, unplaced towers lives. Written by the server's
-- grant, read here to decide whether the prompt sells one or hands one over.
local STOCK_ATTRIBUTE = "TeslaTowers"

-- Where the tower's model lives. One model, not a folder per level: the tesla
-- tower is bought rather than upgraded, so it has no levels to swap between.
local ASSET_FOLDER = "TeslaTowers"
local ASSET_MODEL = "TeslaTowerModel"

-- The stand in the world. Same tag the placeable model carries, so a stand is
-- simply the tagged thing that is not already placed.
local TESLA_TAG = "TeslaTower"

-- Must match the id ShopService registers the grant against. Two places rather
-- than one because the shop config module name is ambiguous -- there are two
-- ShopConfig files -- and reaching for it here could resolve to the wrong one.
local PRODUCT_ID = 3710270757

-- The markers its gold signs stand on, by name, anywhere in workspace.Buttons
-- (where the tycoon's markers are)
local SIGN_MARKER = "UpgradeTeslaTower"
local BUTTONS_FOLDER = "Buttons"
-- Asking Roblox the price: tries, and seconds between them
local PRICE_TRIES, PRICE_RETRY = 3, 5

local PROMPT_BUY_TEXT = "Buy"
local PROMPT_TAKE_TEXT = "Pick up"
local PROMPT_OBJECT_TEXT = "Tesla Tower"
local PROMPT_MAX_DISTANCE = shared("PromptConfig").MaxDistance

local TeslaTowerController = {
	-- The model standing on the marker, handed over when a tower is taken
	_markerModel = nil,
}

--[=[
	Takes a bought tower and puts it over the player's head.

	The same request every other defence pickup makes -- the server spends the
	stock instead of charging dollars, and refuses if someone else took the last
	one first, so two players buying at once cannot both walk off with it.
]=]
function TeslaTowerController:_take()
	local model = self._markerModel
	if not model then
		return
	end

	-- Hands full already, with a barrel or another defence
	if LocalPlayer:GetAttribute("Carry") then
		notifyError("Your hands are full! Put down what you're carrying first.")
		return
	end

	pickupDefence
		:Request(model.Name)
		:andThen(function(success)
			if success then
				DefenceController:CarryModel(model)
			else
				notifyError("No Tesla Tower left to take!")
			end
		end)
		:catch(function(err)
			warn("Request failed:", err)
		end)
end

--[=[
	Builds the tower's model on its marker.

	The marker in the world is a placeholder -- the appearance lives in
	ReplicatedStorage, the same as every other defence. Seated by aligning the
	model's Attachment onto the marker's, which is how the level-swap
	controllers place theirs, so a marker moved in Studio takes its tower with
	it.
]=]
local function spawnModel(marker: Instance): Model?
	-- Bounded waits. An open WaitForChild on a name that does not exist yields
	-- for ever and says nothing, which looks exactly like the code never
	-- running -- a missing folder should be a message, not silence.
	local assets = ReplicatedStorage:WaitForChild("Assets", 10)
	if not assets then
		warn("TeslaTowerController: no ReplicatedStorage.Assets")
		return nil
	end

	local folder = assets:WaitForChild(ASSET_FOLDER, 10)
	if not folder then
		warn(("TeslaTowerController: no Assets.%s -- children are: %s")
			:format(ASSET_FOLDER, table.concat((function()
				local names = {}
				for _, child in assets:GetChildren() do
					table.insert(names, child.Name)
				end
				return names
			end)(), ", ")))
		return nil
	end

	local template = folder:WaitForChild(ASSET_MODEL, 10)
	if not template then
		warn(("TeslaTowerController: no Assets.%s.%s"):format(ASSET_FOLDER, ASSET_MODEL))
		return nil
	end

	local model = template:Clone()

	-- Only the appearance: players walk through it, and nothing in it falls
	ignorePlayerCollisions(model)

	-- Stood on the marker, facing the way the marker faces, plus whatever the
	-- template's Orientation attribute says about how this asset was built
	if not alignModelToMarker(model, marker) then
		warn(("TeslaTowerController: missing Attachment on %s or on the marker"):format(ASSET_MODEL))

		-- No marker to align to, so it simply stands where the marker stands
		if marker:IsA("PVInstance") then
			model:PivotTo(marker:GetPivot())
		end
	end

	model.Parent = marker
	return model
end

--[=[
	The gold signs that sell it, one on each marker named SIGN_MARKER in
	workspace.Buttons, put up as each one's first part streams in: the
	tycoon's sign (UpgradePanel) drawn for Robux (info.robux), its price
	what Roblox says this player pays (GetProductInfoAsync takes a Roblox
	Plus member's discount off) once it has said it.
]=]
function TeslaTowerController:_watchSigns()
	local info = upgradeBenefits.describe(SIGN_MARKER, TeslaTowerConfig, 0)
	if not info then
		warn("TeslaTowerController: TeslaTowerConfig has no level 1 to sell")
		return
	end
	info.robux = true
	-- Its video on the card's left, playing while the card is up
	-- (upgradeDetailCard), its models fetched now
	info.video = TeslaTowerVideo.show
	task.spawn(TeslaTowerVideo.preload)

	-- [marker] = what takes its sign down, and the signs up
	local signs: { [Instance]: () -> () } = {}
	local panels = {}
	local robux: number? = nil

	local function addSign(marker: Instance)
		if signs[marker] then
			return
		end
		if not marker:IsA("Model") then
			warn(("TeslaTowerController: '%s' is not a Model, so it gets no sign"):format(marker:GetFullName()))
			return
		end
		local panel, pad, waiting = nil, nil, nil
		local function putUp(): boolean
			pad = marker.PrimaryPart or marker:FindFirstChildWhichIsA("BasePart", true)
			if not pad then
				return false
			end
			-- Its see-through pad out of sight on this client, as a tycoon
			-- marker's is under its sign
			pad.LocalTransparencyModifier = 1
			panel = UpgradePanel.new(marker, function()
				-- Nothing checked here: Roblox owns the purchase, and the
				-- server's grant adds the tower (the flow's success hands it
				-- over, onStart)
				Store:promptProduct(PRODUCT_ID)
			end)
			panel:SetInfo(info)
			panel:SetPrice(robux)
			-- Always buyable: no money of the game's comes into it
			panel:SetState(true, false)
			panels[panel] = true
			return true
		end
		if not putUp() then
			waiting = marker.DescendantAdded:Connect(function(descendant)
				if not panel and descendant:IsA("BasePart") and putUp() and waiting then
					waiting:Disconnect()
					waiting = nil
				end
			end)
		end
		signs[marker] = function()
			if waiting then
				waiting:Disconnect()
				waiting = nil
			end
			if panel then
				panels[panel] = nil
				panel:Destroy()
				panel = nil
			end
			if pad then
				pad.LocalTransparencyModifier = 0
			end
		end
	end

	local function removeSign(marker: Instance)
		local remove = signs[marker]
		if remove then
			signs[marker] = nil
			remove()
		end
	end

	-- The price, asked for once
	task.spawn(function()
		for try = 1, PRICE_TRIES do
			local ok, product = pcall(function()
				return MarketplaceService:GetProductInfoAsync(PRODUCT_ID, Enum.InfoType.Product)
			end)
			if ok and type(product) == "table" and type(product.PriceInRobux) == "number" then
				robux = product.PriceInRobux
				for panel in panels do
					panel:SetPrice(robux)
				end
				return
			end
			if try == PRICE_TRIES then
				warn("TeslaTowerController: could not read the Tesla Tower's price:", product)
				return
			end
			task.wait(PRICE_RETRY)
		end
	end)

	task.spawn(function()
		local buttons = workspace:WaitForChild(BUTTONS_FOLDER, 30)
		if not buttons then
			warn(("TeslaTowerController: no workspace.%s for the Tesla Tower's sign"):format(BUTTONS_FOLDER))
			return
		end
		for _, descendant in buttons:GetDescendants() do
			if descendant.Name == SIGN_MARKER then
				addSign(descendant)
			end
		end
		self._trove:Add(buttons.DescendantAdded:Connect(function(descendant)
			if descendant.Name == SIGN_MARKER then
				addSign(descendant)
			end
		end))
		self._trove:Add(buttons.DescendantRemoving:Connect(removeSign))
		self._trove:Add(function()
			for marker in signs do
				removeSign(marker)
			end
		end)
	end)
end

function TeslaTowerController:onInit() end

function TeslaTowerController:onStart()
	self._trove = Trove.new()

	-- Buying puts it straight over the player's head: having just paid, being
	-- made to walk back to the stand and press the prompt again is a step for
	-- no reason.
	--
	-- "success" rather than the prompt closing -- the flow only reaches it once
	-- the server confirms the grant, so the stock is already there to spend. It
	-- is per player too, so someone else's purchase does not lift this one.
	self._trove:Add(Store:observeFlow(function(state, info)
		if state == "success" and info.productId == PRODUCT_ID then
			self:_take()
		end
	end))

	-- The gold signs that sell it too
	self:_watchSigns()

	self._trove:Add(Observers.observeTag(TESLA_TAG, function(tagged)
		-- The tag can sit on the part itself or on a model containing one
		local primary = if tagged:IsA("BasePart")
			then tagged
			else tagged.PrimaryPart or tagged:FindFirstChildWhichIsA("BasePart")

		if not primary then
			warn(("TeslaTowerController: '%s' has no BasePart to hold a prompt"):format(tagged.Name))
			return function() end
		end

		-- Everything built for this marker, torn down together when it is
		-- untagged or destroyed
		local markerTrove = Trove.new()

		-- Spawned off to the side so the observer can return its cleanup now:
		-- the asset lookup waits on ReplicatedStorage, and blocking here would
		-- hold up every other tagged marker behind this one.
		task.spawn(function()
			local model = spawnModel(tagged)
			if model then
				-- What the prompt hands over when a bought tower is taken
				self._markerModel = model
				markerTrove:Add(model)
				-- The stand a taken tower flies from, and shows as taken
				markerTrove:Add(pickupStands.add(model))
			end
		end)

		-- Reuse a prompt the model already ships with rather than adding a second
		-- one beside it. An authored prompt keeps whatever text and distance it
		-- was given; only one built here gets the defaults.
		local prompt = tagged:FindFirstChildWhichIsA("ProximityPrompt", true)
		local ownsPrompt = false

		if not prompt then
			prompt = Instance.new("ProximityPrompt")
			prompt.ActionText = PROMPT_BUY_TEXT
			prompt.ObjectText = PROMPT_OBJECT_TEXT
			prompt.MaxActivationDistance = PROMPT_MAX_DISTANCE
			prompt.RequiresLineOfSight = false
			prompt.Parent = primary
			ownsPrompt = true
		end
		-- Looked at and away from with a whoosh (PromptHighlightController),
		-- whichever prompt it is
		prompt:SetAttribute("ProximitySounds", true)
		PromptSetup.apply(prompt)

		-- The one prompt does both jobs: with nothing bought it sells a tower,
		-- and once one is paid for it hands that tower over to be carried. The
		-- stock is global, so a tower bought by anyone can be taken by anyone.
		local function inStock(): boolean
			return (workspace:GetAttribute(STOCK_ATTRIBUTE) or 0) > 0
		end

		markerTrove:Add(workspace:GetAttributeChangedSignal(STOCK_ATTRIBUTE):Connect(function()
			prompt.ActionText = if inStock() then PROMPT_TAKE_TEXT else PROMPT_BUY_TEXT
		end))
		prompt.ActionText = if inStock() then PROMPT_TAKE_TEXT else PROMPT_BUY_TEXT

		local connection = prompt.Triggered:Connect(function()
			if not inStock() then
				-- Nothing is checked or reserved here. Roblox owns the purchase,
				-- and the server's grant is the only thing that decides a tower
				-- was actually bought -- a client cannot talk its way into one.
				Store:promptProduct(PRODUCT_ID)
				return
			end

			self:_take()
		end)

		return function()
			connection:Disconnect()
			markerTrove:Destroy()
			self._markerModel = nil

			-- Only tear down a prompt this created. An authored one belongs to
			-- the model and has to survive the tag going away.
			if ownsPrompt then
				prompt:Destroy()
			end
		end
	end))
end

return TeslaTowerController
