--!nonstrict
--[=[
	One of the lobby's gear shops (guns, bombs, totems, classes), shown in the new UI: a gear screen
	(ReplicatedStorage.UI.Screens.<Screen>, built on GearPanel) opened by walking into its stall (the world model
	tagged <PromptTag> marks the square: its WalkIn attribute, see _walkIn), or from a ProximityPrompt on that
	model when it has no WalkIn. While it's open the camera stands at the podium (Assets.Shop.ForUi), where the
	character clone shows what's picked, with the clone at the left quarter of the screen and the screen docked
	on the right; the player can turn the podium by dragging. The camera frames the figure, feet to head,
	in the middle of the space the screen's panel leaves free, at any screen size (_target). Closing the screen puts the camera back behind the
	character and turns the prompt on again.

	gearShop.new({
		Screen = "Bombs",          the new UI's screen
		PromptTag = "BombPrompt",  tag of the shop's world model (the prompt goes on its PrimaryPart)
		Kind = "Bomb",             what a row's label says when the screen has no tiers
		PromptEvents = "Bombs",    fires ShopPromptShown/Hidden(name, position) for the shop's NPC (or nil)
		Headroom = 2,              studs of room over the head in the camera's frame (for what's held up high)
		Fill = 0.6,                the figure's share of the screen's height (FILL)
		FigureY = 0.5,             where the figure's middle sits, from the top of the screen (0.5 is the middle)
		Badge = "Weapons",         the HUD play bar button whose up-arrow badge shows while there's something here
		                           the player can afford and doesn't own (HUD.setBadge)
		Items = function() -> { GearPanel item },
		Tiers = { ... }?,          the screen's tier tabs (GearPanel Tiers)
		Source = { owns, equipped, money, buy, equip, inspect?, preview?, tier? },  (GearPanel Source)
		OnOpen = function(panel)?,  the camera is at the podium: dress the clone
		OnClose = function()?,      the camera is back: undress it
		HeldLights = { Key = {...}, ... }?,  the lights aim at what the copy holds, not at the figure, with these
		                           changes to LIGHTS (the Weapons shop: the gun, not the player, is what's on show)
	})
	shop:init()    from the controller's onInit (makes the prompt)
	shop:start()   from its onStart (loads the rows; waits for the new UI to start)
	shop:refresh() when the player's data changes
	gearShop.open("Weapons")   opens a shop from anywhere (the HUD's buttons), its screen's name
]=]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Observers = shared("Observers")
local HudController = shared("HudController")
local shopCamera = shared("shopCamera")
local Players = shared("Players")
local Trove = shared("Trove")
local Meteor = shared("Meteor")
local FOVController = shared("FOVController")

local LocalPlayer = Players.LocalPlayer

-- The shop camera's framing: the figure on the podium (feet to head, with BELOW studs of the podium under it and
-- ABOVE of room over the head) fills FILL of the screen's height, seen from PITCH degrees above level and YAW
-- degrees round to one side (a three-quarter view), in the middle of the space left of the screen's panel.
-- While a shop is open the view is narrowed to LENS of its field of view (SHOP_FOV, the zoomed-out view's, see
-- CameraFovController): a longer lens from further back, so the figure isn't bulged by a wide angle up close.
local FILL = 0.6
local PITCH = 10
local YAW = -18
local LENS = 0.75
local SHOP_FOV = 70
-- Seconds into the camera's move when it cuts to the shop (shopCamera's DIVE_TIME): the lens changes there
local CUT = 0.14

