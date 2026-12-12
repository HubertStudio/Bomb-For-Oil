--!nonstrict

local UIController = shared("UIController")
local HudController = shared("HudController")
local shopCamera = shared("shopCamera")
local Observers = shared("Observers")
local Trove = shared("Trove")
local Guns = shared("Guns")
local Skins = shared("Skins")
local MarketplaceService = shared("MarketplaceService")
local Store = shared("Store")
local Net = shared("Net")

local skinsNs = Net.Client("Skins")
local selectSkinGunRpc = skinsNs:Rpc("SelectSkinGun")
local equipSkinRpc = skinsNs:Rpc("EquipSkin")
local unequipSkinRpc = skinsNs:Rpc("UnequipSkin")
-- A skin with a Price (configs.Skins) is bought with Tickets (BuySkin); one with a ProductId with Robux
local buySkinRpc = skinsNs:Rpc("BuySkin")
local ButtonsController = shared("ButtonsController")
local AnimationBasic = shared("AnimationBasic")
local Me = shared("Data")
local Players = shared("Players")
local Meteor = shared("Meteor")

local LocalPlayer = Players.LocalPlayer

local itemViewport = shared("itemViewport")
local equippedSkin = shared("equippedSkin")

-- The gun's own look, with no skin on: the first card in the skins list
local DEFAULT_TITLE = "Default"

local SkinsController = {
	_trove = Trove.new(),
	_troveButtons = {},
	_hud = nil,
	_skinsHud = nil,
	_allGuns = nil,
	_skins = nil,
	_template = nil,
	_selectedGun = nil,
	_skinFrames = {},
	_skinPrices = {},
	_skinTroves = {},
	_wallOpen = false,
	_character = nil,
}

-- The order a gun sits in the list: by tier first, then by its number inside
-- the tier, so T1 guns come before T2 and G1T1 before G2T1
function SkinsController:gunOrder(gunId)
	local gun = tonumber(string.match(gunId, "^G(%d+)")) or 0
	local tier = tonumber(string.match(gunId, "T(%d+)$")) or 0
	return tier * 100 + gun
end

function SkinsController:clearGuns()
	for i, v in self._troveButtons do
		v:Destroy()
	end
	self._troveButtons = {}

	for i, v in self._scroll:GetChildren() do
		if v:IsA("GuiObject") and v:GetAttribute("SkinGun") then
			v:Destroy()
		end
	end
end

function SkinsController:loadGuns(ownedGuns)
	self:clearGuns()

	if not ownedGuns then
		return
	end

	for tier, guns in ownedGuns do
		for _, gunId in guns do
			local gunData = Guns[tier] and Guns[tier][gunId]
			local newGun = self._template:Clone()

			newGun.Name = gunId
			newGun.LayoutOrder = self:gunOrder(gunId)
			newGun.Visible = true
			newGun:SetAttribute("SkinGun", true)
			newGun.Icon.Image = gunData and gunData.Icon or ""
			newGun.Parent = self._scroll

			self._troveButtons[gunId] = Trove.new()
			self._troveButtons[gunId]:Connect(newGun.TextButton.Activated, function()
				self:openSkins(gunId)
			end)
		end
	end

	-- Each gun wearing the player's skin for it
	self:drawGunCards()
end

-- Each gun in the list wearing the skin the player has on it (equippedSkin):
-- redrawn only where that changed
function SkinsController:drawGunCards()
	for _, card in self._scroll:GetChildren() do
		if card:GetAttribute("SkinGun") then
			local skin = equippedSkin(card.Name) or ""
			if card:GetAttribute("ShownSkin") ~= skin then
				card:SetAttribute("ShownSkin", skin)
				itemViewport.skin(card, card.Name, if skin ~= "" then skin else nil)
			end
		end
	end
end

function SkinsController:setupCameraBehindCharacter()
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

