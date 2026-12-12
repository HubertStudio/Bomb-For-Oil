--!nocheck
--[=[
	A gun's own animations on the character holding it -- the hold (Idle), the
	shot and the reload, from its Animations folder -- as everyone else sees
	it. In first person the view model has its own (ViewModelController).

	Loaded as soon as the gun is handed out, onto this player's character, and
	kept from then on: loading them is the one moment that costs -- the first
	time, the download and the reading of them both -- so it happens out of the
	way rather than the moment the gun is first taken out, and never again
	each time after. Only the three it plays (PLAYED): anything else in the
	folder is never loaded at all.

	A loaded track counts toward the Animator's limit of 64 until it is
	destroyed, whether or not it is playing -- tracks that were only stopped
	once piled up with every blaster equipped, every respawn and every new
	tool, until the character could not play anything at all, its own walk and
	idle included. So a gun holds only those three, on the one character, and
	lets them go when it goes (destroy) or its holder's character is another
	one (loadAnimations).
]=]

local Players = game:GetService("Players")

local Constants = shared("Constants")

-- The animations a gun plays on the character, by their names in its
-- Animations folder
local PLAYED = { "Idle", "Shoot", "Reload" }

-- The Animator a gun's animations play on: the character holding it, or --
-- still in the backpack -- this player's own
local function animatorFor(blaster: Tool): Animator?
	local holder = blaster.Parent
	local character = if holder and holder:IsA("Model") then holder else Players.LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid and humanoid:FindFirstChildOfClass("Animator")
end

local CharacterAnimationController = {}
CharacterAnimationController.__index = CharacterAnimationController

function CharacterAnimationController.new(blaster: Tool)
	local self = {
		enabled = false,
		blaster = blaster,
		animationTracks = {},
		-- The Animator they are loaded on
		animator = nil :: Animator?,
	}
	setmetatable(self, CharacterAnimationController)

	-- Loaded now, as the gun is handed out, not the first time it is taken out
	task.defer(function()
		if blaster.Parent then
			self:loadAnimations()
		end
	end)
	-- Let go of with the gun
	self.destroying = blaster.Destroying:Connect(function()
		self:destroy()
	end)

	return self
end

-- Both no-ops while the blaster is put away: its tracks are kept loaded then,
-- but never played
function CharacterAnimationController:playShootAnimation()
	local track = self.enabled and self.animationTracks.Shoot
	if track then
		-- Only as far as the gun's shootKick says, as in first person
		-- (ViewModelController)
		local kick = self.blaster:GetAttribute(Constants.SHOOT_KICK_ATTRIBUTE)
		track:Play(0, if type(kick) == "number" then math.clamp(kick, 0, 1) else 1)
	end
end

function CharacterAnimationController:playReloadAnimation(reloadTime: number)
	local track = self.enabled and self.animationTracks.Reload
	if track then
		local speed = track.Length / reloadTime
		track:Play(0.1, 1, speed)
	end
end

-- The three it plays, loaded on the character that is to play them -- once:
-- nothing to do if they are on that one already
function CharacterAnimationController:loadAnimations()
	local animator = animatorFor(self.blaster)
	if not animator or (animator == self.animator and next(self.animationTracks)) then
		return
	end
	self:unloadAnimations()

	local folder = self.blaster:FindFirstChild("Animations")
	if not folder then
		return
	end
	for _, name in PLAYED do
		local animation = folder:FindFirstChild(name)
		if animation and animation:IsA("Animation") then
			local track = animator:LoadAnimation(animation)
			-- Played once a time, whatever Looping it was published with
			if Constants.ONE_SHOT_ANIMATIONS[name] then
				track.Looped = false
			end
			self.animationTracks[name] = track
		end
	end
	self.animator = animator
	-- Unlike the ViewModelController, we won't tie any sounds to these animations.
	-- Since we're playing these animations from the client and relying on default replication behavior,
	-- any sounds we played here would overlap the view model sounds and wouldn't replicate.
end

-- Stops and destroys every loaded track: off the Animator's count for good
function CharacterAnimationController:unloadAnimations()
	for _, track in self.animationTracks do
		track:Stop()
		track:Destroy()
	end
	table.clear(self.animationTracks)
	self.animator = nil
end

function CharacterAnimationController:enable()
	if self.enabled then
		return
	end
	self.enabled = true

	-- Already loaded, as a rule: only a gun taken out before its own load ran,
	-- or by a new character, loads here
	self:loadAnimations()
	local idle = self.animationTracks.Idle
	if idle then
		idle:Play()
	end
end

function CharacterAnimationController:disable()
	if not self.enabled then
		return
	end
	self.enabled = false

	-- Stopped, not unloaded: kept for the next time it is taken out
	for _, track in self.animationTracks do
		track:Stop()
	end
end

function CharacterAnimationController:destroy()
	self.enabled = false
	if self.destroying then
		self.destroying:Disconnect()
		self.destroying = nil
	end
	self:unloadAnimations()
end

return CharacterAnimationController