-- Lights on the podium while a shop is open, so the figure reads against the night. They stay by the podium all
-- the time (it sits under the map, where only the shop camera looks): Roblox takes a few seconds to bring in a
-- light that arrives from far away, so they're put there as soon as the podium exists and only nudged to fit when
-- a shop opens. (The lobby's Bloom only glows what's really bright: threshold 1.4.)
-- (2026-12-04, picked by Axel from six tests, "B": the lobby's own TOTEMS/BOMBS display lights at half scale, so
-- the shop looks like the lobby. A key straight from the camera washed the studs flat; this amber spot stands
-- above and in front of the figure and casts shadows, which brings out the studs' relief. A warm glow from above
-- (the display's billboard lamp) and a faint amber glow from below (its base lamp) round it off. The backdrop's
-- own SurfaceLight is off: it lit the figure flat from behind.)
-- Offsets are studs from the figure's middle: Side (to the camera's right), Up, Front (toward the camera).
local LIGHTS = {
	Key = { Kind = "SpotLight", Color = Color3.fromRGB(255, 201, 60), Brightness = 2.5, Range = 17, Angle = 70, Shadows = true, Side = 0, Up = 5, Front = 6 },
	Top = { Kind = "PointLight", Color = Color3.fromRGB(245, 207, 152), Brightness = 1, Range = 10, Side = 0, Up = 5.5, Front = 0 },
	Base = { Kind = "PointLight", Color = Color3.fromRGB(255, 158, 47), Brightness = 0.5, Range = 8, Side = 0, Up = -3, Front = 0 },
}
-- (The first time the camera reaches the podium, Roblox takes a couple of seconds to fill in its lighting round
-- the camera, so the lights come up then; after that they're there at once.)
local BELOW = 0.9
local ABOVE = 0.45
-- How tall the figure is when there's no character copy to measure: an R6 character, and a totem's height
local FIGURE = 5

-- Half a part's height, whichever way it's turned
local function halfHeight(part: BasePart): number
	local cframe, size = part.CFrame, part.Size
	return (math.abs(cframe.RightVector.Y) * size.X
		+ math.abs(cframe.UpVector.Y) * size.Y
		+ math.abs(cframe.LookVector.Y) * size.Z) / 2
end

local gearShop = {}
gearShop.__index = gearShop

-- Every shop, by its screen's name
gearShop.shops = {}

-- Opens a shop from anywhere (the HUD's buttons): its screen, the camera at the podium, as its prompt does.
function gearShop.open(screen: string)
	local shop = gearShop.shops[screen]
	if shop then
		shop:_show()
	end
end

function gearShop.new(def)
	local self = setmetatable({}, gearShop)
	self._def = def
	self._trove = Trove.new()
	self._prompt = nil
	self._character = nil
	self._open = false
	self.Panel = nil
	self.Manager = nil
	gearShop.shops[def.Screen] = self
	return self
end

-- Where the camera stands to show the podium, framed for this screen size and this shop's panel.
function gearShop:_target(): (CFrame?, Vector3?)
	local model = HudController._shopModel
	local podium = model and model.PrimaryPart
	if not podium then
		return nil
	end
	local camera = workspace.CurrentCamera

	-- The figure: from the podium's top (its feet) to the top of the copy's head
	local feet = podium.Position.Y + halfHeight(podium)
	local height = FIGURE
	local head = HudController._clone and HudController._clone:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		height = math.max(head.Position.Y + head.Size.Y / 2 - feet, FIGURE * 0.6)
	end
	local bottom, top = feet - BELOW, feet + height + (self._def.Headroom or ABOVE)
	local middle = Vector3.new(podium.Position.X, (bottom + top) / 2, podium.Position.Z)

	-- Looking at it from the front of the podium (its -Z side), a little round and from a little above
	local turn = CFrame.Angles(0, math.rad(YAW), 0) * CFrame.Angles(-math.rad(PITCH), 0, 0)
	local facing = CFrame.lookAt(Vector3.zero, Vector3.new(0, 0, 1)) * turn
	local vFOV = math.rad(SHOP_FOV * LENS)
	local distance = ((top - bottom) / (self._def.Fill or FILL)) / (2 * math.tan(vFOV / 2))
	local view = facing + middle - facing.LookVector * distance

	-- Sideways, so the figure stands in the middle of the space the panel leaves on the left: half way to the
	-- panel's left edge (a quarter of the way across when the screen isn't up yet)
	local viewport = camera.ViewportSize
	local x = viewport.X * 0.25
	-- (A screen with a Stage frame, its panels either side, puts the figure in the middle of that instead.)
	local gui = self.Manager and self.Manager:Get(self._def.Screen)
	local stage = gui and gui:FindFirstChild("Stage", true)
	local holder = gui and gui:FindFirstChild("Holder", true)
	if stage and stage.AbsoluteSize.X > 0 then
		x = stage.AbsolutePosition.X + stage.AbsoluteSize.X / 2
	elseif holder and holder.AbsoluteSize.X > 0 then
		x = math.max(holder.AbsolutePosition.X, viewport.X * 0.3) / 2
	end
	local ndc = x / viewport.X * 2 - 1
	local aspect = viewport.X / viewport.Y
	local halfHeight = distance * math.tan(vFOV / 2)
	local halfWidth = halfHeight * aspect
	-- Up or down, so its middle sits at FigureY of the way down the screen
	local ndcY = 1 - 2 * (self._def.FigureY or 0.5)
	return view * CFrame.new(-ndc * halfWidth, -ndcY * halfHeight, 0), middle
end

-- An anchored, invisible, untouchable part holding a light, at `cframe`.
local function lightPart(name: string, cframe: CFrame, parent: Instance): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Size = Vector3.one * 0.2
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = cframe
	part.Parent = parent
	return part
end

-- The middle of what the podium's copy holds (HudController.equipToolOnClone puts it in the copy with a Handle),
-- or nil when it holds nothing
local function heldMiddle(): Vector3?
	local clone = HudController._clone
	if not clone then
		return nil
	end
	for _, child in clone:GetChildren() do
		if child:FindFirstChild("Handle") and not child:IsA("Accessory") then
			local low, high
			for _, part in child:GetDescendants() do
				if part:IsA("BasePart") and part.Transparency < 1 then
					low = if low then low:Min(part.Position) else part.Position
					high = if high then high:Max(part.Position) else part.Position
				end
			end
			if low then
				return (low + high) / 2
			end
		end
	end
	return nil
end

-- Light `name`'s settings for this shop: LIGHTS, with the shop's HeldLights changes while it aims at a held item
function gearShop:_lightDef(name: string, held: boolean)
	local changes = held and self._def.HeldLights and self._def.HeldLights[name]
	if not changes then
		return LIGHTS[name]
	end
	local def = table.clone(LIGHTS[name])
	for key, value in changes do
		def[key] = value
	end
	return def
end

-- The podium's lights, placed for a camera at `view` showing a figure whose middle is `middle` (made the first
-- time). A shop with HeldLights aims them at what the copy holds instead, when it holds something.
function gearShop:_placeLights(view: CFrame, middle: Vector3)
	local lights = gearShop._lights
	if not lights then
		local folder = Instance.new("Folder")
		folder.Name = "ShopLights"
		lights = {}
		for name, def in LIGHTS do
			local light = Instance.new(def.Kind)
			light.Name = name
			if def.Angle then
				light.Face = Enum.NormalId.Front
				light.Angle = def.Angle
			end
			-- (A shadow-casting light takes a few seconds to show after the camera jumps from far away: these are by
			-- the podium from the start, see _warmLights)
			light.Color, light.Brightness, light.Range, light.Shadows = def.Color, def.Brightness, def.Range, def.Shadows == true
			light.Parent = lightPart(name, CFrame.identity, folder)
			lights[name] = light
		end
		folder.Parent = workspace
		gearShop._lights = lights
		-- The backdrop's own SurfaceLight lit the figure flat from behind: these three do the job now
		local backdrop = HudController._shopModel and HudController._shopModel:FindFirstChild("Part")
		local glow = backdrop and backdrop:FindFirstChildWhichIsA("SurfaceLight")
		if glow then
			glow.Enabled = false
		end
	end
	local held = if self._def.HeldLights then heldMiddle() else nil
	local aim = held or middle
	self._lightsAim = aim
	-- Each light stands at its offset from what it aims at, in the camera's directions (the lights are shared by
	-- every shop, so each shop sets them as it wants them)
	for name in LIGHTS do
		local def = self:_lightDef(name, held ~= nil)
		local light = lights[name]
		light.Brightness, light.Range, light.Shadows = def.Brightness, def.Range, def.Shadows == true
		if def.Angle then
			light.Angle = def.Angle
		end
		light:SetAttribute("Brightness", def.Brightness)
		local at = aim + view.RightVector * def.Side + Vector3.yAxis * def.Up - view.LookVector * def.Front
		light.Parent.CFrame = CFrame.lookAt(at, aim)
	end
