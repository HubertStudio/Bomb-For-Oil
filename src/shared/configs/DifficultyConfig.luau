--!strict

--[=[
	What each of the lobby's difficulties does to the zombies (the user,
	11-21: "1.5x damage and HP for medium dificulty ... and 2x damage and HP
	for hard"). Health and Damage multiply what each enemy's Configuration
	says, at spawn (NPCService): its health, every hit, and its blast.

	The lobby sends the name with the teleport (TeleportData.difficulty,
	LobbyService); GameplayService reads it and carries it into PLAY AGAIN.
	None sent -- Studio, or a server joined straight -- is the Difficulty
	attribute set on the place's workspace, else Default.
]=]

return {
	Default = "Easy",

	Zombies = {
		Easy = { Health = 1, Damage = 1 },
		Medium = { Health = 1.5, Damage = 1.5 },
		Hard = { Health = 2, Damage = 2 },
	},
}
