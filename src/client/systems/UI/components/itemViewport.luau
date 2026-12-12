--!nonstrict

--[=[
	An item's 3D model in a shop card -- a gun, a bomb, a totem -- built from
	its asset (scripts out), framed by a camera of its own, and turning round
	while the mouse is over the card, easing back once it leaves.

	In the card's own ViewportFrame where it has one; otherwise in one laid
	over the card's Icon, which is blanked under it. Used by the lobby's guns,
	bombs and totems shops and the skins shop's list of guns, and in both
	places by the hotbar (HotbarViewportController). The player's own
	equipped items, by kind: itemViewport.equipped.
]=]

local ReplicatedStorage = shared("ReplicatedStorage")
local toolToModel = shared("toolToModel")
local gunSkin = shared("gunSkin")
-- What the player has equipped, each of it fetched ahead as soon as it is
-- known -- its meshes, textures and skin -- so it is drawn the moment it is
-- shown. Only that: every gun, bomb and totem there is would be most of the
-- download for things never shown here.
local equippedItems = shared("equippedItems")

-- The gun shown in each card of the list: the viewport camera's field of
-- view, how much room is left round the gun (1 is a tight fit), and how far
-- the view is turned off a flat side-on look and tipped down onto it, in
-- degrees, so the gun reads as a solid thing rather than a silhouette
local VIEW_FOV = 30
local VIEW_MARGIN = 1.15
local VIEW_TURN = 25
local VIEW_TILT = 12
-- With the mouse over a card its gun turns round, at HOVER_SPIN degrees a
-- second; let go of, it eases back to where it started, HOVER_RETURN being
-- the share of the way back it covers a second
local HOVER_SPIN = 120
local HOVER_RETURN = 6
-- The flourish (flourish): one whole turn over FLOURISH_TIME seconds, the
-- camera pushed in by FLOURISH_PUSH of its distance at the height of it
local FLOURISH_TIME = 0.55
local FLOURISH_PUSH = 0.12

local RunService = shared("RunService")

-- Which way a totem's front faces, as its asset stands: along its +X (the
-- shop's podium turns totems a quarter turn to face its camera, TOTEM_TURN)
local TOTEM_FRONT = Vector3.xAxis

-- What each card shown has running -- its hover connections and its spin --
-- let go of when the card is shown something else (the skins' cards are,
-- every time a gun is picked), so a card never turns two models at once
local running = setmetatable({}, { __mode = "k" })

local function release(card: GuiObject)
	local was = running[card]
	if was then
		for _, connection in ipairs(was) do
			connection:Disconnect()
		end
		running[card] = nil
	end
end

