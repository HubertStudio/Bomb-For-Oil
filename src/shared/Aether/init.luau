local RunService: RunService = game:GetService("RunService")

type UsersConfig = {
	schema: any, -- schema object returned by Schema.define({})
	store: string?, -- ProfileStore key, defaults to "PlayerData"
}

type LaunchParams = {
	Modules: { Instance }?,
	Systems: { Instance }?,
	Strict: boolean?,
	AllowSharedOverride: boolean?,
	Users: UsersConfig?,
	Chrono: boolean?,
}

local Aether = { _VERSION = "2.0.0" }
local CycleMetatable = require(script.CycleMetatable)

local IS_STUDIO = RunService:IsStudio()
local IS_SERVER = RunService:IsServer()
local SystemKey: string = IS_SERVER and "service" or "controller"
local Phase: "Idle" | "Indexing" | "LoadingSystems" | "Init" | "Start" | "Running" = "Idle"

local Strict = false

-- FIX 1: plain table — weak values (`__mode = "v"`) allowed the GC to collect
-- ModuleScript userdata wrappers between `walk` and the Player/Chrono assert,
-- silently dropping entries even though the DataModel instance still exists.
local ModulesByName: { [string]: ModuleScript } = {}

local SystemModules: { ModuleScript } = {}
local Systems: { any } = {}

-- FIX 2: plain table — `__mode = "k"` (weak keys) offered no benefit here.
-- ModuleScript instances live in the DataModel and are never GC'd, so weak
-- references never actually expire. The misleading weak semantics are removed.
local ModulesLoading: { [ModuleScript]: boolean } = {}

local FakeByName: { [string]: any } = {}
local DependencyGraph: { [string]: { string } } = {}
local CurrentlyLoading: string? = nil

local SERVICES = {
	"ReplicatedStorage",
	"ServerScriptService",
	"ServerStorage",
	"StarterGui",
	"StarterPlayerScripts",
	"StarterPack",
	"Workspace",
	"Players",
	"RunService",
	"TweenService",
	"UserInputService",
	"HttpService",
	"SoundService",
	"CollectionService",
	"PathfindingService",
	"MarketplaceService",
	"TextService",
	"ContentProvider",
	"DataStoreService",
	"LogService",
}

local BuiltinModules: { [string]: any } = {}

local function countAncestors(instance: Instance): number
	local c = 0
	while instance.Parent do
		c += 1
		instance = instance.Parent
	end
	return c
end

local function failOrWarn(msg: string)
	if Strict then
		error(msg, 3)
	else
		warn(msg)
	end
end

local function sortedChildren(inst: Instance): { Instance }
	local children = inst:GetChildren()
	table.sort(children, function(a, b)
		return a.Name < b.Name
	end)
	return children
end

