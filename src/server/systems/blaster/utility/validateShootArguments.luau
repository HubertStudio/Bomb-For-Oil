local validateInstance = shared("validateInstance")
local validateNumber = shared("validateNumber")
local validateCFrame = shared("validateCFrame")
local validateSimpleTable = shared("validateSimpleTable")

--[=[
	Checks that a shot packet is shaped the way the server expects, before
	anything reads a value out of it.

	Types only -- whether the shot is *allowed* is validateShot's job, and whether
	each tag is plausible is validateTag's. This is the layer that means neither
	of those has to defend against a string where a CFrame should be.

	Every one of these arrives from a client and so is worth nothing until it has
	been checked: validateInstance exists because a table with the right-looking
	keys is not a Tool, and validateNumber and validateVector3 reject NaN, which
	compares false against everything and slips through range checks written the
	obvious way.
]=]
local function validateShootArguments(
	timestamp: number,
	blaster: Tool,
	origin: CFrame,
	tagged: { [string]: Humanoid },
	taggedNpcs: { [string]: number },
	headshots: { [string]: boolean }
): boolean
	if not validateNumber(timestamp) then
		return false
	end

	if not validateInstance(blaster, "Tool") then
		return false
	end

	if not validateCFrame(origin) then
		return false
	end

	-- The client's own hit claims: humanoids keyed by the ray that tagged them.
	-- Only the shape is checked here -- validateTag decides whether each one
	-- could actually have been hit.
	if not validateSimpleTable(tagged, "string", function(humanoid)
		return validateInstance(humanoid, "Humanoid")
	end) then
		return false
	end

	-- The NPC hits, by network id. Numbers rather than instances, because there
	-- is no instance on this side to point at -- which is exactly why the shape
	-- of this one is worth checking before anything indexes into it.
	if not validateSimpleTable(taggedNpcs, "string", validateNumber) then
		return false
	end

	-- Which NPC hits were headshots, keyed the same way as taggedNpcs
	if not validateSimpleTable(headshots, "string", function(value)
		return type(value) == "boolean"
	end) then
		return false
	end

	return true
end

return validateShootArguments