end

-- While a HeldLights shop is open, its lights follow what the copy holds: a new item picked, or the podium
-- turned by the player, moves them along with it.
local FOLLOW_EVERY = 0.2
local FOLLOW_MOVE = 0.2
function gearShop:_followHeld(view: CFrame, middle: Vector3)
	if not self._def.HeldLights then
		return
	end
	task.spawn(function()
		while self._open do
			task.wait(FOLLOW_EVERY)
			local aim = heldMiddle() or middle
			if self._open and (not self._lightsAim or (aim - self._lightsAim).Magnitude > FOLLOW_MOVE) then
				self:_placeLights(view, middle)
			end
		end
	end)
end

-- Roblox only starts drawing a light once one of its properties changes while the camera is near it, and takes
-- a moment after the camera arrives to be ready: so for the first seconds of a shop being open, the lights'
-- brightness is nudged by a hair every half second.
function gearShop:_wakeLights()
	local lights = gearShop._lights
	if not lights then
		return
	end
	task.spawn(function()
		for step = 1, 6 do
			task.wait(0.5)
			if not self._open then
				return
			end
			local hair = if step % 2 == 0 then 0 else 0.001
			for name, def in LIGHTS do
				lights[name].Brightness = (lights[name]:GetAttribute("Brightness") or def.Brightness) + hair
			end
		end
	end)
