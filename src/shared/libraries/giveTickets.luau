local Users = shared("Data")

return function(player, amount: number)
	local user = Users:get(player.UserId)
	if not user then return end

	local boost = user:get("FriendBoost") or 0
	local total = math.floor(amount * (1 + boost / 100))
	user:push("Tickets", total)
end