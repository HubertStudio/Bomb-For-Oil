-- Module: ObjectBinderController
-- Date: 2024-10-14
-- Author: DevCrut

local Import = shared("Import")

local NetworkingController = shared("NetworkingController")

local RequestBinderCountRemote = NetworkingController:FromRoute("Binders", "Request_Count")
local RequestBinderDataRemote = NetworkingController:FromRoute("Binders", "Request_Data")
local containers = Import:GetSourceContainers()

local IsTargetModule = function(str)
	local suffix = "Binder"

	local str_len = #str
	local suffix_len = #suffix

	if str_len >= suffix_len then
		return str:sub(-suffix_len) == suffix
	else
		return false
	end
end

local ALL_BINDERS = {}
for _, container in pairs(containers) do
	for _, binder in pairs(container:GetDescendants()) do
		if binder.ClassName == "ModuleScript" and binder.Name ~= "Binder" and IsTargetModule(binder.Name) then
			ALL_BINDERS[binder.Name] = Import(binder.Name)
		end
	end
end

local ObjectBinderController = {}

function ObjectBinderController:SetupNondeterministicBinders()
	for _, specificBinder in pairs(ALL_BINDERS) do
		local config = specificBinder:GetConfig()
		local tag = config.Tag

		local setup = function(instance: Instance)
			specificBinder:Bind(instance):Start("remotely")
		end

		local desetup = function(instance: Instance)
			specificBinder:Bind(instance):Stop()
		end

		if tag == nil or tag == "" then
			continue
		end

		Import.CollectionService:GetInstanceAddedSignal(tag):Connect(setup)
		Import.CollectionService:GetInstanceRemovedSignal(tag):Connect(desetup)

		local objTable = Import.CollectionService:GetTagged(tag)
		for _, obj in pairs(objTable) do
			setup(obj)
		end
	end
end

function ObjectBinderController:SetupRemoteBinders()
	local clientTag = nil
	RequestBinderCountRemote:Once(function(baseTag, count)
		clientTag = baseTag
		
		for i = 1, count do
			local currentTag = baseTag .. tostring(i)
			local requestInstanceData = function(instance: Instance)
				RequestBinderDataRemote:FireServer(i, instance)
			end
			
			local desetupRemoteBinder = function(instance: Instance)
				--specificBinder:Bind(instance):Stop()
			end

			Import.CollectionService:GetInstanceAddedSignal(currentTag):Connect(requestInstanceData)
			Import.CollectionService:GetInstanceRemovedSignal(currentTag):Connect(desetupRemoteBinder)

			local objTable = Import.CollectionService:GetTagged(currentTag)
			for _, obj in pairs(objTable) do
				requestInstanceData(obj)
			end
		end
	end)
	
	RequestBinderDataRemote:Connect(function(tagNumber: number, instance: Instance, binderName: string, network: {})
		if instance == nil or instance.Parent == nil then
			return
		end
		
		local currentTag = clientTag .. tostring(tagNumber)
		if Import.CollectionService:HasTag(instance, currentTag) == false then
			return
		end
		
		local specificBinder = ALL_BINDERS[binderName]
		if specificBinder == nil then
			return warn(`Unable to start Client Binder [{binderName}]. Missing or Typo?`)
		end
		
		specificBinder:Bind(instance):WithNetworkData(network):Start()
	end)
end

function ObjectBinderController:Init()
end

function ObjectBinderController:Start()
	ObjectBinderController:SetupNondeterministicBinders()
	ObjectBinderController:SetupRemoteBinders()
end

return ObjectBinderController