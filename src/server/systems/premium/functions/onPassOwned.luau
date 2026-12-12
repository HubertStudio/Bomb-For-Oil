--!nonstrict

--[=[
	onPassOwned(passId, grant)

	Calls `grant(user)` whenever the game pass `passId` is found to be the
	player's: as their data comes in and Roblox says they own it, and the
	moment they buy it in this game (the Store's gamepass check,
	Store.gamepass(...):onOwned). Checked again on every join, so a pass bought
	anywhere else still counts.

	Each grant is kept: several things sold by one pass -- a premium bomb and a
	premium gun on the same pass, say -- each get theirs, where two
	Store.gamepass registrations of one pass would leave only the last. Used by
	the premium bombs, guns and totems (IsPremium on their Tools: BombsService,
	GunsService, TotemsService). Register before players' data is ready -- in a system's
	onInit -- since the Store looks at the passes it knows of as each player's
	data comes in.
]=]

local Store = shared("Store")

-- Each pass's grants, in the order they were registered
local grants: { [number]: { (user: any) -> () } } = {}

return function(passId: number, grant: (user: any) -> ())
	local list = grants[passId]
	if not list then
		list = {}
		grants[passId] = list
		Store.gamepass(passId):onOwned(function(user)
			for _, each in list do
				task.spawn(each, user)
			end
		end)
	end
	table.insert(list, grant)
end
