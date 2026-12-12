return {
	transitionTime = 2, -- seconds to fade the lighting between states
	-- The time of day each state settles at, for a setup in Lighting
	-- (Day_LightingSetup, Night_LightingSetup) with no ClockTime attribute of
	-- its own: one with it is at that (DayNightLighting). How long either lasts
	-- is up to the players: Day lasts until someone starts the night, Night
	-- until someone calls Day and the wave on the field has been wiped out.
	Day = {
		clockTime = 14,
	},
	Night = {
		clockTime = 21,
	},
}
