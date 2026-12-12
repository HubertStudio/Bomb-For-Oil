--!nonstrict

--[=[
	Everyone else's bombs, as the gameplay place shows them: a bomb another
	player throws flies and goes off on this screen too, and is out of their
	hand until they hold the next one. The thrower's own bomb Tool script tells
	the server about each throw (ReplicateBomb), and the server passes it on
	here (RunBomb, BombsService).
]=]

local ReplicatedStorage = shared("ReplicatedStorage")
local Players = shared("Players")
local Net = shared("Net")
local Trap = shared("Trap")
local BombThrowable = shared("BombThrowable")
local ns = Net.Client("Mine")
local runBomb = ns:Event("RunBomb")

-- Seconds a thrown bomb passes through things before it can collide -- the
-- same as the thrower's own copy in the bomb Tool's script, so the two fly
-- the same arc
local COLLIDE_AFTER = 0.15

local BombsReplicationController = {}

local function isCharacterPart(part)
	for _, plr in Players:GetPlayers() do
		local char = plr.Character
		if char and part:IsDescendantOf(char) then
			return true
		end
	end
	return false
end

-- Each thrower's empty hand, by the tool: a token per throw, so a later throw
-- takes over and an earlier one's ending does not bring the bomb back early,
-- and what is waiting to bring it back
local emptyToken = setmetatable({}, { __mode = "k" })
local emptyWatch = setmetatable({}, { __mode = "k" })

-- The animations a bomb is held with, standing or running, big or small. The
-- bomb comes back into the thrower's hand the moment one of these starts again
-- on their character -- the same moment their own screen shows it back, since
-- those animations are what replicate from them.
local HOLD_ANIMATIONS = { "BigBombHandle", "RunBigBomb", "SmallBombHandle", "RunSmallBomb" }

-- Backstop, past the time the thrower said: the bomb comes back even if the
-- animation never shows
local EMPTY_BACKSTOP = 1

local holdAnimationIds = nil
local function isHoldAnimation(track: AnimationTrack): boolean
	if not holdAnimationIds then
		holdAnimationIds = {}
		local assets = ReplicatedStorage:FindFirstChild("Assets")
		local anims = assets and assets:FindFirstChild("Anims")
		for _, name in HOLD_ANIMATIONS do
			local animation = anims and anims:FindFirstChild(name)
			if animation and animation:IsA("Animation") then
				holdAnimationIds[animation.AnimationId] = true
			end
		end
	end
	local animation = track.Animation
	return animation ~= nil and holdAnimationIds[animation.AnimationId] == true
end

local function showHeld(tool: Tool, shown: boolean)
	for _, part in tool:GetDescendants() do
		if part:IsA("BasePart") then
			part.LocalTransparencyModifier = if shown then 0 else 1
		end
	end
end

--[=[
	Takes the bomb out of `thrower`'s hand on this screen, and puts it back the
	moment their hold or run animation starts again -- which is when their own
	screen brings it back -- so the bomb and the arm return together. The arm
	does the rest by itself: the thrower's animations replicate.

	`emptyFor`, how long they said their hand stays empty, only sets the
	backstop: the bomb comes back a little after it even if the animation is
	never seen.
]=]
local function emptyHand(thrower: Player?, bombName: string, emptyFor: number?)
	local character = thrower and thrower.Character
	local tool = character and character:FindFirstChild(bombName)
	if not (tool and tool:IsA("Tool")) then
		return
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")

	-- This throw takes over from any before it
	local previous = emptyWatch[tool]
	if previous then
		previous:Disconnect()
		emptyWatch[tool] = nil
	end
	local token = {}
	emptyToken[tool] = token
	showHeld(tool, false)

	local function bringBack()
		if emptyToken[tool] ~= token then
			return
		end
		emptyToken[tool] = nil
		local watch = emptyWatch[tool]
		if watch then
			watch:Disconnect()
			emptyWatch[tool] = nil
		end
		if tool.Parent then
			showHeld(tool, true)
		end
	end

	if animator then
		emptyWatch[tool] = animator.AnimationPlayed:Connect(function(track)
			if isHoldAnimation(track) then
				bringBack()
			end
		end)
	end

	local duration = if type(emptyFor) == "number" then emptyFor else 0
	task.delay(math.max(duration, 0) + EMPTY_BACKSTOP, bringBack)
end

function BombsReplicationController:onInit() end

function BombsReplicationController:onStart()
	-- The blast's textures down before the first bomb goes off, so the first
	-- explosion does not arrive late
	Trap.Preload()

	runBomb:On(function(initPos, direction, power, bombName, thrower, emptyFor)
		local bomb = ReplicatedStorage.Assets.Bombs:FindFirstChild(bombName)
		if not bomb then
			return
		end

		-- Gone from their hand here as it is on their screen
		emptyHand(thrower, bombName, emptyFor)

		-- The whole bomb, the same as the thrower's: the middle of what you see
		-- of it where theirs started, flying the same way. It passes through
		-- things for its first moment, as theirs does, or it would bounce off
		-- the thrower's arm and fly a different arc.
		local thrownBombs = workspace.ThrownBombs
		local model, handle = BombThrowable.launch(bomb, thrownBombs, initPos, direction * power)
		if not model then
			return
		end

		task.delay(COLLIDE_AFTER, function()
			BombThrowable.collide(handle)
		end)

		local landed = false
		local conn
		conn = handle.Touched:Connect(function(hit)
			if landed then return end
			if isCharacterPart(hit) then return end
			if hit:IsDescendantOf(thrownBombs) then return end
			if BombThrowable.isPocket(hit) then return end
			landed = true
			conn:Disconnect()
			Trap.Play(handle.Position)
			model:Destroy()
		end)

		task.delay(6, function()
			if not landed then
				landed = true
				pcall(function()
					conn:Disconnect()
				end)
				if model.Parent then
					Trap.Play(handle.Position)
					model:Destroy()
				end
			end
		end)
	end)
end

return BombsReplicationController