function SkinsController:openWall(gunId)
    local camera = workspace.CurrentCamera
    -- snap camera so clone sits at the left quarter of the screen
    local target = nil
    local clone = HudController._clone
    if clone then
        -- The middle of the whole figure, at the middle of the screen's height
        local clonePos = clone:GetBoundingBox().Position
        local distance = 10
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

	-- The gun that was pressed, not the one equipped: this is where its skins
	-- are picked, so the clone has to be holding it -- wearing the skin it has
	-- on, if any
	Meteor:Fire("EquipToolOnClone", gunId, equippedSkin(gunId))

	self._wallOpen = true
end

function SkinsController:closeWall()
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

-- For the gun on the wall: "Equipped" if it's wearing this skin, "Equip" if
-- it owns it, the price otherwise
function SkinsController:refreshSkinButton(skinId)
	local frame = self._skinFrames[skinId]
	if not frame then
		return
	end

	local owned = Me:get("OwnedSkins")
	local equipped = Me:get("EquippedSkins")
	local gunId = self._selectedGun

	local title = frame.BuyCash.Move.Title
	local gradient = frame.BuyCash.Move.Layout.UIGradient

	if gunId and equipped and equipped[skinId] == gunId then
		title.Text = "Equipped"
		gradient.Color = ColorSequence.new(Color3.fromRGB(60, 255, 16))
	elseif gunId and owned and owned[skinId] and table.find(owned[skinId], gunId) then
		title.Text = "Equip"
		gradient.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255))
	else
		title.Text = self._skinPrices[skinId] or "..."
		gradient.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255))
	end
end

-- The Default card: "Equipped" while the gun on the wall wears no skin
function SkinsController:refreshDefaultButton()
	local frame = self._defaultFrame
	if not frame then
		return
	end

	local gunId = self._selectedGun
	local title = frame.BuyCash.Move.Title
	local gradient = frame.BuyCash.Move.Layout.UIGradient
	if gunId and not equippedSkin(gunId) then
		title.Text = "Equipped"
		gradient.Color = ColorSequence.new(Color3.fromRGB(60, 255, 16))
	else
		title.Text = "Equip"
		gradient.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255))
	end
end

function SkinsController:refreshSkinButtons()
	for skinId in Skins do
		self:refreshSkinButton(skinId)
	end
	self:refreshDefaultButton()
end

--[=[
	The Default card, first in the list: the gun as it comes, wearing its own
	texture (the one its Tool in ReplicatedStorage has). Always the player's,
	nothing to buy: equipping it takes whatever skin is on the gun off -- the
	server's UnequipSkin -- and the gun in their hands is back to its own look.
]=]
function SkinsController:makeDefaultCard(template)
	local card = template:Clone()
	card.Name = DEFAULT_TITLE
	card.LayoutOrder = -1
	card.TitleDown.Text = DEFAULT_TITLE
	card.TitleUp.Text = DEFAULT_TITLE
	-- Its gun is drawn over the icon (openSkins)
	card.Main.Icon.Image = ""
	card.Timer.Visible = false
	card.Power.Visible = false
	card.Parent = template.Parent

	local trove = Trove.new()
	self._skinTroves[DEFAULT_TITLE] = trove
	trove:Connect(card.BuyCash.Activated, function()
		local gunId = self._selectedGun
		if not gunId then
			return
		end

		if not equippedSkin(gunId) then
			-- Already as it comes: back on the clone, after inspecting a skin
			Meteor:Fire("EquipToolOnClone", gunId)
			return
		end

		unequipSkinRpc
			:Request(gunId)
			:andThen(function(success)
				if success then
					-- The clone holds it as it comes, too
					Meteor:Fire("EquipToolOnClone", gunId)
				else
					print("Unequip failed")
				end
			end)
			:catch(function(err)
				warn("Request failed:", err)
			end)
	end)

	-- Inspect: the gun as it comes, in the clone's hands, only to look at
	local inspect = card:FindFirstChild("Inspect", true)
	if inspect and inspect:IsA("GuiButton") then
		if inspect:FindFirstChild("Move") then
			ButtonsController:AnimateUIButton(inspect, AnimationBasic)
		end
		trove:Connect(inspect.Activated, function()
			if self._selectedGun then
				Meteor:Fire("EquipToolOnClone", self._selectedGun)
			end
		end)
	end

	ButtonsController:AnimateUIButton(card.BuyCash, AnimationBasic)
	self._defaultFrame = card
