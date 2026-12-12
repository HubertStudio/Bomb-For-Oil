--!strict
-- CounterEffect.lua
-- Constructs a rolling-digit counter on a Frame.
-- Text scales automatically with the frame's height.
--
-- Usage:
--   local CounterEffect = require(path.to.CounterEffect)
--   local counter = CounterEffect.new(someFrame)
--   counter:Update(12345)
--   counter:Destroy()

local TweenService = game:GetService("TweenService")

-- ─── Configuration ────────────────────────────────────────────────────────────

local CONFIG = {
	MaxDigits      = 10,                       -- maximum number of digit columns
	TweenTime      = 0.45,                     -- scroll animation duration (seconds)
	EasingStyle    = Enum.EasingStyle.Quart,
	EasingDir      = Enum.EasingDirection.Out,
	Font           = Enum.Font.GothamBold,
	TextColor      = Color3.new(1, 1, 1),
	DigitAspect    = 0.60,                     -- slot width : slot height ratio
	DigitGap       = 0.08,                     -- gap between slots, as a fraction of slot width
}

local TWEEN_INFO = TweenInfo.new(CONFIG.TweenTime, CONFIG.EasingStyle, CONFIG.EasingDir)

-- ─── Types ────────────────────────────────────────────────────────────────────

type Slot = {
	frame  : Frame,
	column : Frame,
	digit  : number,
	tween  : Tween?,
}

export type CounterEffect = typeof(setmetatable(
	{} :: {
		_frame     : Frame,
		_container : Frame,
		_slots     : { Slot },
		_value     : number,
	},
	{} :: { __index: {} }
	))

-- ─── Module ───────────────────────────────────────────────────────────────────

local CounterEffect = {}
CounterEffect.__index = CounterEffect

--- Constructs a new CounterEffect on the given Frame.
-- The frame should already be visible and sized before calling this.
-- @param frame Frame  The host frame. Text size scales with frame height.
function CounterEffect.new(frame: Frame): CounterEffect
	local self = setmetatable({} :: any, CounterEffect)
	self._frame     = frame
	self._container = nil :: any
	self._slots     = {}
	self._value     = 0
	self:_setup()
	return self
end

-- ─── Private ──────────────────────────────────────────────────────────────────

-- Builds the root container and pre-creates all digit slot objects.
function CounterEffect:_setup()
	local container = Instance.new("Frame")
	container.Name               = "CounterRoot"
	container.Size               = UDim2.fromScale(1, 1)
	container.Position           = UDim2.fromScale(0, 0)
	container.BackgroundTransparency = 1
	container.ClipsDescendants   = false
	container.Parent             = self._frame
	self._container              = container

	for i = 1, CONFIG.MaxDigits do
		self._slots[i] = self:_buildSlot()
	end

	-- Render after a brief deferral so AbsoluteSize is available.
	task.defer(function()
		if self._container and self._container.Parent then
			self:_render(self._value, false)
		end
	end)
end

--[[
    Builds a single digit slot.

    Internal layout:
      SlotFrame (ClipsDescendants = true)
        └── Column   (height = 10 × SlotFrame height)
              ├── Label "0"  at Y = 0.0  (each label = 1/10 of column)
              ├── Label "1"  at Y = 0.1
              ...
              └── Label "9"  at Y = 0.9

    Scrolling Column.Position.Y (in scale units relative to SlotFrame):
      Y = 0    → digit 0 visible
      Y = -1   → digit 1 visible
      Y = -d   → digit d visible

    Because Column height = 10 × SlotFrame height, one scale unit == one slot height,
    so -d in scale puts exactly digit d at the top of the clipping window.
]]
function CounterEffect:_buildSlot(): Slot
	local slotFrame = Instance.new("Frame")
	slotFrame.BackgroundTransparency = 1
	slotFrame.ClipsDescendants       = true
	slotFrame.Visible                = false
	slotFrame.Parent                 = self._container

	local column = Instance.new("Frame")
	column.Name               = "Column"
	column.BackgroundTransparency = 1
	column.Size               = UDim2.new(1, 0, 10, 0)
	column.Position           = UDim2.fromScale(0, 0)
	column.Parent             = slotFrame

	for d = 0, 9 do
		local lbl = Instance.new("TextLabel")
		lbl.Name             = "D" .. d
		lbl.BackgroundTransparency = 1
		lbl.Size             = UDim2.new(1, 0, 0.1, 0)      -- 1/10 of column = 1 slot height
		lbl.Position         = UDim2.new(0, 0, d * 0.1, 0)
		lbl.Text             = tostring(d)
		lbl.TextScaled       = true
		lbl.Font             = CONFIG.Font
		lbl.TextColor3       = CONFIG.TextColor
		lbl.TextXAlignment   = Enum.TextXAlignment.Center
		lbl.TextYAlignment   = Enum.TextYAlignment.Center
		lbl.Parent           = column
	end

	return { frame = slotFrame, column = column, digit = 0, tween = nil }
