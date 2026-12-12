--!nonstrict

--[=[
	How long a new enemy takes to rise out of the ground, shared by the client
	that animates it and the server that holds it still meanwhile.

	The client plays the rise (BaseRenderer). The server keeps the enemy in
	Idle -- not moving, not turning -- until the slowest possible rise is over,
	so nothing walks off while it is still climbing out. Both read the numbers
	here so the two can never drift apart.
]=]

local SpawnConfig = {
	-- Seconds the rise takes at its normal pace
	Duration = 3.5,

	-- Each enemy rises up to this share faster or slower than Duration, so a
	-- wave does not stand up in unison. 0.1 is anywhere from 90% to 110%.
	PaceSpread = 0.1,
}

-- The longest any rise can take: what the server waits out
SpawnConfig.MaxDuration = SpawnConfig.Duration * (1 + SpawnConfig.PaceSpread)

return SpawnConfig