end

-- The lights by the podium from the start, once it exists (HudController makes it with the first character).
function gearShop:_warmLights()
	if gearShop._warming then
		return
	end
	gearShop._warming = true
	task.spawn(function()
		while not (HudController._shopModel and HudController._shopModel.PrimaryPart) do
			task.wait(0.5)
		end
		local view, middle = self:_target()
		if view and middle and not gearShop._lights then
			self:_placeLights(view, middle)
		end
	end)
end

-- The camera at the podium, lit.
function gearShop:_openWall()
	local view, middle = self:_target()
	if view and middle then
		self:_placeLights(view, middle)
		self:_wakeLights()
		self:_followHeld(view, middle)
	end
	-- and taken there: the view leans in, cuts and settles (shopCamera)
	shopCamera.open(view)
	-- Roblox works out lighting round the camera's Focus: on the podium, so its lights are drawn
	if middle then
		workspace.CurrentCamera.Focus = CFrame.new(middle)
	end
	Meteor:Fire("EnableRotation", true)
	-- The longer lens, from the cut on (hidden by it)
	if self._lens then
		self._lens:Destroy()
	end
	local lens = FOVController:CreateFOV()
	self._lens = lens
	task.delay(CUT, function()
		if self._lens == lens then
			lens.Value.Value = LENS
		end
	end)
end

-- The camera back behind the character.
function gearShop:_closeWall()
	local root = self._character and self._character:FindFirstChild("HumanoidRootPart")
	local camera = workspace.CurrentCamera
	if root then
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = root.CFrame * CFrame.new(0, 6, 12)
	end
	camera.CameraType = Enum.CameraType.Custom
	shopCamera.close()
end

function gearShop:_show()
	if self._open or not self.Manager then
		return
	end
	self._open = true
	if self._prompt then
		self._prompt.Enabled = false
	end
	self.Manager:Show(self._def.Screen)
	self:_openWall()
	if self._def.OnOpen then
		self._def.OnOpen(self.Panel)
	end
end

function gearShop:_closed()
	if not self._open then
		return
	end
	self._open = false
	if self._prompt then
		self._prompt.Enabled = true
	end
	self:_closeWall()
	-- Back to the player's own field of view, as the camera cuts back to them
	if self._lens then
		self._lens:Destroy()
		self._lens = nil
	end
	if self._def.OnClose then
		self._def.OnClose()
	end
	Meteor:Fire("EnableRotation", false)
