--!nonstrict

--[=[
	How every ProximityPrompt in the game is set up for the look-and-hold
	interaction (PromptHighlightController). Called by whatever makes a prompt,
	right after making it -- rather than the whole workspace being watched for
	prompts, which ran a check on every part, zombie and mine fragment that ever
	appeared.

	  - Custom style: no Roblox popup; the line under the dot stands in for it
	  - No key of its own, and no hold of its own: holding the click is the way in
	  - Shows alongside every other prompt in reach; the dot picks among them
	  - Reaches PromptConfig.MaxDistance, times a ReachMultiplier attribute for
	    the odd one that needs further, plus a ProximityAdder -- studs, for a
	    very big model whose middle is far from its edge -- and is held there.
	    ProximityAdder is read off the prompt, else off the nearest model it
	    sits in, else off a model standing directly in that one (a drill on its
	    marker), else off what its HitTarget / HighlightTarget names. How close
	    the player has to be to what is looked at is lookReach plus that
	    target's own adder (targetAdder); the look highlight fades over it.

	Safe to call more than once on the same prompt.

	A prompt made on this client can have its press handled here instead of
	on its own Triggered (onPress): then a finished hold on it always goes
	through, even while Roblox has it hidden (pressed).
]=]

local PromptConfig = shared("PromptConfig")

-- The key every prompt is given, so no ordinary key fires one. Not
-- KeyCode.Unknown -- a mouse click is an input whose KeyCode is Unknown, so
-- that made every click fire the prompt on the spot.
local UNUSED_KEY = Enum.KeyCode.F15

-- Extra studs of reach for a very big model, on the prompt or its model
local ADDER_ATTRIBUTE = "ProximityAdder"

-- How long a finished hold waits for Roblox's own Triggered before pressing
-- the prompt itself (pressed), and how long after that a late Triggered is
-- taken for the same press
local TRIGGER_WAIT = 0.1
local LATE_TRIGGER = 0.5

local function adderOf(instance: Instance?): number?
	local value = instance and instance:GetAttribute(ADDER_ATTRIBUTE)
	return if type(value) == "number" then value else nil
end

-- The ProximityAdder that applies to `prompt`: its own, else the nearest
-- ancestor's that has one, else that of a model standing directly in its
-- nearest model (a drill built in its marker), else what its HitTarget or
-- HighlightTarget names
local function proximityAdder(prompt: ProximityPrompt): number
	local own = adderOf(prompt)
	if own then
		return own
	end

	local node = prompt.Parent
	while node and node ~= workspace and node ~= game do
		local value = adderOf(node)
		if value then
			return value
		end
		node = node.Parent
	end

	local model = prompt:FindFirstAncestorWhichIsA("Model")
	if model and model ~= workspace then
		for _, child in model:GetChildren() do
			local value = child:IsA("Model") and child.Name ~= prompt:GetAttribute("ExtraHitChild") and adderOf(child)
			if value then
				return value
			end
		end
	end

	for _, name in { "HitTarget", "HighlightTarget" } do
		local link = prompt:FindFirstChild(name)
		if link and link:IsA("ObjectValue") then
			local value = adderOf(link.Value)
			if value then
				return value
			end
		end
	end

	return 0
end

local PromptSetup = {}

--[=[
	The ProximityAdder that applies to `target`, the thing looked at: its own,
	else the nearest ancestor's that has one, else that of a model standing
	directly in it -- a drill built inside its marker, whose template carries
	the attribute. `skipChild` names a child not to read it off: the showcase
	parented into a tycoon button is a copy of the building, attribute and all,
	and is its own target with its own reach, not the button's.

	Read off the target, never off the prompt: a prompt's own adder only stretches
	where Roblox shows it from (see apply), which says nothing about how close
	the player has to be to what is looked at.
]=]
function PromptSetup.targetAdder(target: Instance?, skipChild: string?): number
	local node = target
	while node and node ~= workspace and node ~= game do
		local value = adderOf(node)
		if value then
			return value
		end
		node = node.Parent
	end

	if target then
		for _, child in target:GetChildren() do
			if child:IsA("Model") and child.Name ~= skipChild then
				local value = adderOf(child)
				if value then
					return value
				end
			end
		end
	end

	return 0
end

-- Prompts already set up, so a second call does not stack its connections
local applied = setmetatable({}, { __mode = "k" })

