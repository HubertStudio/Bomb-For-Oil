-- << Imports >> --
--!nonstrict
local Idle = require(script.Idle)
local Chase = require(script.Chase)
local Death = require(script.Death)
local Attack = require(script.Attack)

-- << Module >> --
return {
	initialState = "Idle",

	states = {
		Idle = Idle,
		Chase = Chase,
		Death = Death,
        Attack = Attack,
	},
}
