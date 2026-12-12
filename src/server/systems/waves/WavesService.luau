--!nonstrict

--[=[
	The waves streak, per player, for the leaderboard (BEST WAVES, the lobby's
	MaxWaves): how many waves a run has got through -- the wave number, which
	keeps counting from one night to the next and only starts again with a
	new game, a server of its own -- kept in the Waves field of the player's
	data as the best of all their runs.

	Every wave wiped out (NPCService.WaveCleared) is a wave got through by
	everyone in the run, the dead waiting to come back included: each one
	whose best it beats has it written there and then. A run is a handful of
	waves, so a write each costs little, and a player who quits mid-run keeps
	what they reached.

	The same file is on each place's branch -- Gameplay, tutorial, cutscene --
	and RECORDS says whether this place counts: the game and the tutorial do;
	the cutscene keeps the file only to match them, and records nothing.
]=]

local Players = game:GetService("Players")

local Data = shared("Data")
local NPCService = shared("NPCService")

-- Whether this place records the streak
local RECORDS = true

-- The field in the player's data the best streak goes into
local WAVES_FIELD = "Waves"

local WavesService = {}

-- `wave` got through by everyone here: written as theirs where it beats their best
function WavesService:_reached(wave: number)
	for _, player in Players:GetPlayers() do
		local user = Data:get(player.UserId)
		if user then
			local best = user:get(WAVES_FIELD)
			if wave > (if type(best) == "number" then best else 0) then
				user:set(WAVES_FIELD, wave)
			end
		end
	end
end

function WavesService:onInit() end

function WavesService:onStart()
	if not RECORDS then
		return
	end
	NPCService.WaveCleared:Connect(function(wave)
		if type(wave) == "number" then
			self:_reached(math.floor(wave))
		end
	end)
end

return WavesService