--[=[
	`asset` shown in `card`: its model, built from it (a Tool's contents,
	scripts out), framed by a camera of its own. In the card's own ViewportFrame
	where it has one; otherwise in one laid over its Icon, which is blanked
	under it. Looked at from `front` when given, else side-on to its longest
	side.
]=]
local function show(card: GuiObject, asset: Instance?, front: Vector3?)
	release(card)
	if not asset then
		return
	end

	-- Nothing to see in it -- a tool that is only an icon: the card keeps its
	-- icon, rather than being blanked for an empty view
	local model = if asset:IsA("Tool") then toolToModel(asset) else asset:Clone()
	if not model:FindFirstChildWhichIsA("BasePart", true) then
		model:Destroy()
		return
	end

	local viewport = card:FindFirstChildWhichIsA("ViewportFrame", true)
	if not viewport then
		local icon = card:FindFirstChild("Icon", true)
		if not (icon and icon:IsA("GuiObject")) then
			return
		end
		viewport = Instance.new("ViewportFrame")
		viewport.Name = "ItemView"
		viewport.Size = UDim2.fromScale(1, 1)
		viewport.BackgroundTransparency = 1
		viewport.Parent = icon
		if icon:IsA("ImageLabel") or icon:IsA("ImageButton") then
			icon.ImageTransparency = 1
		end
	end
	viewport:ClearAllChildren()
	viewport.Ambient = Color3.fromRGB(170, 170, 170)
	viewport.LightColor = Color3.fromRGB(255, 255, 255)
	viewport.LightDirection = Vector3.new(-1, -1, -0.5)

	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			-- Shown, whatever hid the tool it was copied from for its own view:
			-- a copy keeps what it is copied with, and a gun held in first
			-- person has its parts hidden that way (ViewModelController)
			part.LocalTransparencyModifier = 0
		elseif part:IsA("Decal") then
			part.LocalTransparencyModifier = 0
		end
	end
	model.Parent = viewport

	-- Looked at side-on to its longest side, a little turned and from a little
	-- above, from just far enough off for all of it to fit
	local box, size = model:GetBoundingBox()
	local axes = { box.RightVector, box.UpVector, box.LookVector }
	local lengths = { size.X, size.Y, size.Z }
	local longest = 1
	for index = 2, 3 do
		if lengths[index] > lengths[longest] then
			longest = index
		end
	end
	local along = axes[longest]
	local side = front or along:Cross(Vector3.yAxis)
	if side.Magnitude < 1e-3 then
		side = Vector3.zAxis
	end
	local look = CFrame.fromAxisAngle(Vector3.yAxis, math.rad(VIEW_TURN)) * side.Unit
	look = (look + Vector3.yAxis * math.tan(math.rad(VIEW_TILT))).Unit
	local radius = size.Magnitude / 2 * VIEW_MARGIN
	local distance = radius / math.sin(math.rad(VIEW_FOV) / 2)

	local camera = Instance.new("Camera")
	camera.FieldOfView = VIEW_FOV
	camera.Parent = viewport
	viewport.CurrentCamera = camera

	-- Where the camera stands, `angle` round the gun from where it starts, and
	-- `closer` of the way in toward it
	local center = box.Position
	local function view(angle: number, closer: number?)
		local turned = CFrame.fromAxisAngle(Vector3.yAxis, angle) * look
		camera.CFrame = CFrame.lookAt(center + turned * distance * (1 - (closer or 0)), center)
	end
	view(0)

	-- Turning while the mouse is over the card, easing back once it leaves, and
	-- the flourish (flourish) laid on top. Stepped only while there is
	-- something to do, and let go of with the card.
	local angle = 0
	local hovered = false
	local stepping = nil
	local flourishFrom = nil
	local connections = {}
	running[card] = connections
	local function step(dt: number)
		if not viewport.Parent or running[card] ~= connections then
			stepping:Disconnect()
			stepping = nil
			return
		end
		if hovered then
			angle = (angle + math.rad(HOVER_SPIN) * dt) % (math.pi * 2)
		else
			-- Back the short way round
			local back = if angle > math.pi then angle - math.pi * 2 else angle
			back -= back * math.min(dt * HOVER_RETURN, 1)
			if math.abs(back) < 1e-3 then
				back = 0
			end
			angle = back % (math.pi * 2)
		end

		-- One whole turn, quick off the mark and settling softly, with a little
		-- push in toward it halfway round
		local extra, closer = 0, 0
		if flourishFrom then
			local t = (os.clock() - flourishFrom) / FLOURISH_TIME
			if t >= 1 then
				flourishFrom = nil
			else
				extra = (1 - (1 - t) ^ 3) * math.pi * 2
				closer = FLOURISH_PUSH * math.sin(math.pi * t)
			end
		end

		view(angle + extra, closer)
		if not hovered and angle == 0 and not flourishFrom then
			stepping:Disconnect()
			stepping = nil
		end
	end
	local function wake()
		if not stepping then
			stepping = RunService.RenderStepped:Connect(step)
		end
	end
	local function hover(on: boolean)
		hovered = on
		wake()
	end
	connections.flourish = function()
		flourishFrom = os.clock()
		wake()
	end
	table.insert(connections, card.MouseEnter:Connect(function()
		hover(true)
	end))
	table.insert(connections, card.MouseLeave:Connect(function()
		hover(false)
	end))
end

local itemViewport = {}

-- The gun `gunId`, from its tier's folder in the guns (equippedItems.gunAsset)
function itemViewport.gun(card: GuiObject, gunId: string)
	show(card, equippedItems.gunAsset(gunId))
