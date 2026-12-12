--[[
	Network Definition
	The single source of truth for ALL remote communication in the game.

	Both server and client import this via shared("Network").
	Net caches endpoints by name — calling Net.Namespace("X") on both
	sides is safe and resolves to the same underlying RemoteEvent.

	Type annotations (:: Net.ServerEvent<T> etc.) give you full autocomplete:
	  Net.ServerEvent<T>     — client fires (T), server listens (Player, T)
	  Net.ClientEvent<T>     — server fires (T) to client(s), client listens (T)
	  Net.Rpc<TArgs, TReturn>— request/response, client sends TArgs, server returns TReturn
	  Net.NetState<T>        — server-authoritative value replicated to all clients

	Example:

	    local Combat = Net.Namespace("Combat")

	    return {
	        Combat = {
	            Footstep   = Combat:Event("Footstep")     :: Net.ServerEvent<string>,
	            TakeDamage = Combat:Event("TakeDamage")   :: Net.ClientEvent<number>,
	            Shoot      = Combat:Rpc("Shoot")          :: Net.Rpc<Vector3, boolean>,
	            Health     = Combat:State("Health", 100)  :: Net.NetState<number>,
	        },
	    }

	Refer to the README or implementation plan for the full API.
]]

local Net = shared("Net")

-- ── Declare your namespaces here ─────────────────────────────────
-- local MyNamespace = Net.Namespace("MyNamespace")

-- ── Return the full network definition ───────────────────────────
return {
	-- MyNamespace = {
	--     MyEvent = MyNamespace:Event("MyEvent") :: Net.ServerEvent<string>,
	-- },
}
