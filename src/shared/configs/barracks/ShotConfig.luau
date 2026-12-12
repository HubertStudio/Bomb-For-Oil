--!nonstrict

--[=[
	How each defence's shot flies.

	Shared because both sides need the same answer: the client draws the shot
	travelling, and the server waits for it to land before dealing splash
	damage. If they disagreed, a mortar shell would kill things before it
	arrived or well after it hit.

	Appearance -- size, colour, shape -- is not here. That is only ever a client
	concern, and lives with the renderer.
]=]

local ShotConfig = {}

-- Even a shot at something standing at the foot of the tower gets a moment of
-- flight, rather than snapping straight onto it
ShotConfig.MIN_FLIGHT_TIME = 0.15

--[=[
	`arc` is the height a shot peaks at as a fraction of how far it travels, so
	a long shot lobs and a short one barely curves. Zero is a flat line.

	`speed` sets the flight time, and `maxFlight` caps it: a mortar can reach
	500 studs, and at its speed the far edge of that would be eleven seconds in
	the air. Capped, a long shot simply travels faster rather than hanging.

	`drop` makes it a crossbow bolt instead: it leaves level, flies straight
	and horizontal at the height it was fired from, and only near the end
	curves down onto the target -- never up: one higher than it was fired from
	is flown at level, straight ahead. The bigger the number, the later and
	sharper that turn -- 6 keeps it level for most of the flight. A shot with a
	drop ignores arc; leave drop out for an ordinary lob.

	`horizontal` keeps a flat shot at the height it was fired from the whole
	way: straight across to where the target is, never down (or up) to it --
	for a gun whose barrel only turns, so its rounds go the way it points.
]=]
ShotConfig.Shots = {
	-- A crossbow, loosed rather than guided: the bolt flies at where the zombie
	-- was standing when it left and holds that path. Level out of the bow,
	-- straight and horizontal, curving down onto the zombie only at the end
	-- (`drop`), and never up to one standing higher than the bow. arc is not
	-- used by a dropping shot, so it is zeroed.
	ArcherTower = {
		speed = 90,
		arc = 0,
		minArc = 0,
		maxArc = 0,
		drop = 6,
		maxFlight = 1.5,
		homing = false,
	},

	-- A stream of small rounds. Flat and fast, and the only shot fast enough
	-- that its flight is barely visible, which is the point of one.
	MachineGun = {
		speed = 260,
		arc = 0,
		minArc = 0,
		maxArc = 0,
		maxFlight = 0.6,
		-- Fired, not guided. A round leaves the barrel on a line to wherever
		-- the target was standing and holds it, so a burst reads as a straight
		-- stream rather than a set of curves bending after a walking zombie --
		-- level, at the height of the barrel it left.
		homing = false,
		horizontal = true,
	},

	-- Fired the same way: a ball straight and level from the barrel, at where
	-- the target stood as it went off
	Canon = {
		speed = 200,
		arc = 0,
		minArc = 0,
		maxArc = 0,
		maxFlight = 1,
		homing = false,
		horizontal = true,
	},

	-- Thrown high and slow. Its arc clamps are an order of magnitude above the
	-- archer's -- a shell peaking at fourteen studs over a two hundred stud
	-- throw would look like a flat line.
	Mortar = {
		speed = 40,
		arc = 0.35,
		minArc = 10,
		maxArc = 90,
		-- Raised alongside the speed. The cap is what a long shot actually flies
		-- at, so leaving it where it was would have made distant shells travel
		-- faster again -- exactly what slowing the speed was meant to stop.
		maxFlight = 5,

		-- Has to stay guided: the server reads the target's position again when
		-- the shell lands and blasts there, so an unguided shell would explode
		-- somewhere other than its own crater.
		homing = true,
	},
}

-- Anything not listed fires a flat shot at a middling speed rather than nothing
ShotConfig.Default = {
	speed = 140,
	arc = 0,
	minArc = 0,
	maxArc = 0,
	maxFlight = 1.5,
	homing = true,
}

--[=[
	Whether a shot of this kind steers after its target while in the air.

	Guided shots track a walking zombie; unguided ones commit to the point they
	were aimed at. Only the drawing cares -- damage is settled on the server
	either way.
]=]
function ShotConfig.homes(defenceName: unknown): boolean
	return ShotConfig.get(defenceName).homing ~= false
end

--[=[
	Whether a shot of this kind holds the height it was fired from all the way
	(`horizontal`), rather than flying down or up to its target's.
]=]
function ShotConfig.horizontal(defenceName: unknown): boolean
	return ShotConfig.get(defenceName).horizontal == true
end

--[=[
	The flight profile for a defence, by its canonical name.
]=]
function ShotConfig.get(defenceName: unknown)
	if type(defenceName) ~= "string" then
		return ShotConfig.Default
	end

	return ShotConfig.Shots[defenceName] or ShotConfig.Default
end

--[=[
	How long a shot of this kind spends covering `distance`.

	The server delays splash damage by exactly this, so the blast lands with the
	shell rather than at the moment the trigger was pulled.
]=]
function ShotConfig.flightTime(defenceName: unknown, distance: number): number
	local shot = ShotConfig.get(defenceName)

	return math.clamp(distance / shot.speed, ShotConfig.MIN_FLIGHT_TIME, shot.maxFlight)
end

--[=[
	How high a shot of this kind peaks over `distance`, or zero for a flat one.

	Zero arc stays exactly zero rather than being clamped up to the minimum: a
	canon fires flat, and the clamps only exist to stop a lob looking silly at
	either extreme of its range.
]=]
function ShotConfig.arcHeight(defenceName: unknown, distance: number): number
	local shot = ShotConfig.get(defenceName)

	if shot.arc <= 0 then
		return 0
	end

	return math.clamp(distance * shot.arc, shot.minArc, shot.maxArc)
end

--[=[
	For a crossbow shot (one with a `drop`): how far it has come down from the
	height it was fired at toward the target's, at `alpha` through its flight.
	0 is still level with the muzzle, 1 is at the target's height.

	alpha^drop: flat for most of the flight, turning sharply onto the target at
	the end. Nil for a shot without a drop, which arcs the ordinary way.
]=]
function ShotConfig.dropShare(defenceName: unknown, alpha: number): number?
	local drop = ShotConfig.get(defenceName).drop

	if type(drop) ~= "number" or drop <= 0 then
		return nil
	end

	return alpha ^ drop
end

return ShotConfig
