local function stateKey(namespaceName: string, stateName: string)
	return namespaceName .. "::" .. stateName
end

local function cloneValue(value, seen)
	if type(value) ~= "table" then
		return value
	end

	seen = seen or {}
	if seen[value] then
		return seen[value]
	end

	local clone = {}
	seen[value] = clone
	for key, nested in value do
		clone[key] = cloneValue(nested, seen)
	end
	return clone
end

local DELTA_PATCH_MARKER = "__aigle_state_delta_patch"

local function isDeltaPatch(value): boolean
	return type(value) == "table" and value[DELTA_PATCH_MARKER] == true and (value.m == "p" or value.m == "f")
end

local function applyPatchedValue(previousValue, value)
	if isDeltaPatch(value) then
		if value.m == "f" then
			return cloneValue(value.v)
		end

		local patched = previousValue
		if type(patched) ~= "table" then
			patched = {}
		end

		for key, nestedValue in value.c or {} do
			patched[key] = applyPatchedValue(patched[key], nestedValue)
		end

		for _, key in value.r or {} do
			patched[key] = nil
		end

		return patched
	end

	return cloneValue(value)
end

local function new()
	local states = {}
	local manager = {}

	function manager:createState(namespaceName: string, stateName: string, initialValue)
		local key = stateKey(namespaceName, stateName)
		local existing = states[key]
		if existing then
			return existing
		end

		local state = {
			namespace = namespaceName,
			name = stateName,
			_value = initialValue,
			_version = -1,
			_observers = {},
		}

		function state:Get()
			return self._value
		end

		function state:_notify(value, previous)
			for _, observer in self._observers do
				task.spawn(observer, value, previous)
			end
		end

		function state:_applyFull(value, version)
			if version and version < self._version then
				return
			end

			local previous = self._value
			self._version = version or (self._version + 1)
			self._value = value
			self:_notify(value, previous)
		end

		function state:_applyPatch(changed, removed, version)
			if version and version < self._version then
				return
			end

			local previous = cloneValue(self._value)

			if type(self._value) ~= "table" then
				self._value = {}
			end

			local target = self._value
			for key, value in changed or {} do
				target[key] = applyPatchedValue(target[key], value)
			end

			for _, key in removed or {} do
				target[key] = nil
			end

			self._version = version or (self._version + 1)
			self:_notify(self._value, previous)
		end

		function state:Set()
			error("Net.State is read-only on the client")
		end

		function state:Update()
			error("Net.State is read-only on the client")
		end

		function state:Observe(callback)
			table.insert(self._observers, callback)
			callback(self._value, nil)

			local disconnected = false
			return function()
				if disconnected then
					return
				end
				disconnected = true

				for index, observer in self._observers do
					if observer == callback then
						table.remove(self._observers, index)
						break
					end
				end
			end
		end

		state.get = state.Get
		state.set = state.Set
		state.update = state.Update
		state.observe = state.Observe

		states[key] = state
		return state
	end

	function manager:applyPacket(packet)
		local state = self:createState(packet.n, packet.k, nil)
		if packet.m == "p" then
			state:_applyPatch(packet.c, packet.r, packet.ver)
		else
			state:_applyFull(packet.v, packet.ver)
		end
	end

	return manager
end

return {
	new = new,
}
