--!nonstrict

--[=[
	The pose a player lies in once they are dead.

	When the local character dies it plays ReplicatedStorage.Assets.Anims.
	DeadPlayer on itself and holds the last frame until the respawn takes the
	body away. Played by this client on its own character, so it replicates:
	everyone else sees the same pose.

	The body has to still be in one piece for any of that to show:
	GameplayService turns BreakJointsOnDeath off on every character. And the
	pose has to be the only thing laying it down: settleDeadBody stands it
	upright and anchors it first, so physics does not topple it as well.
]=]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local settleDeadBody = shared("settleDeadBody")

local LocalPlayer = Players.LocalPlayer

local ANIMATION_NAME = "DeadPlayer"

-- Over anything still playing when it died, walk or blaster pose alike
local PRIORITY = Enum.AnimationPriority.Action4
local FADE_IN = 0.15

-- Stopped this far short of the end and held there. A track left to finish
-- stops, and the body would snap back to standing.
local HOLD_BEFORE_END = 0.03

local DeathPoseController = {}

local function findAnimation(): Animation?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local anims = assets and assets:FindFirstChild("Anims")
	local animation = anims and anims:FindFirstChild(ANIMATION_NAME)
	if animation and animation:IsA("Animation") then
		return animation
	end
	return nil
end

-- Plays the death pose on `humanoid` and holds its last frame
local function playDeathPose(humanoid: Humanoid)
	local animation = findAnimation()
	if not animation then
		warn(("[DeathPoseController] no Animation at ReplicatedStorage.Assets.Anims.%s"):format(ANIMATION_NAME))
		return
	end

	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end

	-- Whatever was playing when it died stops under it
	for _, track in animator:GetPlayingAnimationTracks() do
		track:Stop(FADE_IN)
	end

	local track = animator:LoadAnimation(animation)
	track.Priority = PRIORITY
	track.Looped = false
	track:Play(FADE_IN)

	-- Its length is only known once the animation has loaded
	local waited = 0
	while track.Length <= 0 and waited < 5 do
		waited += task.wait()
	end
	if track.Length <= 0 then
		return
	end

	task.delay(math.max(track.Length - HOLD_BEFORE_END, 0), function()
		if track.IsPlaying then
			track:AdjustSpeed(0)
		end
	end)
end

local function watchCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not (humanoid and humanoid:IsA("Humanoid")) then
		return
	end

	humanoid.Died:Connect(function()
		-- Upright and pinned first, so the pose alone lays it down. The server
		-- does the same for everyone else; this is for this screen, at once.
		settleDeadBody(character)
		task.spawn(playDeathPose, humanoid)
	end)
end

function DeathPoseController:onInit() end

function DeathPoseController:onStart()
	LocalPlayer.CharacterAdded:Connect(watchCharacter)
	if LocalPlayer.Character then
		task.spawn(watchCharacter, LocalPlayer.Character)
	end
end

return DeathPoseController
