--!nonstrict

local UIController = shared("UIController")
local ButtonsController = shared("ButtonsController")
local AnimationBasic = shared("AnimationBasic")
local Observers = shared("Observers")
local Guns = shared("Guns")
local Me = shared("Data")
 local HudController = shared("HudController")
local Players = shared("Players")
local Trove = shared("Trove")
local BlurController = shared("BlurController")
local FOVController = shared("FOVController")
local Meteor = shared("Meteor")
local SoundController = shared("SoundController")

local Net = shared("Net")

-- How soon the screen's opening or closing may sound again
local MENU_SOUND_GAP = 0.1

local ns = Net.Client("Guns")
local buyGunRpc = ns:Rpc("BuyGun")
local equipGunRpc = ns:Rpc("EquipGun")

local LocalPlayer = Players.LocalPlayer

local GunsController = {
	_trove = Trove.new(),
	_troveButtons = {},
	_troveTierButtons = {},
	_hud = nil,
	_gunsHud = nil,
	_ownedGuns = nil,
	_tierFrames = {},
	_frames = {},
	_equippedGuns = { ["T1"] = nil, ["T2"] = nil, ["T3"] = nil, ["T4"] = nil },
}

function GunsController:GiveOpenedTier()
	for i,v in self._tierFrames do 
		if v:IsA("ScrollingFrame") and v.Visible == true then 
			return v.Name
		end
	end
	return
end

function GunsController:hasGun(bombName)
	for _, guns in self._ownedGuns do
		for i, v in guns do
			if v == bombName then
				return true
			end
		end
	end
	return
end


function GunsController:setupCameraBehindCharacter()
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

function GunsController:openWall()
    local camera = workspace.CurrentCamera
    camera.CameraType = Enum.CameraType.Scriptable

    local blur = BlurController:CreateBlur()
    local fov = FOVController:CreateFOV()

    -- spike up instantly
    blur:SetBlur(40, 0.05)
    fov:SetFOV(1.4, 0.05)

    -- snap camera so clone sits at the left quarter of the screen
   
    local clone = HudController._clone
    if clone then
        local clonePos = clone:GetPivot().Position + Vector3.new(0, 1.5, 0)
        local distance = 8
        local camPos = clonePos + Vector3.new(0, 0, -distance)
        local baseCFrame = CFrame.new(camPos, clonePos)

        local vFOV = math.rad(camera.FieldOfView)
        local aspect = camera.ViewportSize.X / camera.ViewportSize.Y
        local hFOV = 2 * math.atan(math.tan(vFOV / 2) * aspect)
        local halfWidth = distance * math.tan(hFOV / 2)
        local shift = halfWidth * 0.5

        camera.CFrame = baseCFrame * CFrame.new(shift, -1, 0)
    end
	Meteor:Fire("EnableRotation", true)

	local tierOpened = self:GiveOpenedTier()

	if tierOpened then
		local weapons = Me:get("EquippedGuns")
		if weapons and weapons[tierOpened] then
			Meteor:Fire("EquipToolOnClone", weapons[tierOpened])
		end
	end

	
    -- ease back down
    task.delay(0.1, function()
        blur:SetBlur(0, 0.4)
        fov:SetFOV(1, 0.4)
        task.delay(0.4, function()
            blur:Destroy()
            fov:Destroy()
        end)
    end)
end

function GunsController:closeWall()
    local camera = workspace.CurrentCamera
    camera.CameraType = Enum.CameraType.Scriptable

    local blur = BlurController:CreateBlur()
    local fov = FOVController:CreateFOV()

    -- spike up instantly
    blur:SetBlur(40, 0.05)
    fov:SetFOV(1.4, 0.05)

    -- snap camera to destination
        self:setupCameraBehindCharacter()

    -- ease back down
    task.delay(0.1, function()
        blur:SetBlur(0, 0.4)
        fov:SetFOV(1, 0.4)
        task.delay(0.4, function()
            blur:Destroy()
            fov:Destroy()
        end)
    end)
end

function GunsController:openScreen()
	self._hud.Visible = false
	self._gunsHud.Visible = true
	self._proximityPrompt.Enabled = false
end

function GunsController:CloseAllScrollingFrames()
	for i, v in self._gunsHud.Frame:GetChildren() do
		if v:IsA("ScrollingFrame") then
			v.Visible = false
		end
	end

	for i, v in self._gunsHud.ButtonsFrame:GetChildren() do
		if v:IsA("TextButton") then
			v.Move.Layout.UIGradient.Color = ColorSequence.new( Color3.fromRGB(255, 255, 57))
		end
	end
end

function GunsController:loadScreens()
	for i, v in self._gunsHud.ButtonsFrame:GetChildren() do
		if v:IsA("TextButton") then
			self._troveTierButtons[i] = Trove.new()
			ButtonsController:AnimateUIButton(v, AnimationBasic)
			self._troveTierButtons[i]:Connect(v.Activated, function()
				self:CloseAllScrollingFrames()
				self._gunsHud.Frame:FindFirstChild(v.Name).Visible = true
				v.Move.Layout.UIGradient.Color = ColorSequence.new( Color3.fromRGB(155, 255, 180))

				local weapons = Me:get("EquippedGuns")
				if weapons and weapons[v.Name] then
					Meteor:Fire("EquipToolOnClone", weapons[v.Name])
				end

				return function()
					self._troveTierButtons[i]:Clean()
				end
			end)
		end
	end

	for i, v in self._gunsHud.Frame:GetChildren() do
		if v:IsA("ScrollingFrame") then
			v.Visible = false
			if v.Name == "T1" then
				v.Visible = true
			end
		end
	end
