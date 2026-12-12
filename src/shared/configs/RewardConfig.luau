--!nonstrict

--[=[
	Bones dropped by a dead zombie, and how a player picks them up.

	How much a kill is worth is not here -- that is a Reward NumberRange on each
	enemy's Configuration in ServerStorage, rolled per enemy when it spawns. This
	is only the behaviour of the drop it leaves behind.

	One zombie dying makes one bone, and one player takes it. Every client draws
	it, but the first to reach it wins it and it clears off everyone's screen.
	Past MaxOnMap bones lying about, a kill's bone goes onto the nearest one
	instead.
]=]

return {
	-- Percent of kills that drop anything, when an enemy's Configuration does
	-- not say. A hundred, so an enemy with a Reward range and no ChanceReward
	-- drops every time -- silence about the odds means no filtering, not never.
	DefaultChancePercent = 100,

	-- How close a player has to be for the bone to jump to them, in studs.
	-- Generous, because a drop that has to be stood on exactly is a chore in the
	-- middle of a wave.
	PickupRange = 8,

	-- Seconds a drop lasts before it is written off: five minutes, long enough
	-- to come back for what was left lying around after a fight.
	Lifetime = 300,

	-- The most bones lying on the map at once. A kill past that makes no bone of
	-- its own: what it is worth goes onto the bone already lying nearest to where
	-- it died, so the clients never have more than this many to draw and turn.
	MaxOnMap = 100,

	-- The bone lies on the ground, lying along whatever it landed on -- flat on
	-- the flat, tilted on a slope. This is the gap left between the model and
	-- that surface, just enough that the two do not z-fight.
	GroundClearance = 0.05,

	-- It breathes upward off that ground: the surface is the bottom of the
	-- motion, never the middle of it, so the bone never sinks into the floor it
	-- is resting on. Studs it rises at the top of the cycle, and how fast.
	BobHeight = 0.4,
	BobSpeed = 2,

	-- Radians a second it turns in place, about the ground's normal rather than
	-- about world up, so a bone on a slope spins along the slope
	SpinSpeed = 1.5,

	-- How long the bone takes to fly to the player once collected
	CollectTime = 0.25,
}
