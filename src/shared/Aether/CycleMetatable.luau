local RunService: RunService = game:GetService("RunService")

local CycleMetatable = { CurrentModuleLoading = "Unknown" }

local METAMETHODS = {
	__index = "read key '%s'",
	__newindex = "set key '%s' to %s",
	__call = "call module",
	__concat = "concatenate module with %s",
	__unm = "use unary operator on module",
	__add = "add module with %s",
	__sub = "subtract module with %s",
	__mul = "multiply module with %s",
	__div = "divide module with %s",
	__mod = "modulo module with %s",
	__pow = "raise module to power of %s",
	__tostring = "convert module to string",
	__eq = "compare module with %s",
	__lt = "compare module with %s",
	__le = "compare module with %s",
	__len = "get length of module",
}

local seen: { [string]: boolean } = {}
local doTraceback = RunService:IsStudio()

local function formatWarning(self, action: string, ...: any): string
	local from = tostring(CycleMetatable.CurrentModuleLoading)
	local to = tostring(self.Name)
	return string.format(
		"Detected bare code referencing a cyclic dependency (%s -> %s). Attempt to %s. Please revise.",
		from,
		to,
		string.format(action, ...)
	)
end

for name, action in METAMETHODS do
	CycleMetatable[name] = function(self, ...)
		local from = tostring(CycleMetatable.CurrentModuleLoading)
		local to = tostring(self.Name)
		local key = from .. "->" .. to .. ":" .. name
		if seen[key] then
			return nil
		end
		seen[key] = true
		if doTraceback then
			warn(formatWarning(self, action, ...), debug.traceback())
		else
			warn(formatWarning(self, action, ...))
		end
		return nil
	end
end

CycleMetatable.__tostring = function(self)
	return ("[FakeModule: %s]"):format(tostring(self.Name))
end

function CycleMetatable.Reset()
	table.clear(seen)
end

return CycleMetatable
