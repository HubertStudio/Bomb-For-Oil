--!nonstrict

--[=[
	The game's settings (the user, 12-04: "now look at teh lobby branch and
	from there brind the settings ui with teh same hud button, but this one
	should only have 3 things: 2 slidebars for the sound of SFX and Music and
	1 toggle button for overhead (visible on invisible, for start should be
	visible)").

	The lobby's Settings window (SettingsScreen, beside this: Lobby branch
	src/gui/Settings.rbxm, bound there by src/ui/Screens/Settings.luau), cut
	to three rows, each bound as the lobby binds its own:

	  SFX       its Volume slider: every sound but the music
	            (SoundController.SFX: the UI, World and Ambient groups)
	  Music     the same slider: the music (the Music group, MusicController)
	  Overhead  its Show Names switch: everyone's nametag over their head
	            (NametagController) -- on to start

	Kept as the lobby keeps its own: attributes on the LocalPlayer, which
	whoever a setting is for reads and follows -- SettingSfxVolume and
	SettingMusicVolume (0 to 1), SettingOverhead. Not saved: they start again
	on every join, as the lobby's do.

	A slider starts at 67%, the game as it is mixed: its groups at 1, every
	sound at its own catalog volume. At 100% they play half as loud again --
	the lobby's Volume works so (its Sound.DefaultVolume), and the same number
	is as loud in both places.

	Opened by the lobby's gear on Roblox's top bar (its HudController,
	SETTINGS_BUTTON): a TopbarPlus icon, made with the copy Satchel carries,
	reached as BackpackOffController reaches it -- at the bar's right end on a
	touch screen, out of the way of the HUD's plate in the middle of its row
	(the user, 12-11: "the setting button move it to the right top corner");
	at its left, by Roblox's own buttons, on a computer. It opens and closes as the
	game-pass shop does (PassShopController): a little pop as its shade comes
	up and the game blurs behind it, nothing else on screen while it is up
	and the gun out of the hands (uiCurtain), the mouse the player's
	(MouseController, by its screen's name); closed as the character dies.

	  SettingsController:Open()
	  SettingsController:Close()
	  SettingsController:IsOpen()
]=]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local GameHud = shared("GameHud")
local SoundController = shared("SoundController")
local UiAssets = shared("UiAssets")
local UiButton = shared("UiButton")
local UiDraw = shared("UiDraw")
local UiKit = shared("UiKit")
local UiPixelScale = shared("UiPixelScale")
local UiSound = shared("UiSound")
local UiTheme = shared("UiTheme")
local uiCurtain = shared("uiCurtain")

local LocalPlayer = Players.LocalPlayer

-- Its screen in PlayerGui, by this name (MouseController's list), over the
-- shop's (20) and under the messages (1001)
local SCREEN_NAME = "GameSettings"
local DISPLAY_ORDER = 21
-- As the shop: how much the game behind is blurred, and a closing one's shrink
local BLUR = 12
local OUT = TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
-- Who has the rest of the UI out of sight while it is up (uiCurtain)
local CURTAIN_OWNER = "Settings"

-- The settings, on the LocalPlayer. The overhead one is read by
-- NametagController under this same name.
local SFX_ATTRIBUTE = "SettingSfxVolume"
local MUSIC_ATTRIBUTE = "SettingMusicVolume"
local OVERHEAD_ATTRIBUTE = "SettingOverhead"
-- A slider's level where it starts: the game as mixed, its groups at 1 (the
-- lobby's Sound.DefaultVolume)
local MIXED = 0.67

-- The sliders: each one's row in the window, its setting, and the SoundGroups
-- it sets (SoundController)
local SLIDERS = {
	{ row = "Sfx", attribute = SFX_ATTRIBUTE, groups = SoundController.SFX },
	{ row = "Music", attribute = MUSIC_ATTRIBUTE, groups = { "Music" } },
}
-- A slider dragged clicks at every step this big it passes, as the lobby's
-- ticks (its "tick" is a click; this kit's "tick" is a hover's whoosh)
local STEPS = 20
local STEP_SOUND = "switch"

-- The gear: Satchel's script in PlayerScripts (its module inside has the same
-- name), and how long to wait for it; the icon's name, picture (UiAssets),
-- words on hover and place on the bar, the lobby's
local SATCHEL = "Satchel"
local WAIT = 30
local GEAR_NAME = "Settings"
local GEAR_ART = "g_gear"
local GEAR_CAPTION = "Settings"
local GEAR_ORDER = 2

local SettingsController = {
	_gui = nil,
	_open = false,
}

-- Follows a path of names from root, or nil where something along it isn't there
local function find(root: Instance, ...: string): Instance?
	local node = root
	for _, name in { ... } do
		node = node and node:FindFirstChild(name)
	end
	return node
end

-- A slider's level now, 0 to 1
local function levelOf(attribute: string): number
	local level = LocalPlayer:GetAttribute(attribute)
	return if typeof(level) == "number" then math.clamp(level, 0, 1) else MIXED
end