end

function SkinsController:loadSkins()
	local template = self._skins.ScrollingFrame.Template

	for i, v in Skins do
		local newSkin = template:Clone()

		newSkin.Main.Icon.Image = v.Icon
		newSkin.TitleDown.Text = v.Title
		newSkin.TitleUp.Text = v.Title
		newSkin.Parent = template.Parent
		newSkin.Name = i
		newSkin.LayoutOrder = tonumber(string.match(i, "%d+")) or 0
		-- The price lives on the product, not in the config: it's whatever the
		-- Developer Product is set to right now, so changing it on the Creator
		-- Dashboard updates the button with no code change. Fetched off the
		-- loading thread because GetProductInfo yields, and it can fail.
		newSkin.BuyCash.Move.Title.Text = "..."
		if v.Price then
			-- A ticket skin: its price is in the config
			self._skinPrices[i] = tostring(v.Price) .. " Tickets"
		end
		task.spawn(function()
			if not v.ProductId then
				self:refreshSkinButton(i)
				return
			end
			local ok, info = pcall(function()
				return MarketplaceService:GetProductInfo(v.ProductId, Enum.InfoType.Product)
			end)

			if ok and info and info.PriceInRobux then
				self._skinPrices[i] = info.PriceInRobux
			else
				self._skinPrices[i] = "?"
				warn("[Skins] could not get the price for", i, v.ProductId)
			end
			self:refreshSkinButton(i)
		end)

		self._skinTroves[i] = Trove.new()
		self._skinTroves[i]:Connect(newSkin.BuyCash.Activated, function()
			local gunId = self._selectedGun
			if not gunId then
				return
			end

			local owned = Me:get("OwnedSkins")
			if owned and owned[i] and table.find(owned[i], gunId) then
				local equipped = Me:get("EquippedSkins")
				if equipped and equipped[i] == gunId then
					-- Already on it: back on the clone, after inspecting another
					Meteor:Fire("EquipToolOnClone", gunId, i)
					return
				end

				-- equip
				equipSkinRpc
					:Request(i, gunId)
					:andThen(function(success)
						if success then
							-- The clone wears it too, as Inspect shows it
							Meteor:Fire("EquipToolOnClone", gunId, i)
						else
							print("Equip failed")
						end
					end)
					:catch(function(err)
						warn("Request failed:", err)
					end)
				return
			end

			-- A ticket skin: bought outright, checked and paid on the server
			if not v.ProductId then
				buySkinRpc
					:Request(i, gunId)
					:andThen(function(success)
						if success and self._wallOpen and self._selectedGun == gunId then
							Meteor:Fire("EquipToolOnClone", gunId, i)
						elseif not success then
							print("Skin purchase refused")
						end
					end)
					:catch(function(err)
						warn("Request failed:", err)
					end)
				return
			end

			-- Tell the server which gun this is for first: the purchase itself
			-- only carries who paid
			selectSkinGunRpc
				:Request(i, gunId)
				:andThen(function(success)
					if success then
						-- Remembered, for the clone to put it on once it is bought
						self._buying = { skinId = i, gunId = gunId, productId = v.ProductId }
						Store:promptProduct(v.ProductId)
					else
						print("Skin purchase refused")
					end
				end)
				:catch(function(err)
					warn("Request failed:", err)
				end)
		end)

		-- A skin has no reload time or power, so the bomb card's stat labels have
		-- nothing to show
		newSkin.Timer.Visible = false
		newSkin.Power.Visible = false

		-- Inspect: the gun on the wall wearing this skin, in the clone's hands,
		-- only to look at -- nothing is bought or equipped
		local inspect = newSkin:FindFirstChild("Inspect", true)
		if inspect and inspect:IsA("GuiButton") then
			-- The shop's press animation moves the button's Move frame: only a
			-- button built that way gets it
			if inspect:FindFirstChild("Move") then
				ButtonsController:AnimateUIButton(inspect, AnimationBasic)
			end
			self._skinTroves[i]:Connect(inspect.Activated, function()
				if self._selectedGun then
					Meteor:Fire("EquipToolOnClone", self._selectedGun, i)
				end
			end)
		end

		ButtonsController:AnimateUIButton(newSkin.BuyCash, AnimationBasic)
		self._skinFrames[i] = newSkin
	end

	self:makeDefaultCard(template)
	template:Destroy()
