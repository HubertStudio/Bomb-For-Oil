--!nonstrict

--[=[
	The tesla tower's arcs, for its video on its sign's card (TeslaTowerVideo;
	the lobby's, 12-03): its bolt -- the same LightningBolt with the same look
	as a placed one's (Projectile, LOOKS.TeslaTower.bolt) -- between two points
	that are asked again every frame it is up, so it stays on a muzzle and a
	zombie that are moving.

	Each arc is put away once it has been up its LIFE, not destroyed: switched
	off and kept for the next strike, as Projectile keeps them, so a gun
	striking five times a second is not a fresh set of parts every time.
]=]

local RunService = game:GetService("RunService")
local LightningBolt = shared("LightningBolt")

-- The tesla tower's bolt, as Projectile draws it
local BOLT = {
	partCount = 14,
	thickness = 0.7,
	spread = 1.6,
	color = Color3.fromRGB(120, 200, 255),
	animationSpeed = 8,
	pulseSpeed = 12,
	pulseLength = 1.2,
	fadeLength = 0.3,
}
-- Seconds an arc hangs before it is put away
local LIFE = 0.18
-- Arcs kept switched off for the next strike, at most
local MAX_SPARE = 24

local spare = {}
local live = {}
local stepping = nil

--[=[
	A bolt between the fake attachments `a0` and `a1`: a spare one restarted if
	there is one -- unless the library has torn its parts down meanwhile, its
	pulse having run out -- otherwise a new one. Fainter down the fork: full on
	the strike, a half on the first fork, a third on the next (`tier`), as the
	tower's.
]=]
local function acquire(a0, a1, tier: number)
	local bolt = nil
	while #spare > 0 do
		local candidate = table.remove(spare)
		local first = candidate.Parts[1]
		if first and first.Parent then
			bolt = candidate
			break
		end
	end

	if bolt then
		bolt.Attachment0, bolt.Attachment1 = a0, a1
		bolt.StartT = os.clock()
		bolt.RanNum = math.random() * 100
	else
		bolt = LightningBolt.new(a0, a1, BOLT.partCount)
		bolt.Color = BOLT.color
		bolt.Thickness = BOLT.thickness
		bolt.MinRadius, bolt.MaxRadius = 0, BOLT.spread
		bolt.AnimationSpeed = BOLT.animationSpeed
		bolt.PulseSpeed = BOLT.pulseSpeed
		bolt.PulseLength = BOLT.pulseLength
		bolt.FadeLength = BOLT.fadeLength
	end

	bolt.MinTransparency = 1 - 1 / tier
	bolt.Enabled = true
	return bolt
end

local function release(bolt)
	if #spare >= MAX_SPARE then
		bolt:Destroy()
		return
	end
	bolt.Enabled = false
	table.insert(spare, bolt)
end

-- Every live arc onto its ends as they are now; the spent ones put away
local function step()
	local now = os.clock()
	for index = #live, 1, -1 do
		local arc = live[index]
		local from = if now < arc.expires then arc.from() else nil
		local to = from and arc.to()
		if not (from and to) then
			release(arc.bolt)
			table.remove(live, index)
			continue
		end
		arc.a0.WorldPosition = from
		arc.a1.WorldPosition = to
	end

	if #live == 0 and stepping then
		stepping:Disconnect()
		stepping = nil
	end
end

local teslaArcs = {}

--[=[
	An arc from wherever `from` says to wherever `to` says, both asked again
	every frame for as long as it is up; either saying nil puts it away. The
	`tier`-th of its fork (1 is the strike itself).
]=]
function teslaArcs.draw(from: () -> Vector3?, to: () -> Vector3?, tier: number)
	local start, finish = from(), to()
	if not (start and finish) then
		return
	end

	local offset = finish - start
	local axis = if offset.Magnitude > 1e-4 then offset.Unit else Vector3.yAxis
	local a0 = { WorldPosition = start, WorldAxis = axis }
	local a1 = { WorldPosition = finish, WorldAxis = -axis }

	table.insert(live, {
		bolt = acquire(a0, a1, tier),
		a0 = a0,
		a1 = a1,
		from = from,
		to = to,
		expires = os.clock() + LIFE,
	})

	if not stepping then
		stepping = RunService.RenderStepped:Connect(step)
	end
end

return teslaArcs
