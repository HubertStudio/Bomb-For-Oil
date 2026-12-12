--!nonstrict

local Observers = shared("Observers")
local Trove = shared("Trove")
local Net = shared("Net")
local Players = shared("Players")
local DefenceController = shared("DefenceController")
local pickupStands = shared("pickupStands")
local defencePrice = shared("defencePrice")
local notifyError = shared("notifyError")
local isLocalPlayerDead = shared("isLocalPlayerDead")

local LocalPlayer = Players.LocalPlayer

-- Longest a pickup waits for its reply before it settles on what the
-- server's Defence attribute says, in seconds: the reply does not always come
local SETTLE_TIME = 2

local ns = Net.Client("Defence")
local pickupDefence = ns:Rpc("PickupDefence")
local PromptSetup = shared("PromptSetup")

local PROMPT_ACTION_TEXT = "Pick up"
local PROMPT_MAX_DISTANCE = shared("PromptConfig").MaxDistance

-- On a bought defence's stand: how many times the usual reach its prompt has,
-- and the look highlight with it (placeDefenceStand; PromptSetup's
-- ReachMultiplier)
local PICKUP_REACH_ATTRIBUTE = "PickupReach"

-- `node`'s PickupReach, or the nearest model's it stands in that has one
local function pickupReachOf(node: Instance?): number?
	while node and node ~= workspace do
		local value = node:GetAttribute(PICKUP_REACH_ATTRIBUTE)
		if type(value) == "number" and value > 0 then
			return value
		end
		node = node.Parent
	end
	return nil
end

-- What each pickup costs is defencePrice's: the same sum BarracksService
-- charges, shared with the placement preview. The tesla tower has none -- it's
-- bought with Robux, and its prompt is its own controller's.

local function formatPrice(price: number): string
	if price <= 0 then
		return "Free"
	end

	if price % 1 == 0 then
		return ("$%d"):format(price)
	end

	return ("$%.2f"):format(price)
end

-- Prompts have no rich text, so the old price is struck through with a
-- combining stroke after every character
local function strikethrough(text: string): string
	return (text:gsub(".", "%0\u{0336}"))
end

-- What picking up `name` costs this player now, with its full price for the
-- label: nothing while free ones are left (defencePrice.free), which go
-- first. Nil for one with no dollar price.
local function pickupPrice(name: string): (number?, number?)
	local fullPrice, price = defencePrice.of(name)
	if price and defencePrice.free(name) > 0 then
		return fullPrice, 0
	end
	return fullPrice, price
end

-- "$100" normally; "$̶1̶0̶0̶ $60" when the engineer's discount applies, and
-- "$̶1̶0̶0̶ Free" for a free one
local function priceLabel(fullPrice: number, price: number): string
	if price < fullPrice then
		return ("%s %s"):format(strikethrough(formatPrice(fullPrice)), formatPrice(price))
	end

	return formatPrice(price)
end

