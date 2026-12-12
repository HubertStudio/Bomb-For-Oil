-- Shows and hides the screens and moves between them. Each screen is a static ScreenGui in StarterGui
-- (src/gui/<Name>.rbxmx) whose Frame "Fade" holds everything (a plain Frame, not a CanvasGroup: a CanvasGroup
-- draws its screen into a texture first, which softens text and edges); its module in UI.Screens binds behavior to
-- it. A screen opens with a little pop (Fade's UIScale) while its shade (Root's background, the dark backdrop
-- behind a popup) comes up, and closes with a quick shrink.
--
-- Screens are either full screens (the HUD, menus) or popups: a screen module with Overlay = true opens on top
-- of the current screen instead of replacing it: the game behind is softly blurred and the screen under it
-- (the HUD) sits under the popup's shade, in view without competing with it. A popup with Blur = false (the
-- loadout panels docked at the side) leaves the game sharp, so the character stays in view; with HideBehind =
-- true the screen under it is hidden while it is open, so nothing covers the character -- all but the parts of it
-- the popup names in KeepBehind, which stay just where they are while everything around them goes (the shops keep
-- the HUD's { "Wallet" }; the user, 11-22: "keep this while shop uis are open").
--   manager:Show("Settings")        switch full screens, or open a popup over the current one
--   manager:Close()                 close the open popup
--   manager:IsOpen("Weapons")       is that screen showing (as the full screen or the popup)?
--   manager:Watch("Weapons", fn)    fn(true) when it opens and fn(false) when it closes, for game code that
--                                   moves the camera or turns world prompts off while a screen is up

local Lighting = game:GetService("Lighting")
local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)
local PixelScale = require(script.Parent.PixelScale)
local Kit = require(script.Parent.Components.Kit)
local Sound = require(script.Parent.Sound)

local ScreenManager = {}
ScreenManager.__index = ScreenManager

local BLUR = 12 -- how much the game behind an open popup is blurred
local OUT = TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In) -- a closing screen's shrink

function ScreenManager.new(playerGui: PlayerGui)
	local self = setmetatable({}, ScreenManager)
	self.PlayerGui = playerGui
	self.Screens = {}
	self.Current = nil -- the full screen showing
	self.Popup = nil -- the popup open over it, if any
	self.Watchers = {} -- screen name -> { fn(open) }
	self.Blur = Instance.new("BlurEffect")
	self.Blur.Name = "PopupBlur"
	self.Blur.Size = 0
	self.Blur.Parent = Lighting
	return self
end

-- screen: a module from UI.Screens, { Name, Overlay, Blur, Bind = function(manager, screenGui) }. Its ScreenGui
-- (same name) comes from StarterGui; this keeps it in proportion, starts its decorations and lets the module
-- bind its behavior to it.
function ScreenManager:Register(screen)
	assert(
		type(screen) == "table" and type(screen.Name) == "string" and type(screen.Bind) == "function",
		"Screen modules must return { Name = string, Bind = function(manager, screenGui) }"
	)
	local gui = self.PlayerGui:WaitForChild(screen.Name)
	local fade = gui:WaitForChild("Fade") :: Frame
	-- The shade: Root's background, when it has one (a popup's backdrop), and how dark it is at rest
	local root = fade:FindFirstChild("Root")
	local shade = root and root:IsA("GuiObject") and root.BackgroundTransparency < 1 and root or nil
	PixelScale.watch(gui)
	Kit.animate(gui)
	screen.Bind(self, gui)

	self.Screens[screen.Name] = {
		Gui = gui,
		Group = fade,
		Scale = fade:FindFirstChildOfClass("UIScale"),
		Overlay = screen.Overlay == true,
		Blur = screen.Blur ~= false,
		HideBehind = screen.HideBehind == true,
		KeepBehind = screen.KeepBehind, -- (with HideBehind) the names of the parts of the screen under it kept in view
		Shade = shade,
		ShadeRest = shade and shade.BackgroundTransparency,
	}
end

function ScreenManager:IsOpen(name: string): boolean
	return self.Current == name or self.Popup == name
end

function ScreenManager:Watch(name: string, callback: (open: boolean) -> ())
	self.Watchers[name] = self.Watchers[name] or {}
	table.insert(self.Watchers[name], callback)
end

function ScreenManager:_tell(name: string?, open: boolean)
	for _, callback in (name and self.Watchers[name]) or {} do
		task.spawn(callback, open)
	end
end

-- The ScreenGui of a registered screen.
function ScreenManager:Get(name: string)
	local entry = self.Screens[name]
	return entry and entry.Gui
