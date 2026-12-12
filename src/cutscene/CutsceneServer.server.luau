--[[
	CutsceneServer

	Reads the Moon Animator 2 save delivered by the agency (ServerStorage.MoonAnimator2Saves)
	and serves it to clients in a compact form. Clients play it locally (camera, rigs,
	properties, markers) with ReplicatedStorage.CutscenePlayer.

	Attributes on this script:
		SaveName       (string)  Moon Animator save to play. Default "Cutscene_Full_S1+S2_"
		AutoPlayOnJoin (boolean) Play the cutscene once for every player when they first spawn.

	From other server scripts:
		ServerScriptService.CutsceneServer.PlayCutscene:Fire(player)  -- one player
		ServerScriptService.CutsceneServer.PlayCutscene:Fire()        -- everyone
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local HttpService = game:GetService("HttpService")

local DEFAULT_SAVE = "Cutscene_Full_S1+S2_"
if script:GetAttribute("SaveName") == nil then
	script:SetAttribute("SaveName", DEFAULT_SAVE)
end
if script:GetAttribute("AutoPlayOnJoin") == nil then
	script:SetAttribute("AutoPlayOnJoin", true)
end

------------------------------------------------------------------------
-- Remotes
------------------------------------------------------------------------
local remotes = ReplicatedStorage:FindFirstChild("CutsceneRemotes")
if not remotes then
	remotes = Instance.new("Folder")
	remotes.Name = "CutsceneRemotes"
	remotes.Parent = ReplicatedStorage
end

local function getRemote(className: string, name: string)
	local r = remotes:FindFirstChild(name)
	if not r then
		r = Instance.new(className)
		r.Name = name
		r.Parent = remotes
	end
	return r
end

local GetData = getRemote("RemoteFunction", "GetData") :: RemoteFunction
local PlayRemote = getRemote("RemoteEvent", "Play") :: RemoteEvent
local FinishedRemote = getRemote("RemoteEvent", "Finished") :: RemoteEvent

local PlayCutscene = script:FindFirstChild("PlayCutscene") or Instance.new("BindableEvent")
PlayCutscene.Name = "PlayCutscene"
PlayCutscene.Parent = script

------------------------------------------------------------------------
-- Moon Animator 2 save reader
------------------------------------------------------------------------
-- A property / joint track is a folder of key groups. Each group folder is named
-- after its start frame and holds `Values` (children named by frame offset) and
-- optionally `Eases` (same offsets, with a `Type` / `Direction` StringValue).
local function readTrack(trackFolder: Instance)
	local keys = {}
	for _, group in trackFolder:GetChildren() do
		local start = tonumber(group.Name)
		local values = group:FindFirstChild("Values")
		if start and values then
			local eases = group:FindFirstChild("Eases")
			for _, v in values:GetChildren() do
				local offset = tonumber(v.Name)
				if offset and v:IsA("ValueBase") then
					local ease = "Linear"
					local easeFolder = eases and eases:FindFirstChild(v.Name)
					if easeFolder then
						local t = easeFolder:FindFirstChild("Type")
						local d = easeFolder:FindFirstChild("Direction")
						if t then
							ease = tostring((t :: any).Value)
							if d then
								ease ..= "/" .. tostring((d :: any).Value)
							end
						end
					end
					table.insert(keys, { start + offset, (v :: any).Value, ease })
				end
			end
		end
	end
	table.sort(keys, function(a, b)
		return a[1] < b[1]
	end)

	local frames, vals, eases = {}, {}, {}
	for _, k in keys do
		if #frames > 0 and frames[#frames] == k[1] then
			-- duplicate frame: last one wins
			vals[#vals] = k[2]
			eases[#eases] = k[3]
		else
			table.insert(frames, k[1])
			table.insert(vals, k[2])
			table.insert(eases, k[3])
		end
	end
	return { frames = frames, values = vals, eases = eases }
end

local function resolveServer(names: { string }): Instance?
	local cur: Instance? = game
	for i = 2, #names do
		if not cur then
			return nil
		end
		cur = cur:FindFirstChild(names[i])
	end
	return cur
end

-- Make sure animated models are always streamed to clients.
local function makePersistent(names: { string })
	if names[2] ~= "Workspace" then
		return
	end
	local inst = resolveServer(names)
	if not inst then
		return
	end
	local model: Instance? = if inst:IsA("Model") then inst else inst:FindFirstAncestorWhichIsA("Model")
	while model and model.Parent and model.Parent:IsA("Model") do
		model = model.Parent
	end
	if model and model:IsA("Model") then
		model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	end
end

local function buildData(saveName: string)
	local saves = ServerStorage:FindFirstChild("MoonAnimator2Saves")
	local save = saves and saves:FindFirstChild(saveName)
	assert(save and save:IsA("StringValue"), "[Cutscene] Moon Animator save not found: " .. saveName)

	local header = HttpService:JSONDecode(save.Value)
	local info = header.Information or {}
	local data = {
		name = saveName,
		fps = info.FPS or 60,
		length = info.Length or 0,
		items = {},
		markers = {},
	}

	for _, itemFolder in save:GetChildren() do
		local index = tonumber(itemFolder.Name)
		local itemInfo = index and header.Items[index]
		if itemInfo then
			local item = {
				kind = itemInfo.Path.ItemType,
				path = itemInfo.Path.InstanceNames,
				props = {},
				joints = {},
			}
			for _, child in itemFolder:GetChildren() do
				if child.Name == "Rig" then
					for _, joint in child:GetChildren() do
						local hier = joint:FindFirstChild("_hier")
						local keyframes = joint:FindFirstChild("_keyframes")
						if hier and keyframes then
							table.insert(item.joints, { hier = (hier :: StringValue).Value, track = readTrack(keyframes) })
						end
					end
				elseif child.Name == "MarkerTrack" then
					for _, marker in child:GetChildren() do
						local frame = tonumber(marker.Name)
						local code = marker:FindFirstChild("codeBegin")
						if frame and code then
							table.insert(data.markers, { frame = frame, code = (code :: StringValue).Value })
						end
					end
				else
					local track = readTrack(child)
					if #track.frames > 0 then
						table.insert(item.props, { name = child.Name, track = track })
					end
				end
			end
			table.insert(data.items, item)
			makePersistent(item.path)
		end
	end
	table.sort(data.markers, function(a, b)
		return a.frame < b.frame
	end)
	return data
end

local ok, cutsceneData = pcall(buildData, script:GetAttribute("SaveName"))
if not ok then
	warn(cutsceneData)
	cutsceneData = nil
else
	print(string.format("[Cutscene] Loaded '%s': %d items, %d frames @ %d fps",
		cutsceneData.name, #cutsceneData.items, cutsceneData.length, cutsceneData.fps))
end

GetData.OnServerInvoke = function()
	return cutsceneData
end

------------------------------------------------------------------------
-- Triggers
------------------------------------------------------------------------
local function playFor(player: Player)
	if cutsceneData then
		PlayRemote:FireClient(player)
	end
end

PlayCutscene.Event:Connect(function(player: Player?)
	if player then
		playFor(player)
	else
		for _, p in Players:GetPlayers() do
			playFor(p)
		end
	end
end)

local function onPlayerAdded(player: Player)
	if not script:GetAttribute("AutoPlayOnJoin") then
		return
	end
	local character = player.Character or player.CharacterAdded:Wait()
	character:WaitForChild("HumanoidRootPart", 10)
	playFor(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, p in Players:GetPlayers() do
	task.spawn(onPlayerAdded, p)
end

FinishedRemote.OnServerEvent:Connect(function(player: Player)
	player:SetAttribute("CutsceneWatched", true)
end)
