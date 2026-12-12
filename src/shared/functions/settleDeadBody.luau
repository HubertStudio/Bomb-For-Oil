--!nonstrict

--[=[
	Stands a dead character upright where it died, feet on the ground, and
	anchors it there -- so the death pose animation (DeathPoseController) is the
	only thing laying the body down.

	Left to physics the body topples over on its own, and the animation then
	lays it down a second time from wherever it landed: it ends up at an angle,
	and the posed limbs knocking against the ground keep it rocking. Anchored
	upright, the animation's lying pose sits flat on the ground and stays still.

	Run on the server so everyone sees it, and by the dying player's own client
	so they see it at once.
]=]

local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.IgnoreWater = true

-- How far below the root the ground is looked for: a body killed in mid-air
-- is set down on whatever is under it
local GROUND_SEARCH = 60

local function settleDeadBody(character: Model)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not (humanoid and root and root:IsA("BasePart")) then
		return
	end

	-- How high the root sits above the ground when standing. R6 stands on its
	-- legs with no hip height; R15 says it in HipHeight.
	local rootAbove = humanoid.HipHeight + root.Size.Y / 2
	if humanoid.RigType == Enum.HumanoidRigType.R6 then
		local leg = character:FindFirstChild("Left Leg") or character:FindFirstChild("Right Leg")
		rootAbove += if leg and leg:IsA("BasePart") then leg.Size.Y else 2
	end

	local position = root.Position
	params.FilterDescendantsInstances = { character }
	local hit = workspace:Raycast(position + Vector3.new(0, 2, 0), Vector3.new(0, -GROUND_SEARCH, 0), params)
	local groundY = if hit then hit.Position.Y else position.Y - rootAbove

	-- Facing kept, flat: upright whatever angle it had started falling at
	local look = root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-3 then
		flat = Vector3.zAxis
	end

	local standing = Vector3.new(position.X, groundY + rootAbove, position.Z)
	root.Anchored = true
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	root.CFrame = CFrame.lookAt(standing, standing + flat.Unit)
end

return settleDeadBody