end

-- A quick shrink, then gone (unless it was opened again meanwhile).
function ScreenManager:_fadeOut(name: string)
	local entry = self.Screens[name]
	local shrink = TweenService:Create(entry.Scale, OUT, { Scale = if entry.Overlay then 0.96 else 1.02 })
	shrink.Completed:Connect(function(state)
		if state == Enum.PlaybackState.Completed and self.Current ~= name and self.Popup ~= name then
			entry.Group.Visible = false
		end
	end)
	shrink:Play()
	if entry.Shade then
		TweenService:Create(entry.Shade, OUT, { BackgroundTransparency = 1 }):Play()
	end
end

-- Shown with a little pop, its shade coming up behind it.
function ScreenManager:_fadeIn(name: string)
	local entry = self.Screens[name]
	self:_unhide(entry) -- whole again, should a popup have left it with parts hidden around what it kept (_hideAround)
	entry.Group.Visible = true
	entry.Scale.Scale = if entry.Overlay then 0.94 else 0.97
	TweenService:Create(entry.Scale, Theme.Tween.Screen, { Scale = 1 }):Play()
	if entry.Shade then
		entry.Shade.BackgroundTransparency = 1
		TweenService:Create(entry.Shade, Theme.Tween.Screen, { BackgroundTransparency = entry.ShadeRest }):Play()
	end
end

-- Whatever a popup hid of a screen around the parts it kept in view, shown again (only that: the screen's own
-- hidden parts stay hidden).
function ScreenManager:_unhide(entry)
	for part in entry.Hidden or {} do
		part.Visible = true
	end
	entry.Hidden = nil
end

-- A screen hidden under a popup that hides what's behind it, all but the parts of it the popup keeps in view (keep:
-- their names): those stay just where they are, and everything around them goes -- what sits beside each of them,
-- and beside each frame they're in, up to the screen's Fade. With nothing of it to keep, the whole screen goes.
function ScreenManager:_hideAround(entry, keep: { string })
	local kept, holding = {}, {} -- the parts kept in view, and the frames they're in
	for _, name in keep do
		local part = entry.Group:FindFirstChild(name, true)
		if part and part:IsA("GuiObject") then
			kept[part] = true
			local frame = part.Parent
			while frame and frame ~= entry.Group do
				holding[frame] = true
				frame = frame.Parent
			end
		end
	end
	entry.Group.Visible = next(kept) ~= nil
	local hidden = {}
	local function hideBeside(frame: Instance)
		for _, child in frame:GetChildren() do
			if kept[child] then
				continue -- in view, all of it
			end
			if holding[child] then
				hideBeside(child)
			elseif child:IsA("GuiObject") and child.Visible then
				child.Visible = false
				hidden[child] = true
			end
		end
	end
	if entry.Group.Visible then
		hideBeside(entry.Group)
	end
	entry.Hidden = hidden
end

-- Blurs the game while a popup is open; a popup that hides what's behind it (HideBehind) hides the screen under it,
-- all but the parts it keeps in view (KeepBehind).
function ScreenManager:_blur(on: boolean)
	local popup = self.Popup and self.Screens[self.Popup]
	local blur = on and (popup == nil or popup.Blur)
	TweenService:Create(self.Blur, Theme.Tween.Screen, { Size = if blur then BLUR else 0 }):Play()
	local base = self.Current and self.Screens[self.Current]
	if base then
		self:_unhide(base)
		if on and popup and popup.HideBehind then
			self:_hideAround(base, popup.KeepBehind or {})
		else
			base.Group.Visible = true
		end
	end
end

function ScreenManager:Show(name: string)
	local entry = self.Screens[name]
	assert(entry, "No screen registered named " .. tostring(name))
	if self.Current == name or self.Popup == name then
		return
	end

	local popup = self.Popup
	if entry.Overlay then
		self.Popup = name
		Sound.play("open")
	else
		local previous = self.Current
		self.Popup = nil
		self.Current = name
		if previous then
			self:_fadeOut(previous)
			self:_tell(previous, false)
		end
	end
	if popup then
		self:_fadeOut(popup)
		self:_tell(popup, false)
	end
	self:_fadeIn(name)
	self:_blur(self.Popup ~= nil)
	self:_tell(name, true)
end

function ScreenManager:Close()
	local popup = self.Popup
	if popup then
		self.Popup = nil
		self:_fadeOut(popup)
		Sound.play("close")
	end
	self:_blur(false)
	self:_tell(popup, false)
end

return ScreenManager
