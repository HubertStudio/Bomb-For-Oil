--!strict
--[=[
	How a sound swells in and dies away, by its SoundCatalog key, wherever it
	is played from (SoundController):

	  In     seconds it takes to swell up to its volume as it starts
	  Out    a loop: seconds it takes to die away once it is stopped (Loop)
	         anything else: the last this many seconds of what plays of it,
	         faded to nothing (Play)
	  From   seconds into its recording it starts at, what comes before
	         skipped as it plays (Play). A lead-in is better cut off the
	         upload itself (catalog.json's "from"): then there is nothing to
	         skip, and it starts the same in Studio as in the Roblox player
	  Until  seconds into its recording it stops at: a long take of which
	         only the start is wanted (Play)
	  Variants  for a key whose variants want different ones: the variant
	         at that place among the key's (catalog.json's order) goes by its
	         own instead; one not listed goes by the key's

	Kept by hand, unlike the catalog that build.py writes, and measured off the
	processed files: a loop that would start at full and stop dead, and the
	one-shots whose recordings stop while they are still loud, or start part
	way into what they are of. A hit, a shot or a click keeps its edges; the
	pipeline already takes the click off every file's ends.

	A loop not here fades by SoundController's own LOOP_FADE_IN / LOOP_FADE_OUT;
	anything else not here plays as it is. Music, the night wind and the horde
	fade on their own (MusicController, AmbienceController).
]=]

export type Fade = {
	In: number?,
	Out: number?,
	From: number?,
	Until: number?,
	Variants: { Fade }?,
}

local SoundFades: { [string]: Fade } = {
	-- Machines: run up as they start, wind down as they stop
	DrillMotor = { In = 0.5, Out = 0.8 },
	GrinderLoop = { In = 0.25, Out = 0.8 },
	-- The oil in the tank: up as the tank comes, away as it goes; in between
	-- as loud as the oil moves (TankSoundsController)
	TankWater = { In = 2, Out = 2 },
	TeslaHum = { In = 0.8, Out = 0.5 },
	-- The stream into a barrel: up as its front falls into it, and gone as the
	-- last of it does once it is cut, each about 0.13 s (BarrelFill's fallen)
	BarrelFill = { In = 0.1, Out = 0.15 },
	-- Picked as it comes into earshot, and let go as it goes up or out of it
	BombermanFuse = { In = 0.3, Out = 0.25 },
	-- Creeping in as health runs low, and ebbing away once healed
	LowHealthHeartbeat = { In = 1, Out = 1.5 },
	-- The tutorial's slow motion: its breath eased in as time slows, quick
	-- enough to be heard whole -- it peaks 0.3 s in -- as the rest glides
	-- away under it; the heartbeat ebbing away as time comes back, while the
	-- rest glides back
	SlowMotion = { In = 0.25, Out = 1.2 },

	-- Ambience that starts part way in and is cut off still loud: 12 dB and
	-- 14 dB under their loudest at the very end
	NightCreak = { In = 0.3, Out = 0.8 },
	-- The crows call loudly right up to the end of both takes (within 3 to
	-- 9 dB of their loudest in the last second and a half): let them die away
	-- slowly over their last four seconds, as though flying off
	DayCrows = { In = 1, Out = 4 },
	DayCrows2 = { In = 0.5, Out = 4 },
	-- Day ambience cut from the middle of a longer take, so it opens part way
	-- in -- the hammering on a blow. Its end is faded in the pipeline.
	DayDistantHammering = { In = 0.3 },
	-- The bell is loudest on its strike, the very start, and rings out over
	-- sixteen seconds: swelling in over the first five, there is no strike to
	-- hear, only the ringing coming up from far off
	DayDistantBell = { In = 5 },
	-- (DayFlies is played in short stretches, faded by AmbienceController)

	-- The spawn cutscene's music is dying away as its recording ends, but stops
	-- 32 dB down, still to be heard in the hush of the intro: the rest of the
	-- way to nothing over its last second
	CutsceneIntro = { Out = 1 },
	-- The spawn shot's riser, its quiet start cut off as uploaded: 3.7 s to
	-- its dead stop, half a second short of the shot's length
	-- (SpawnIntroController's INTRO_TIME), stopping half a second before the
	-- camera comes into the eyes. Swelling in over 0.2 s, rather than starting
	-- part way up its rise all at once.
	CutsceneSpawnIntro = { In = 0.2 },

	-- Cut off mid-sound: 4 dB and 18 dB under their loudest at the end
	BombermanHurt = { Out = 0.12 },
	GrinderCrunch = { Out = 0.25 },

	-- The throw's swish, its slow creep up cut off as uploaded so the whoosh
	-- comes the moment the throw does (playThrow): eased onto, as it starts
	-- most of the way up
	DefenceSwish = { In = 0.02 },

	-- A perk bought: cut to start at the top of its swell, eased onto over
	-- its first moment so starting near full does not click
	PerkUnlock = { In = 0.03 },
	-- A showcase hologram held up, and set down: each cut to start at the top
	-- of its swell, eased onto the same way
	ShowcaseSelect = { In = 0.02 },
	ShowcaseDeselect = { In = 0.02 },
}

return SoundFades
