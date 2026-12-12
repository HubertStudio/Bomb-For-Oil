--!nonstrict

--[=[
	What a player's arms do while they hold something.

	  Carrying    both arms straight up, holding it over the head. A defence, a
	              totem and a barrel are all carried that way, and the server
	              marks all three with the Carry attribute.
	Filling a barrel at the tank is not posed here: BarrelFill plays the bomb's
	hold animation for it, and the arms swing up from wherever that leaves them
	once the barrel is full.

	The arms are turned on their shoulder joints and nothing else: each stays
	where it hangs from the shoulder and swings forward and up about it -- down,
	out in front, overhead are three points along one swing, so moving between
	any of them always goes through the front. Done on the joint's Transform
	every frame, after the animations have posed it, so it overrides walking,
	running and a tool's hold pose while it lasts.

	R6: one Motor6D per arm, Left Shoulder and Right Shoulder in the Torso.

	Run on every client for every player, the same way the carried models are,
	so everyone sees everyone's arms.
]=]

local RunService = game:GetService("RunService")
local Profiler = shared("Profiler")

local Observers = shared("Observers")

-- The full swing, about the shoulder: 180 degrees is straight up. Holding a
-- barrel out in front is halfway along it.
local RAISE_ANGLE = math.rad(180)

-- Where along the swing each pose sits: 0 is hanging, 1 is RAISE_ANGLE
local POSE_DOWN = 0
local POSE_FORWARD = 0.5
local POSE_UP = 1

-- A lean in toward the head once the arms are up, so the hands meet under
-- what they hold. Zero until straight up is confirmed: which way it tips
-- depends on the rig.
local INWARD_ANGLE = math.rad(0)

-- How far the raised arms are lifted, straight up along the torso, in studs.
-- An R6 arm is one rigid part, so reaching higher means moving the whole arm.
-- Only overhead: held out in front, the arms stay on the shoulders.
local RAISE_LIFT = 0.5

-- How long the whole swing takes, down to up or back, in seconds. Going only
-- part of the way -- down to forward, forward to up -- takes its share.
local RAISE_TIME = 0.2
local LOWER_TIME = 0.25

local SHOULDERS = {
	-- R6 shoulders swing about their own Z, forward being the positive way on
	-- the right and the negative way on the left. The inward lean is about the
	-- arm's length, opposite ways on the two sides too.
	{ joint = "Right Shoulder", forward = 1, inward = 1 },
	{ joint = "Left Shoulder", forward = -1, inward = -1 },
}

local CarryPoseController = {}

-- [character] = { player, joints, level }
local posed = {}

-- [character] = how many things have the arms right now (BarrelSell's throw, a
-- defence being caught -- one can still be easing out as the next begins)
local suspended = {}

--[=[
	Hands `character`'s arms to something else (`on`) or takes them back,
	once everything that took them has given them back. Whatever pose they
	were held in is let go of: they come back from hanging -- or from `level`
	along the swing, for one that hands them back exactly as this holds them
	there (1, overhead) -- and go on from there to wherever they belong.

	Returns how far along the swing they were, so whatever takes them can
	start from exactly there.
]=]
function CarryPoseController:Suspend(character: Model, on: boolean, level: number?): number
	local holders = (suspended[character] or 0) + (if on then 1 else -1)
	suspended[character] = if holders > 0 then holders else nil

	local state = posed[character]
	local was = if state then state.level else 0
	if state and (on or holders <= 0) then
		state.level = if on then 0 else math.clamp(level or 0, 0, 1)
	end
	return was
end

-- How far along the swing `character`'s arms are, 0 hanging to 1 overhead --
-- 0 while anything else has them (Suspend)
function CarryPoseController:GetLevel(character: Model): number
	if suspended[character] then
		return 0
	end
	local state = posed[character]
	return if state then state.level else 0
end

-- Where along the swing `player`'s arms belong right now
local function targetFor(player: Player): number
	if player:GetAttribute("Carry") then
		return POSE_UP
	end
	-- Filling has an animation of its own (BarrelFill plays BigBombHandle),
	-- which the arms are left to
	return POSE_DOWN
end

--[=[
	The arm's pose at `level` along the swing: turned forward about the
	shoulder's own Z, and -- over the upper half, once it is heading overhead --
	lifted along the torso's up and leaned in about the arm's length.

	Built from the angle itself rather than eased between two ends. Half a turn
	is the same rotation either way round, so easing between hanging and raised
	lets the arm swing up the back as easily as the front; stepping the angle
	keeps it going forward on the way up and the way down.
]=]
local function armPose(spec, level: number): CFrame
	local overhead = math.clamp((level - POSE_FORWARD) / (POSE_UP - POSE_FORWARD), 0, 1)

	return CFrame.new(0, RAISE_LIFT * overhead, 0)
		* CFrame.Angles(0, 0, RAISE_ANGLE * spec.forward * level)
		* CFrame.Angles(INWARD_ANGLE * spec.inward * overhead, 0, 0)
end

local function smoothstep(x: number): number
	return x * x * (3 - 2 * x)
end

--[=[
	Moves every character's arms along the swing toward where they belong, and
	lays the pose over what the animations produced this frame.
]=]
local function step(dt: number)
	for character, state in posed do
		if not character.Parent then
			posed[character] = nil
			suspended[character] = nil
			continue
		end

		-- Someone else's arms for now
		if suspended[character] then
			continue
		end

		local target = targetFor(state.player)
		if state.level < target then
			state.level = math.min(state.level + dt / RAISE_TIME, target)
		elseif state.level > target then
			state.level = math.max(state.level - dt / LOWER_TIME, target)
		end

		-- Hanging and staying there: the animations have the arms to themselves
		if state.level <= 0 then
			continue
		end

		-- How much the pose overrides the animations: fully, from the moment the
		-- arms are out in front, easing in on the way there
		local blend = smoothstep(math.min(state.level / POSE_FORWARD, 1))

		for _, entry in state.joints do
			local joint = entry.joint
			if joint.Parent then
				-- What is left to blend is always less than half a turn, since
				-- the pose itself is already partway round, so it stays in front
				joint.Transform = joint.Transform:Lerp(armPose(entry.spec, state.level), blend)
			end
		end
	end
end

function CarryPoseController:onInit() end

function CarryPoseController:onStart()
	-- After the animations have posed the joints for this frame, and before the
	-- frame is drawn, so the pose is laid over them rather than replaced
	RunService.Stepped:Connect(Profiler.wrap("Carry.Pose", function(_, dt)
		step(dt)
	end))

	-- Every character is tracked from the moment it spawns; step reads the
	-- player's attributes each frame to know where its arms belong. A respawn
	-- starts clean, hanging.
	Observers.observeCharacter(function(player, character)
		local torso = character:WaitForChild("Torso", 10)
		if not torso then
			return function() end
		end

		local joints = {}
		for _, spec in SHOULDERS do
			local joint = torso:WaitForChild(spec.joint, 5)
			if joint and joint:IsA("Motor6D") then
				table.insert(joints, { joint = joint, spec = spec })
			end
		end

		if #joints == 0 then
			return function() end
		end

		posed[character] = { player = player, joints = joints, level = 0 }

		return function()
			posed[character] = nil
		end
	end)
end

return CarryPoseController
