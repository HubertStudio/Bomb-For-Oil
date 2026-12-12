--!nonstrict

--[=[
	Behaviour shared by the screens, the lobby's (src/ui/Components/Kit.luau):
	what their switches, bars and decorations do at runtime.

	  UiKit.animate(root)          start every decorative loop under `root`, found by name:
	                                 Rays      turn slowly          BackRays  turn slowly the other way
	                                 Sparkle   twinkle              Shine     a band of light sweeps across
	                                                                          (a Frame, or a button's glint)
	  UiKit.bindToggle(switch, onClick)   a sliding ON/OFF switch; returns show(on, instant)
	  UiKit.bindBar(bar)           a rounded progress bar; returns set(ratio, instant, seconds).
	                               A bar with a Trail leaves a pale bar behind that follows a drop
	                               a moment later (health). `seconds` fills it linearly over that
	                               long instead (a wait of known length).
]=]

local TweenService = game:GetService("TweenService")

local UiDraw = require(script.Parent.UiDraw)
local UiArt = require(script.Parent.UiArt)
local UiSound = require(script.Parent.UiSound)

local UiKit = {}

local C = UiDraw.Colors

local SPIN = TweenInfo.new(40, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1)
local SPIN_BACK = TweenInfo.new(60, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1)
local SWEEP = TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut, -1, false, 2.4) -- art boxes
local GLINT = TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut, -1, false, 2.6) -- buttons
local SLIDE = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local FILL = TweenInfo.new(0.35, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
local TRAIL = TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, 0.35)

-- The switch's knob centre, as a share of the switch's width (22 of its 92
-- design pixels), off and on; and the ON/OFF word's left edge
local KNOB_OFF, KNOB_ON = 22 / 92, 1 - 22 / 92
local WORD_ON, WORD_OFF = 6 / 92, 40 / 92

-- The same pseudo-random numbers on every run, so sparkles twinkle out of step but predictably
local function random(seed: number): number
	local x = math.sin(seed * 12.9898) * 43758.5453
	return x - math.floor(x)
end

function UiKit.animate(root: Instance)
	local sparkles = 0
	local function start(d: Instance)
		if d.Name == "Rays" and d:IsA("ImageLabel") then
			d.Rotation = 0
			TweenService:Create(d, SPIN, { Rotation = 360 }):Play()
		elseif d.Name == "BackRays" and d:IsA("ImageLabel") then
			TweenService:Create(d, SPIN_BACK, { Rotation = d.Rotation - 360 }):Play()
		elseif d.Name == "Sparkle" and d:IsA("ImageLabel") then
			sparkles += 1
			local twinkle = TweenInfo.new(
				0.9 + random(sparkles) * 0.8,
				Enum.EasingStyle.Sine,
				Enum.EasingDirection.InOut,
				-1,
				true,
				random(sparkles + 50) * 1.5
			)
			TweenService:Create(d, twinkle, { ImageTransparency = 1, Rotation = 45 }):Play()
		elseif d.Name == "Shine" and d:FindFirstChildOfClass("UIGradient") then
			local gradient = d:FindFirstChildOfClass("UIGradient") :: UIGradient
			gradient.Offset = Vector2.new(-1, 0)
			TweenService:Create(gradient, if d:IsA("ImageLabel") then GLINT else SWEEP, { Offset = Vector2.new(1, 0) }):Play()
		end
	end
	start(root)
	for _, d in root:GetDescendants() do
		start(d)
	end
end

function UiKit.bindToggle(switch: GuiButton, onClick: () -> ())
	local knob = switch:FindFirstChild("Knob") :: GuiObject
	local state = switch:FindFirstChild("State") :: GuiObject
	switch.Activated:Connect(onClick)

	local function show(on: boolean, instant: boolean?)
		UiArt.swap(switch :: any, if on then "toggle_on" else "toggle_off")
		local goal = UDim2.fromScale(if on then KNOB_ON else KNOB_OFF, 0.5)
		if instant then
			knob.Position = goal
		else
			TweenService:Create(knob, SLIDE, { Position = goal }):Play()
			UiSound.play("switch", if on then 1.15 else 0.9)
		end
		UiDraw.setText(state, if on then "ON" else "OFF")
		UiDraw.setColor(state, if on then C.White else C.Muted)
		state.Position = UDim2.fromScale(if on then WORD_ON else WORD_OFF, state.Position.Y.Scale)
	end
	return show
end

function UiKit.bindBar(bar: Instance)
	-- The lobby's bars hold Inside straight under the track; UiBuild.bar's
	-- under a holder with the words beside the track: found either way
	local inside = (bar:FindFirstChild("Inside") or bar:FindFirstChild("Inside", true)) :: Instance
	assert(inside, "UiKit.bindBar: no Inside in " .. bar:GetFullName())
	local fill = inside:FindFirstChild("Fill") :: GuiObject
	local trail = inside:FindFirstChild("Trail") :: GuiObject?

	local shown = 0
	local filling: Tween? = nil
	local following: Tween? = nil
	local function set(ratio: number, instant: boolean?, seconds: number?)
		ratio = math.clamp(ratio, 0, 1)
		local goal = UDim2.fromScale(ratio, 1)
		if filling then
			filling:Cancel()
			filling = nil
		end
		if instant then
			fill.Size = goal
		elseif seconds then
			filling = TweenService:Create(fill, TweenInfo.new(seconds, Enum.EasingStyle.Linear), { Size = goal })
			filling:Play()
		else
			filling = TweenService:Create(fill, FILL, { Size = goal })
			filling:Play()
		end
		if trail then
			if following then
				following:Cancel()
				following = nil
			end
			if ratio < shown and not instant then
				following = TweenService:Create(trail, TRAIL, { Size = goal })
				following:Play()
			else
				trail.Size = goal
			end
		end
		shown = ratio
	end
	return set
end

return UiKit