local function walk(root: Instance, onFound: (ModuleScript) -> ())
	local stack = { root }
	while #stack > 0 do
		local node = table.remove(stack)
		for _, child in sortedChildren(node) do
			if child:IsA("ModuleScript") then
				if child ~= script then
					onFound(child)
					stack[#stack + 1] = child
				end
			else
				stack[#stack + 1] = child
			end
		end
	end
end

local function pickPreferred(existing: ModuleScript?, incoming: ModuleScript): ModuleScript
	if not existing then
		return incoming
	end
	if countAncestors(incoming) < countAncestors(existing) then
		return incoming
	end
	return existing
end

local function addModule(ms: ModuleScript)
	-- FIX 4: guard against nil Parent before indexing its Name.
	-- In practice a ModuleScript always has a parent, but the guard prevents
	-- an obscure crash if the instance tree is mid-mutation during indexing.
	local isInit = ms.Name == "init" or ms.Name == "init.luau"
	local name = (isInit and ms.Parent) and ms.Parent.Name or ms.Name
	local existing = ModulesByName[name]
	ModulesByName[name] = pickPreferred(existing, ms)
end

local function fakeFor(name: string): any
	local f = FakeByName[name]
	if f then
		return f
	end
	local fake = { IsFakeModule = true, Name = name }
	setmetatable(fake, CycleMetatable)
	FakeByName[name] = fake
	return fake
end

-- FIX 3: save and restore CurrentModuleLoading around every require.
-- Without this, a chain A→safeRequire(B)→safeRequire(C) leaves
-- CurrentModuleLoading = nil after C returns, so any subsequent cycle
-- detection triggered while A is still loading would report "Unknown".
local function safeRequire(ms: ModuleScript): any?
	local prev = CycleMetatable.CurrentModuleLoading
	CycleMetatable.CurrentModuleLoading = ms.Name
	local ok, result = pcall(require, ms)
	CycleMetatable.CurrentModuleLoading = prev
	if ok then
		return result
	end
	failOrWarn(("Aether: failed to load '%s'\nError: %s"):format(ms:GetFullName(), tostring(result)))
	return nil
end

local function requireModule(ms: ModuleScript): any?
	if ModulesLoading[ms] then
		return fakeFor(ms.Name)
	end
	ModulesLoading[ms] = true
	local data = safeRequire(ms)
	ModulesLoading[ms] = nil
	return data
end

local function loadInternal(system: any, rootModule: ModuleScript)
	if typeof(system) ~= "table" then
		return
	end

	local dirs = system.DirectoriesToLoad
	if typeof(dirs) ~= "table" then
		return
	end

	local internal = system.Internal
	if typeof(internal) ~= "table" then
		internal = {}
		system.Internal = internal
	end

	local root: Instance = rootModule
	local folderAncestor = rootModule:FindFirstAncestorWhichIsA("Folder")
	if folderAncestor then
		root = folderAncestor
	end

	for _, dirKey in dirs do
		if typeof(dirKey) ~= "string" then
			continue
		end
		local dir = root:FindFirstChild(dirKey)
		if not dir or not dir:IsA("Folder") then
			warn(("Aether: internal directory '%s' not found for system '%s'"):format(dirKey, rootModule:GetFullName()))
			continue
		end

		walk(dir, function(child: ModuleScript)
			local ok, dataOrErr = pcall(require, child)
			if not ok then
				warn(
					("Aether: failed internal '%s' for system '%s'\nError: %s"):format(
						child:GetFullName(),
						rootModule:GetFullName(),
						tostring(dataOrErr)
					)
				)
				return
			end
			internal[child.Name] = dataOrErr
		end)
	end
end

local function systemSortKey(sys: any): (number, string)
	local p = 0
	local n = ""
	if typeof(sys) == "table" then
		local v = sys.Priority
		if typeof(v) == "number" then
			p = v
		end
		n = tostring(sys._Name or "")
	end
	return p, n
end

local SystemNameSet: { [string]: boolean } = {}

local function recordDependency(name: string)
	if not CurrentlyLoading then
		return
	end
	if not SystemNameSet[name] then
		return
	end
	if not DependencyGraph[CurrentlyLoading] then
		DependencyGraph[CurrentlyLoading] = {}
	end
	table.insert(DependencyGraph[CurrentlyLoading], name)
end

local function topoSort(systemMap: { [string]: any }): { string }
	local sorted = {}
	local visited: { [string]: "visiting" | "done" } = {}

	local function visit(name: string)
		if visited[name] == "done" then
			return
		end
		if visited[name] == "visiting" then
			error(("Aether: circular dependency detected at '%s'"):format(name), 2)
		end

		visited[name] = "visiting"
		for _, dep in DependencyGraph[name] or {} do
			visit(dep)
		end
		visited[name] = "done"
		table.insert(sorted, name)
	end

	for name in systemMap do
		visit(name)
	end

	return sorted
end

function Aether.__call(_: {}, spec: string | ModuleScript): any?
	if Phase == "Indexing" then
		local msg = "Aether: module requested during indexing; call after Launch completes."
		if IS_STUDIO then
			error(msg, 2)
		else
			warn(msg)
		end
	end

	if typeof(spec) == "string" then
		local builtin = BuiltinModules[spec]
		if builtin then
			return builtin
		end
	end

	if typeof(spec) == "Instance" then
		if not spec:IsA("ModuleScript") then
			return nil
		end
		return requireModule(spec :: ModuleScript)
	end

	local name = spec :: string

	if Phase == "LoadingSystems" then
		recordDependency(name)
	end

	local ms = ModulesByName[name]
	if not ms then
		warn(("Aether: module '%s' not found."):format(name))
		return fakeFor(name)
	end

	return requireModule(ms)
end

function Aether.Launch(params: LaunchParams)
	assert(typeof(params) == "table", ("Aether: Launch expected table, got %s"):format(typeof(params)))
	assert(Phase == "Idle", "Aether: Launch called while framework is already running")

	local allow = params.AllowSharedOverride == true
	local ok, current = pcall(getmetatable, shared)

	if ok and current and current ~= Aether then
		if current.__aether_framework == true then
			setmetatable(shared, Aether)
		elseif allow then
			setmetatable(shared, Aether)
		elseif IS_STUDIO then
			error("Aether: shared already has a metatable set by another system.", 2)
		else
			warn("Aether: shared already has a metatable set by another system; Aether will not override it.")
		end
	else
		setmetatable(shared, Aether)
	end

	Strict = params.Strict == true

	table.clear(ModulesByName)
	table.clear(SystemModules)
	table.clear(Systems)
	table.clear(FakeByName)
	table.clear(DependencyGraph)
	table.clear(SystemNameSet)
	table.clear(BuiltinModules)
	table.clear(ModulesLoading)
	CycleMetatable.Reset()

	for _, name in SERVICES do
		local sOk, service = pcall(game.GetService, game, name)
		if sOk then
			BuiltinModules[name] = service
		end
	end

	Phase = "Indexing"

	-- FIX 5: all post-Indexing logic runs inside a pcall so that any error
	-- (including the Net/Player assert below) resets Phase back to "Idle".
	-- Without this, a failed Launch permanently blocks re-launching because
	-- the Phase guard at the top would see a non-Idle phase forever.
	local launchOk, launchErr = pcall(function()
		for _, root in params.Modules or {} do
			if typeof(root) == "Instance" then
				walk(root, addModule)
			end
		end

		for _, root in params.Systems or {} do
			if typeof(root) == "Instance" then
				walk(root, function(ms: ModuleScript)
					if ms.Name:lower():find(SystemKey, 1, true) then
						SystemModules[#SystemModules + 1] = ms
					end
				end)
			end
		end

		table.sort(SystemModules, function(a, b)
			return a:GetFullName() < b:GetFullName()
		end)

		for _, ms in SystemModules do
			SystemNameSet[ms.Name] = true
		end

		-- Accept `Data` or the legacy `Users` key for the data-layer config.
		local dataConfig = params.Data or params.Users
		if dataConfig then
			local netMs = ModulesByName["Net"]
			-- explicit error (not assert) so the pcall wrapper above catches it
			-- and resets Phase before re-throwing
			if not netMs then
				error("Aether: Data config requires a 'Net' module in your Modules list", 2)
			end
			local net = safeRequire(netMs)
			if not net then
				error("Aether: failed to load Net module", 2)
			end

			-- Data routes to the server authority or client mirror by context.
			local DataModule = require(script.Data)
			if IS_SERVER then
				DataModule._setup(dataConfig, net)
				-- Net user-swap: inbound handlers receive the wrapped user.
				if typeof(net.setUserResolver) == "function" then
					net.setUserResolver(function(player)
						return DataModule:fromPlayer(player)
					end)
				end
			else
				DataModule._setup(net)
			end
			BuiltinModules["Data"] = DataModule
		end

		if params.Chrono ~= false then
			local netMs = ModulesByName["Net"]
			if netMs then
				local net = safeRequire(netMs)
				if net then
					local ChronoModule = require(script.Chrono)
					if IS_SERVER then
						ChronoModule._setup(net, BuiltinModules["Data"])
					else
						ChronoModule._setup(net)
					end
					BuiltinModules["Chrono"] = ChronoModule
				end
			else
				warn("Aether: Chrono requires a 'Net' module in your Modules list")
			end
		end

		-- Server-only DataStore safety layer (budget-managed access + GDPR erasure).
		if IS_SERVER then
			BuiltinModules["Stores"] = require(script.Stores)

			-- Inbound protection: install the default 30 Hz per-player rate limit
			-- globally, and expose Guards for per-namespace tightening.
			local GuardsModule = require(script.Guards)
			BuiltinModules["Guards"] = GuardsModule
			local netMs = ModulesByName["Net"]
			if netMs then
				local net = safeRequire(netMs)
				if net and typeof(net.Use) == "function" then
					net:Use(GuardsModule.rateLimit({ hz = 30 }))
				end
			end
		end

		-- Monetization layer (depends on Data + Net). Enabled whenever Data is.
		if dataConfig then
			local netMs = ModulesByName["Net"]
			local net = netMs and safeRequire(netMs)
			if net then
				-- Live-ops config control plane (remote config, flags, A/B).
				local ConfigModule = require(script.Config)
				if IS_SERVER then
					ConfigModule._setup(net, BuiltinModules["Data"], BuiltinModules["Stores"])
				else
					ConfigModule._setup(net)
				end
				BuiltinModules["Config"] = ConfigModule

				-- Moderation + compensation (announcements observable on the client).
				local OpsModule = require(script.Ops)
				if IS_SERVER then
					OpsModule._setup(net, BuiltinModules["Data"], BuiltinModules["Stores"])
				else
					OpsModule._setup(net)
				end
				BuiltinModules["Ops"] = OpsModule

				-- Telemetry pipeline (server-only).
				if IS_SERVER then
					local AnalyticsModule = require(script.Analytics)
					AnalyticsModule._setup(ConfigModule, nil)
					BuiltinModules["Analytics"] = AnalyticsModule
				end

				local StoreModule = require(script.Store)
				if IS_SERVER then
					StoreModule._setup(net, BuiltinModules["Data"], BuiltinModules["Chrono"])
				else
					StoreModule._setup(net)
				end
				BuiltinModules["Store"] = StoreModule

				-- Merchandising layer (depends on Store).
				local ShopModule = require(script.Shop)
				if IS_SERVER then
					ShopModule._setup(net, BuiltinModules["Data"], BuiltinModules["Chrono"], StoreModule)
				else
					ShopModule._setup(net, BuiltinModules["Chrono"])
				end
				BuiltinModules["Shop"] = ShopModule

				-- Feature modules (thin, sit on the spine).
				local LeaderboardsModule = require(script.Leaderboards)
				if IS_SERVER then
					LeaderboardsModule._setup(net, BuiltinModules["Data"], BuiltinModules["Stores"])
				else
					LeaderboardsModule._setup(net)
				end
				BuiltinModules["Leaderboards"] = LeaderboardsModule

				if IS_SERVER then
					local QuestsModule = require(script.Quests)
					QuestsModule._setup(BuiltinModules["Data"], BuiltinModules["Chrono"])
					BuiltinModules["Quests"] = QuestsModule

					local DailyModule = require(script.DailyRewards)
					DailyModule._setup(BuiltinModules["Chrono"])
					BuiltinModules["DailyRewards"] = DailyModule
				end
			end
		end

		-- Client boot orchestrator (waits for data + assets; drives a load screen).
		if not IS_SERVER then
			local LoaderModule = require(script.Loader)
			LoaderModule._setup(BuiltinModules["Data"])
			BuiltinModules["Loader"] = LoaderModule

			-- Device-agnostic action input.
			local InputModule = require(script.Input)
			InputModule._setup()
			BuiltinModules["Input"] = InputModule
		end

		Phase = "LoadingSystems"

		local SystemsByName: { [string]: any } = {}

		for _, ms in SystemModules do
			CurrentlyLoading = ms.Name
			local sys = safeRequire(ms)
			CurrentlyLoading = nil

			if sys then
				if typeof(sys) == "table" then
					sys._Name = sys.Name or ms.Name
					sys._Module = ms
					loadInternal(sys, ms)
				end
				Systems[#Systems + 1] = sys
				SystemsByName[ms.Name] = sys
			end
		end

		local sortOk, sortResult = pcall(topoSort, SystemsByName)
		if sortOk then
			local ordered = {}
			local inOrdered: { [string]: boolean } = {}
			for _, name in sortResult do
				if SystemsByName[name] then
					table.insert(ordered, SystemsByName[name])
					inOrdered[name] = true
				end
			end
			for _, sys in Systems do
				if not inOrdered[sys._Name] then
					table.insert(ordered, sys)
				end
			end
			Systems = ordered
		else
			warn(("Aether: %s — falling back to priority sort"):format(tostring(sortResult)))
			table.sort(Systems, function(a, b)
				local ap, an = systemSortKey(a)
				local bp, bn = systemSortKey(b)
				if ap ~= bp then
					return ap < bp
				end
				return an < bn
			end)
		end

		Phase = "Init"

		for _, sys in Systems do
			if typeof(sys) == "table" and typeof(sys.onInit) == "function" then
				local thread = task.spawn(function()
					local initOk, err = pcall(sys.onInit, sys)
					if not initOk then
						warn(("Aether: onInit failed in '%s'\nError: %s"):format(tostring(sys._Name), tostring(err)))
					end
				end)
				if coroutine.status(thread) ~= "dead" then
					warn(
						("Aether: onInit in '%s' yielded — this may stall initialization"):format(tostring(sys._Name))
					)
				end
			end
		end

		Phase = "Start"

		for _, sys in Systems do
			if typeof(sys) == "table" and typeof(sys.onStart) == "function" then
				task.spawn(function()
					local startOk, err = pcall(sys.onStart, sys)
					if not startOk then
						warn(("Aether: onStart failed in '%s'\nError: %s"):format(tostring(sys._Name), tostring(err)))
					end
				end)
			end
		end

		-- onUserReady/onUserLeaving only apply on the server authority (the client
		-- Data mirror has no such hooks), so gate on IS_SERVER.
		local DataModule = BuiltinModules["Data"]
		if IS_SERVER and DataModule then
			for _, sys in Systems do
				if typeof(sys) == "table" then
					if typeof(sys.onUserReady) == "function" then
						local fn = sys.onUserReady
						DataModule:onReady(function(player)
							local pOk, err = pcall(fn, sys, player)
							if not pOk then
								warn(
									("Aether: onUserReady failed in '%s'\nError: %s"):format(
										tostring(sys._Name),
										tostring(err)
									)
								)
							end
						end)
					end
					if typeof(sys.onUserLeaving) == "function" then
						local fn = sys.onUserLeaving
						DataModule:onLeaving(function(player)
							local pOk, err = pcall(fn, sys, player)
							if not pOk then
								warn(
									("Aether: onUserLeaving failed in '%s'\nError: %s"):format(
										tostring(sys._Name),
										tostring(err)
									)
								)
							end
						end)
					end
				end
			end
		end

		Phase = "Running"
	end)

	if not launchOk then
		Phase = "Idle"
		error(launchErr, 2)
	end
end

--[=[
	Whether Launch has finished: every system loaded and started. For code
	outside the systems that uses the framework (shared) and may run before it
	is up -- a gun's own script, run as the gun reaches a slow phone's Backpack
	before the game's client has started (the cutscene's gun's Blaster script).
]=]
function Aether.IsRunning(): boolean
	return Phase == "Running"
end

Aether.__aether_framework = true
setmetatable(Aether, Aether)

return Aether
