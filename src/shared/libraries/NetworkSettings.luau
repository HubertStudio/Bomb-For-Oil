local NetworkSettings = {
	MAX_NETWORK_ID = 65535, -- drop to 255 only alongside NETWORK_ID_BYTES = 1
	NETWORK_ID_BYTES = 2, -- size of MAX_NETWORK_ID ( 1 or 2 )

	NETWORK_SYNC_REMOTE_FOLDER_NAME = "_NPC_SYSTEM_REMOTES_",

	-- Put on every NPC model the client builds. NPCs exist only as ECS rows on
	-- the server, so a client raycast is the only thing that can ever hit one --
	-- this is how whatever did the casting knows a hit belongs to an NPC, and
	-- the model's Name carries the network id to report it by.
	NPC_TAG = "Mob",
	-- Put on an NPC model as it dies (BaseRenderer:OnDespawn): it keeps NPC_TAG
	-- through its death animation, but is nothing to aim at any more (the
	-- blasters' aim assist passes it by)
	NPC_DEAD_ATTRIBUTE = "Dead",

    --// Timings
	FULL_SYNC_INTERVAL = 5, -- Full reliable position sync
    FLUSH_RATE = 0.05, -- Position updates
    BATCHED_NETWORK_UPDATE_MAGNITUDE_LIMIT = 200, -- Studs from player where position will stop replicating
    REPLICATION_UPDATE_RATE = 0.1, --//TODO: Remove

	POSITION_QUANTIZATION_SCALAR = 5, -- 0.2 stud precision, but limited to ±6,553.4 studs

	--// Movement
	-- Shared because the client interpolates NPC movement itself and the server
	-- moves the authoritative position. Speed is not replicated per NPC, so if
	-- these drift apart the models race ahead of or lag behind where the NPCs
	-- actually are, until the next full sync snaps them back.
	NPC_BASE_SPEED = 6,
	NPC_CHASE_SPEED_MULTIPLIER = 1, -- 1 so chasing runs at the base speed, 6 studs/s
}

-- Position updates carry X and Z only. Y is the client's business: it is sent
-- once with the spawn and from then on the client raycasts the ground itself.
NetworkSettings.BYTES_PER_NPC = NetworkSettings.NETWORK_ID_BYTES + 4 -- (NETWORK_ID_BYTES) + 4 bytes (i16 x2)

return table.freeze(NetworkSettings)
