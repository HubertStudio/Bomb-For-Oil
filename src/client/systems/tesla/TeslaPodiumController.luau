--!nonstrict

--[=[
	The electricity on the Tesla gun's golden podium (the GoldPodium in the TeslaStand model, built by
	integration/to_replace/build.luau): bolts crackling from the cap's four corners (its BoltFrom markers) up to
	the gun, now and then from one corner to the next, drawn with the place's LightningBolt library in the Tesla gun's own bolt look
	(teslaArcs: light blue, quick pulses), only on this client and only while the player is near enough to see it.
	Each bolt flickers the podium's electric light; the library puts each one away once its pulse has run.

	The gun floats over the cap's glowing pad (the build lifts it there): here it bobs gently, rocks a little and
	turns slowly about its own middle (the user: "make the tesla gun model float nicely"), only while the player is
	near.
]=]

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local Observers = shared("Observers")
local LightningBolt = shared("LightningBolt")

local STAND_TAG = "TeslaStand"

-- The bolt, the Tesla gun's look scaled down to the podium
local BOLT = {
	partCount = 10,
	thickness = 0.32,
	spread = 0.75,
	color = Color3.fromRGB(140, 215, 255),
	animationSpeed = 9,
	pulseSpeed = 5, -- with pulseLength, each bolt lasts (2 + 1) / 5 = 0.6 s
	pulseLength = 2,
	fadeLength = 0.35,
}
-- Seconds between bolts, at random between these
local GAP_MIN, GAP_MAX = 0.08, 0.2
-- Bolts at a time, at random up to this
local AT_ONCE = 2
-- Of the bolts: this share goes corner to corner, the rest corner to gun
local ACROSS = 0.25
-- No bolts while the player is further than this, in studs
local NEAR = 110
-- The electric light: its rest brightness, and how bright a bolt makes it
local REST, FLASH = 1.2, 3.2
-- The gun's float, calm rather than busy: seconds a turn takes, how far it bobs up and down (studs), seconds a bob
-- takes, and how far it rocks (degrees), a quarter of a bob behind it, so it hovers like it's held up by the arcs
local TURN_TIME, BOB, BOB_TIME, ROCK = 11, 0.3, 3.4, 5

local TeslaPodiumController = {
	_podiums = {},
}

-- A point somewhere on the gun's body (inside its box, toward the middle)
local function pointOnGun(gun: Model): Vector3
	local cframe, size = gun:GetBoundingBox()
	local r = Random.new()
	return cframe
		* Vector3.new(r:NextNumber(-0.35, 0.35) * size.X, r:NextNumber(-0.25, 0.25) * size.Y, r:NextNumber(-0.35, 0.35) * size.Z)
end

local function strike(from: Vector3, to: Vector3)
	local offset = to - from
	local axis = if offset.Magnitude > 1e-4 then offset.Unit else Vector3.yAxis
	local a0 = { WorldPosition = from, WorldAxis = axis }
	local a1 = { WorldPosition = to, WorldAxis = -axis }
	local bolt = LightningBolt.new(a0, a1, BOLT.partCount)
	bolt.Color = BOLT.color
	bolt.Thickness = BOLT.thickness
	bolt.MinRadius, bolt.MaxRadius = 0, BOLT.spread
	bolt.AnimationSpeed = BOLT.animationSpeed
	bolt.PulseSpeed = BOLT.pulseSpeed
	bolt.PulseLength = BOLT.pulseLength
	bolt.FadeLength = BOLT.fadeLength
end

function TeslaPodiumController:onStart()
	Observers.observeTag(STAND_TAG, function(stand: Instance)
		local podium = stand:WaitForChild("GoldPodium", 10)
		local gun = stand:FindFirstChild("TeslaGun")
		if not podium or not gun then
			return nil
		end
		local tips = {}
		for _, part in podium:GetChildren() do
			if part.Name == "BoltFrom" and part:IsA("BasePart") then
				table.insert(tips, part)
			end
		end
		local light = podium:FindFirstChild("Electric", true)
		-- The gun's pivot relative to its middle, as built: the float turns it about that middle
		local middle = gun:GetBoundingBox().Position
		local entry = {
			podium = podium,
			gun = gun,
			tips = tips,
			light = light,
			next = 0,
			middle = middle,
			fromMiddle = CFrame.new(middle):ToObjectSpace(gun:GetPivot()),
		}
		self._podiums[stand] = entry
		return function()
			self._podiums[stand] = nil
		end
	end, { workspace })

	local random = Random.new()
	RunService.Heartbeat:Connect(function(dt: number)
		local character = Players.LocalPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local now = os.clock()
		for _, entry in self._podiums do
			local tips = entry.tips
			if #tips == 0 or not entry.gun.Parent then
				continue
			end
			if entry.light then
				-- back to rest after each flash
				entry.light.Brightness += (REST - entry.light.Brightness) * math.min(1, dt * 12)
			end
			if root and (root.Position - tips[1].Position).Magnitude > NEAR then
				continue
			end
			local phase = now * 2 * math.pi / BOB_TIME
			local bob = math.sin(phase) * BOB
			local rock = math.rad(ROCK) * math.sin(phase - math.pi / 2)
			local turn = (now / TURN_TIME % 1) * 2 * math.pi
			entry.gun:PivotTo(
				CFrame.new(entry.middle + Vector3.new(0, bob, 0))
					* CFrame.Angles(0, turn, 0)
					* CFrame.Angles(0, 0, rock)
					* entry.fromMiddle
			)
			if now < entry.next then
				continue
			end
			entry.next = now + random:NextNumber(GAP_MIN, GAP_MAX)
			for _ = 1, random:NextInteger(1, AT_ONCE) do
				local i = random:NextInteger(1, #tips)
				local from = tips[i].Position
				if random:NextNumber() < ACROSS then
					local j = i % #tips + 1
					strike(from, tips[j].Position)
				else
					strike(from, pointOnGun(entry.gun))
				end
			end
			if entry.light then
				entry.light.Brightness = FLASH
			end
		end
	end)
end

return TeslaPodiumController
