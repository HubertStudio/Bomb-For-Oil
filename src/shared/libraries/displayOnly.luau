--!nonstrict

--[=[
	Makes a Tool from the shared assets display-only, for the lobby: every
	script in it switched off before it is put anywhere, so it can be held and
	seen but runs none of the game's code. The guns' Blaster is the gameplay
	place's, and needs its systems (the blaster library), which the lobby does
	not have. (The bombs' own script does run in the lobby: BombsService.)

	And every part in it unanchored, since it is going in a hand -- the shop
	preview's or a player's. An anchored part in a hand pins whoever holds it in
	place and stays where it was left as the arm moves; with the Tool's own
	scripts off, nothing else would unanchor it.

	Called on a fresh clone, before it is parented: by the server before a gun
	reaches a player's Backpack (GunsService), so their client never starts its
	scripts, and by the client for every tool in the shop's preview
	(HudController), which only shows them.
]=]
return function(tool: Instance): Instance
	for _, descendant in tool:GetDescendants() do
		if descendant:IsA("BaseScript") then
			descendant.Enabled = false
		elseif descendant:IsA("BasePart") then
			descendant.Anchored = false
		end
	end
	return tool
end
