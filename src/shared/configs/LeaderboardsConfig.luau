--!strict

--[=[
	The global leaderboards, the same in every place: what each ranks -- a field of the player's data -- and where
	it is kept. The lobby shows them on its boards -- Roblox's ordered data stores (LeaderboardService) and Upstash
	Redis (RedisLeaderboardService) -- whose models say which they are by their Domain and Type attributes. Every
	place sends a player's scores as they leave it (LeaderboardSubmitService, submitScores), so the waves of a run
	count without coming back to the lobby (the user, 11-22: "the values are not send if the player exits the game
	in gameplay or tutorial places").

	  Boards   each one's Domain (the board models' attribute) and Field (what of the player's data it ranks)
	  Type     the board models' Type: the stores are named Domain .. Type .. "_v2" (ordered data stores) and the
	           Redis keys "lb:" .. Domain .. Type -- the names the lobby's boards make from their attributes
]=]

return {
	Type = "LiveGlobal",

	Boards = {
		{ Domain = "WavesLeaderboard", Field = "Waves" },
		{ Domain = "KillsLeaderboard", Field = "Kills" },
		{ Domain = "TicketsLeaderboard", Field = "Tickets" },
	},
}
