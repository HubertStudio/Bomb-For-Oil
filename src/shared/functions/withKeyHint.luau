--!nonstrict

--[=[
	A button's label with the key that does the same as it on the end --
	"Drop" becomes "Drop [X]", "Sell for 30$" becomes "Sell for 30$ [X]" --
	unless the label already names the key ("Press X", "Press X to Drop"),
	which is left as it was written.

	X by default: the key that goes back to base, drops a barrel and drops or
	sells a carried defence (MiningController, PetrolController,
	DefenceController).
]=]

local DEFAULT_KEY = "X"

return function(text: string, key: string?): string
	local name = key or DEFAULT_KEY
	-- The key standing as a word of its own, not a letter inside one
	if string.find(text, "%f[%w]" .. name .. "%f[%W]") then
		return text
	end
	return ("%s [%s]"):format(text, name)
end