end

function GunsController:loadGuns()
	local template = nil
	for tier, guns in Guns do
		template = self._gunsHud.Frame[tier].Template

		for i, v in guns do
			local newBomb = template:Clone()

			newBomb.Main.Icon.Image = v.Icon
			newBomb.TitleDown.Text = v.Name
			newBomb.TitleUp.Text = v.Name
			newBomb.Power.Text = v.Power
			newBomb.Timer.Text = v.ReloadTime
			newBomb.Parent = template.Parent
			newBomb.Name = v.Id
			newBomb.BuyCash.Move.Title.Text = v.Price
			newBomb:SetAttribute("Price", v.Price)
			ButtonsController:AnimateUIButton(newBomb.BuyCash, AnimationBasic)

			self._tierFrames[tier] = self._gunsHud.Frame[tier]
			self._frames[i] = newBomb
			self._troveButtons[i] = Trove.new()
			self._troveButtons[i]:Connect(newBomb.BuyCash.activated, function()
				if not self._ownedGuns then
					return
				end

				if self:hasGun(i) then
					-- equip
					-- call this when the player wants to buy a bomb
					equipGunRpc
						:Request(i)
						:andThen(function(success)
							if success then
								-- print("Bomb purchased!")
								Meteor:Fire("EquipToolOnClone", i)
							else
								-- print("Purchase failed")
							end
						end)
						:catch(function(err)
							warn("Request failed:", err)
						end)
				else
					-- buy

					if Me:get("Tickets") < Guns[tier][i].Price then
						-- print("not Enough Money")
						return
					end

					buyGunRpc
						:Request(i)
						:andThen(function(success)
							if success then
								-- print("Bomb purchased!")
							else
								-- print("Purchase failed")
							end
						end)
						:catch(function(err)
							warn("Request failed:", err)
						end)
				end

				return function()
					self._troveButtons[i]:Clean()
				end
			end)
		end
		template:Destroy()
	end
	Me:observe("OwnedGuns", function(value, source)
		self._ownedGuns = value

		for i, v in self._tierFrames do
			for _, n in v:GetChildren() do
				if n:IsA("Frame") then
					n.BuyCash.Move.Title.Text = n:GetAttribute("Price")
					n.BuyCash.Move.Layout.UIGradient.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255))
				end
			end
		end

		local eqp = Me:get("EquippedGuns")

		for i, v in value do
			for _, gun in v do
				self._frames[gun]:SetAttribute("Owned", true)
				self._frames[gun].BuyCash.Move.Title.Text = "Equip"
				self._frames[gun].BuyCash.Move.Layout.UIGradient.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255))
				if eqp[i] == gun then
					self._frames[gun].BuyCash.Move.Title.Text = "Equipped"
					self._frames[gun].BuyCash.Move.Layout.UIGradient.Color = ColorSequence.new(Color3.fromRGB(60, 255, 16))
				end
			end
		end
	end)

	Me:observe("EquippedGuns", function(value, source)
		
		 for i, v in self._tierFrames do
			for _, n in v:GetChildren() do
				if n:IsA("Frame") and n:GetAttribute("Owned") then
					n.BuyCash.Move.Title.Text = "Equip"
					n.BuyCash.Move.Layout.UIGradient.Color =  ColorSequence.new(Color3.fromRGB(255, 255, 255))
				end
			end
		end 

		for tier, gunId in value do
			if self._frames[gunId] then
				self._frames[gunId].BuyCash.Move.Title.Text = "Equipped"
				self._frames[gunId].BuyCash.Move.Layout.UIGradient.Color = ColorSequence.new( Color3.fromRGB(60, 255, 16))
			end
		end
	end)
end

function GunsController:onInit()
	Observers.observeTag("GunPrompt", function(model)
		self._proximityPrompt = Instance.new("ProximityPrompt", model.PrimaryPart)
		self._trove:Connect(self._proximityPrompt.Triggered, function()
			SoundController:Play("MenuOpen", nil, { gap = MENU_SOUND_GAP })
			self:openScreen()
			self:openWall()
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

function GunsController:onStart()
	self._gunsHud = UIController:GetUI("Guns")
	self._hud = UIController:GetUI("Hud")
	self._gunsHud.Visible = false
	self:loadScreens()
	self:loadGuns()
	local closeButon = self._gunsHud.Top.Main.Close

	ButtonsController:AnimateUIButton(closeButon, AnimationBasic)
	closeButon.Activated:Connect(function()
		SoundController:Play("MenuClose", nil, { gap = MENU_SOUND_GAP })
		self._hud.Visible = true
		self._gunsHud.Visible = false
		self._proximityPrompt.Enabled = true

		self:closeWall()
		Meteor:Fire("UnequipToolOnClone")
		Meteor:Fire("EnableRotation", false)
	end)
end

return GunsController
