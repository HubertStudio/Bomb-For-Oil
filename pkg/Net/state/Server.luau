local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local function makeDisconnect(disconnectFn)
	return {
		Disconnect = disconnectFn,
		disconnect = disconnectFn,
	}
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
local applyDeltaToCache

local function isDeltaPatch(value): boolean
	return type(value) == "table" and value[DELTA_PATCH_MARKER] == true and (value.m == "p" or value.m == "f")
end

local function applyPatchedValue(previousValue, value)
	if isDeltaPatch(value) then
		return applyDeltaToCache(previousValue, value)
	end

	return cloneValue(value)
end

local function computeDelta(previous, current)
	if previous == nil then
		return {
			m = "f",
			v = current,
		}
	end

	if type(previous) ~= "table" or type(current) ~= "table" then
		if previous ~= current then
			return {
				m = "f",
				v = current,
			}
		end
		return nil
	end

	local changed = {}
	local removed = {}

	for key, value in current do
		local previousValue = previous[key]
		if type(previousValue) == "table" and type(value) == "table" then
			local nestedDelta = computeDelta(previousValue, value)
			if nestedDelta ~= nil then
				if nestedDelta.m == "f" then
					changed[key] = value
				else
					changed[key] = {
						[DELTA_PATCH_MARKER] = true,
						m = "p",
						c = nestedDelta.c,
						r = nestedDelta.r,
					}
				end
			end
		elseif previousValue ~= value then
			changed[key] = value
		end
	end

	for key in previous do
		if current[key] == nil then
			table.insert(removed, key)
		end
	end

	if next(changed) == nil and #removed == 0 then
		return nil
	end

	return {
		m = "p",
		c = changed,
		r = removed,
	}
end

applyDeltaToCache = function(previous, delta)
	if delta.m == "f" then
		return cloneValue(delta.v)
	end

	local cached = previous
	if type(cached) ~= "table" then
		cached = {}
	end

	for key, value in delta.c or {} do
		cached[key] = applyPatchedValue(cached[key], value)
	end

	for _, key in delta.r or {} do
		cached[key] = nil
	end

	return cached
end

local function stateKey(namespaceName: string, stateName: string)
	return namespaceName .. "::" .. stateName
end

local function canReplicateToPlayer(state, player: Player): boolean
	if state._ownerUserId ~= nil then
		return player.UserId == state._ownerUserId
	end

	if typeof(state._visibilityPredicate) == "function" then
		local ok, allowed = pcall(state._visibilityPredicate, player)
		if not ok then
			warn("Net.State visibility predicate failed:", allowed)
			return false
		end
		return allowed == true
	end

	return true
end

local function new(sendToPlayer)
	local states = {}
	local dirtyStates = {}
	local flushScheduled = false

	local flushDirtyStates

	local function ensureFlushScheduled()
		if flushScheduled then
			return
		end

		flushScheduled = true
		task.defer(function()
			RunService.Heartbeat:Wait()
			flushScheduled = false
			flushDirtyStates()
		end)
	end

	local manager = {}

	local function markStateDirty(state, player: Player?)
		dirtyStates[state] = true

		if player then
			if not state._pendingAll then
				state._pendingPlayers[player.UserId] = true
			end
		else
			state._pendingAll = true
			table.clear(state._pendingPlayers)
		end

		ensureFlushScheduled()
	end

	function manager:createState(namespaceName: string, stateName: string, initialValue, options)
		local key = stateKey(namespaceName, stateName)
		local existing = states[key]
		if existing then
			return existing
		end

		local state = {
			namespace = namespaceName,
			name = stateName,
			_key = key,
			_value = initialValue,
			_version = 0,
			_observers = {},
			_cache = {},
			_pendingAll = false,
			_pendingPlayers = {},
			_ownerUserId = options and options.ownerUserId,
			_visibilityPredicate = options and options.visibilityPredicate,
		}

		function state:Get()
			return self._value
		end

		function state:_notify(value, previous)
			for _, observer in self._observers do
				task.spawn(observer, value, previous)
			end
		end

		function state:_replicateOne(player: Player)
			if not canReplicateToPlayer(self, player) then
				self._cache[player.UserId] = nil
				return
			end

			local userId = player.UserId
			local previous = self._cache[userId]
			local delta = computeDelta(previous, self._value)
			if delta == nil then
				return
			end

			sendToPlayer(player, {
				t = "s",
				n = self.namespace,
				k = self.name,
				ver = self._version,
				m = delta.m,
				v = delta.v,
				c = delta.c,
				r = delta.r,
			})

			self._cache[userId] = applyDeltaToCache(previous, delta)
		end

		function state:_replicate(player: Player?)
			if player then
				self:_replicateOne(player)
				return
			end

			for _, currentPlayer in Players:GetPlayers() do
				self:_replicateOne(currentPlayer)
			end
		end

		function state:Set(value, player: Player?)
			local previous = self._value
			self._version += 1
			self._value = value
			self:_notify(value, previous)
			markStateDirty(self, player)
			return value
		end

		function state:Update(updater, player: Player?)
			return self:Set(updater(self._value), player)
		end

		function state:Observe(callback)
			table.insert(self._observers, callback)
			callback(self._value, nil)

			local disconnected = false
			return makeDisconnect(function()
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
			end)
		end

		state.get = state.Get
		state.set = state.Set
		state.update = state.Update
		state.observe = state.Observe

		function state:Destroy()
			states[self._key] = nil
			dirtyStates[self] = nil
			table.clear(self._pendingPlayers)
			table.clear(self._cache)
			table.clear(self._observers)
		end
		state.destroy = state.Destroy

		states[key] = state
		return state
	end

	function flushDirtyStates()
		for state in dirtyStates do
			if state._pendingAll then
				state:_replicate(nil)
			else
				for userId in state._pendingPlayers do
					local player = Players:GetPlayerByUserId(userId)
					if player then
						state:_replicateOne(player)
					end
				end
			end

			state._pendingAll = false
			table.clear(state._pendingPlayers)
			dirtyStates[state] = nil
		end
	end

	function manager:snapshotPlayer(player: Player)
		for _, state in states do
			state._cache[player.UserId] = nil
			state._pendingAll = false
			state._pendingPlayers[player.UserId] = nil
			dirtyStates[state] = nil
			state:_replicate(player)
		end
	end

	function manager:clearPlayer(player: Player)
		for _, state in states do
			state._cache[player.UserId] = nil
		end
	end

	return manager
end

return {
	new = new,
}
