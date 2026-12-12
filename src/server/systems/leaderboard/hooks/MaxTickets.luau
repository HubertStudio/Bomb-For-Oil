--!nonstrict

local Users = shared("Data")

return function(player: Player, profile) :number | nil
	local wrapped = Users:get(player.UserId)
    if not wrapped then return end

    local days = Users:get(player.UserId):get("Tickets")
    if days and days > 0 then
        return player.UserId, days
    end
    return
end
