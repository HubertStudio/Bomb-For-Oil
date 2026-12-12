export type Entity = {
	[number]: any,
	["1"]: string,
	["2"]: number,
	["3"]: { [string]: any }?,
}

export type HalfEntity = {
	[number]: any,
	["1"]: number,
	["2"]: { [string]: any }?,
}

local EntityUtils = {}

local function hex(n): string
	return string.lower(string.format("%x", n))
end

function EntityUtils.IsEntity(entity: any): boolean
	if typeof(entity) ~= "table" then
		return false
	end

	if #entity < 2 then
		return false
	end

	if type(entity[1]) ~= "string" then
		return false
	end

	if type(entity[2]) ~= "number" then
		return false
	end

	return true
end

function EntityUtils.BuildIdentifier(index, modifiers): string
	if not modifiers or #modifiers == 0 then
		return tostring(index)
	end

	local parts = { tostring(index) }

	for _, v in ipairs(modifiers) do
		table.insert(parts, tostring(v))
	end

	return table.concat(parts, "-")
end

function EntityUtils.ParseIdentifier(identifier)
	if not identifier then
		return nil, {}
	end

	local parts = {}
	for part in tostring(identifier):gmatch("[^-]+") do
		table.insert(parts, part)
	end

	-- First element is the index
	local index = tonumber(parts[1])

	-- Remaining elements are modifiers
	local modifiers = {}
	for i = 2, #parts do
		table.insert(modifiers, parts[i])
	end

	return index, modifiers
end

function EntityUtils.CreateUniqueId(nextItemId: number, userId: number): string
	return hex(userId) .. "-" .. hex(nextItemId)
end

return EntityUtils
