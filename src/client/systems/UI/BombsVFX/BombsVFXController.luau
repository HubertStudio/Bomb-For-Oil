--!nonstrict

local UIController = shared("UIController")
local HudController = shared("HudController")
local shopCamera = shared("shopCamera")
local Observers = shared("Observers")
local Trove = shared("Trove")
local Bombs = shared("Bombs")
local BombVFX = shared("BombVFX")
local MarketplaceService = shared("MarketplaceService")
local Store = shared("Store")
local Net = shared("Net")

local vfxNs = Net.Client("BombsVFX")
local selectBombVFXRpc = vfxNs:Rpc("SelectBombVFX")
local equipBombVFXRpc = vfxNs:Rpc("EquipBombVFX")
local ButtonsController = shared("ButtonsController")
local AnimationBasic = shared("AnimationBasic")
local Me = shared("Data")
local Players = shared("Players")
local Meteor = shared("Meteor")

local LocalPlayer = Players.LocalPlayer

local BombsVFXController = {
	_trove = Trove.new(),
	_troveButtons = {},
	_hud = nil,
	_vfxHud = nil,
	_allBombs = nil,
	_vfx = nil,
	_template = nil,
	_selectedBomb = nil,
	_vfxFrames = {},
	_vfxPrices = {},
	_vfxTroves = {},
	_wallOpen = false,
	_character = nil,
}

-- The order a bomb sits in the list: by the number in its id, so B1 before B2
function BombsVFXController:bombOrder(bombId)
	return tonumber(string.match(bombId, "%d+")) or 0
end

function BombsVFXController:clearBombs()
	for i, v in self._troveButtons do
		v:Destroy()
	end
	self._troveButtons = {}

	for i, v in self._scroll:GetChildren() do
		if v:IsA("GuiObject") and v:GetAttribute("VFXBomb") then
			v:Destroy()
		end
	end
end

function BombsVFXController:loadBombs(ownedBombs)
	self:clearBombs()

	if not ownedBombs then
		return
	end

	-- OwnedBombs is one flat list, unlike OwnedGuns which is split by tier
	for _, bombId in ownedBombs do
		local bombData = Bombs[bombId]
		local newBomb = self._template:Clone()

		newBomb.Name = bombId
		newBomb.LayoutOrder = self:bombOrder(bombId)
		newBomb.Visible = true
		newBomb:SetAttribute("VFXBomb", true)
		newBomb.Icon.Image = bombData and bombData.Icon or ""
		newBomb.Parent = self._scroll

		self._troveButtons[bombId] = Trove.new()
		self._troveButtons[bombId]:Connect(newBomb.TextButton.Activated, function()
			self:openVFX(bombId)
		end)
	end
end

function BombsVFXController:setupCameraBehindCharacter()
	if not self._character then
		return
	end

	local camera = workspace.CurrentCamera
	camera.CameraType = Enum.CameraType.Scriptable
	local root = self._character:FindFirstChild("HumanoidRootPart")
	if root then
		camera.CFrame = root.CFrame * CFrame.new(0, 6, 12)
	end
	camera.CameraType = Enum.CameraType.Custom
end

function BombsVFXController:openWall(bombId)
    local camera = workspace.CurrentCamera
    -- snap camera so clone sits at the left quarter of the screen
    local target = nil
    local clone = HudController._clone
    if clone then
        -- The middle of the whole figure, at the middle of the screen's height
        local clonePos = clone:GetBoundingBox().Position
        local distance = 8
        local camPos = clonePos + Vector3.new(0, 0, -distance)
        local baseCFrame = CFrame.new(camPos, clonePos)

        local vFOV = math.rad(camera.FieldOfView)
        local aspect = camera.ViewportSize.X / camera.ViewportSize.Y
        local hFOV = 2 * math.atan(math.tan(vFOV / 2) * aspect)
        local halfWidth = distance * math.tan(hFOV / 2)
        local shift = halfWidth * 0.5

        target = baseCFrame * CFrame.new(shift, 0, 0)
    end
    -- and taken there: the view leans in, cuts and settles (shopCamera)
    shopCamera.open(target)
	Meteor:Fire("EnableRotation", true)

	-- The bomb that was pressed, not the one equipped: this is where its VFX
	-- are picked, so the clone has to be holding it
	Meteor:Fire("EquipToolOnClone", bombId)

	self._wallOpen = true
