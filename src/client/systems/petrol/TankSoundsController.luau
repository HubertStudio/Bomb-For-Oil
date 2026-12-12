--!nonstrict
--[=[
	What the oil tank sounds like, from the tank itself:

	  TankWater     the oil inside it, heard only up close, as loud as it
	                moves (TankLiquid.motion): the most half full, nothing
	                empty or full, and in between a straight line to and from
	                the most -- the rule its surface moves by. It swells in as
	                the tank comes and dies away as it goes (SoundFades).
	  TankHit       a blow landing on it -- whenever its hitpoints drop
	  TankStrain    the metal groaning, once, as it falls below TANK_LOW of
	                its hitpoints, and not again until it has been back above
	                TANK_LOW_RESET (the same marks as AlertsController's warning)

	Heard from the server's tank marker (PetrolTankModel), its PrimaryPart: the
	marker stays as the tank is upgraded, while the tank you see is a copy of
	the level's model that PetrolController swaps for the next. The hitpoints
	are the workspace's CurrentHP and MaxHP.
]=]

local RunService = game:GetService("RunService")

local Observers = shared("Observers")
local Profiler = shared("Profiler")
local SoundController = shared("SoundController")
local SoundFades = shared("SoundFades")
local TankLiquid = shared("TankLiquid")

-- The server's tank marker
local TANK_TAG = "PetrolTankModel"

local WATER_KEY = "TankWater"
-- At its loudest, the oil moving the most: 10% over the churning that played
-- while the drills pumped before it (the user, 11-18). That (TankWaterFlow) had
-- 1.29 on its own catalog volume, and the pipeline gives both the same
-- loudness there, so this is that x1.1.
local WATER_VOLUME = 1.29 * 1.1
-- Seconds the sound takes to follow the oil's motion. The level the liquid
-- moves by is sprung already (PetrolController); this smooths the steps of
-- the fill read straight off the tank, where there is no liquid to ask.
local WATER_EASE = 0.3

local HIT_KEY = "TankHit"
local HIT_CAPS = { gap = 0.25, max = 2, pitch = 0.08 }
local STRAIN_KEY = "TankStrain"
local STRAIN_CAPS = { gap = 10 }

-- Below this share of its hitpoints it strains; only again once it has been
-- back above TANK_LOW_RESET
local TANK_LOW = 0.3
local TANK_LOW_RESET = 0.5

-- How much the oil moves now, 0 to 1: as its liquid moves (TankLiquid.motion),
-- or by the same rule from the tank's fill where there is no liquid to ask --
-- not made yet, or the engine would not make one
local function oilMotion(): number
	-- The tank fallen (TankFallController): no oil left to move, until it is
	-- rebuilt
	local hp = tonumber(workspace:GetAttribute("CurrentHP"))
	if hp and hp <= 0 then
		return 0
	end
	local motion = TankLiquid.motion()
	if motion then
		return motion
	end
	local petrol = tonumber(workspace:GetAttribute("TankPetrol"))
	local capacity = tonumber(workspace:GetAttribute("TankCapacity"))
	if not (petrol and capacity and capacity > 0) then
		return 0
	end
	return TankLiquid.fillMotion(petrol / capacity)
end

--[=[
	The oil's sound, from `spot`: once it has loaded, swelling in over its In
	(SoundFades), and every frame as loud as the oil moves, until the function
	handed back is called -- then dying away over its Out from where it is.
	From a point rather than the part, so it still dies away as the tank goes.
]=]
local function playWater(spot: Vector3): () -> ()
	local fades = SoundFades[WATER_KEY] or {}
	local fadeIn, fadeOut = fades.In or 0, fades.Out or 0

	local holder = Instance.new("Attachment")
	holder.WorldPosition = spot
	holder.Parent = workspace.Terrain

	local handler = SoundController:GetSound(WATER_KEY)
	local sound: Sound = handler.Sound
	local loudest = sound.Volume * WATER_VOLUME
	sound.Volume = 0
	handler:SetLooped(true):SetSource(holder)
	sound:Play()

	-- 0 to 1: how far it has swelled in, or died away
	local presence = 0
	local leaving = false
	local motion = oilMotion()
	local connection = nil

	local function release()
		connection:Disconnect()
		handler:Destroy()
		holder:Destroy()
	end

	connection = RunService.Heartbeat:Connect(Profiler.wrap("Petrol.TankWater", function(dt: number)
		if not sound.Parent then
			release()
			return
		end
		if leaving then
			presence = if fadeOut > 0 then presence - dt / fadeOut else 0
			if presence <= 0 then
				release()
				return
			end
		elseif sound.IsLoaded then
			presence = if fadeIn > 0 then math.min(presence + dt / fadeIn, 1) else 1
		end
		motion += (oilMotion() - motion) * (1 - math.exp(-dt / WATER_EASE))

		-- Eased in and out of, as SoundController's fades are
		local swell = (1 - math.cos(math.pi * presence)) / 2
		local volume = loudest * motion * swell
		if math.abs(sound.Volume - volume) > 1e-3 then
			sound.Volume = volume
		end
	end))

	return function()
		leaving = true
	end
end

local TankSoundsController = {
	-- The part the tank's sounds come from: the marker's PrimaryPart
	_part = nil,
}

-- The marker's oil, from where its PrimaryPart stands -- once it has one: a
-- part that streams in after the marker is set as it arrives
function TankSoundsController:_watchTank()
	Observers.observeTag(TANK_TAG, function(marker)
		if not marker:IsA("Model") then
			return
		end

		local stopWater = nil

		local function start()
			local part = marker.PrimaryPart
			if stopWater or not part then
				return
			end
			self._part = part
			stopWater = playWater(part.Position)
		end
		local watch = marker:GetPropertyChangedSignal("PrimaryPart"):Connect(start)
		start()

		return function()
			watch:Disconnect()
			if stopWater then
				stopWater()
			end
			if self._part and self._part:IsDescendantOf(marker) then
				self._part = nil
			end
		end
	end, { workspace })
end

-- Its hitpoints: a hit on every loss, and the strain once it is low
function TankSoundsController:_watchHealth()
	local lastHP = tonumber(workspace:GetAttribute("CurrentHP"))
	local strained = false

	workspace:GetAttributeChangedSignal("CurrentHP"):Connect(function()
		local hp = tonumber(workspace:GetAttribute("CurrentHP"))
		local maxHP = tonumber(workspace:GetAttribute("MaxHP"))
		local before = lastHP
		lastHP = hp
		if not hp or not before then
			return
		end

		local share = if maxHP and maxHP > 0 then hp / maxHP else 1
		if share > TANK_LOW_RESET then
			strained = false
		end

		-- Only a loss: a rebuild or a heal is not a hit, and at 0 it is gone
		local part = self._part
		if hp >= before or hp <= 0 or not part then
			return
		end

		SoundController:Play(HIT_KEY, part, HIT_CAPS)
		if share < TANK_LOW and not strained then
			strained = true
			SoundController:Play(STRAIN_KEY, part, STRAIN_CAPS)
		end
	end)
end

function TankSoundsController:onInit() end

function TankSoundsController:onStart()
	self:_watchTank()
	self:_watchHealth()
end

return TankSoundsController
