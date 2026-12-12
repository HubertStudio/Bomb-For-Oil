local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

-- ── Generic endpoint types ────────────────────────────────────────
-- These enable typed casts in Network.luau:
--   Combat:Event("Footstep") :: Net.ServerEvent<string>
--
-- ServerEvent<T>: client fires T → server, server fires T → client(s)
export type ServerEvent<T> = {
	On: (self: ServerEvent<T>, fn: (player: Player, data: T) -> ()) -> ServerEvent<T>,
	Fire: (self: ServerEvent<T>, player: Player, data: T) -> (),
	FireAll: (self: ServerEvent<T>, data: T) -> (),
	FireExcept: (self: ServerEvent<T>, except: Player, data: T) -> (),
	Use: (self: ServerEvent<T>, ...any) -> ServerEvent<T>,
}
-- ClientEvent<T>: server fires T → client, client listens for T
export type ClientEvent<T> = {
	On: (self: ClientEvent<T>, fn: (data: T) -> ()) -> ClientEvent<T>,
	Fire: (self: ClientEvent<T>, player: Player, data: T) -> (),
	FireAll: (self: ClientEvent<T>, data: T) -> (),
	FireExcept: (self: ClientEvent<T>, except: Player, data: T) -> (),
	Use: (self: ClientEvent<T>, ...any) -> ClientEvent<T>,
}
-- Rpc<TArgs, TReturn>: client sends TArgs, server returns TReturn
export type Rpc<TArgs, TReturn> = {
	OnRequest: (self: Rpc<TArgs, TReturn>, fn: (player: Player, args: TArgs) -> TReturn) -> (),
	Request: (self: Rpc<TArgs, TReturn>, args: TArgs) -> any,
	Invoke: (self: Rpc<TArgs, TReturn>, player: Player, args: TArgs) -> any,
	Use: (self: Rpc<TArgs, TReturn>, ...any) -> Rpc<TArgs, TReturn>,
}
-- NetState<T>: server-authoritative value replicated to all clients
export type NetState<T> = {
	Get: (self: NetState<T>) -> T,
	Set: (self: NetState<T>, value: T, player: Player?) -> (),
	Update: (self: NetState<T>, fn: (current: T) -> T, player: Player?) -> (),
	Observe: (self: NetState<T>, fn: (new: T, old: T) -> ()) -> () -> (),
}

local REMOTE_NAME = "AigleNet"
local UNRELIABLE_REMOTE_NAME = "AigleNetUnreliable"
local GLOBAL_NAMESPACE = "__global"
local RPC_TIMEOUT = 10
local StateManager = require(script.Parent.Parent.state.Server)
local EventManager = require(script.Parent.Parent.event.Server)
local FunctionManager = require(script.Parent.Parent["function"].Server)
local BuiltinMiddleware = require(script.Parent.Parent.middleware)

local reliableRemote = ReplicatedStorage:FindFirstChild(REMOTE_NAME) :: RemoteEvent?
if reliableRemote == nil then
	reliableRemote = Instance.new("RemoteEvent")
	reliableRemote.Name = REMOTE_NAME
	reliableRemote.Parent = ReplicatedStorage
end

local unreliableRemote = ReplicatedStorage:FindFirstChild(UNRELIABLE_REMOTE_NAME) :: UnreliableRemoteEvent?
if unreliableRemote == nil then
	unreliableRemote = Instance.new("UnreliableRemoteEvent")
	unreliableRemote.Name = UNRELIABLE_REMOTE_NAME
	unreliableRemote.Parent = ReplicatedStorage
end

local namespaces = {}
local globalMiddleware = {}
local globalMiddlewareVersion = 0

local function fireClient(player: Player, packet)
	reliableRemote:FireClient(player, packet)
end

local function fireAllClients(packet)
	reliableRemote:FireAllClients(packet)
end

local function fireUnreliableClient(player: Player, packet)
	unreliableRemote:FireClient(player, packet)
end

local function fireUnreliableAll(packet)
	unreliableRemote:FireAllClients(packet)
end

local stateManager = StateManager.new(fireClient)