end

--[=[
	The gun `gunId` wearing the skin `skinId`, to look at: a copy of it with
	the skin's palette on (gunSkin) -- or, where its tier has no texture for
	that skin, the gun as it is. Only ever this client's own: what a player's
	gun really wears is the server's to put on.
]=]
function itemViewport.skinnedGun(gunId: string, skinId: string?): Instance?
	local gun = equippedItems.gunAsset(gunId)
	local texture = gun and skinId and gunSkin.texture(gunId, skinId)
	if not texture then
		return gun
	end
	local skinned = gun:Clone()
	gunSkin.apply(skinned, texture)
	return skinned
end

-- The gun `gunId` wearing the skin `skinId` (skinnedGun) -- or, with none,
-- as it is
function itemViewport.skin(card: GuiObject, gunId: string, skinId: string?)
	show(card, itemViewport.skinnedGun(gunId, skinId))
end

-- The bomb `bombId`, from Assets.Bombs
function itemViewport.bomb(card: GuiObject, bombId: string)
	local bombs = ReplicatedStorage.Assets:FindFirstChild("Bombs")
	show(card, bombs and bombs:FindFirstChild(bombId))
end

-- The totem `totemId`, from Assets.Totems, seen from its front
function itemViewport.totem(card: GuiObject, totemId: string)
	local totems = ReplicatedStorage.Assets:FindFirstChild("Totems")
	show(card, totems and totems:FindFirstChild(totemId), TOTEM_FRONT)
end

--[=[
	Whatever item the Tool `tool` is -- a bomb, a gun, a totem, by its name --
	as its asset shows it; anything else, as the Tool itself is.
]=]
function itemViewport.tool(card: GuiObject, tool: Tool)
	local assets = ReplicatedStorage.Assets
	local bombs = assets:FindFirstChild("Bombs")
	local bomb = bombs and bombs:FindFirstChild(tool.Name)
	if bomb then
		show(card, bomb)
		return
	end
	-- The Tesla gun too, from the guns' Premium folder
	local gun = equippedItems.gunAsset(tool.Name)
	if gun then
		-- Wearing the skin the server put on this one (gunSkin), as it carries it
		local skin = tool:GetAttribute("SkinTexture")
		if skin then
			local skinned = gun:Clone()
			gunSkin.apply(skinned, skin, tool:GetAttribute("SkinBase"))
			show(card, skinned)
		else
			show(card, gun)
		end
		return
	end
	local totems = assets:FindFirstChild("Totems")
	local totem = totems and totems:FindFirstChild(tool.Name)
	if totem then
		show(card, totem, TOTEM_FRONT)
		return
	end
	show(card, tool)
end

--[=[
	The local player's own, as they have it equipped (equippedItems): "Gun"
	-- of `tier`, 1 to 5 or "T3", else the tier they are at -- in its skin,
	"TeslaGun", "Bomb" or "Totem". Already fetched, so drawn at once. The
	card goes back to its icon where there is none.
]=]
function itemViewport.equipped(card: GuiObject, kind: string, tier: (number | string)?)
	local asset, texture = equippedItems.asset(kind, tier)
	if not asset then
		itemViewport.clear(card)
		return
	end
	if texture then
		local skinned = asset:Clone()
		gunSkin.apply(skinned, texture)
		asset = skinned
	end
	show(card, asset, if kind == "Totem" then TOTEM_FRONT else nil)
end

-- `card`'s model does one quick whole turn, with a little push in toward it:
-- the item in it has just been taken up (an equip in the hotbar)
function itemViewport.flourish(card: GuiObject)
	local state = running[card]
	if state and state.flourish then
		state.flourish()
	end
end

-- Takes `card`'s model away again, its icon shown as it was
function itemViewport.clear(card: GuiObject)
	release(card)
	local viewport = card:FindFirstChild("ItemView", true)
	if viewport then
		local icon = viewport.Parent
		viewport:Destroy()
		if icon and (icon:IsA("ImageLabel") or icon:IsA("ImageButton")) then
			icon.ImageTransparency = 0
		end
	end
end

return itemViewport