-- The overhead switch: on unless switched off
local function isOn(attribute: string): boolean
	return LocalPlayer:GetAttribute(attribute) ~= false
end

-- Each setting at its start, unless something set it already
local function setDefaults()
	for _, slider in SLIDERS do
		if typeof(LocalPlayer:GetAttribute(slider.attribute)) ~= "number" then
			LocalPlayer:SetAttribute(slider.attribute, MIXED)
		end
	end
	if typeof(LocalPlayer:GetAttribute(OVERHEAD_ATTRIBUTE)) ~= "boolean" then
		LocalPlayer:SetAttribute(OVERHEAD_ATTRIBUTE, true)
	end
end

-- Each slider's groups at its level, now and as it changes
local function followVolumes()
	for _, slider in SLIDERS do
		local function apply()
			local volume = levelOf(slider.attribute) / MIXED
			for _, category in slider.groups do
				SoundController:SetVolume(category, volume)
			end
		end
		LocalPlayer:GetAttributeChangedSignal(slider.attribute):Connect(apply)
		apply()
	end
end

--[=[
	A slider's row: the fill and the knob at its level, and the level in
	words, as it changes; pressed and dragged along its track, set where the
	pointer is, in steps of 1% -- a click at every 5% passed.
]=]
local function bindSlider(row: Instance, attribute: string)
	local track = row:FindFirstChild("Volume") :: GuiButton
	local knob = track:FindFirstChild("Knob") :: GuiObject
	local setFill = UiKit.bindBar(track:FindFirstChild("Bar"))
	local percent = row:FindFirstChild("Percent")

	local function show()
		local level = levelOf(attribute)
		setFill(level, true)
		knob.Position = UDim2.fromScale(level, knob.Position.Y.Scale)
		UiDraw.setText(percent, string.format("%d%%", math.round(level * 100)))
	end
	LocalPlayer:GetAttributeChangedSignal(attribute):Connect(show)
	show()

	-- The press and the drag both as input positions, so they are measured the
	-- same way as the track's own (AbsolutePosition)
	local dragging = false
	local function setFrom(x: number)
		local share = math.clamp((x - track.AbsolutePosition.X) / math.max(track.AbsoluteSize.X, 1), 0, 1)
		local before = levelOf(attribute)
		local level = math.round(share * 100) / 100
		if level == before then
			return
		end
		LocalPlayer:SetAttribute(attribute, level)
		if math.floor(level * STEPS + 1e-6) ~= math.floor(before * STEPS + 1e-6) then
			UiSound.play(STEP_SOUND)
		end
	end
	track.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			setFrom(input.Position.X)
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			setFrom(input.Position.X)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
end

-- A switch's row: flipped by a press, slid over as its setting changes
local function bindSwitch(switch: GuiButton, attribute: string)
	local show = UiKit.bindToggle(switch, function()
		LocalPlayer:SetAttribute(attribute, not isOn(attribute))
	end)
	LocalPlayer:GetAttributeChangedSignal(attribute):Connect(function()
		show(isOn(attribute))
	end)
	show(isOn(attribute), true)
end

function SettingsController:IsOpen(): boolean
	return self._open
end

-- Shown with a little pop, its shade coming up behind it and the game blurring
function SettingsController:Open()
	local gui = self._gui
	if not gui or self._open then
		return
	end
	-- One window at a time: the shop's away first (its curtain with it)
	local shop = shared("PassShopController")
	if shop:IsOpen() then
		shop:Close()
	end
	self._open = true
	UiSound.play("open")
	gui.Enabled = true
	gui.Fade.Visible = true
	-- Nothing else on screen while it is up
	uiCurtain.hide(CURTAIN_OWNER, { [gui] = true })
	if self._scale then
		self._scale.Scale = 0.94
		TweenService:Create(self._scale, UiTheme.Tween.Screen, { Scale = 1 }):Play()
	end
	if self._shade then
		self._shade.BackgroundTransparency = 1
		TweenService:Create(self._shade, UiTheme.Tween.Screen, { BackgroundTransparency = self._shadeRest }):Play()
	end
	self._blur.Enabled = true
	TweenService:Create(self._blur, UiTheme.Tween.Screen, { Size = BLUR }):Play()
end

-- A quick shrink, then gone -- unless it was opened again meanwhile
function SettingsController:Close()
	local gui = self._gui
	if not gui or not self._open then
		return
	end
	self._open = false
	UiSound.play("close")
	-- The rest of the UI back at once, as it shrinks away
	uiCurtain.show(CURTAIN_OWNER)
	local function gone(state: Enum.PlaybackState)
		if state == Enum.PlaybackState.Completed and not self._open then
			gui.Fade.Visible = false
			gui.Enabled = false
		end
	end
	if self._scale then
		local shrink = TweenService:Create(self._scale, OUT, { Scale = 0.96 })
		shrink.Completed:Connect(gone)
		shrink:Play()
	else
		gone(Enum.PlaybackState.Completed)
	end
	if self._shade then
		TweenService:Create(self._shade, OUT, { BackgroundTransparency = 1 }):Play()
	end
	local unblur = TweenService:Create(self._blur, UiTheme.Tween.Screen, { Size = 0 })
	unblur.Completed:Connect(function(state)
		if state == Enum.PlaybackState.Completed and not self._open then
			self._blur.Enabled = false
		end
	end)
	unblur:Play()
