--!nonstrict

--[=[
	A thrown bomb: the whole bomb, not just its Handle.

	A bomb Tool's Handle is only the grip -- invisible, with the bomb you
	actually see welded to it. Throwing a copy of the Handle alone threw an
	invisible block. This copies the whole Tool instead, keeps every weld, and
	turns it into a plain Model fit to fly:

	  - no scripts in it, so a copy of the Tool does not start acting as one
	  - the Handle is the body that flies and collides, and stays hidden
	  - everything else rides along on its welds, weightless and passing
	    through things, so the shape that collides is the Handle's alone

	Used by the thrower's own bomb (the bomb Tool's script) and by the copy
	every other player sees (BombsReplicationController), so both fly the same
	thing the same way.
]=]

local BombThrowable = {}

-- Petrol pockets: a thrown bomb flies straight through them rather than going
-- off on them
local POCKETS_FOLDER_NAME = "PetrolPockets"

-- Whether `part` is a petrol pocket's, which a thrown bomb is not stopped by
function BombThrowable.isPocket(part: Instance): boolean
	local pockets = workspace:FindFirstChild(POCKETS_FOLDER_NAME)
	return pockets ~= nil and part:IsDescendantOf(pockets)
end

-- Lets `bomb` pass through every pocket in the world: no bounce off them
-- either, not only no blast
function BombThrowable.passThroughPockets(bomb: BasePart)
	local pockets = workspace:FindFirstChild(POCKETS_FOLDER_NAME)
	if not pockets then
		return
	end

	for _, part in pockets:GetDescendants() do
		if part:IsA("BasePart") then
			local constraint = Instance.new("NoCollisionConstraint")
			constraint.Part0 = bomb
			constraint.Part1 = part
			constraint.Parent = bomb
		end
	end
end

--[=[
	Builds a throwable copy of `tool`, puts it in `parent`, and sets it flying:
	its Handle at `start` -- the position the thrower's own bomb started from,
	which is what they send -- moving at `velocity`. Passes
	through everything until `collide()` is called on the returned handle --
	the thrower leaves a moment for it to clear their arm.

	Returns the model (destroy it when it lands) and its Handle (the part that
	flies, is touched and says where it is), or nil if the tool has no Handle.
]=]
function BombThrowable.launch(tool: Instance, parent: Instance, start: Vector3, velocity: Vector3): (Model?, BasePart?)
	local copy = tool:Clone()

	-- A copy of the Tool would run its own scripts: none of those
	for _, descendant in copy:GetDescendants() do
		if descendant:IsA("LuaSourceContainer") then
			descendant:Destroy()
		end
	end

	local model = Instance.new("Model")
	model.Name = tool.Name
	for _, child in copy:GetChildren() do
		child.Parent = model
	end
	copy:Destroy()

	local handle = model:FindFirstChild("Handle")
	if not (handle and handle:IsA("BasePart")) then
		model:Destroy()
		return nil, nil
	end
	model.PrimaryPart = handle

	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = false
			part.CanCollide = false
			part.CanQuery = false
			-- Only the Handle reports what it hits
			part.CanTouch = part == handle
			part.Massless = part ~= handle
			-- Whatever the bomb in hand was faded to, this one is seen whole
			part.LocalTransparencyModifier = 0
		end
	end
	-- The grip: never seen, in the hand or in the air
	handle.Transparency = 1

	-- In the world first, moved second: moved before it is in the world, the
	-- welds would put it back where the template stands as it arrived
	model.Parent = parent
	BombThrowable.passThroughPockets(handle)
	model:PivotTo(model:GetPivot() + (start - handle.Position))
	handle.AssemblyLinearVelocity = velocity

	return model, handle
end

-- Lets a thrown bomb hit things: its Handle only, the rest stays weightless
function BombThrowable.collide(handle: BasePart)
	if handle.Parent then
		handle.CanCollide = true
	end
end

return BombThrowable
