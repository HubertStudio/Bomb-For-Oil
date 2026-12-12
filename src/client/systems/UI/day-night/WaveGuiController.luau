--!nonstrict

--[=[
	The wave on the map's wave sign (the user, 12-03: "i have a model tagged
	WaveGui, want to put there the current wave in TextLabel"): every model
	tagged WaveGui has its OilMineGUI's SurfaceGui's TextLabel say "WAVE 3".

	The same wave the HUD's day/night bar gives (DayNightController): by night
	the wave on the field -- or, waiting between two, the one coming -- and by
	day the wave the next night starts with (NextWave, which is the lost one
	again after a Rebuild). Before the first night, WAVE 1.

	Written when the server's wave attributes change, never per frame. The map
	streams (StreamingEnabled), so a model's parts can come after the model:
	its label is looked for again as they arrive.
]=]

local Observers = shared("Observers")

local TAG = "WaveGui"
-- Where the words go in the model (the user's: wavegui > OilMineGUI >
-- SurfaceGui > TextLabel)
local BOARD_NAME = "OilMineGUI"
local LABEL_NAME = "TextLabel"

local TEXT = "WAVE %d"

-- The attributes the number is worked out from (NPCService, GameplayService)
local WATCHED = { "Wave", "NextWave", "WaveState", "DayNight" }

local WaveGuiController = {
	-- [model] = its label, once found
	_labels = {},
}

-- The wave to show, as the HUD's bar has it
local function waveNumber(): number
	local wave = tonumber(workspace:GetAttribute("Wave")) or 0
	if workspace:GetAttribute("DayNight") == "Night" then
		if workspace:GetAttribute("WaveState") == "Waiting" then
			return wave + 1
		end
		return math.max(wave, 1)
	end
	return tonumber(workspace:GetAttribute("NextWave")) or math.max(wave, 1)
end

-- The model's label, or nil while it has not streamed in. Looked for in
-- every SurfaceGui on the board, not only the first: the board has a second
-- one, "ignore", the backdrop's, and a client can get that one first -- the
-- label was then never found and the sign kept the "WAVE 67" it was made
-- with (the user, 12-09: "why wavegui is not showing me the current wave im
-- in, it shows me this always")
local function labelOf(model: Instance): TextLabel?
	local board = model:FindFirstChild(BOARD_NAME)
	if not board then
		return nil
	end
	for _, surface in board:GetChildren() do
		if surface:IsA("SurfaceGui") then
			local label = surface:FindFirstChild(LABEL_NAME)
			if label and label:IsA("TextLabel") then
				return label
			end
		end
	end
	return nil
end

function WaveGuiController:_write(label: TextLabel)
	local text = TEXT:format(waveNumber())
	if label.Text ~= text then
		label.Text = text
	end
end

function WaveGuiController:_refresh()
	for _, label in self._labels do
		if label.Parent then
			self:_write(label)
		end
	end
end

function WaveGuiController:onInit() end

function WaveGuiController:onStart()
	Observers.observeTag(TAG, function(model: Instance)
		local function find()
			local label = labelOf(model)
			if label and self._labels[model] ~= label then
				self._labels[model] = label
				self:_write(label)
			end
		end

		local added = model.DescendantAdded:Connect(function(descendant)
			if descendant:IsA("TextLabel") or descendant:IsA("SurfaceGui") or descendant:IsA("BasePart") then
				find()
			end
		end)
		find()

		return function()
			added:Disconnect()
			self._labels[model] = nil
		end
	end, { workspace })

	for _, attribute in WATCHED do
		workspace:GetAttributeChangedSignal(attribute):Connect(function()
			self:_refresh()
		end)
	end
end

return WaveGuiController