end

function BombsVFXController:closeWall()
	-- Nothing to undo if the wall never opened: re-running the camera snap
	-- here would yank the camera for a player who only looked at the list
	if not self._wallOpen then
		return
	end
	self._wallOpen = false

    -- snap camera to destination, its view settling in there (shopCamera)
    self:setupCameraBehindCharacter()
    shopCamera.close()

	Meteor:Fire("UnequipToolOnClone")
	Meteor:Fire("EnableRotation", false)
end

-- For the bomb on the wall: "Equipped" if it's wearing this VFX, "Equip" if
-- it owns it, the price otherwise
function BombsVFXController:refreshVFXButton(vfxId)
	local frame = self._vfxFrames[vfxId]
	if not frame then
		return
	end

	local owned = Me:get("OwnedBombVFX")
	local equipped = Me:get("EquippedBombVFX")
	local bombId = self._selectedBomb

	local title = frame.BuyCash.Move.Title
	local gradient = frame.BuyCash.Move.Layout.UIGradient

	if bombId and equipped and equipped[vfxId] == bombId then
		title.Text = "Equipped"
		gradient.Color = ColorSequence.new(Color3.fromRGB(60, 255, 16))
	elseif bombId and owned and owned[vfxId] and table.find(owned[vfxId], bombId) then
		title.Text = "Equip"
		gradient.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255))
	else
		title.Text = self._vfxPrices[vfxId] or "..."
		gradient.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255))
	end
end

function BombsVFXController:refreshVFXButtons()
	for vfxId in BombVFX do
		self:refreshVFXButton(vfxId)
	end
end

function BombsVFXController:loadVFX()
	local template = self._vfx.ScrollingFrame.Template

	for i, v in BombVFX do
		local newVFX = template:Clone()

		newVFX.Main.Icon.Image = v.Icon
		newVFX.TitleDown.Text = v.Title
		newVFX.TitleUp.Text = v.Title
		newVFX.Parent = template.Parent
		newVFX.Name = i
		newVFX.LayoutOrder = tonumber(string.match(i, "%d+")) or 0
		-- The price lives on the product, not in the config: it's whatever the
		-- Developer Product is set to right now, so changing it on the Creator
		-- Dashboard updates the button with no code change. Fetched off the
		-- loading thread because GetProductInfo yields, and it can fail.
		newVFX.BuyCash.Move.Title.Text = "..."
		task.spawn(function()
			local ok, info = pcall(function()
				return MarketplaceService:GetProductInfo(v.ProductId, Enum.InfoType.Product)
			end)

			if ok and info and info.PriceInRobux then
				self._vfxPrices[i] = info.PriceInRobux
			else
				self._vfxPrices[i] = "?"
				warn("[BombsVFX] could not get the price for", i, v.ProductId)
			end
			self:refreshVFXButton(i)
		end)

		self._vfxTroves[i] = Trove.new()
		self._vfxTroves[i]:Connect(newVFX.BuyCash.Activated, function()
			local bombId = self._selectedBomb
			if not bombId then
				return
			end

			local owned = Me:get("OwnedBombVFX")
			if owned and owned[i] and table.find(owned[i], bombId) then
				local equipped = Me:get("EquippedBombVFX")
				if equipped and equipped[i] == bombId then
					return
				end

				-- equip
				equipBombVFXRpc
					:Request(i, bombId)
					:andThen(function(success)
						if not success then
							print("Equip failed")
						end
					end)
					:catch(function(err)
						warn("Request failed:", err)
					end)
				return
			end

			-- Tell the server which bomb this is for first: the purchase itself
			-- only carries who paid
			selectBombVFXRpc
				:Request(i, bombId)
				:andThen(function(success)
					if success then
						Store:promptProduct(v.ProductId)
					else
						print("VFX purchase refused")
					end
				end)
				:catch(function(err)
					warn("Request failed:", err)
				end)
		end)

		-- A VFX has no reload time or power, so the bomb card's stat labels have
		-- nothing to show
		newVFX.Timer.Visible = false
		newVFX.Power.Visible = false

		ButtonsController:AnimateUIButton(newVFX.BuyCash, AnimationBasic)
		self._vfxFrames[i] = newVFX
	end

	template:Destroy()