end

function SkinsController:openAllGuns()
	self:closeWall()
	self._skins.Visible = false
	self._allGuns.Visible = true
end

function SkinsController:openSkins(gunId)
	self._selectedGun = gunId
	self._allGuns.Visible = false
	self._skins.Visible = true
	self:refreshSkinButtons()
	-- Every skin's card shows this gun wearing it, and Default the gun as it comes
	for skinId, frame in self._skinFrames do
		itemViewport.skin(frame, gunId, skinId)
	end
	if self._defaultFrame then
		itemViewport.skin(self._defaultFrame, gunId, nil)
	end
	self:openWall(gunId)
end

function SkinsController:Open()
	self._hud.Visible = false
	self._skinsHud.Visible = true
	if self._proximityPrompt then
		self._proximityPrompt.Enabled = false
	end
	self:openAllGuns()
end

function SkinsController:Close()
	self:closeWall()
	self._hud.Visible = true
	self._skinsHud.Visible = false
	if self._proximityPrompt then
		self._proximityPrompt.Enabled = true
	end
	self._selectedGun = nil
end

function SkinsController:onInit()
	Observers.observeTag("SkinPrompt", function(model)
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

function SkinsController:onStart()
	self._skinsHud = UIController:GetUI("Skins")
	self._hud = UIController:GetUI("Hud")
	self._allGuns = self._skinsHud.AllGuns
	self._skins = self._skinsHud.Skins
	self:loadSkins()

	-- Found under Top rather than at a fixed path, so it works whether Close sits
	-- straight in Top or in Top.Main the way the Bombs UI has it
	local closeButon = self._skins.Top:FindFirstChild("Close", true)
	if closeButon then
		ButtonsController:AnimateUIButton(closeButon, AnimationBasic)
		closeButon.Activated:Connect(function()
			self:Close()
		end)
	else
		warn("[Skins] no Close button under Skins.Top")
	end

	-- Back to the gun list. openAllGuns also leaves the clone view: camera back
	-- behind the character, gun off the clone, rotation off
	local backButon = self._skins.Top:FindFirstChild("Back", true)
	if backButon then
		ButtonsController:AnimateUIButton(backButon, AnimationBasic)
		backButon.Activated:Connect(function()
			self:openAllGuns()
		end)
	else
		warn("[Skins] no Back button under Skins.Top")
	end

	local allGunsClose = self._allGuns.Top.Main.Close
	ButtonsController:AnimateUIButton(allGunsClose, AnimationBasic)
	allGunsClose.Activated:Connect(function()
		self:Close()
	end)
	self._scroll = self._allGuns.Frame.Scroll

	-- Kept out of the list rather than destroyed: the owned guns change after a
	-- purchase, and every rebuild clones from it again
	self._template = self._scroll.Template
	self._template.Parent = nil

	self._skinsHud.Visible = false

	-- A skin just bought is put on by the server (ShopService): the clone on the
	-- wall wears it too, if it is still that gun on show. Its buttons and cards
	-- follow on their own (the observers below).
	Store:observeFlow(function(state, info)
		local buying = self._buying
		if not buying or info.productId ~= buying.productId then
			return
		end
		if state == "success" then
			self._buying = nil
			if self._wallOpen and self._selectedGun == buying.gunId then
				Meteor:Fire("EquipToolOnClone", buying.gunId, buying.skinId)
			end
		elseif state == "declined" or state == "failed" then
			self._buying = nil
		end
	end)

	-- A purchase or an equip updates the buttons without reopening
	Me:observe("OwnedSkins", function(value, source)
		self:refreshSkinButtons()
		self:drawGunCards()
	end)

	Me:observe("EquippedSkins", function(value, source)
		self:refreshSkinButtons()
		self:drawGunCards()
	end)

	Me:observe("OwnedGuns", function(value, source)
		self:loadGuns(value)
	end)
end

return SkinsController
