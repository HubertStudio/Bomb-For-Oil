--!nonstrict

--[=[
	The Tesla gun's video, shown in the Tesla panel's VideoFrame.

	It plays on a stage: a model in the workspace tagged TeslaVideo. The
	lobby's own is kept in ReplicatedStorage.Assets.TeslaVideo and put out in
	the workspace when the player joins -- on this client only, as everything
	in the video is -- and everything the video shows is fetched then too
	(TeslaVideo.preload).

	While the panel shows it (Show, from TeslaController), the stage plays the
	video (TeslaVideo) and it is filmed into the panel (TeslaVideoFeed); once
	the panel shuts (Hide) it stops, and the stage stands empty. Each time it
	opens, it starts from the top of a take.
]=]

local Players = shared("Players")
local ReplicatedStorage = shared("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")
local Observers = shared("Observers")
local TeslaVideo = shared("TeslaVideo")
local TeslaVideoFeed = shared("TeslaVideoFeed")

local TAG = "TeslaVideo"

-- The stage put out on joining: ReplicatedStorage.Assets.TeslaVideo -- the
-- model itself, or a folder holding it by this name
local STAGE_NAME = "TeslaVideo"

-- A stage with nothing playing on it is shown from this far off its middle,
-- at this field of view
local STILL_VIEW = Vector3.new(0, 20, 30)
local STILL_FIELD_OF_VIEW = 60

local TeslaVideoController = {
	-- Every stage out in the workspace
	_stages = {},
	-- The panel's frame the video is shown in, the stage it is of, the video
	-- playing on that stage and the feed showing it -- while it is shown
	_shownIn = nil,
	_shownStage = nil,
	_video = nil,
	_feed = nil,
}

-- The stage to show in the panel: the one nearest the player (there is
-- usually just the one)
function TeslaVideoController:_stageToShow(): Instance?
	local character = Players.LocalPlayer.Character
	local from = if character then character:GetPivot().Position else nil
	local best, bestDistance = nil, math.huge
	for stage in self._stages do
		local distance = if from then (stage:GetPivot().Position - from).Magnitude else 0
		if distance < bestDistance then
			best, bestDistance = stage, distance
		end
	end
	return best
end

-- The video and its feed stopped and taken away, if they are up
function TeslaVideoController:_stop()
	if self._feed then
		self._feed:Destroy()
		self._feed = nil
	end
	if self._video then
		self._video:Destroy()
		self._video = nil
	end
end

--[=[
	The video shown in `container` (the panel's VideoFrame) until Hide: the
	nearest stage's, from the top of a take.
]=]
function TeslaVideoController:Show(container: GuiObject)
	self:_stop()
	self._shownIn = container
	self._shownStage = self:_stageToShow()
	local stage = self._shownStage
	if not stage then
		warn(("[TeslaVideo] no model tagged %s in the workspace to show the video of"):format(TAG))
		return
	end

	-- Nil if the stage has nothing to play on (TeslaVideo has said why): the
	-- stage is shown as it stands
	local video = TeslaVideo.new(stage)
	self._video = video

	local function view(): (CFrame, number)
		if video and video.playing then
			return video:view()
		end
		local center = stage:GetPivot().Position
		return CFrame.lookAt(center + STILL_VIEW, center), STILL_FIELD_OF_VIEW
	end
	self._feed = TeslaVideoFeed.new(stage, video and video.folder, view, container)
end

-- The video no longer shown, and stopped
function TeslaVideoController:Hide()
	self._shownIn = nil
	self._shownStage = nil
	self:_stop()
end

-- The lobby's stage, from Assets, out in the workspace where it was built to
-- stand, tagged so it is found; nil if Assets has none
function TeslaVideoController:_putOutStage(): Instance?
	local assets = ReplicatedStorage:WaitForChild("Assets")
	local found = assets:WaitForChild(STAGE_NAME, 10)
	if found and not (found:IsA("Model") or found:IsA("BasePart")) then
		found = found:FindFirstChild(STAGE_NAME)
	end
	if not (found and (found:IsA("Model") or found:IsA("BasePart"))) then
		warn(("[TeslaVideo] no ReplicatedStorage.Assets.%s to put out for the video"):format(STAGE_NAME))
		return nil
	end

	local stage = found:Clone()
	stage.Name = STAGE_NAME
	CollectionService:AddTag(stage, TAG)
	stage.Parent = workspace
	return stage
end

function TeslaVideoController:onInit() end

function TeslaVideoController:onStart()
	-- On joining: the stage out, and everything the video shows fetched and
	-- loaded in the background (TeslaVideo.preload), so the first time the
	-- panel opens it plays smoothly
	task.spawn(function()
		local stage = self:_putOutStage()
		TeslaVideo.preload(stage)
	end)

	-- Stages in the world only, not a tagged template kept in storage
	Observers.observeTag(TAG, function(stage: Instance)
		self._stages[stage] = true
		return function()
			self._stages[stage] = nil
			if self._shownStage == stage then
				self:_stop()
				self._shownStage = nil
			end
		end
	end, { workspace })
end

return TeslaVideoController
