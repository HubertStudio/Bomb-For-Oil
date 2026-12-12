--[=[
	The Player behind whatever Net handed a server callback.

	Net passes the wrapped user once that player's data has loaded, and the raw
	Player before then -- or for the whole session, if the data never loads, as
	happens in Studio without data store access. Calling user:getInstance() on a
	raw Player throws, which reaches the client as a failed request. A handler
	that only needs the Player takes either through this instead.

	Anything that reads saved data (user:get) still needs the wrapper, and should
	not use this to get past its absence.
]=]
local function toPlayer(user): Player?
	if typeof(user) == "Instance" then
		return if user:IsA("Player") then user else nil
	end

	if type(user) == "table" and type(user.getInstance) == "function" then
		return user:getInstance()
	end

	return nil
end

return toPlayer
