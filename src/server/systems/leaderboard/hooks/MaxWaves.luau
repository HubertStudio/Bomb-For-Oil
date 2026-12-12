--!nonstrict

local Users = shared("Data")

return function(player: Player, profile) :number | nil
	local wrapped = Users:get(player.UserId)
    if not wrapped then return end

    local waves = Users:get(player.UserId):get("Waves")
    if waves and waves > 0 then
        return player.UserId, waves
    end
    return
end
