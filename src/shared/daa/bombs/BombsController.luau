--!nonstrict

local UIController = shared("UIController")
local ButtonsController = shared("ButtonsController")
local AnimationBasic = shared("AnimationBasic")
local HudController = shared("HudController")
local ReplicatedStorage = shared("ReplicatedStorage")
local Observers = shared("Observers")
local Trove = shared("Trove")
local Bombs = shared("Bombs")
local Me = shared("Data")
local Players = shared("Players")
local BlurController = shared("BlurController")
local FOVController = shared("FOVController")
local Meteor = shared("Meteor")
local SoundController = shared("SoundController")

local LocalPlayer = Players.LocalPlayer

-- How soon the screen's opening or closing may sound again
local MENU_SOUND_GAP = 0.1

local Net = shared("Net")

local ns = Net.Client("Bombs")
local buyBombRpc = ns:Rpc("BuyBomb")
local equipBombRpc = ns:Rpc("EquipBomb")

local BombsController = {
	_trove = Trove.new(),
	_troveButtons = {},
	_hud = nil,
	_bombsHud = nil,
	_frames = {},
	_ownedBombs = {},
    _equippedBomb = nil,
    _character = nil,
}

function BombsController:hasBomb(bombName)
	for i, v in self._ownedBombs do
		if v == bombName then
			return true
		end
	end
	return
end

function BombsController:setupCameraBehindCharacter()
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


function BombsController:loadBombs()
	local template = self._bombsHud.ScrollingFrame.Template

	for i, v in Bombs do
		local newBomb = template:Clone()

		newBomb.Main.Icon.Image = v.Icon
		newBomb.TitleDown.Text = v.Name
		newBomb.TitleUp.Text = v.Name
		newBomb.Parent = template.Parent
		newBomb.Name = i
		newBomb.BuyCash.Move.Title.Text = v.Price
		newBomb.Timer.Text = v.ReloadTime
		newBomb.Power.Text = v.Power

		-- print(newBomb)
		ButtonsController:AnimateUIButton(newBomb.BuyCash, AnimationBasic)
		self._frames[i] = newBomb

		self._troveButtons[i] = Trove.new()
		self._troveButtons[i]:Connect(newBomb.BuyCash.activated, function()
			if not self._ownedBombs then
				return
			end

			if self:hasBomb(i) then
				-- equip
					-- call this when the player wants to buy a bomb
					equipBombRpc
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

                if Me:get("Tickets") < Bombs[i].Price then
                    -- print("not Enough Money")
                    return
                end

				buyBombRpc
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
	Me:observe("OwnedBombs", function(value, source)
		self._ownedBombs = value
        local equipedBomb = Me:get("EquippedBomb")
		for _, bomb in value do
			self._frames[bomb].BuyCash.Move.Title.Text = "Equip"
            if equipedBomb == bomb then 
                self._frames[bomb].BuyCash.Move.Title.Text = "Equipped"
            end
		end
	end)

    Me:observe("EquippedBomb", function(value, source)
        if self._equippedBomb then 
            self._frames[self._equippedBomb].BuyCash.Move.Title.Text = "Equip"
            self._frames[self._equippedBomb].BuyCash.Move.Layout.UIGradient.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255))
        end

		self._equippedBomb = value
		self._frames[value].BuyCash.Move.Title.Text = "Equipped"
        self._frames[value].BuyCash.Move.Layout.UIGradient.Color = ColorSequence.new(Color3.fromRGB(60, 255, 16))
	end)
	template:Destroy()
end

function BombsController:openScreen()
	self._hud.Visible = false
	self._bombsHud.Visible = true
	self._proximityPrompt.Enabled = false
end



function BombsController:openWall()
    local camera = workspace.CurrentCamera
    camera.CameraType = Enum.CameraType.Scriptable

    local blur = BlurController:CreateBlur()
    local fov = FOVController:CreateFOV()

    -- spike up instantly
    blur:SetBlur(40, 0.05)
    fov:SetFOV(1.4, 0.05)

    -- snap camera so clone sits at the left quarter of the screen
    
    local clone =  HudController._clone
    if clone then
        local clonePos = clone:GetPivot().Position + Vector3.new(0, 1.5, 0)
        local distance = 8
        local camPos = clonePos + Vector3.new(0, 0, -distance)
        local baseCFrame = CFrame.new(camPos, clonePos)

        local vFOV = math.rad(camera.FieldOfView)
        local aspect = camera.ViewportSize.X / camera.ViewportSize.Y
        local hFOV = 2 * math.atan(math.tan(vFOV / 2) * aspect)
        local halfWidth = distance * math.tan(hFOV / 2)
        local shift = halfWidth * 0.5  -- push clone to left quarter

        camera.CFrame = baseCFrame * CFrame.new(shift, -1, 0)
    end
    Meteor:Fire("EnableRotation", true)
    local bomb  = Me:get("EquippedBomb")
    Meteor:Fire("EquipToolOnClone", bomb)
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

function BombsController:closeWall()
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

function BombsController:onInit()
	Observers.observeTag("BombPrompt", function(model)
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



function BombsController:onStart()
	self._bombsHud = UIController:GetUI("Bombs")
	self._hud = UIController:GetUI("Hud")
	self._bombsHud.Visible = false
	self:loadBombs()
	local closeButon = self._bombsHud.Top.Main.Close
    ButtonsController:AnimateUIButton(closeButon, AnimationBasic)
	closeButon.Activated:Connect(function()
		SoundController:Play("MenuClose", nil, { gap = MENU_SOUND_GAP })
		self._hud.Visible = true
		self._bombsHud.Visible = false
		self._proximityPrompt.Enabled = true
        self:closeWall()
        Meteor:Fire("UnequipToolOnClone")
        Meteor:Fire("EnableRotation", false)
	end)
end

return BombsController