end

-- The window's rows and close button, bound
function SettingsController:_bind(gui: ScreenGui): boolean
	local window = find(gui, "Fade", "Root", "Holder", "Window")
	local page = window and find(window, "Content", "SettingsPage")
	local switch = page and find(page, "Overhead", "OverheadSwitch")
	local close = window and window:FindFirstChild("Close")
	if not (page and switch and close) then
		warn("[Settings] SettingsScreen is not the window this binds: no settings to open")
		return false
	end
	for _, slider in SLIDERS do
		local row = page:FindFirstChild(slider.row)
		if row then
			bindSlider(row, slider.attribute)
		else
			warn(("[Settings] no %s row in SettingsScreen"):format(slider.row))
		end
	end
	bindSwitch(switch :: GuiButton, OVERHEAD_ATTRIBUTE)
	UiButton.bind(close :: GuiButton, function()
		self:Close()
	end)
	return true
end

-- The lobby's gear on Roblox's top bar, opening this; waits for Satchel. At
-- the bar's right end while the HUD is a touch screen's (GameHud.onLayout)
function SettingsController:_addGear()
	local playerScripts = LocalPlayer:WaitForChild("PlayerScripts")
	local loader = playerScripts:WaitForChild(SATCHEL, WAIT)
	local module = loader and loader:WaitForChild(SATCHEL, WAIT)
	local packages = module and module:WaitForChild("Packages", WAIT)
	local topbar = packages and packages:WaitForChild("topbarplus", WAIT)
	if not topbar then
		warn("[Settings] no TopbarPlus (Satchel's) to put the settings gear on the top bar")
		return
	end
	local ok, problem = pcall(function()
		local Icon = require(topbar)
		local icon = Icon.new()
		icon:setName(GEAR_NAME)
		icon:setImage(UiAssets[GEAR_ART].Id)
		icon:setCaption(GEAR_CAPTION)
		icon:setOrder(GEAR_ORDER)
		icon:oneClick()
		icon.selected:Connect(function()
			self:Open()
		end)
		local side = nil
		GameHud.onLayout(function(touch: boolean)
			local want = if touch then "Right" else "Left"
			if want ~= side then
				side = want
				icon:align(want)
			end
		end)
	end)
	if not ok then
		warn("[Settings] could not put the settings gear on the top bar:", problem)
	end
end

function SettingsController:onInit() end

function SettingsController:onStart()
	-- The settings themselves first: they hold whether or not the window does
	setDefaults()
	followVolumes()

	local components = script.Parent:FindFirstChild("components")
	local template = components and components:FindFirstChild("SettingsScreen")
	if not (template and template:IsA("ScreenGui")) then
		warn("[Settings] no SettingsScreen beside SettingsController: there are no settings to open")
		return
	end

	local gui = template:Clone()
	gui.Name = SCREEN_NAME
	gui.ResetOnSpawn = false
	gui.DisplayOrder = DISPLAY_ORDER
	gui.Enabled = false
	-- On only while it is up: UIController switches on every other screen in
	-- PlayerGui as the game starts
	gui:SetAttribute("ManualEnable", true)
	local fade = gui.Fade
	fade.Visible = false
	local root = fade.Root
	-- The backdrop takes the clicks that miss the window, so none reaches the
	-- game behind it
	root.Active = true
	self._scale = fade:FindFirstChildOfClass("UIScale")
	-- The shade: the backdrop's dark, and how dark it is at rest
	if root.BackgroundTransparency < 1 then
		self._shade = root
		self._shadeRest = root.BackgroundTransparency
	end
	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	-- Never the rest of the UI kept out of sight by a window that is gone
	gui.Destroying:Connect(function()
		self._open = false
		uiCurtain.show(CURTAIN_OWNER)
	end)

	local blur = Instance.new("BlurEffect")
	blur.Name = "SettingsBlur"
	blur.Size = 0
	blur.Enabled = false
	blur.Parent = Lighting
	self._blur = blur

	UiPixelScale.watch(gui)
	UiKit.animate(gui)
	if not self:_bind(gui) then
		return
	end
	self._gui = gui

	task.spawn(function()
		self:_addGear()
	end)

	-- Closed as the character dies: the respawn screen comes up instead
	local function watch(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") then
			humanoid.Died:Connect(function()
				self:Close()
			end)
		end
	end
	LocalPlayer.CharacterAdded:Connect(watch)
	if LocalPlayer.Character then
		task.spawn(watch, LocalPlayer.Character)
	end
	-- And as the character goes any other way (a respawn without a death)
	LocalPlayer.CharacterRemoving:Connect(function()
		self:Close()
	end)
end

return SettingsController