end

-- Scrolls a slot to display the given digit, optionally animating.
function CounterEffect:_scrollSlot(slot: Slot, digit: number, animate: boolean)
	-- Cancel any running tween on this slot first
	if slot.tween then
		slot.tween:Cancel()
		slot.tween = nil
	end

	-- Target column Y: -digit in scale units (see _buildSlot comment above)
	local target = UDim2.new(0, 0, -digit, 0)

	if animate then
		local tween = TweenService:Create(slot.column, TWEEN_INFO, { Position = target })
		tween.Completed:Once(function()
			slot.tween = nil
		end)
		slot.tween = tween
		tween:Play()
	else
		slot.column.Position = target
	end

	slot.digit = digit
end

--[[
    Positions, sizes, and updates every slot to match `value`.

    Slots are laid out centered inside the container.
    Only as many slots as needed are shown — no leading zeros
    (except when value == 0, which shows a single "0").

    Slot pixel dimensions are derived from the container's AbsoluteSize
    so that everything scales with the frame size automatically.
]]
function CounterEffect:_render(value: number, animate: boolean)
	local n   = math.max(0, math.floor(math.abs(value)))
	local str = tostring(n)
	local num = math.min(#str, CONFIG.MaxDigits)

	-- Pixel dimensions from the live AbsoluteSize of the container
	local abs  = self._container.AbsoluteSize
	local sH   = abs.Y                          -- slot height  = full container height
	local sW   = sH * CONFIG.DigitAspect        -- slot width   = height × aspect ratio
	local gap  = sW * CONFIG.DigitGap           -- gap between slots

	-- Total width of all visible slots; centered horizontally
	local totalW = num * sW + math.max(0, num - 1) * gap
	local startX = (abs.X - totalW) * 0.5

	for i = 1, CONFIG.MaxDigits do
		local slot   = self._slots[i]
		local active = i <= num

		if active then
			-- Map slot index to string character
			-- Slot 1 = most significant digit, slot `num` = least significant
			local charIdx = (#str - num) + i
			local digit   = tonumber(str:sub(charIdx, charIdx)) or 0

			-- Place and size the slot (pixel offsets inside the container)
			slot.frame.Position = UDim2.new(0, startX + (i - 1) * (sW + gap), 0, 0)
			slot.frame.Size     = UDim2.new(0, sW, 1, 0)
			slot.frame.Visible  = true

			self:_scrollSlot(slot, digit, animate)
		else
			-- Hide unused slots; cancel any tweens
			if slot.tween then
				slot.tween:Cancel()
				slot.tween = nil
			end
			slot.frame.Visible = false
		end
	end
end

-- ─── Public API ───────────────────────────────────────────────────────────────

--- Animates the counter to display a new integer value.
-- Digits roll upward when the value increases, downward when it decreases.
-- @param value number  The target value (rounded to the nearest integer).
function CounterEffect:Update(value: number)
	value = math.max(0, math.round(value))
	self._value = value
	self:_render(value, true)
end

--- Destroys all GUI instances owned by this counter effect.
-- Call this when the owning screen/component is removed.
function CounterEffect:Destroy()
	for _, slot in self._slots do
		if slot.tween then
			slot.tween:Cancel()
		end
	end
	if self._container then
		self._container:Destroy()
	end
	self._slots = {}
end

return CounterEffect