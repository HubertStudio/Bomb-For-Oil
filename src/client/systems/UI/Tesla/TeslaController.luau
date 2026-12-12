--!nonstrict

--[=[
	The Tesla gun's stand, opening our Tesla screen (ReplicatedStorage.UI.Screens.Tesla, built by
	tools/make-tesla-screen.luau) in place of the old Hud.Tesla panel. The user asked for "a proper screen for
	this with a cool buy button" and for the stand to open it with a proximity prompt ("tesla gun thing must be
	proximity prompt"), so walking up no longer opens it by itself.

	Each stand (a model tagged TeslaStand) gets a prompt on its PrimaryPart, "View / Tesla Gun", drawn in our style
	by PromptController; pressing it opens the screen. In the screen:
	  Buy      the Game Pass prompt (TeslaGunConfig.GamePassId) through the game's Store; its price is asked of
	           MarketplaceService; once the player's saved TeslaGun is true it reads OWNED
	  Preview  the live demo filmed into its VideoFrame (TeslaVideoController) when the place has the demo's stage
	           (a model tagged TeslaVideo in the workspace); otherwise the stand's own gun, turning slowly in its
	           Stage. Either starts when the screen opens and stops when it closes.
]=]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local MarketplaceService = game:GetService("MarketplaceService")
local RunService = game:GetService("RunService")

local Players = shared("Players")
local Observers = shared("Observers")
local Store = shared("Store")
local Me = shared("Data")
local TeslaGunConfig = shared("TeslaGunConfig")
local TeslaVideoController = shared("TeslaVideoController")

local STAND_TAG = "TeslaStand"
local VIDEO_TAG = "TeslaVideo"
local SCREEN = "Tesla"

-- The prompt: its words and reach (the shops' 15 studs is a lot for one podium)
local ACTION, OBJECT, REACH = "View", "Tesla Gun", 12
-- The gun in the preview: a turn every TURN seconds, seen from this far (times its size) and this high
local TURN = 9
local DISTANCE, RISE, FIELD_OF_VIEW = 1.25, 0.18, 40

local TeslaController = {
	_stands = {},
	_preview = nil, -- what's running in the preview while the screen is open
}

-- The stand nearest the player
function TeslaController:_nearestStand(): Instance?
	local character = Players.LocalPlayer.Character
	local from = character and character:GetPivot().Position
	local best, bestDistance = nil, math.huge
	for stand in self._stands do
		local distance = if from then (stand:GetPivot().Position - from).Magnitude else 0
		if distance < bestDistance then
			best, bestDistance = stand, distance
		end
	end
	return best
end

-- The preview running: the demo if the place has its stage, else the stand's gun turning in the Stage
function TeslaController:_startPreview(Tesla)
	self:_stopPreview(Tesla)
	local preview = Tesla.Preview
	if not preview then
		return
	end
	local inside = preview:FindFirstChild("Inside")
	local item = preview:FindFirstChild("Item")
	local video = preview:FindFirstChild("VideoFrame", true)
	local stage = preview:FindFirstChild("Stage", true)

	local hasStage = false
	for _, model in CollectionService:GetTagged(VIDEO_TAG) do
		if model:IsDescendantOf(workspace) then
			hasStage = true
		end
	end
	if hasStage and video then
		video.Visible = true
		if item then
			item.Visible = false
		end
		TeslaVideoController:Show(video)
		self._preview = { video = video }
		return
	end

	local stand = self:_nearestStand()
	local gun = stand and stand:FindFirstChild("TeslaGun")
	if not (gun and stage) then
		return -- the picture stays
	end
	local copy = gun:Clone()
	for _, d in copy:GetDescendants() do
		if d:IsA("LuaSourceContainer") or d:IsA("ProximityPrompt") then
			d:Destroy()
		end
	end
	local cframe, size = copy:GetBoundingBox()
	copy:PivotTo(cframe:Inverse() * copy:GetPivot()) -- its middle at the origin, square to it
	copy.Parent = stage
	local camera = Instance.new("Camera")
	camera.FieldOfView = FIELD_OF_VIEW
	camera.Parent = stage
	stage.CurrentCamera = camera
	local reach = math.max(size.X, size.Y, size.Z)
	local distance = reach * DISTANCE / math.tan(math.rad(FIELD_OF_VIEW / 2)) * 0.5
	local started = os.clock()
	local home = copy:GetPivot()
	local spin = RunService.RenderStepped:Connect(function()
		local turn = ((os.clock() - started) / TURN % 1) * math.pi * 2
		copy:PivotTo(CFrame.Angles(0, turn, 0) * home)
	end)
	camera.CFrame = CFrame.lookAt(Vector3.new(0, distance * RISE, distance), Vector3.zero)
	stage.Visible = true
	if item then
		item.Visible = false
	end
	self._preview = { stage = stage, copy = copy, camera = camera, spin = spin }
end

function TeslaController:_stopPreview(Tesla)
	local running = self._preview
	self._preview = nil
	if not running then
		return
	end
	if running.video then
		TeslaVideoController:Hide()
		running.video.Visible = false
	end
	if running.spin then
		running.spin:Disconnect()
		running.copy:Destroy()
		running.camera:Destroy()
		running.stage.Visible = false
	end
	local item = Tesla.Preview and Tesla.Preview:FindFirstChild("Item")
	if item then
		item.Visible = true
	end
end

function TeslaController:onInit() end

function TeslaController:onStart()
	local UI = ReplicatedStorage:WaitForChild("UI")
	local manager = require(UI:WaitForChild("App")).await()
	local Tesla = require(UI:WaitForChild("Screens"):WaitForChild(SCREEN))
	local passId = TeslaGunConfig.GamePassId

	Tesla.onBuy(function()
		if passId then
			Store:promptGamepass(passId)
		else
			warn("[Tesla] TeslaGunConfig.GamePassId is not set: no Game Pass to prompt")
		end
	end)
	Me:observe("TeslaGun", function(owned)
		Tesla.setOwned(owned == true)
	end)
	if passId then
		task.spawn(function()
			local ok, info = pcall(function()
				return MarketplaceService:GetProductInfo(passId, Enum.InfoType.GamePass)
			end)
			if ok and info and info.PriceInRobux then
				Tesla.setPrice(info.PriceInRobux)
			end
		end)
	end

	manager:Watch(SCREEN, function(open)
		if open then
			self:_startPreview(Tesla)
		else
			self:_stopPreview(Tesla)
		end
	end)

	-- Stands in the world only, not a tagged template kept in storage
	Observers.observeTag(STAND_TAG, function(stand)
		local anchor = if stand:IsA("Model") then stand.PrimaryPart else stand:FindFirstChildWhichIsA("BasePart", true)
		if not anchor then
			return nil
		end
		self._stands[stand] = true
		local prompt = Instance.new("ProximityPrompt")
		prompt.Name = "TeslaPrompt"
		prompt.ActionText = ACTION
		prompt.ObjectText = OBJECT
		prompt.MaxActivationDistance = REACH
		prompt.RequiresLineOfSight = false
		prompt.Parent = anchor
		local triggered = prompt.Triggered:Connect(function()
			manager:Show(SCREEN)
		end)
		return function()
			self._stands[stand] = nil
			triggered:Disconnect()
			prompt:Destroy()
		end
	end, { workspace })
end

return TeslaController
