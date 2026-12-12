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
local Room = Net.Namespace("Room")

export type RoomData = {
	RoomId: string,
	state: string,
	ownerUserId: number?,
	currentPlayers: number,
	maxPlayers: number,
}

-- ── Return the full network definition ───────────────────────────
return {
	Room = {
		-- Client asks the server to claim/release/confirm a room
		CreateRoom = Room:Event("CreateRoom") :: Net.ServerEvent<{ RoomId: string }>,
		LeaveRoom = Room:Event("LeaveRoom") :: Net.ServerEvent<{ RoomId: string }>,
		ConfirmRoom = Room:Event("ConfirmRoom") :: Net.ServerEvent<{ RoomId: string, maxPlayers: number, difficulty: number? }>,
		-- The room's owner starts it now (the party panel's START)
		StartRoom = Room:Event("StartRoom") :: Net.ServerEvent<{ RoomId: string }>,
		-- Server broadcasts authoritative room state to every client
		RoomUpdate = Room:Event("RoomUpdate") :: Net.ClientEvent<RoomData>,
	},
}
