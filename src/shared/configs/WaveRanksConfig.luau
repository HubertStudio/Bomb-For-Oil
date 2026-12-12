--!strict

--[=[
	The wave ranks on the players' nametags (the user, 11-22): each player's best wave over their name -- their
	rank's emblem and the number by it -- five ranks: bronze, silver, gold, platinum and diamond, for under 50,
	50 to 100, 100 to 150, 150 to 200, and 200 and up (NametagController, waveNametag). The best wave is their
	saved Waves -- the best run the gameplay place wrote, the BEST WAVES board's number -- which the server
	publishes on the Player as Attribute (NametagService).

	Each rank, lowest first; a player has the last one whose From their best wave reaches:
	  From    the first wave of it
	  Name    what it is called
	  Emblem  its emblem, uploaded: art/ranks/<Name>.png (drawn by art/ranks/make_ranks.py), as
	          "rbxassetid://<id>". nil until it is: the Icon glyph in the rank's colours stands in for it
	  Light   the colour at the top of the number (and the stand-in glyph)
	  Color   the colour at their bottom: the rank's own
]=]

local rgb = Color3.fromRGB

return {
	-- On the Player: their best wave, a number (NametagService)
	Attribute = "BestWave",

	-- What stands in for a rank's emblem until it has one: one of the screens' glyphs (ReplicatedStorage.UI.Assets)
	Icon = "g_skull",

	Ranks = {
		{
			From = 0,
			Name = "Bronze",
			Emblem = "rbxassetid://96464765639903",
			Light = rgb(255, 214, 170),
			Color = rgb(214, 128, 64),
		},
		{
			From = 50,
			Name = "Silver",
			Emblem = "rbxassetid://120114862635616",
			Light = rgb(255, 255, 255),
			Color = rgb(164, 176, 196),
		},
		{
			From = 100,
			Name = "Gold",
			Emblem = "rbxassetid://100406167979331",
			Light = rgb(255, 246, 176),
			Color = rgb(255, 180, 30),
		},
		{
			From = 150,
			Name = "Platinum",
			Emblem = "rbxassetid://135986083784550",
			Light = rgb(240, 255, 250),
			Color = rgb(96, 212, 190),
		},
		{
			From = 200,
			Name = "Diamond",
			Emblem = "rbxassetid://120416147485497",
			Light = rgb(222, 246, 255),
			Color = rgb(56, 140, 255),
		},
	},
}
