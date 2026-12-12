--!nonstrict

--[=[
	The stands defences are picked up from -- the models standing at the
	barracks and in the tycoon with a Pick up prompt, and the tesla tower's --
	and how a stand looks while its defence is being carried.

	Stands are registered by whatever gives them their prompt (pickupDefence,
	TeslaTowerController), on every client, so another player's pickup can fly
	from the stand it came off: found here by the model's name, near them.

	Each stand has its name over it, and a defence's level under that, on
	every client (standLabel).

	While the local player carries a defence taken off a stand, that stand is a
	see-through ghost on their screen -- taken -- and fills back in once the
	defence is dropped or placed. A stand rebuilt meanwhile (an upgrade swaps
	its model) comes in as a ghost too. Done with LocalTransparencyModifier, a
	layer over the parts' own transparency that only this client sees: nobody
	else's stand changes, and fading the layer back to 0 is the whole of
	restoring it.
]=]

local TweenService = game:GetService("TweenService")

local standLabel = shared("standLabel")

local pickupStands = {}

-- How see-through a taken stand is, and how quickly it goes and comes back
local GHOST = 0.7
local GHOST_IN = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local GHOST_OUT = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- [model] = true for every stand in the world
local stands = {}

-- The name of the stands shown as taken, while one is
local ghostName: string? = nil

-- [model] = { value, looks, changed, tween } for every stand faded, or fading back
local faders = {}

-- What of `model` can be faded
local function looksOf(model: Instance): { Instance }
	local looks = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") or descendant:IsA("Decal") or descendant:IsA("Texture") then
			table.insert(looks, descendant)
		end
	end
	return looks
end

local function dropFader(model: Model)
	local fader = faders[model]
	if not fader then
		return
	end
	faders[model] = nil
	if fader.tween then
		fader.tween:Cancel()
	end
	fader.changed:Disconnect()
	fader.value:Destroy()
end

--[=[
	Takes `model` to `amount` of see-through. One value per stand, every part
	following it, so the whole model fades as one.
]=]
local function fadeTo(model: Model, amount: number, info: TweenInfo)
	local fader = faders[model]
	if not fader then
		if amount <= 0 then
			return
		end
		local value = Instance.new("NumberValue")
		local looks = looksOf(model)
		fader = {
			value = value,
			looks = looks,
			changed = value.Changed:Connect(function(layer)
				for _, look in looks do
					look.LocalTransparencyModifier = layer
				end
			end),
		}
		faders[model] = fader
	end

	if fader.tween then
		fader.tween:Cancel()
	end
	local tween = TweenService:Create(fader.value, info, { Value = amount })
	fader.tween = tween
	tween:Play()

	-- Solid again: nothing left to keep
	if amount <= 0 then
		tween.Completed:Connect(function(state)
			if state == Enum.PlaybackState.Completed and faders[model] == fader then
				for _, look in fader.looks do
					look.LocalTransparencyModifier = 0
				end
				dropFader(model)
			end
		end)
	end
end

--[=[
	Registers `model` as a stand. Returns a function that takes it off again,
	for whatever registered it to call when the model goes.
]=]
function pickupStands.add(model: Model): () -> ()
	stands[model] = true

	-- Its name over it, and its level under that: a stand is a bought
	-- defence's (a locked one's ghost is labelled by UnlockGhostController)
	local removeLabel = standLabel.attach(model, nil, true)

	-- Rebuilt while its defence is out: taken, like the one it replaced
	if ghostName and model.Name == ghostName then
		fadeTo(model, GHOST, GHOST_IN)
	end

	local destroying = model.Destroying:Connect(function()
		stands[model] = nil
		dropFader(model)
		removeLabel()
	end)

	return function()
		destroying:Disconnect()
		stands[model] = nil
		dropFader(model)
		removeLabel()
	end
end

--[=[
	The stand called `name` nearest `near`, within `reach` studs of it, if any:
	where a defence carried by someone standing at `near` was taken from.
]=]
function pickupStands.find(name: string, near: Vector3, reach: number): Model?
	local best, bestDistance = nil, reach
	for model in stands do
		if model.Name == name and model:IsDescendantOf(workspace) then
			local distance = (model:GetPivot().Position - near).Magnitude
			if distance <= bestDistance then
				best, bestDistance = model, distance
			end
		end
	end
	return best
end

--[=[
	Shows the stands called `name` as taken, on this screen: the local player
	has just picked their defence up.
]=]
function pickupStands.ghost(name: string)
	pickupStands.unghost()
	ghostName = name
	for model in stands do
		if model.Name == name then
			fadeTo(model, GHOST, GHOST_IN)
		end
	end
end

-- Every stand shown as taken, filled back in: the carry is over
function pickupStands.unghost()
	ghostName = nil
	for model in faders do
		fadeTo(model, 0, GHOST_OUT)
	end
end

return pickupStands
