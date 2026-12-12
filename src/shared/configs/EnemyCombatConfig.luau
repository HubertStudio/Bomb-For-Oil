--!nonstrict

--[=[
	How an enemy's attack is timed, shared by the server that lands the damage
	and the client that animates it.

	The server owns the numbers -- they come off each enemy's Configuration in
	ServerStorage, which clients cannot read -- so the fire rate is sent with the
	spawn. What lives here is only the shape of the cycle, which both sides have
	to agree on for the animation to land on the same tick as the damage.

	FIRE RATE IS AN INTERVAL, IN SECONDS. A FireRate of 0.5 is a hit every half
	second, so two a second; 2 is a hit every two seconds. Lower is faster.

	That is the opposite of the FireRate the defences use -- Turret reads it as
	shots per second and derives the interval as 1 / FireRate. Same attribute
	name, inverted meaning, on two systems that sit next to each other. Read the
	one you are actually in.

	Damage is per hit here, not per second: a zombie deals its Damage attribute
	on every attack, so its damage per second is Damage / FireRate. The defences
	go the other way, dividing a per-second figure down into each shot.
]=]

return {
	--[=[
		What an enemy is for, read from a Type attribute on its Configuration.

		Named here rather than written as strings at each comparison, because a
		misspelt one does not fail -- it silently reads as "not a bomber" and the
		enemy quietly behaves like a generalist for the rest of the game.

		  Generalist  chases players, and turns on a defence that shoots at it or
		              that it walks into. The behaviour every enemy had before
		              types existed, and what anything unrecognised falls back to.

		  GeneralistSpecial
		              behaves exactly like a Generalist. A type of its own only
		              so it takes its own share of the wave (WaveConfig.ClassShares).

		  Bomber      after the buildings and nothing else. Goes for the nearest
		              defence on the map rather than waiting to be shot at, and
		              never attacks a player even standing next to one.

		  Tank        buildings only, and players do not exist to it. Walks to
		              whichever is closer, the nearest defence or the oil tank,
		              and keeps hitting it until it falls, then the next. Never
		              targets, follows or attacks a player.

		  Venomous    moves and picks targets exactly like a Bomber, but hits
		              in melee like a generalist -- over and over, without
		              dying for it. When it is killed, by anything, it explodes:
		              every player, defence and the oil tank in its blast radius
		              takes its Damage.
	]=]
	Types = {
		Generalist = "Generalist",
		GeneralistSpecial = "GeneralistSpecial",
		Bomber = "Bomber",
		Tank = "Tank",
		Venomous = "Venomous",
	},

	-- How near the petrol tank an enemy has to get before the tank becomes the
	-- only thing it cares about. Inside this, nothing else is looked at: not the
	-- tower shooting at it, not the player standing next to it.
	--
	-- Applies to every type. It is the thing the whole night is about, and an
	-- enemy that has got this close to it has already got past everything.
	TankAggroRange = 50,

	-- What an enemy is when its Configuration does not say. Every enemy that
	-- existed before this attribute did behaves exactly as it did.
	DefaultType = "Generalist",

	-- A Bomber going off hurts the players caught in it this share of its
	-- Damage -- a quarter, so the Bomberman's 200 is 50 to a player -- and the
	-- defences and the oil tank all of it, as they are what it is after
	BomberPlayerDamageShare = 0.25,

	-- Seconds between attacks when a Configuration does not set FireRate. This
	-- is the cadence every zombie had while it was hardcoded, so an enemy that
	-- says nothing keeps behaving exactly as it did.
	DefaultFireRate = 1.2,

	-- Where in the interval the hit lands, as a share of it. The wind-up has to
	-- scale with the cadence rather than being a fixed 0.45s: at a fire rate
	-- faster than the wind-up, a fixed one never completes before the cycle
	-- restarts and the enemy deals no damage at all.
	--
	-- 0.4 of the old 1.2s interval is 0.48s, which is where the wind-up already
	-- sat, so nothing visibly changes for an enemy left on the default.
	WindupShare = 0.4,

	-- Floor on the interval. The state machine ticks at 30Hz, so anything below
	-- one tick cannot be timed and would just fire every tick.
	MinFireRate = 1 / 30,

	-- Where a hit came from, when it matters to how it looks. Sent with each
	-- hit's damage update as lastDamageSource; nil is an ordinary hit. The
	-- daylight burn is the sun: it does not make a zombie flinch, and one it
	-- kills slumps over tired instead of being knocked down.
	SunDamageSource = "Sun",
}