local function getNamespace(name: string)
	local cached = namespaces[name]
	if cached then
		return cached
	end

	local eventHandlers = {}
	local namespaceMiddleware = {}
	local namespaceMiddlewareVersion = 0
	local functionManager = FunctionManager.new(name, fireClient, RPC_TIMEOUT, function()
		return namespaceMiddleware
	end, function()
		return globalMiddleware
	end, function()
		return namespaceMiddlewareVersion
	end, function()
		return globalMiddlewareVersion
	end)
	local stateObjects = {}
	local eventManager = EventManager.new(
		name,
		fireClient,
		fireAllClients,
		fireUnreliableClient,
		fireUnreliableAll,
		function()
			return Players:GetPlayers()
		end,
		function()
			return namespaceMiddleware
		end,
		function()
			return globalMiddleware
		end,
		function()
			return namespaceMiddlewareVersion
		end,
		function()
			return globalMiddlewareVersion
		end
	)
	eventHandlers = eventManager.handlers

	local namespace = {
		Name = name,
		_middleware = namespaceMiddleware,
		_eventHandlers = eventHandlers,
		_functionManager = functionManager,
		_eventManager = eventManager,
	}

	function namespace:Use(...)
		for _, middleware in { ... } do
			table.insert(namespaceMiddleware, middleware)
		end
		namespaceMiddlewareVersion += 1
		return self
	end

	function namespace:Event(eventName: string)
		return eventManager:createEvent(eventName)
	end

	function namespace:UnreliableEvent(eventName: string)
		return eventManager:createEvent(eventName, true)
	end

	function namespace:Rpc(rpcName: string)
		return functionManager:createFunction(rpcName)
	end

	function namespace:Function(functionName: string)
		return self:Rpc(functionName)
	end

	function namespace:State(stateName: string, initialValue, options)
		local existing = stateObjects[stateName]
		if existing then
			return existing
		end

		local createdState = stateManager:createState(name, stateName, initialValue, options)
		stateObjects[stateName] = createdState
		return createdState
	end

	namespaces[name] = namespace
	return namespace
end

local function snapshotPlayer(player: Player)
	stateManager:snapshotPlayer(player)
end

Players.PlayerAdded:Connect(snapshotPlayer)
Players.PlayerRemoving:Connect(function(player)
	stateManager:clearPlayer(player)
	for _, namespace in namespaces do
		namespace._functionManager:clearPlayer(player)
	end
end)
for _, player in Players:GetPlayers() do
	snapshotPlayer(player)
end

local function handleIncoming(player: Player, packet)
	if type(packet) ~= "table" then
		return
	end

	local packetType = packet.t
	if packetType == "e" then
		local namespace = namespaces[packet.n]
		if namespace == nil then
			return
		end

		namespace._eventManager:dispatchFromClient(player, packet.k, packet.a, false)
	elseif packetType == "u" then
		local namespace = namespaces[packet.n]
		if namespace == nil then
			return
		end

		namespace._eventManager:dispatchFromClient(player, packet.k, packet.a, true)
	elseif packetType == "q" then
		local namespace = namespaces[packet.n]
		if namespace == nil then
			return
		end

		namespace._functionManager:dispatchRequest(player, packet.k, packet.id, packet.a)
	elseif packetType == "r" then
		local namespace = namespaces[packet.n]
		if namespace == nil then
			return
		end

		namespace._functionManager:dispatchResponse(player, packet.id, packet.ok, packet.a)
	elseif packetType == "sync" then
		snapshotPlayer(player)
	end
end

reliableRemote.OnServerEvent:Connect(function(player: Player, packet)
	handleIncoming(player, packet)
end)

unreliableRemote.OnServerEvent:Connect(function(player: Player, packet)
	handleIncoming(player, packet)
end)

local Net = {}
Net.middleware = BuiltinMiddleware

function Net:Use(...)
	for _, middleware in { ... } do
		table.insert(globalMiddleware, middleware)
	end
	globalMiddlewareVersion += 1
	return self
end

function Net.Namespace(name: string)
	return getNamespace(name)
end

function Net.State(selfOrIndex: any, indexOrInitial: any, maybeInitial: any)
	local index
	local initialValue

	if type(selfOrIndex) == "table" and selfOrIndex == Net then
		index = indexOrInitial
		initialValue = maybeInitial
	else
		index = selfOrIndex
		initialValue = indexOrInitial
	end

	return getNamespace(GLOBAL_NAMESPACE):State(index, initialValue)
end

function Net.Server(name: string)
	return Net.Namespace(name)
end

-- Aether user-swap: register a resolver mapping a Player instance to its wrapped
-- user. Inbound event/RPC handlers then receive the user (falling back to the raw
-- player before the user's data is ready).
function Net.setUserResolver(fn: (player: Player) -> any)
	EventManager.setUserResolver(fn)
	FunctionManager.setUserResolver(fn)
end

return Net
