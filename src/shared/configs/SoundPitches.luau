--!strict
--[=[
	Sounds that come out a little different every time, by their name, for a
	sound heard over and over that would otherwise be the exact same each time
	(SoundController:GetSound): every copy at one of these PlaybackSpeeds,
	picked at random but never the one the last copy had. Above 1 is higher and
	shorter, below 1 lower and longer -- as a record played faster or slower.

	A semitone is a speed 1.0595 times the one below it: 0.89 is two down,
	0.84 three, 1.12 two up.
]=]

local SoundPitches: { [string]: { number } } = {
	-- The bomb going off (the place's own Sound, wherever it is played from):
	-- as recorded, three semitones deeper, two higher
	BOMBEXPLOSION = { 1, 0.84, 1.12 },
}

return SoundPitches
