local NetworkRemotes = {
	SpawnNPC = "SpawnNPC",
	RemoveNPC = "RemoveNPC",
	UpdateNPC = "UpdateNPC",
	InitialSync = "InitialSync",
	StateChanged = "StateChanged",
	OnTargetUpdated = "UpdateTarget",
	FullPositionSync = "FullPositionSync",
	CustomDataChanged = "CustomDataChanged",
	RequestInitialSync = "RequestInitialSync",
	UnreliablePositionUpdate = "UnreliablePositionUpdate",
}

table.freeze(NetworkRemotes)

export type NetworkRemotes = typeof(NetworkRemotes)

return NetworkRemotes
