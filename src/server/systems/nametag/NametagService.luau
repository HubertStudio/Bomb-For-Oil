--!nonstrict

--[=[
	Publishes each player's best wave on their Player, as WaveRanksConfig.Attribute, for everyone's nametags to
	show over their name (NametagController): their saved Waves -- the best run the gameplay place has written
	(its WavesService), the BEST WAVES board's number. Set as their data comes in, and again whenever it changes
	while they are here. Only the server writes it, so a client setting its own changes nobody else's view.
]=]

local Data = shared("Data")
local WaveRanksConfig = shared("WaveRanksConfig")

local NametagService = {}

function NametagService:onInit() end

function NametagService:onStart()
	Data:onReady(function(user)
		local player = user:getInstance()
		user:observe("Waves", function(waves)
			if player and player.Parent then
				player:SetAttribute(WaveRanksConfig.Attribute, if type(waves) == "number" then waves else 0)
			end
		end)
	end)
end

return NametagService