end

-- A walk-in stall (its model has a WalkIn attribute: how far its square reaches from its middle, in studs, along
-- WalkInAlong and across it): the shop opens as the player steps into the square. Having opened, it waits for
-- them to step out again before it can open again, so closing it while still standing there doesn't reopen it.
-- Near enough to see the stall (NEAR), its NPC turns to them as it did for the prompt (PromptEvents).
local WALK_IN_HEIGHT = 6
local NEAR = 15
function gearShop:_walkIn(model: Model)
	local def = self._def
	local root = model.PrimaryPart
	local reach = model:GetAttribute("WalkIn")
	local along = model:GetAttribute("WalkInAlong") or Vector3.xAxis
	local across = Vector3.new(along.Z, 0, -along.X)
	local armed, near = true, false
	return RunService.Heartbeat:Connect(function()
		local character = self._character
		local hrp = character and character:FindFirstChild("HumanoidRootPart")
		if not (hrp and root.Parent) then
			return
		end
		local offset = hrp.Position - root.Position
		local inside = math.abs(offset:Dot(along)) < reach
			and math.abs(offset:Dot(across)) < reach
			and math.abs(offset.Y) < WALK_IN_HEIGHT
		if inside and armed and not self._open then
			armed = false
			self:_show()
		elseif not inside then
			armed = true
		end
		if def.PromptEvents then
			local isNear = Vector3.new(offset.X, 0, offset.Z).Magnitude < NEAR
			if isNear ~= near then
				near = isNear
				Meteor:Fire(if near then "ShopPromptShown" else "ShopPromptHidden", def.PromptEvents, model:GetPivot().Position)
			end
		end
	end)
end

function gearShop:init()
	local def = self._def
	Observers.observeTag(def.PromptTag, function(model)
		if model:GetAttribute("WalkIn") and model.PrimaryPart then
			local watch = self:_walkIn(model)
			return function()
				watch:Disconnect()
			end
		end
		self._prompt = Instance.new("ProximityPrompt", model.PrimaryPart)
		-- Half again Roblox's default reach of 10 studs; it says which shop it opens
		self._prompt.MaxActivationDistance = 15
		self._prompt.ActionText = "Open"
		self._prompt.ObjectText = def.Screen
		self._trove:Connect(self._prompt.Triggered, function()
			self:_show()
		end)
		if def.PromptEvents then
			-- Walked up to the shop, or away again: its NPC turns to face the player, or back to idling
			-- (AnimNpcController)
			self._trove:Connect(self._prompt.PromptShown, function()
				Meteor:Fire("ShopPromptShown", def.PromptEvents, model:GetPivot().Position)
			end)
			self._trove:Connect(self._prompt.PromptHidden, function()
				Meteor:Fire("ShopPromptHidden", def.PromptEvents, model:GetPivot().Position)
			end)
		end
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

function gearShop:start()
	local def = self._def
	workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
		local target, middle = nil, nil
		if self._open then
			target, middle = self:_target()
		end
		if target and workspace.CurrentCamera.CameraType == Enum.CameraType.Scriptable then
			workspace.CurrentCamera.CFrame = target
			if middle then
				self:_placeLights(target, middle)
			end
		end
	end)
	local UI = ReplicatedStorage:WaitForChild("UI")
	self.Manager = require(UI:WaitForChild("App")).await()
	self:_warmLights()
	self.Panel = require(UI.Screens:WaitForChild(def.Screen)).Panel
	self._items = def.Items()
	self.Panel:Load({ Kind = def.Kind, Items = self._items, Tiers = def.Tiers, Source = def.Source })
	self:_badge()
	-- However the screen closes (its X, or another screen opening over it), the camera comes back.
	self.Manager:Watch(def.Screen, function(open)
		if not open then
			self:_closed()
		end
	end)
end

