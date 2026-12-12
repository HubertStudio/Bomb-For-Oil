--[[
	Main idea behind this module is to inject and change references.
	
	A LUA piece of code would be as follows:
	
	local Import = require(game.ReplicatedStorage.Shared.Import)
	local MyService = Import("MyService")
	
	
	It also contains useful references to make writing code faster
]]--

local RunService = game:GetService("RunService")

local targetContainer = nil
local secondaryContainer = game.ReplicatedStorage.Shared
if RunService:IsServer() then
	targetContainer = game.ServerScriptService.Services
else
	targetContainer = game.ReplicatedStorage.Shared.Controllers
end



local Import = {
	_Queue = {},

	AvatarEditorService = game:GetService("AvatarEditorService"),
	AdService = game:GetService("AdService"),
	AnalyticsService = game:GetService("AnalyticsService"),
	AssetService = game:GetService("AssetService"),
	BadgeService = game:GetService("BadgeService"),
	ChangeHistoryService = game:GetService("ChangeHistoryService"),
	Chat = game:GetService("Chat"),
	CollectionService = game:GetService("CollectionService"),
	ContentProvider = game:GetService("ContentProvider"),
	ContextActionService = game:GetService("ContextActionService"),
	CoreGui = game:GetService("CoreGui"),
	Debris = game:GetService("Debris"),
	FriendService = game:GetService("FriendService"),
	GamePassService = game:GetService("GamePassService"),
	GamepadService = game:GetService("GamepadService"),
	GroupService = game:GetService("GroupService"),
	HttpService = game:GetService("HttpService"),
	InsertService = game:GetService("InsertService"),
	Lighting = game:GetService("Lighting"),
	LocalizationService = game:GetService("LocalizationService"),
	LogService = game:GetService("LogService"),
	MarketplaceService = game:GetService("MarketplaceService"),
	PhysicsService = game:GetService("PhysicsService"),
	PolicyService = game:GetService("PolicyService"),
	Players = game:GetService("Players"),
	ReplicatedFirst = game:GetService("ReplicatedFirst"),
	ReplicatedStorage = game:GetService("ReplicatedStorage"),
	RunService = game:GetService("RunService"),
	ServerScriptService = game:GetService("ServerScriptService"),
	ServerStorage = game:GetService("ServerStorage"),
	SoundService = game:GetService("SoundService"),
	StarterGui = game:GetService("StarterGui"),
	StarterPlayer = game:GetService("StarterPlayer"),
	TextService = game:GetService("TextService"),
	TextChatService = game:GetService("TextChatService"),
	Teams = game:GetService("Teams"),
	TeleportService = game:GetService("TeleportService"),
	TweenService = game:GetService("TweenService"),
	UserInputService = game:GetService("UserInputService"),
	VRService = game:GetService("VRService"),
	GuiService = game:GetService("GuiService"),
	Workspace = game:GetService("Workspace"),
}

function Import:_ClearQueue()
	Import._Queue = {}
end

function Import:_GetQueue()
	return table.clone(Import._Queue)
end

function Import:GetSourceContainers()
	return {targetContainer, secondaryContainer}
end

setmetatable(Import, {
	__call = function(self, targetModule: string)
		if modules[targetModule] == nil then
			error(`\n\nUnknown module as [{targetModule}]. Typo?`)
		end
		
		Import._Queue[#Import._Queue + 1] = targetModule
		
		return require(modules[targetModule] :: ModuleScript<targetModule>)
	end,
	
	__index = function(self, targetModule: string)
		if modules[targetModule] == nil then
			error(`\n\nUnknown module as [{targetModule}]. Typo?`)
		end

		return require(modules[targetModule] :: ModuleScript)
	end,
})


return Import
