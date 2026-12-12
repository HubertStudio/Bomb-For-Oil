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
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Constants = shared("Constants")

--[=[
	The character's gun animations (third person only -- the view model's in
	first person are its own: ViewModelController), from
	ReplicatedStorage.Assets.Anims rather than each gun's own folder (the user,
	12-11): the pistol's for tier 1 and 2 guns and the Tesla gun, the rifle's
	for tiers 3, 4 and 5. A gun is told by its name: G<n>T<tier>, or TeslaGun.
	A gun named otherwise, or an animation missing from Anims, plays its own
	folder's as before. (Ported from the gameplay place, 12-11.)
]=]
local PISTOL = { Idle = "PistolHold", Shoot = "PistolShoot", Reload = "PistolReload" }
local RIFLE = { Idle = "RifleIdle", Shoot = "RifleFire", Reload = "RifleReload" }

-- Which set a gun plays, by its name; nil for its own folder's
local function animationSet(blaster: Tool)
	if blaster.Name == "TeslaGun" then
		return PISTOL
	end
	local tier = tonumber(string.match(blaster.Name, "^G%d+T(%d+)$"))
	if tier == nil then
		return nil
	end
	return if tier <= 2 then PISTOL else RIFLE
end

-- The Animation `name` (Idle, Shoot, Reload) of `blaster` plays on the character
local function animationFor(blaster: Tool, name: string): Animation?
	local set = animationSet(blaster)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local anims = assets and assets:FindFirstChild("Anims")
	local shared_ = set and anims and anims:FindFirstChild(set[name])
	if shared_ and shared_:IsA("Animation") then
		return shared_
	end
	local folder = blaster:FindFirstChild("Animations")
	local own = folder and folder:FindFirstChild(name)
	return if own and own:IsA("Animation") then own else nil
end

-- The shot and the reload over the hold, whatever priority they were published
-- with (all of Anims' are Action): at one priority, the shot -- played at its
-- kick's weight -- only blended into the hold
local OVER_HOLD = { Shoot = Enum.AnimationPriority.Action2, Reload = Enum.AnimationPriority.Action2 }
local Profiler = shared("Profiler")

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

	for _, name in PLAYED do
		local animation = animationFor(self.blaster, name)
		if animation then
			local track = animator:LoadAnimation(animation)
			-- Played once a time, whatever Looping it was published with
			if Constants.ONE_SHOT_ANIMATIONS[name] then
				track.Looped = false
			end
			if OVER_HOLD[name] then
				track.Priority = OVER_HOLD[name]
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

-- Its part in taking the gun out, for the debug profiler
CharacterAnimationController.enable = Profiler.wrapInner("Blaster.Equip > character animations", CharacterAnimationController.enable)

-- Loading the gun's animations, for the debug profiler
CharacterAnimationController.loadAnimations = Profiler.wrapInner("Blaster > character animations load", CharacterAnimationController.loadAnimations)

return CharacterAnimationController
