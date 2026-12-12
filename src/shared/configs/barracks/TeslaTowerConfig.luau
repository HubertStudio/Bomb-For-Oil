--!nonstrict

--[=[
	The tesla tower's stats.

	Shaped like the other defence configs so it goes through the same pricing,
	placement and turret machinery -- but it has a single level and a price of
	zero, because it is bought with Robux rather than unlocked by the tycoon.
	What limits it is the count on workspace, not a barrack level.
]=]

return {
	Init = { damage = 0, radius = 0, hitpoints = 0, price = 0 },
	Capacity = {
		[1] = { damage = 120, firerate = 4, radius = 30, hitpoints = 400, price = 0 },
	},
	Attack = 1,

	--[=[
		Chain lightning. The bolt strikes one zombie, then forks from it to more,
		halving on every jump.

		`branches` is how many each hit zombie arcs on to, `depth` counts the
		strike itself as the first tier, and `falloff` multiplies the damage each
		tier down. At 2 branches and 3 tiers that is 1 + 2 + 4 zombies, taking
		x, x/2 and x/4.

		`range` is how far a single jump can reach between zombies. It never
		carries the chain outside the tower's own radius though: every zombie
		the fork touches has to be one the tower could have shot at directly, so
		this only decides how far apart two links may be inside that circle.
	]=]
	Chain = {
		branches = 2,
		depth = 3,
		falloff = 0.5,
		range = 18,
	},
	Dictionary = {
		["TeslaTower1"] = 1,
	},
	MaxLevel = 1,
	Title = "Tesla Tower",
}
