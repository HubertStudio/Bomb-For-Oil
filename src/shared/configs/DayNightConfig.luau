return {
	transitionTime = 2, -- seconds to fade the lighting between states
	-- How long a day lasts, in seconds: then the night comes by itself
	-- (GameplayService), unless someone starts it sooner with START NIGHT (the
	-- user, 12-11: "once every 3 minutes the night to come automatically ... i
	-- want to let the user to be able to start night tho earlier")
	dayLength = 180,
	-- How many waves a night is (the user, 12-11: "each night is 5 waves"),
	-- counted from the wave it starts with -- the tutorial's first night is
	-- waves 1 to 3 (TutorialService) -- its last cannot be skipped, and once
	-- that one is wiped out Day comes by itself (NPCService, GameplayService)
	wavesPerNight = 5,
	-- The time of day each state settles at, for a setup in Lighting
	-- (Day_LightingSetup, Night_LightingSetup) with no ClockTime attribute of
	-- its own: one with it is at that (DayNightLighting).
	Day = {
		clockTime = 14,
	},
	Night = {
		clockTime = 21,
	},
}
