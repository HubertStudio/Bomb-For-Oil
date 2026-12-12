--!strict

--[=[
	The Tickets a game pays (TicketRewardService; the user, 11-21: "Tickets
	rewards after finishing the gameplay based on the numbers of zombies
	killed and the wave number. The cap should be 1000 Tickets ... a
	logarithm function ... not very steep"):

	  tickets = KillsWeight * ln(1 + kills / KillsScale)
	          + WaveWeight * ln(1 + wave / WaveScale)      rounded, at most Cap

	kills: the player's own this game, their guns' and their defences'
	(KillsService). wave: the wave the game got to. Each Scale is where its
	curve starts to bend: below it the tickets come about evenly, past it ever
	slower; the larger it is, the gentler the start.

	What that comes to with WaveConfig's waves -- alone, killing all of them
	bar a tenth, and in four, each with a quarter of those kills:

	  wave      5   10   20   30   40   60   80   100
	  kills    54  149  398  919 1905 6450 12795 20940
	  alone    84  169  304  433  552  757  887  986
	  four     57  111  205  304  404  592  718  815
]=]

-- (12-06, the user: "increase the max tickets that you can get per gameplay
-- session ... make it 3K"). The table above was worked out under the old
-- 1000 cap; the curve itself is unchanged.
return {
	Cap = 3000,
	KillsWeight = 125,
	KillsScale = 150,
	WaveWeight = 205,
	WaveScale = 20,
}
