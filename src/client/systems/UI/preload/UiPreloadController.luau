--!nonstrict

--[=[
	Every picture the UI draws, fetched as the game starts, so none of it comes
	in piece by piece the first time it shows (the user, 11-11: "the player can
	see his ui loading when it first appears").

	Roblox fetches an image only once something draws it, and the UI is first
	drawn as the spawn intro gives it back (SpawnIntroController) -- until
	then every screen is shrunk to nothing, and nothing in it drawn. So every
	frame, button and icon used to come in a moment apart, just as the game
	began. The intro is the time to fetch them in, and this starts as the game
	does.

	  the kit         every image in UiAssets -- the HUD, the upgrade tree's
	                  skin, its info cards and stats, the messages -- by id
	  the screens     all that is in PlayerGui -- the HUD (GameHud, built here
	                  if nothing has asked for it yet), Satchel's hotbar, the
	                  upgrade tree -- and every screen added after, once it has
	                  been built in it
	  the templates   the UI kept in ReplicatedStorage to be copied in later:
	                  the gun's screens (Assets.Blaster.Ui), the tree's perk
	                  template (PerkTree.Visuals), the boards and labels put
	                  out in the world -- and those out there already
	  the backpack    each tool as it is handed out: its picture and the
	                  meshes and textures the hotbar's slots and the gun's ammo
	                  box show it in, in 3D (HotbarViewportController,
	                  GuiController)

	All in the background: nothing waits on it. Sounds are
	SoundPreloadController's. An image that will not load is named in the
	Output, once.
]=]

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameHud = shared("GameHud")
local UiAssets = shared("UiAssets")

local LocalPlayer = Players.LocalPlayer

-- A screen is built just after it is put in PlayerGui (UiBuild.screen parents
-- it first): fetched this many seconds after it arrives, with all in it
local SCREEN_SETTLE = 1

local UiPreloadController = {}

-- [content id] = true, once named for not loading
local warned = {}

-- How each one went: named in the Output, once, if it did not load
local function report(contentId: string, status: Enum.AssetFetchStatus)
	if status ~= Enum.AssetFetchStatus.Success and not warned[contentId] then
		warned[contentId] = true
		--warn(("UiPreloadController: %s did not load (%s)"):format(contentId, status.Name))
	end
end

-- Fetches `list` -- content ids, or instances with everything in them -- in
-- the background
local function fetch(list: { any })
	if #list == 0 then
		return
	end
	task.spawn(function()
		ContentProvider:PreloadAsync(list, report)
	end)
end

-- Every screen, board and label under `root`: the UI in it, without the
-- models and sounds round it
local function screensIn(root: Instance): { Instance }
	local found = {}
	for _, descendant in root:GetDescendants() do
		if descendant:IsA("LayerCollector") then
			table.insert(found, descendant)
		end
	end
	return found
end

-- Tools come into the backpack a frame's worth at a time: fetched together
local arriving = {}
local fetchQueued = false

local function fetchSoon(instance: Instance)
	table.insert(arriving, instance)
	if fetchQueued then
		return
	end
	fetchQueued = true
	task.defer(function()
		fetchQueued = false
		local batch = arriving
		arriving = {}
		fetch(batch)
	end)
end

-- A backpack's tools, those in it now and those that come
local function watchBackpack(backpack: Instance)
	for _, tool in backpack:GetChildren() do
		fetchSoon(tool)
	end
	backpack.ChildAdded:Connect(fetchSoon)
end

function UiPreloadController:onInit() end

function UiPreloadController:onStart()
	-- The kit's images, by id, straight away
	local ids = {}
	for _, info in UiAssets do
		if type(info) == "table" and type(info.Id) == "string" then
			table.insert(ids, info.Id)
		end
	end
	fetch(ids)

	task.spawn(function()
		-- The screens in PlayerGui, the HUD among them, and each added later
		GameHud.get()
		local playerGui = LocalPlayer:WaitForChild("PlayerGui")
		fetch({ playerGui })
		playerGui.ChildAdded:Connect(function(child)
			task.delay(SCREEN_SETTLE, function()
				if child.Parent then
					fetch({ child })
				end
			end)
		end)

		-- The UI kept to be copied in later, and that out in the world
		local templates = screensIn(ReplicatedStorage)
		local tree = ReplicatedStorage:FindFirstChild("PerkTree")
		local visuals = tree and tree:FindFirstChild("Visuals")
		if visuals then
			table.insert(templates, visuals)
		end
		fetch(templates)
		fetch(screensIn(workspace))
	end)

	-- A new backpack with every life
	local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
	if backpack then
		watchBackpack(backpack)
	end
	LocalPlayer.ChildAdded:Connect(function(child)
		if child:IsA("Backpack") then
			watchBackpack(child)
		end
	end)
end

return UiPreloadController
