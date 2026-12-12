--!nonstrict

--[=[
	Selling placed defences where they stand.

	Every placed defence gets a Sell prompt, usable only with empty hands -- no
	defence, barrel or totem already being carried, which is what the Carry
	attribute covers. It shows what selling pays: the price it was bought for
	times the share of health it has left, the same sum the server pays out (a
	Robux defence goes back to its stock instead). The server frees its cells
	and takes its part away, marked Sold, and PlacedDefenceController bursts the
	model apart.

	A placed totem is not sold but lifted, and only by whoever placed it: a
	Lift prompt that asks the server (LiftDefence) to take it off the ground and
	put its tool back in their hand, equipped. Off the ground its buffs stop,
	until it is placed again.

	A Robux defence (the tesla tower) is not for sale either, so it is lifted
	too -- by anyone, as before -- back into the hands as an ordinary carry: the
	preview to place it again, or the Drop button to put it back on its stock.
]=]

local Players = game:GetService("Players")

local Observers = shared("Observers")
local notifyError = shared("notifyError")
local PromptSetup = shared("PromptSetup")
local Net = shared("Net")
local TotemConfig = shared("TotemConfig")
local DefenceController = shared("DefenceController")
local PlacedDefenceController = shared("PlacedDefenceController")

local ns = Net.Client("Defence")
local sellDefence = ns:Rpc("SellDefence")
local liftDefence = ns:Rpc("LiftDefence")

local LocalPlayer = Players.LocalPlayer

-- The tag BarracksService puts on placed defence parts
local PLACED_TAG = "PlacedDefence"

-- Short enough to be close to the defence, long enough to reach a big tower
-- from beside it. The server checks its own distance too.
local PROMPT_DISTANCE = shared("PromptConfig").MaxDistance

-- A brief hold, so a defence is not sold by brushing past it with the key down
local PROMPT_HOLD = 0.4
-- How long after a hold ends a sale is looked for, before its sound is cut
local HOLD_SETTLE = 0.05

-- Set on a placed model for as long as its drop-in animation runs
-- (playPlacement). Its prompt waits for it to land.
local PLACING_ATTRIBUTE = "Placing"

-- How long to wait for a placed part's model before showing its prompt anyway,
-- in seconds -- for one whose model asset is missing
local MODEL_WAIT = 2

