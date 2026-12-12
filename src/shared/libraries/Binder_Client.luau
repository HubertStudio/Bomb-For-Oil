
local Import = shared("Import")
local NetworkingController = shared("NetworkingController")
local Janitor = shared("Janitor")
local Symbol = shared("Symbol")

local ALL_BINDERS = {}
local GENERAL_BINDER_IDENTIFIER = "!_OBJECT_BINDER_SPECIAL_TAG_CLIENT_!"

local PROPERTIES = Symbol("Binder_Properties")
local RUNNING_OBJECT_BINDERS = Symbol("Binder_Running_Objects")
local TARGET_INSTANCE = Symbol("Binder_Current_Target_Instance")
local CLASS_VALUES = Symbol("Binder_Class_Values")
local NIL = Symbol("nil")

local REMOTE = Symbol("Communication_Remote")
local NETWORK_DATA = Symbol("Binder_Class_Network_Data")

Import.CollectionService:GetInstanceRemovedSignal(GENERAL_BINDER_IDENTIFIER):Connect(function(instance: Instance)
	for specificObjectBinder, allRunningObjectBinders in pairs(ALL_BINDERS) do
		for targetInstance, runningObjectBinders in pairs(allRunningObjectBinders) do
			if targetInstance ~= instance then
				continue
			end

			specificObjectBinder:Bind(targetInstance):Stop()
			return
		end
	end
end)



local ObjectBinder = {}

function ObjectBinder:GetAll()
	if ALL_BINDERS[self] == nil then
		return {}
	else
		return table.clone(ALL_BINDERS[self])
	end
end

function ObjectBinder:FromInstance(instance: Instance)
	if ALL_BINDERS[self] ~= nil then
		local specificBinder = ALL_BINDERS[self]
		return specificBinder[instance]
	end
end

function ObjectBinder:WaitForBinder(instance: Instance, timeout: number?)
	timeout = timeout or 30

	local startTime = os.clock()
	local specificBinder = ALL_BINDERS[self]
	while specificBinder[instance] == nil and (os.clock() - startTime) <= timeout do
		task.wait()
	end
	return self:FromInstance(instance)
end


function ObjectBinder:Bind(targetInstance: Instance)
	self[TARGET_INSTANCE] = targetInstance
	return self
end

function ObjectBinder:WithNetworkData(networkData: {})
	local route = networkData.EncodedRoute
	local signal = NetworkingController:FromEncodedRoute(table.unpack(route))
	if signal == nil then
		return
	end
	
	self[REMOTE] = signal
	self[NETWORK_DATA] = networkData.Routes
	
	return self
end

function ObjectBinder:Start(...)
	local args = {...}
	if self[TARGET_INSTANCE] == NIL then
		error(`\n\nNo target instance set to Start. Forgot to call :Bind(instance)?`)
	end

	local class = table.clone(self[CLASS_VALUES])
	class.Instance = self[TARGET_INSTANCE]
	class.Janitor = Janitor:new()
	
	if self[NETWORK_DATA] ~= NIL then
		class.Routes = {}
		for _, key in pairs(self[NETWORK_DATA]) do
			local signalClass = self[REMOTE]
			class.Routes[key] = {
				Connect = function(_, handler)
					return signalClass:Connect(function(networkInstance, networkKey, ...)
						if networkInstance ~= class.Instance then
							return
						end
						if networkKey ~= key then
							return
						end

						handler(...)
					end)
				end,
				Once = function(_, handler)
					local con
					con = signalClass:Connect(function(networkInstance, networkKey, ...)
						if networkInstance ~= class.Instance then
							return
						end
						if networkKey ~= key then
							return
						end

						con:Disconnect()
						handler(...)
					end)
					return con
				end,
				FireServer = function(_, ...)
					signalClass:FireServer(class.Instance, key, ...)
				end
			}
		end
	end

	self[RUNNING_OBJECT_BINDERS][self[TARGET_INSTANCE]] = class
	task.spawn(function()
		class:Start(table.unpack(args))
	end)

	Import.CollectionService:AddTag(self[TARGET_INSTANCE], GENERAL_BINDER_IDENTIFIER)
	self[TARGET_INSTANCE] = NIL
	self[REMOTE] = NIL
	self[NETWORK_DATA] = NIL


	return class
end

function ObjectBinder:Stop()
	if self[TARGET_INSTANCE] == NIL then
		error(`\n\nNo target instance set to Stop. Forgot to call :Bind(instance)?`)
	end

	local class = self[RUNNING_OBJECT_BINDERS][self[TARGET_INSTANCE]]
	if class == nil then
		return
	end
	task.spawn(function()
		local success, err = pcall(function()
			class:Stop()
		end)
		class.Janitor:Destroy()
	end)

	self[RUNNING_OBJECT_BINDERS][self[TARGET_INSTANCE]] = nil
	Import.CollectionService:RemoveTag(self[TARGET_INSTANCE], GENERAL_BINDER_IDENTIFIER)
	self[TARGET_INSTANCE] = NIL


	return self
end


function ObjectBinder:GetConfig()
	return table.clone(self[PROPERTIES])
end

function ObjectBinder:new(props: {})
	props = props or {}
	if props.Tag ~= nil and typeof(props.Tag) ~= "string" then
		error(`Invalid Binder Configuration: Config.Tag type is expected to be string, got {typeof(props.Tag)}`)
	end
	
	local self = {
		[PROPERTIES] = props,
		[RUNNING_OBJECT_BINDERS] = {},

		[TARGET_INSTANCE] = NIL,
		[NETWORK_DATA] = NIL,
		[REMOTE] = NIL,

		[CLASS_VALUES] = {}
	}

	setmetatable(self, {__index = ObjectBinder, __newindex = self[CLASS_VALUES]})

	ALL_BINDERS[self] = self[RUNNING_OBJECT_BINDERS]

	return self
end

return setmetatable({}, {__call = function(_, ...)
	return ObjectBinder:new(...)
end,})