-- [prompt] = its press (onPress): { handler, triggeredAt, pressedAt }. A plain
-- table, each entry cleared as its prompt is destroyed.
local presses = {}

function PromptSetup.isApplied(prompt: ProximityPrompt): boolean
	return applied[prompt] == true
end

--[=[
	How close the player has to be to what a prompt is about -- measured to the
	thing looked at, its hitbox, not to wherever the prompt itself sits: the
	shared reach, times the prompt's ReachMultiplier. The target's own
	ProximityAdder goes on top of this (targetAdder), read where it is looked
	at; the prompt's is left out.
]=]
function PromptSetup.lookReach(prompt: ProximityPrompt): number
	local multiplier = prompt:GetAttribute("ReachMultiplier")
	return PromptConfig.MaxDistance * (if type(multiplier) == "number" and multiplier > 0 then multiplier else 1)
end

--[=[
	Runs `handler` when `prompt` -- one made on this client -- is pressed: on
	its Triggered, and when a hold on it finishes but Roblox fires nothing
	(pressed).

	Roblox hides a prompt whose spot is off screen, and the look-and-hold
	still picks it: a big platform's prompt sits on one part of it, off
	screen while the player looks at another end of it. There the hold
	filled and nothing happened -- no Triggered, by all signs (the user,
	12-04, selling a barrel at the train).
]=]
function PromptSetup.onPress(prompt: ProximityPrompt, handler: () -> ())
	local press = { handler = handler, triggeredAt = -math.huge, pressedAt = -math.huge }
	presses[prompt] = press
	prompt.Triggered:Connect(function()
		press.triggeredAt = os.clock()
		-- Already pressed here for this hold: Roblox only came late
		if press.triggeredAt - press.pressedAt < LATE_TRIGGER then
			return
		end
		handler()
	end)
	prompt.Destroying:Connect(function()
		if presses[prompt] == press then
			presses[prompt] = nil
		end
	end)
end

--[=[
	A hold on `prompt` has just finished (PromptHighlightController), pressed
	at `at` (os.clock, taken before Roblox was asked: its Triggered can fire
	inside InputHoldBegin). If its press is handled here (onPress) and Roblox
	fires no Triggered for it within TRIGGER_WAIT, it is pressed here.
]=]
function PromptSetup.pressed(prompt: ProximityPrompt, at: number)
	local press = presses[prompt]
	if not press then
		return
	end
	task.delay(TRIGGER_WAIT, function()
		if presses[prompt] ~= press or press.triggeredAt >= at or not prompt.Enabled then
			return
		end
		press.pressedAt = os.clock()
		press.handler()
	end)
end

function PromptSetup.apply(prompt: ProximityPrompt)
	if not prompt or applied[prompt] then
		return
	end
	applied[prompt] = true

	prompt.Style = Enum.ProximityPromptStyle.Custom
	prompt.KeyboardKeyCode = UNUSED_KEY
	prompt.HoldDuration = 0
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.AlwaysShow

	local function reach(): number
		return PromptSetup.lookReach(prompt) + proximityAdder(prompt)
	end
	local function hold()
		local wanted = reach()
		if prompt.MaxActivationDistance ~= wanted then
			prompt.MaxActivationDistance = wanted
		end
	end
	-- A model put into the prompt's own model later -- a drill built on its
	-- marker, swapped on an upgrade -- may carry the adder, so its arrival and
	-- going are watched as well, on whichever model the prompt is in now
	local watching = nil
	local watchConnections = {}
	local function watch()
		local model = prompt:FindFirstAncestorWhichIsA("Model")
		if model == watching then
			return
		end
		for _, connection in watchConnections do
			connection:Disconnect()
		end
		table.clear(watchConnections)
		watching = model
		if model and model ~= workspace then
			table.insert(watchConnections, model.ChildAdded:Connect(hold))
			table.insert(watchConnections, model.ChildRemoved:Connect(hold))
		end
	end

	hold()
	watch()
	prompt:GetPropertyChangedSignal("MaxActivationDistance"):Connect(hold)
	prompt:GetAttributeChangedSignal("ReachMultiplier"):Connect(hold)
	prompt:GetAttributeChangedSignal(ADDER_ATTRIBUTE):Connect(hold)
	-- Usually set up before it is parented: the model it lands in is only
	-- known once it is, and may say how much further it reaches
	prompt.AncestryChanged:Connect(function()
		watch()
		hold()
	end)
end

return PromptSetup