end

function BombsVFXController:openAllBombs()
	self:closeWall()
	self._vfx.Visible = false
	self._allBombs.Visible = true
end

function BombsVFXController:openVFX(bombId)
	self._selectedBomb = bombId
	self._allBombs.Visible = false
	self._vfx.Visible = true
	self:refreshVFXButtons()
	self:openWall(bombId)
end

function BombsVFXController:Open()
	self._hud.Visible = false
	self._vfxHud.Visible = true
	if self._proximityPrompt then
		self._proximityPrompt.Enabled = false
	end
	self:openAllBombs()
end

function BombsVFXController:Close()
	self:closeWall()
	self._hud.Visible = true
	self._vfxHud.Visible = false
	if self._proximityPrompt then
		self._proximityPrompt.Enabled = true
	end
	self._selectedBomb = nil
end

function BombsVFXController:onInit()
	Observers.observeTag("BombVFXPrompt", function(model)
		self._proximityPrompt = Instance.new("ProximityPrompt", model.PrimaryPart)
		-- Half again Roblox's default reach of 10 studs
		self._proximityPrompt.MaxActivationDistance = 15
		self._trove:Connect(self._proximityPrompt.Triggered, function()
			self:Open()
		end)

		return function()
			self._trove:Clean()
		end
	end)

	Observers.observeCharacter(function(player, character)
		if player == LocalPlayer then
			self._character = character
		end
	end)
end

function BombsVFXController:onStart()
	self._vfxHud = UIController:GetUI("BombsVFX")
	self._hud = UIController:GetUI("Hud")
	self._allBombs = self._vfxHud.AllGuns
	self._vfx = self._vfxHud.Skins
	self:loadVFX()

	-- Found under Top rather than at a fixed path, so it works whether Close sits
	-- straight in Top or in Top.Main the way the Bombs UI has it
	local closeButon = self._vfx.Top:FindFirstChild("Close", true)
	if closeButon then
		ButtonsController:AnimateUIButton(closeButon, AnimationBasic)
		closeButon.Activated:Connect(function()
			self:Close()
		end)
	else
		warn("[BombsVFX] no Close button under Skins.Top")
	end

	-- Back to the bomb list. openAllBombs also leaves the clone view: camera back
	-- behind the character, bomb off the clone, rotation off
	local backButon = self._vfx.Top:FindFirstChild("Back", true)
	if backButon then
		ButtonsController:AnimateUIButton(backButon, AnimationBasic)
		backButon.Activated:Connect(function()
			self:openAllBombs()
		end)
	else
		warn("[BombsVFX] no Back button under Skins.Top")
	end

	local allBombsClose = self._allBombs.Top.Main.Close
	ButtonsController:AnimateUIButton(allBombsClose, AnimationBasic)
	allBombsClose.Activated:Connect(function()
		self:Close()
	end)
	self._scroll = self._allBombs.Frame.Scroll

	-- Kept out of the list rather than destroyed: the owned bombs change after a
	-- purchase, and every rebuild clones from it again
	self._template = self._scroll.Template
	self._template.Parent = nil

	self._vfxHud.Visible = false

	-- A purchase or an equip updates the buttons without reopening
	Me:observe("OwnedBombVFX", function(value, source)
		self:refreshVFXButtons()
	end)

	Me:observe("EquippedBombVFX", function(value, source)
		self:refreshVFXButtons()
	end)

	Me:observe("OwnedBombs", function(value, source)
		self:loadBombs(value)
	end)
end

return BombsVFXController
