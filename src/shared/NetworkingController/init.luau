-- Module: NetworkingController
-- Date: 2024-10-14
-- Author: DevCrut

local Import = shared("Import")

local NetworkSignal = require(script.NetworkSignal)


local Container = Import.ReplicatedStorage:WaitForChild("_REMOTING_") :: Folder
local Global_Control = Container:WaitForChild("_CONTROL_") :: RemoteEvent
local Global_Remote = Container:WaitForChild("_GLOBAL_") :: RemoteEvent


local clientRoutes = {}
local routes = {}

local existing_routes = nil
local encoded_string_map = nil
local decoded_string_map = nil

local finishedReplication = false
local module_initialized = false 


local routeToString = function(route)
	local totalRouteString = ""
	for i, v in pairs(route) do
		totalRouteString = totalRouteString .. "[" .. v .. "]"
	end
	return totalRouteString
end

local verifyRouteToTable = function(route, routesTable)
	for _, existing_route in pairs(routesTable) do
		local found = true
		for i, subRoute in pairs(existing_route) do
			if subRoute ~= route[i] then
				found = false
				break
			end
		end
		if found == false then
			continue
		end

		for i, subRoute in pairs(route) do
			if subRoute ~= existing_route[i] then
				found = false
				break
			end
		end
		if found == false then
			continue
		end
		
		return true
	end
	return false
end



local NetworkingController = {}

function NetworkingController:FromRoute(...)
	local route = {...}
	if #route == 0 then
		error(`\n\nInvalid Route: Empty route`)
	end
	for i, v in pairs(route) do
		if typeof(v) ~= "string" then
			error(`\n\nInvalid Route: String expected, got {typeof(v)} [{route}]`)
		end
		route[i] = string.lower(v)
	end

	local totalRouteString = routeToString(route)
	if module_initialized == false then
		if clientRoutes[totalRouteString] == nil then
			local signal = NetworkSignal:new(Global_Remote, nil, totalRouteString)
			if route[1] == string.lower("!_BINDER_SPECIAL_ROUTE_!") then
				signal:SetCanCache(false)
			end
			
			clientRoutes[totalRouteString] = {
				Signal = signal,
				Route = route,
			}

			return signal
		else
			return clientRoutes[totalRouteString].Signal
		end
	else
		if routes[totalRouteString] == nil then
			error(`\n\nUnknown Server Route: {totalRouteString}. Typo?`)
		else
			return routes[totalRouteString].Signal
		end
	end
end

function NetworkingController:FromEncodedRoute(...)
	local encodedRoute = {...}
	if #encodedRoute == 0 then
		error(`\n\nInvalid Route: Empty route`)
	end
	
	local route = {}
	for i, v in pairs(encodedRoute) do
		route[i] = decoded_string_map[v]
	end
	
	local totalRouteString = routeToString(route)
	if routes[totalRouteString] == nil then
		error(`\n\nUnknown Server Route: {totalRouteString}. Typo?`)
	else
		return routes[totalRouteString].Signal
	end
end

function NetworkingController:Init()
	local verify = function()
		finishedReplication = (routes ~= nil) and (encoded_string_map ~= nil) and (decoded_string_map ~= nil) and (existing_routes ~= nil)
	end
	Global_Control.OnClientEvent:Connect(function(index, ...)
		local args = {...}
		if index == "Encoded" then
			encoded_string_map = args[1]
			verify()
		elseif index == "Decoded" then
			decoded_string_map = args[1]
			verify()
		elseif index == "StaticRoutes" then
			existing_routes = args[1]
			verify()
		end
	end)
	
	while finishedReplication == false do
		Import.RunService.Heartbeat:Wait()
	end
	
	for _, signalFolder in pairs(clientRoutes) do
		local route = signalFolder.Route
		local signal = signalFolder.Signal
		
		local totalRouteString = routeToString(route)
		local encodedRoute = {}
		for i, v in pairs(route) do
			local encodedString = encoded_string_map[v]
			if encodedString == nil then
				error(`\n\nUnknown Server Route: {totalRouteString}. Typo?`)
			end

			encodedRoute[i] = encodedString
		end
		
		local found = verifyRouteToTable(route, existing_routes)
		if found == false then
			error(`\n\nInvalid Route: {routeToString(route)}`)
		end
		
		signal:_SetEncodedRoute(encodedRoute)
		routes[totalRouteString] = {
			Signal = signal,
			Route = route,
			EncodedRoute = encodedRoute,
		}
	end
	
	for _, route in pairs(existing_routes) do
		local totalRouteString = routeToString(route)
		local routeInfo = routes[totalRouteString]
		if routeInfo ~= nil then
			continue
		end
		
		local encodedRoute = {}
		for i, v in pairs(route) do
			local encodedString = encoded_string_map[v]
			if encodedString == nil then
				error(`\n\nUnknown Server Route: {totalRouteString}. Typo?`)
			end

			encodedRoute[i] = encodedString
		end
		
		local signal = NetworkSignal:new(Global_Remote, encodedRoute, totalRouteString)
		if route[1] == string.lower("!_BINDER_SPECIAL_ROUTE_!") then
			signal:SetCanCache(false)
		end
		routes[totalRouteString] = {
			Signal = signal,
			Route = route,
			EncodedRoute = encodedRoute,
		}
	end
	
	module_initialized = true
end

function NetworkingController:Start()
	Global_Remote.OnClientEvent:Connect(function(encodedRoute, ...)
		local args = {...}

		local route = {}
		for i, v in pairs(encodedRoute) do
			if typeof(v) ~= "string" then
				return
			end
			route[i] = string.lower(v)

			local decodedString = decoded_string_map[v]
			if decodedString == nil then
				return
			end

			route[i] = decodedString
		end

		local totalRouteString = routeToString(route)
		local routeInfo = routes[totalRouteString]
		if routeInfo == nil then
			error(`\n\nInvalid Route: {totalRouteString}`)
		end
		routeInfo.Signal:_RunAllConnections(unpack(args))
	end)
end

return NetworkingController