function gearShop:refresh()
	if self.Panel then
		self.Panel:Refresh()
	end
	self:_badge()
end

-- The HUD button's up-arrow badge: on while there's something here the player can afford and doesn't own.
function gearShop:_badge()
	local def = self._def
	if not def.Badge or not self._items then
		return
	end
	local money = def.Source.money() or 0
	local locked = def.Source.locked
	local any = false
	for _, item in self._items do
		-- (not what's in a tier the player hasn't unlocked: they can't buy it)
		local open = not (locked and item.Tier and locked(item.Tier))
		if open and item.Price and item.Price <= money and not def.Source.owns(item) then
			any = true
			break
		end
	end
	require(ReplicatedStorage.UI.Screens.HUD).setBadge(def.Badge, any)
end

-- The picture a gear row's 3D model is drawn in (itemViewport looks for "Icon"): the row's item image, grown
-- to fill its art box, since a model reads smaller than a cut-out picture of it.
function gearShop.iconOf(row: GuiObject): GuiObject
	local icon = row.Art:FindFirstChild("Icon") or row.Art.Item
	icon.Name = "Icon"
	icon.AnchorPoint = Vector2.new(0.5, 0.5)
	icon.Position = UDim2.fromScale(0.5, 0.5)
	icon.Size = UDim2.fromScale(0.96, 0.95)
	return icon
end

-- Whether a list holds a value.
function gearShop.has(list, value): boolean
	return type(list) == "table" and table.find(list, value) ~= nil
end

-- Request an Rpc, then call onSuccess(); failures are only warned about, as in the old shops.
function gearShop.request(rpc, onSuccess, ...)
	rpc:Request(...)
		:andThen(function(success)
			if success then
				if onSuccess then
					onSuccess()
				end
			else
				warn("[Shop] the server turned the request down")
			end
		end)
		:catch(function(err)
			warn("[Shop] request failed:", err)
		end)
end

-- The catalog's entries, in the shop's order: the premium ones (Premium, sold for Robux) first (the user, 11-22:
-- "show premium items first, and then the others"), then by their Order, then their ids.
function gearShop.sorted(entries)
	local list = {}
	for id, entry in entries do
		table.insert(list, { Id = entry.Id or id, Entry = entry })
	end
	table.sort(list, function(a, b)
		local pa, pb = a.Entry.Premium == true, b.Entry.Premium == true
		if pa ~= pb then
			return pa
		end
		local oa, ob = a.Entry.Order or math.huge, b.Entry.Order or math.huge
		if oa ~= ob then
			return oa < ob
		end
		local na, nb = tonumber(string.match(a.Id, "%d+")) or 0, tonumber(string.match(b.Id, "%d+")) or 0
		return if na ~= nb then na < nb else a.Id < b.Id
	end)
	return list
end

-- The shop rows `items` (GearPanel items) put in the order a list shows them, in place (the user, 12-04): the
-- premium ones first (as gearShop.sorted), then -- when `byRarity` -- by rarity, Common to Mythic
-- (RarityConfig.rank; no rarity after them all), then by price, cheapest first (no price last); items still level
-- keep the order they came in. Bombs, skins and classes sort by rarity; totems by price alone.
local RarityConfig = shared("RarityConfig")
function gearShop.order(items, byRarity: boolean?)
	local before = {}
	for i, item in items do
		before[item] = i
	end
	table.sort(items, function(a, b)
		local pa, pb = a.Premium == true, b.Premium == true
		if pa ~= pb then
			return pa
		end
		if byRarity then
			local ra, rb = RarityConfig.rank(a.Rarity), RarityConfig.rank(b.Rarity)
			if ra ~= rb then
				return ra < rb
			end
		end
		local ca = if type(a.Price) == "number" then a.Price else math.huge
		local cb = if type(b.Price) == "number" then b.Price else math.huge
		if ca ~= cb then
			return ca < cb
		end
		return before[a] < before[b]
	end)
	return items
end

-- A number for a row's stat, or nil when the item doesn't have one ("-").
function gearShop.number(value): number?
	return tonumber(value)
end

return gearShop
