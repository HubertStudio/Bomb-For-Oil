type TimedConnection = {
	Disconnect: () -> (),
	IsActive: () -> boolean,
	GetConnection: () -> RBXScriptConnection?,
}

local function TimedConnect(signal: RBXScriptSignal, callback: (...any) -> (), duration: number): TimedConnection
	assert(typeof(signal) == "RBXScriptSignal", "First argument must be an RBXScriptSignal")
	assert(type(callback) == "function", "Second argument must be a function")
	assert(type(duration) == "number" and duration >= 0, "Third argument must be a non-negative number")

	local active: boolean = true
	local connection: RBXScriptConnection? = nil

	connection = signal:Connect(function(...: any)
		if not active then
			return
		end
		return callback(...)
	end)

	task.delay(duration, function(): ()
		if active then
			active = false
			if connection then
				connection:Disconnect()
				connection = nil
			end
		end
	end)

	local function Disconnect(): ()
		if not active then
			return
		end
		active = false
		if connection then
			connection:Disconnect()
			connection = nil
		end
	end

	local function IsActive(): boolean
		return active
	end

	local function GetConnection(): RBXScriptConnection?
		return connection
	end

	return {
		Disconnect = Disconnect,
		IsActive = IsActive,
		GetConnection = GetConnection,
	}
end

return TimedConnect