-- The placed defences looked at and away from with a whoosh, as the stand
-- they came from is (PromptHighlightController's Proximity pair)
local LOOK_SOUNDS = {
	TeslaTower = true,
}

local LiftDefenceController = {
	-- One request at a time: the one under way, or false (_holdFor)
	_selling = false,
}

-- Longest one request holds every other prompt off, in seconds: settled by
-- whichever comes first -- its part going (the server took it), the answer,
-- or this. The answer does not always arrive, and waiting out the whole of
-- the request's own timeout left every Sell and Lift prompt doing nothing in
-- the meantime (the user, 11-17: "from time to time it's not possible to sell
-- stuff on the battlefield").
local REQUEST_SETTLE = 3

-- Holds the other prompts off for a request about `part` (one at a time), and
-- hands back what lets them go again: called by the answer, and by the part
-- going or REQUEST_SETTLE passing, whichever comes first
function LiftDefenceController:_holdFor(part: BasePart): () -> ()
	local ticket = {}
	self._selling = ticket
	local gone: RBXScriptConnection? = nil
	local function release()
		if gone then
			gone:Disconnect()
			gone = nil
		end
		if self._selling == ticket then
			self._selling = false
		end
	end
	gone = part.AncestryChanged:Connect(function()
		if not part:IsDescendantOf(workspace) then
			release()
		end
	end)
	task.delay(REQUEST_SETTLE, release)
	return release
end

-- Set on this client while a placed defence is about to be bought again
-- (placementPreview / DefenceController): the hands are as good as full
local AWAITING_REBUY_ATTRIBUTE = "AwaitingRebuy"

-- Nothing carried, and nothing about to be
local function handsFree(): boolean
	return not LocalPlayer:GetAttribute("Carry") and not LocalPlayer:GetAttribute(AWAITING_REBUY_ATTRIBUTE)
end

-- What selling `part` pays right now, the server's sellValue worked out from
-- what it replicates: its price times the share of health left, rounded down
-- to the cent. Nil when it pays nothing in money (a Robux defence).
local function sellValue(part: BasePart): number?
	local price = part:GetAttribute("SellPrice")
	if type(price) ~= "number" or price <= 0 then
		return nil
	end

	local maxHitpoints = part:GetAttribute("MaxHitpoints") or 0
	local hitpoints = part:GetAttribute("Hitpoints") or 0
	local share = if maxHitpoints > 0 then math.clamp(hitpoints / maxHitpoints, 0, 1) else 1

	local value = math.floor(price * share * 100) / 100
	return if value > 0 then value else nil
end

function LiftDefenceController:_sell(part: BasePart)
	if self._selling then
		return
	end
	if not handsFree() then
		notifyError("Your hands are full! Put down what you're carrying first.")
		return
	end

	-- Burst apart on this screen without waiting on the server's word
	PlacedDefenceController:MarkSold(part)

	local release = self:_holdFor(part)
	sellDefence
		:Request(part)
		:andThen(function(success)
			release()
			-- Refused, and still standing: no burst when it goes some other way.
			-- Only a definite no -- the reply is not always reliable, and a part
			-- already gone was sold.
			if success == false and part.Parent then
				PlacedDefenceController:MarkSold(part, false)
				notifyError("You can't sell this right now! Get closer to it.")
			end
		end)
		:catch(function(err)
			release()
			PlacedDefenceController:MarkSold(part, false)
			warn("SellDefence request failed:", err)
		end)
end

-- One of this player's own totems, back into their hand
function LiftDefenceController:_liftTotem(part: BasePart)
	if self._selling then
		return
	end
	if not handsFree() then
		notifyError("Your hands are full! Put down what you're carrying first.")
		return
	end

	-- Lifted, not broken: it must not come down on the way into the hand
	PlacedDefenceController:MarkLifted(part)

	local release = self:_holdFor(part)
	liftDefence
		:Request(part)
		:andThen(function(success)
			release()
			if success == false then
				PlacedDefenceController:MarkLifted(part, false)
				notifyError("You can't pick up this totem right now! Get closer to it.")
			end
		end)
		:catch(function(err)
			release()
			PlacedDefenceController:MarkLifted(part, false)
			warn("LiftDefence request failed:", err)
		end)
end

-- A Robux defence back into the hands, carried like one just bought
function LiftDefenceController:_liftCarry(part: BasePart)
	if self._selling then
		return
	end
	if not handsFree() then
		notifyError("Your hands are full! Put down what you're carrying first.")
		return
	end

	local name = part:GetAttribute("Defence")
	local level = part:GetAttribute("Level")
	if type(name) ~= "string" or type(level) ~= "number" then
		return
	end

	-- Looked up before asking: the part, and the visual laid over it, are gone
	-- the moment the server says yes
	local template, reason = PlacedDefenceController:GetTemplate(name, level)
	if not template then
		warn(("LiftDefenceController: cannot carry '%s' -- %s"):format(name, tostring(reason)))
		return
	end

	-- Lifted, not broken: it must not come down on the way into the hands
	PlacedDefenceController:MarkLifted(part)

	local release = self:_holdFor(part)
	liftDefence
		:Request(part)
		:andThen(function(success)
			release()
			-- Read off the carry as well as the reply, which does not always
			-- come back: lifting sets Defence before the reply arrives
			if success or LocalPlayer:GetAttribute("Defence") == name then
				DefenceController:CarryModel(template)
			elseif success == false then
				PlacedDefenceController:MarkLifted(part, false)
				notifyError("You can't pick this up right now! Get closer to it.")
			end
		end)
		:catch(function(err)
			release()
			PlacedDefenceController:MarkLifted(part, false)
			warn("LiftDefence request failed:", err)
		end)
end

function LiftDefenceController:onInit() end

function LiftDefenceController:onStart()
	Observers.observeTag(PLACED_TAG, function(part)
		if not part:IsA("BasePart") then
			return function() end
		end

		-- A totem is lifted, and only by its owner. Anything else is sold, but
		-- only if it sells for money: never a Robux defence (the tesla tower),
		-- which the server gives no SellPrice.
		local name = part:GetAttribute("Defence")
		if type(name) ~= "string" then
			return function() end
		end
		local isTotem = TotemConfig[name] ~= nil
		if isTotem and part:GetAttribute("Owner") ~= LocalPlayer.UserId then
			return function() end
		end
		-- Neither a totem nor sold for money: a Robux defence, lifted instead
		local isRobux = not isTotem and part:GetAttribute("SellPrice") == nil
		local lifts = isTotem or isRobux

		-- Made here, on this client only, and parented to the server's part, so
		-- it goes when the part does
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = if lifts then "LiftPrompt" else "SellPrompt"
		prompt.ObjectText = name
		prompt.HoldDuration = PROMPT_HOLD
		prompt.MaxActivationDistance = PROMPT_DISTANCE
		prompt.RequiresLineOfSight = false
		if LOOK_SOUNDS[name] then
			prompt:SetAttribute("ProximitySounds", true)
		end
		-- Not until it has landed: false while its model is still dropping in,
		-- or not built yet
		local landed = false
		prompt.Enabled = false

		-- What the look highlight outlines: the defence's model as it is drawn,
		-- not this see-through footprint part the prompt sits on. The model is
		-- built by PlacedDefenceController for the same tag, so it may come a
		-- moment after this.
		local outline = Instance.new("ObjectValue")
		outline.Name = "HighlightTarget"
		outline.Parent = prompt
		local alive = true

		-- Hidden while the hands are full, or about to be, rather than refused
		-- on press -- and until the defence has landed
		local function refreshEnabled()
			prompt.Enabled = landed and handsFree()
		end
		local placingChanged = nil
		task.spawn(function()
			local deadline = os.clock() + MODEL_WAIT
			while alive do
				local model = PlacedDefenceController:GetModel(part)
				if model then
					outline.Value = model
					local function refreshLanded()
						landed = not model:GetAttribute(PLACING_ATTRIBUTE)
						refreshEnabled()
					end
					placingChanged = model:GetAttributeChangedSignal(PLACING_ATTRIBUTE):Connect(refreshLanded)
					refreshLanded()
					return
				end
				if os.clock() >= deadline then
					-- No model coming: nothing to wait on
					landed = true
					refreshEnabled()
					return
				end
				task.wait(0.1)
			end
		end)

		-- "Sell for x$", kept to what it pays as its health goes down -- or,
		-- for a totem, simply "Lift"
		local function refreshText()
			if lifts then
				prompt.ActionText = "Lift"
				return
			end
			local value = sellValue(part)
			prompt.ActionText = if value
				then ("Sell for %s$"):format(DefenceController.FormatDollars(value))
				else "Sell"
		end
		refreshText()
		local valueChanged = {}
		for _, attribute in { "SellPrice", "Hitpoints", "MaxHitpoints" } do
			table.insert(valueChanged, part:GetAttributeChangedSignal(attribute):Connect(refreshText))
		end

		PromptSetup.apply(prompt)
		prompt.Parent = part

		local carryChanged = LocalPlayer:GetAttributeChangedSignal("Carry"):Connect(refreshEnabled)
		local rebuyChanged = LocalPlayer:GetAttributeChangedSignal(AWAITING_REBUY_ATTRIBUTE):Connect(refreshEnabled)

		local triggered = prompt.Triggered:Connect(function()
			if isTotem then
				self:_liftTotem(part)
			elseif isRobux then
				self:_liftCarry(part)
			else
				self:_sell(part)
			end
		end)

		-- A sale's sound from the moment the hold starts (SellSoundBegin), cut
		-- off if it is let go of before it sells. A hold that completes ends
		-- too, about as it triggers: looked at HOLD_SETTLE on, by when a sale
		-- has been marked and the sound is left be.
		local holdBegan = prompt.PromptButtonHoldBegan:Connect(function()
			if not isTotem and not isRobux and handsFree() then
				PlacedDefenceController:SellSoundBegin(part)
			end
		end)
		local holdEnded = prompt.PromptButtonHoldEnded:Connect(function()
			task.delay(HOLD_SETTLE, function()
				PlacedDefenceController:SellSoundCancel(part)
			end)
		end)

		return function()
			alive = false
			if placingChanged then
				placingChanged:Disconnect()
			end
			carryChanged:Disconnect()
			rebuyChanged:Disconnect()
			for _, connection in valueChanged do
				connection:Disconnect()
			end
			triggered:Disconnect()
			holdBegan:Disconnect()
			holdEnded:Disconnect()
			prompt:Destroy()
		end
	end)
end

return LiftDefenceController