-- Prompts live on the client, same as the barrel's: they are a local interaction
-- and there is no reason for the server to own them.
--
-- Picking up is a request rather than an action, though. A client cannot set an
-- attribute on a Player and have it replicate, and it should not be trusted to
-- decide it is carrying something anyway -- so it asks, and the server decides.
-- DefenceController watches for the resulting attribute and builds the visual.
return function()
	local trove = Trove.new()

	-- Prompts already set up. The tag can sit on a model and on parts or models
	-- inside it too; each of those would otherwise find the same prompt and
	-- append the price (and hook Triggered) a second time.
	local claimed = {}

	trove:Add(Observers.observeTag("Defence", function(tagged)
		-- The tag can sit on the part itself or on a model containing one. Either
		-- way the prompt goes on a part, and what gets carried is the model that
		-- part belongs to.
		local primary = if tagged:IsA("BasePart")
			then tagged
			else tagged.PrimaryPart or tagged:FindFirstChildWhichIsA("BasePart")

		if not primary then
			warn(("pickupDefence: '%s' has no BasePart to hold a prompt"):format(tagged.Name))
			return function() end
		end

		local model = if primary.Parent and primary.Parent:IsA("Model") then primary.Parent else tagged

		-- Reuse a prompt the model already ships with rather than adding a second
		-- one next to it. An authored prompt keeps whatever text and distance it
		-- was given; only one built here gets the defaults.
		local prompt = model:FindFirstChildWhichIsA("ProximityPrompt", true)
		local ownsPrompt = false

		-- Claimed by prompt, not by model: nested tagged models can each reach
		-- the same prompt, and a second setup would add the price again
		if prompt and claimed[prompt] then
			return function() end
		end

		if not prompt then
			prompt = Instance.new("ProximityPrompt")
			prompt.ActionText = PROMPT_ACTION_TEXT
			prompt.ObjectText = model.Name
			prompt.MaxActivationDistance = PROMPT_MAX_DISTANCE
			prompt.RequiresLineOfSight = false
			prompt.Parent = primary
			ownsPrompt = true
		end

		-- A bought defence's stand is picked up from further off: its prompt,
		-- and the highlight, which goes by its reach (pickupReachOf)
		local pickupReach = pickupReachOf(model) or pickupReachOf(tagged)
		if pickupReach then
			local own = prompt:GetAttribute("ReachMultiplier")
			prompt:SetAttribute("ReachMultiplier", (if type(own) == "number" and own > 0 then own else 1) * pickupReach)
		end

		PromptSetup.apply(prompt)
		claimed[prompt] = true

		-- A stand: where a pickup flies from, on every screen, and what shows
		-- as taken while its defence is carried
		local removeStand = pickupStands.add(model)

		-- The text without a price, kept on the prompt the first time it's seen.
		-- A prompt that already shows a price -- copied from a priced one, or set
		-- up before -- then never has a second price added after the first.
		if prompt:GetAttribute("BaseActionText") == nil then
			prompt:SetAttribute("BaseActionText", prompt.ActionText)
		end

		-- The price, added to the prompt's own text and kept current: an upgrade
		-- changes the level, and the player's class only arrives once their data
		-- has loaded
		local levelAttribute = defencePrice.levelAttribute(model.Name)
		local baseAction = prompt:GetAttribute("BaseActionText")
		local priceConnections = {}

		if levelAttribute then
			local function refreshPrice()
				local fullPrice, price = pickupPrice(model.Name)
				prompt.ActionText = if fullPrice and price
					then ("%s (%s)"):format(baseAction, priceLabel(fullPrice, price))
					else baseAction
			end

			refreshPrice()

			table.insert(priceConnections, workspace:GetAttributeChangedSignal(levelAttribute):Connect(refreshPrice))
			-- The free ones running out, or given
			table.insert(
				priceConnections,
				workspace:GetAttributeChangedSignal(defencePrice.freeAttribute(model.Name)):Connect(refreshPrice)
			)
			table.insert(priceConnections, LocalPlayer:GetAttributeChangedSignal("Class"):Connect(refreshPrice))
			table.insert(priceConnections, LocalPlayer:GetAttributeChangedSignal("ClassEffect"):Connect(refreshPrice))
		end

		local connection = prompt.Triggered:Connect(function()
			-- Prompts stay enabled. Whether a pickup is allowed depends on the
			-- player, not the model: Carry is set for a barrel as well as a
			-- defence, so hands full is hands full.
			if LocalPlayer:GetAttribute("Carry") then
				notifyError("Your hands are full! Put down what you're carrying first.")
				return
			end

			-- The money is everyone's and on show (Dollars), so a pickup that
			-- cannot be paid for is said here rather than asked about
			if levelAttribute then
				local _, price = pickupPrice(model.Name)
				local dollars = workspace:GetAttribute("Dollars") or 0
				if price and price > 0 and dollars < price then
					notifyError(("Not enough money! It costs $%s."):format(DefenceController.FormatDollars(price)))
					return
				end
			end

			--[=[
				Settled by whichever comes first: the server's Defence going on
				(it sold it -- set before it answers), the reply, or SETTLE_TIME
				passing. The reply alone cannot be waited on: it does not always
				arrive, and when it went missing the defence was paid for and
				carried on the server -- the arms up -- with nothing over the head
				here. Whether it was bought is read off Defence as much as the
				reply, and it is carried once, however it settles.
			]=]
			local done = false
			local defenceSet: RBXScriptConnection? = nil

			local function finish(replied: boolean?)
				if done then
					return
				end
				done = true
				if defenceSet then
					defenceSet:Disconnect()
					defenceSet = nil
				end

				local bought = replied == true or LocalPlayer:GetAttribute("Defence") ~= nil
				if bought then
					-- The exact model this prompt belongs to. The controller cannot
					-- work it out from the name: several pickups share one, a model
					-- per level.
					if not isLocalPlayerDead() and not DefenceController:IsCarryShown(LocalPlayer) then
						DefenceController:CarryModel(model)
					end
				elseif replied == false then
					notifyError("You can't pick this up right now!")
				end
			end

			defenceSet = LocalPlayer:GetAttributeChangedSignal("Defence"):Connect(function()
				if LocalPlayer:GetAttribute("Defence") ~= nil then
					finish()
				end
			end)
			task.delay(SETTLE_TIME, function()
				finish()
			end)

			pickupDefence
				-- The name, not the model: pickup models exist only on the client,
				-- so an instance reference would arrive at the server as nil
				:Request(model.Name)
				:andThen(function(success)
					finish(success == true)
				end)
				:catch(function(err)
					warn("Request failed:", err)
					finish()
				end)
		end)

		return function()
			claimed[prompt] = nil
			removeStand()
			connection:Disconnect()

			for _, priceConnection in priceConnections do
				priceConnection:Disconnect()
			end

			-- Only tear down a prompt this created. An authored one belongs to the
			-- model and has to survive the tag going away -- with its own text back.
			if ownsPrompt then
				prompt:Destroy()
			elseif prompt.Parent then
				prompt.ActionText = baseAction
			end
		end
	end), workspace)

	return trove
end
