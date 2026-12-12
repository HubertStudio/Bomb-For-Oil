--!nonstrict

--[=[
	The oil tank falling, the run lost (the user, 12-04: "when the tank oil is
	destroyed no player should be able to move, until the tank oil is
	rebuild. Also i want the destruction system from fences, the animation of
	them being destroyed, i want the same thing for the destroyed oil tank,
	also look at the player dead thing that you've done, i want something
	similar for the oil tank"). For everyone in the server, dead or alive:

	  at once    its moment starts (DeathMomentController:BeginTankFall): the
	             world grey, the sound dull, and under a quick black the
	             camera on the tank
	  BREAK_AT   it breaks: the explosion (SOUND_KEY), and the tank comes down
	             as a defence broken by the wave does (playCollapse) -- the
	             jolts, falling apart, the dust, the rubble fading away --
	             the view shaking, and THE TANK HAS FALLEN over it
	  3.2 s      the respawn screen's window (RespawnController), the camera
	             left on where the tank stood

	Nobody moves from the moment it falls until it is rebuilt: the controls
	still read, but every frame after them the character is told to stand
	still and not jump (standStill).

	Starts on the tank's hitpoints running out (CurrentHP), and on the
	server's word (RespawnController: ShowRespawn "TankDestroyed"),
	whichever comes first; once a fall. Rebuilt -- its hitpoints back over
	0 -- a new tank stands (PetrolController:RestoreTank), everyone can move,
	and the camera goes back to whoever is on their feet
	(DeathMomentController:EndTankFall).

	Joining a server whose tank is down already: no tank and no moment --
	held still, with the respawn screen's window up (RespawnController asks,
	IsDown), until it is rebuilt. The server sent that screen only to those
	there as it fell, so it is closed here too as it is rebuilt.
]=]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local DeathMomentController = shared("DeathMomentController")
local PetrolController = shared("PetrolController")
local SoundController = shared("SoundController")
local playCollapse = shared("playCollapse")

local LocalPlayer = Players.LocalPlayer

-- The tank's hitpoints, as the server publishes them
local HP_ATTRIBUTE = "CurrentHP"

-- Seconds from the fall to the break: the cut to the tank made (the black
-- down and up again: DeathMomentController's COVER_IN, two frames and
-- COVER_OUT) and a moment of it standing there
local BREAK_AT = 0.65

-- The explosion it breaks with (SoundCatalog): the user's own upload (12-04:
-- "83008491520719 use this sound for when the tank oil is destroyed")
local SOUND_KEY = "TankDestroyed"
local SOUND_GAP = 2

-- After the controls' own step each frame (the PlayerModule's, at Input)
local FREEZE_NAME = "TankDownFreeze"
local FREEZE_PRIORITY = Enum.RenderPriority.Input.Value + 1

local TankFallController = {
	-- Fallen, until it is rebuilt
	_down = false,
	-- Bumped each fall, so a break waiting on one never lands on the next
	_fall = 0,
	_frozen = false,
	-- Joined with it down: the window up here is this one's to close
	_lateJoin = false,
}

-- Every frame while it is down: told to stand still, whatever the controls
-- said a moment before
local function standStill()
	local character = LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid:Move(Vector3.zero)
		humanoid.Jump = false
	end
end

--[=[
	The box round every part of `model` that can be seen -- not the invisible
	helpers -- level: its middle and its size. Nil with nothing to see.
]=]
local function seenBox(model: Model): (CFrame?, Vector3?)
	local low, high = nil, nil
	for _, part in model:GetDescendants() do
		if not (part:IsA("BasePart") and part.Transparency < 1) then
			continue
		end
		local frame, half = part.CFrame, part.Size / 2
		local right, up, look = frame.RightVector, frame.UpVector, frame.LookVector
		local reach = Vector3.new(
			math.abs(right.X) * half.X + math.abs(up.X) * half.Y + math.abs(look.X) * half.Z,
			math.abs(right.Y) * half.X + math.abs(up.Y) * half.Y + math.abs(look.Y) * half.Z,
			math.abs(right.Z) * half.X + math.abs(up.Z) * half.Y + math.abs(look.Z) * half.Z
		)
		local from, to = frame.Position - reach, frame.Position + reach
		low = if low then low:Min(from) else from
		high = if high then high:Max(to) else to
	end
	if not (low and high) then
		return nil, nil
	end
	return CFrame.new((low + high) / 2), high - low
