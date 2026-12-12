--!nonstrict

--[=[
	The game-pass shop: the lobby's shop brought over (the user, 12-03: "from
	the lobby bring here in the gameplay branch the shop button and shop frame
	so you can buy gamepasses here, place the hud button under the grid 2d
	barracks button"). Opened by the HUD's SHOP button -- since put over the
	barracks button instead (GameHud, ShopButton); its screen is the lobby's
	(passShop, ShopScreen), selling the passes in PassShopConfig and, where
	the lobby's sells tickets, the dollars in DollarPacksConfig (the user,
	12-03: "instead of tickets i want to buy dollars"; granted by ShopService).

	It opens as the lobby's popups do (its ScreenManager): a little pop as its
	shade comes up over the HUD and the game blurs behind it, and a quick
	shrink as it closes. Its screen is on only while it is up, so the mouse is
	the player's then, first person or not (MouseController); it closes as the
	character dies.

	While it is up, it is all there is: every other bit of UI -- the HUD, the
	hotbar, prompts, labels in the world, Roblox's chat and player list -- is
	out of sight, and back as it was the moment it closes (the user, 12-04:
	"when opening shop all the rest of the ui should be visible off,
	everything, only shop frame should be visible"; uiCurtain). A gun in the
	hands is put away as it opens, so its own screens go with it, and is back
	in the hands as it closes.

	A pass bought here works at once: its service hears of the purchase and
	publishes it (publishGamePass).

	  PassShopController:Open()
	  PassShopController:Close()
	  PassShopController:IsOpen()
]=]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local GameHud = shared("GameHud")
local PassShopConfig = shared("PassShopConfig")
local DollarPacksConfig = shared("DollarPacksConfig")
local UiKit = shared("UiKit")
local UiPixelScale = shared("UiPixelScale")
local UiSound = shared("UiSound")
local UiTheme = shared("UiTheme")
local passShop = shared("passShop")
local uiCurtain = shared("uiCurtain")

local LocalPlayer = Players.LocalPlayer

-- Its screen in PlayerGui, by this name (MouseController's list), over the
-- HUD (10) and under the messages (1001)
local SCREEN_NAME = "PassShop"
local DISPLAY_ORDER = 20
-- As the lobby's popups: how much the game behind is blurred, and a closing
-- one's shrink
local BLUR = 12
local OUT = TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
-- Who has the rest of the UI out of sight while it is up (uiCurtain)
local CURTAIN_OWNER = "PassShop"

local PassShopController = {
	_gui = nil,
	_open = false,
}

-- The passes, as passShop takes them: PassShopConfig's, each with the id its
-- own config gives (PassId, or the Tesla gun's GamePassId), and its
-- Description, Icon and Color where the entry leaves them to it
local function passList()
	local list = {}
	for _, entry in PassShopConfig.Passes do
		local ok, config = pcall(function()
			return shared(entry.Config)
		end)
		if not ok or type(config) ~= "table" then
			config = {}
		end
		local id = config.PassId or config.GamePassId
		if typeof(id) ~= "number" then
			warn(string.format("[PassShop] no pass id in %s: the %s pass is left out", tostring(entry.Config), entry.Title))
			continue
		end
		table.insert(list, {
			Card = entry.Card,
			Title = entry.Title,
			Tagline = entry.Tagline,
			Featured = entry.Featured == true,
			Description = entry.Description or config.Description,
			Icon = entry.Icon or config.Icon,
			Color = entry.Color or config.Color,
			Id = id,
		})
	end
	return list
end

-- The dollar packs, as passShop takes them: DollarPacksConfig's, smallest first
local function packList()
	local list = {}
	for _, pack in DollarPacksConfig.Packs do
		table.insert(list, { Card = pack.Card, Id = pack.ProductId, Amount = pack.Amount, Icon = pack.Icon })
	end
	return list
end

function PassShopController:IsOpen(): boolean
	return self._open
end

-- Shown with a little pop, its shade coming up behind it and the game blurring
function PassShopController:Open()
	local gui = self._gui
	if not gui or self._open then
		return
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
function PassShopController:Close()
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

function PassShopController:onInit() end

function PassShopController:onStart()
	local components = script.Parent:FindFirstChild("components")
	local template = components and components:FindFirstChild("ShopScreen")
	if not (template and template:IsA("ScreenGui")) then
		warn("[PassShop] no ShopScreen beside PassShopController: there is no shop to open")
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
	-- The backdrop takes the clicks that miss the cards, so none reaches the
	-- gun in hand behind it
	root.Active = true
	self._scale = fade:FindFirstChildOfClass("UIScale")
	-- The shade: the backdrop's dark, and how dark it is at rest
	if root.BackgroundTransparency < 1 then
		self._shade = root
		self._shadeRest = root.BackgroundTransparency
	end
	gui.Parent = LocalPlayer:WaitForChild("PlayerGui")
	self._gui = gui
	-- Never the rest of the UI kept out of sight by a shop that is gone
	gui.Destroying:Connect(function()
		self._open = false
		uiCurtain.show(CURTAIN_OWNER)
	end)

	local blur = Instance.new("BlurEffect")
	blur.Name = "PassShopBlur"
	blur.Size = 0
	blur.Enabled = false
	blur.Parent = Lighting
	self._blur = blur

	UiPixelScale.watch(gui)
	UiKit.animate(gui)
	passShop.bind(gui, passList(), packList(), function()
		self:Close()
	end)

	local hud = GameHud.get()
	local shopButton = hud and hud.ShopButton
	if shopButton then
		shopButton.onPress(function()
			self:Open()
		end)
	else
		warn("[PassShop] the HUD has no shop button")
	end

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

return PassShopController