end

--[=[
	Whatever had the camera lets go of it, for the tank's: a teammate being
	watched (SpectateController), the barracks map (put away at once, as a
	death puts it away)
]=]
local function letGoOfCamera()
	shared("SpectateController"):Stop()
	local barracks = shared("BarracksViewController")
	if barracks:IsOpen() then
		barracks:_destroy()
	end
end

function TankFallController:_freeze(on: boolean)
	if on == self._frozen then
		return
	end
	self._frozen = on
	if on then
		RunService:BindToRenderStep(FREEZE_NAME, FREEZE_PRIORITY, standStill)
	else
		RunService:UnbindFromRenderStep(FREEZE_NAME)
	end
end

-- Whether the tank is down right now
function TankFallController:IsDown(): boolean
	return self._down
end

--[=[
	The tank has fallen: everyone held still, and its moment -- the camera on
	it, its break BREAK_AT in. Once a fall.
]=]
function TankFallController:Begin()
	if self._down then
		return
	end
	self._down = true
	self._fall += 1
	local fall = self._fall
	self:_freeze(true)

	-- Where it stands, for the camera: none here (not streamed in), and the
	-- moment goes on without a cut
	local model = PetrolController:GetTankModel()
	local box, size = nil, nil
	if model then
		box, size = seenBox(model)
	end
	local target = nil
	if model and box and size then
		target = {
			centre = box.Position,
			size = size,
			-- Its own, and the server's marker it stands on, are no wall
			ignore = { model, model.Parent },
			onCut = letGoOfCamera,
		}
	else
		letGoOfCamera()
	end
	DeathMomentController:BeginTankFall(target, os.clock() + BREAK_AT)

	task.delay(BREAK_AT, function()
		-- Rebuilt meanwhile, or another fall since: not this one's to break
		if not self._down or self._fall ~= fall then
			return
		end
		SoundController:Play(SOUND_KEY, nil, { gap = SOUND_GAP })
		local broken = PetrolController:BreakTank()
		if not broken then
			return
		end
		-- Held up by welds, some of it may not be anchored, and the collapse
		-- takes every joint out: anchored where it stands, it is moved only
		-- by the collapse, never dropped by the engine as well
		for _, part in broken:GetDescendants() do
			if part:IsA("BasePart") then
				part.Anchored = true
			end
		end
		local brokenBox, brokenSize = seenBox(broken)
		if not (brokenBox and brokenSize) then
			broken:Destroy()
			return
		end
		-- As a defence broken by the wave comes down, shown in full however
		-- far off it is -- every camera is on it -- with its explosion for
		-- its break (heard)
		playCollapse.play(broken, { CFrame = brokenBox, Size = brokenSize } :: any, true, true)
	end)
end

-- Rebuilt: a new tank standing, everyone free to move, the camera given back
function TankFallController:_rebuilt()
	if not self._down then
		return
	end
	self._down = false
	self:_freeze(false)
	DeathMomentController:EndTankFall()
	-- Made from the level's model, which may still be on its way
	task.spawn(PetrolController.RestoreTank, PetrolController)
	-- The window this one put up (joined with it down): down again with it
	if self._lateJoin then
		self._lateJoin = false
		shared("RespawnController"):Hide()
	end
end

-- Joined with it down already: known before anything starts -- every
-- system's onStart comes after every onInit -- so the tank is never built
-- (PetrolController) and the respawn screen opens on it (RespawnController)
function TankFallController:onInit()
	local hp = tonumber(workspace:GetAttribute(HP_ATTRIBUTE))
	if hp and hp <= 0 then
		self._down = true
		self._fall += 1
		self._lateJoin = true
		PetrolController:BreakTank()
	end
end

function TankFallController:onStart()
	if self._down then
		self:_freeze(true)
		-- Nothing to watch come down: it was down before this player came
		local model = PetrolController:BreakTank()
		if model then
			model:Destroy()
		end
	end

	workspace:GetAttributeChangedSignal(HP_ATTRIBUTE):Connect(function()
		local hp = tonumber(workspace:GetAttribute(HP_ATTRIBUTE))
		if not hp then
			return
		end
		if hp <= 0 then
			self:Begin()
		elseif self._down then
			self:_rebuilt()
		end
	end)
end

return TankFallController
