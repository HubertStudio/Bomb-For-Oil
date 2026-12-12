--!nonstrict

--[=[
	The hotbar's items as themselves: every slot of Satchel's bar and inventory
	(its BackpackGui) shows the 3D model of the tool in it -- a gun, a bomb, a
	totem, as the shops show them (itemViewport) -- in place of the tool's icon,
	and without the name Satchel writes in a slot that has no icon.

	Satchel is not ours to change, so it is watched from outside: a slot is the
	button holding an "Icon" image and a "ToolName" label, and Satchel writes
	the tool's name into that label whenever it fills or empties the slot. The
	tool is found by that name in the Backpack or the character.
]=]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local itemViewport = shared("itemViewport")

local LocalPlayer = Players.LocalPlayer

-- Satchel's screen, and how long to wait for it before going without
local SATCHEL_GUI = "BackpackGui"
local WAIT = 30
-- A slot named for a tool that isn't there (yet): looked for again every RETRY_EVERY seconds, RETRIES times.
-- The server takes every tool out and puts them back to keep the hotbar in order (GunsService), and a
-- slot that gets the same tool back keeps its name, so nothing else would tell it to look again.
local RETRY_EVERY = 0.25
local RETRIES = 12

local HotbarViewportController = {
	-- [slot] = the tool it shows now -- the tool itself, not its name: a new
	-- copy of the same gun, after a respawn, is drawn afresh
	_showing = setmetatable({}, { __mode = "k" }),
	-- [slot] = what turns its model when its tool is equipped
	_equipWatch = setmetatable({}, { __mode = "k" }),
	-- [slot] = what redraws its model when the server changes its gun's skin
	_skinWatch = setmetatable({}, { __mode = "k" }),
	-- [slot] = what looks again once its tool is gone -- replaced by a new copy
	-- of itself, say, which Satchel may leave the slot's name the same for
	_goneWatch = setmetatable({}, { __mode = "k" }),
	-- [slot] = looks left for its named tool (RETRIES)
	_retries = setmetatable({}, { __mode = "k" }),
}

-- What a slot draws for `tool`: a premium gun (the Tesla gun, Assets.Guns.Premium) as its asset in Assets,
-- not the player's own copy. itemViewport draws the tier guns, bombs and totems from Assets itself, but
-- anything else from the copy, and a copy sitting in the Backpack has its welds unsolved: its parts lie
-- where they were sent, hundreds of studs apart once the server has put it back (GunsService's hotbar
-- order), so the slot's camera framed all that and the gun was too small to see.
local function shownFor(tool: Tool): Instance
	local guns = ReplicatedStorage:FindFirstChild("Assets") and ReplicatedStorage.Assets:FindFirstChild("Guns")
	local premium = guns and guns:FindFirstChild("Premium")
	local template = premium and premium:FindFirstChild(tool.Name)
	return if template and template:IsA("Tool") then template else tool
end

-- The tool called `name` the player has, in the Backpack or in hand
local function toolNamed(name: string): Tool?
	for _, holder in { LocalPlayer:FindFirstChildOfClass("Backpack"), LocalPlayer.Character } do
		local tool = holder and holder:FindFirstChild(name)
		if tool and tool:IsA("Tool") then
			return tool
		end
	end
	return nil
end

-- Shows in `slot` the tool Satchel has put in it, or nothing once it is empty
function HotbarViewportController:_refresh(slot: GuiObject, label: TextLabel)
	local name = label.Text
	local tool = if name ~= "" then toolNamed(name) else nil
	-- Just put back and its parts not all here yet: nothing to draw, so looked for again (RETRIES)
	if tool and not tool:FindFirstChildWhichIsA("BasePart", true) then
		tool = nil
	end
	if tool ~= nil and self._showing[slot] == tool then
		return
	end

	for _, watches in { self._equipWatch, self._skinWatch, self._goneWatch } do
		local watch = watches[slot]
		if watch then
			watch:Disconnect()
			watches[slot] = nil
		end
	end

	if not tool then
		self._showing[slot] = nil
		itemViewport.clear(slot)
		label.TextTransparency = 0
		-- Named but not found: it may be on its way back into the Backpack
		local left = self._retries[slot] or RETRIES
		if name ~= "" and left > 0 then
			self._retries[slot] = left - 1
			task.delay(RETRY_EVERY, self._refresh, self, slot, label)
		end
		return
	end

	self._showing[slot] = tool
	itemViewport.tool(slot, shownFor(tool))
	-- Nothing came out of it (its model still arriving): drawn again in a moment
	local view = slot:FindFirstChildWhichIsA("ViewportFrame", true)
	local left = self._retries[slot] or RETRIES
	if not (view and view:FindFirstChildWhichIsA("Model")) and left > 0 then
		self._retries[slot] = left - 1
		self._showing[slot] = nil
		task.delay(RETRY_EVERY, self._refresh, self, slot, label)
	else
		self._retries[slot] = nil
	end
	-- The model says what it is: no name written over it
	label.TextTransparency = 1

	-- Taken up: the model in its slot gives a quick turn
	self._equipWatch[slot] = tool.Equipped:Connect(function()
		itemViewport.flourish(slot)
	end)
	-- A gun shows the skin the server put on it (itemViewport.tool), and again
	-- whenever the server changes it -- a skin put on in the shop
	self._skinWatch[slot] = tool:GetAttributeChangedSignal("SkinTexture"):Connect(function()
		itemViewport.tool(slot, shownFor(tool))
	end)
	self._goneWatch[slot] = tool.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
			self._retries[slot] = nil
			task.defer(self._refresh, self, slot, label)
		end
	end)
end

-- A slot: the button with Satchel's Icon and ToolName in it
function HotbarViewportController:_watchSlot(slot: GuiObject)
	local label = slot:FindFirstChild("ToolName")
	if not (label and label:IsA("TextLabel")) then
		return
	end
	label:GetPropertyChangedSignal("Text"):Connect(function()
		-- Satchel names the slot before the tool is always where it can be found
		self._retries[slot] = nil
		task.defer(self._refresh, self, slot, label)
	end)
	self:_refresh(slot, label)
end

function HotbarViewportController:onInit() end

function HotbarViewportController:onStart()
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")
	local gui = playerGui:WaitForChild(SATCHEL_GUI, WAIT)
	if not gui then
		warn(("[Hotbar] no %s (Satchel) in PlayerGui: the hotbar keeps its icons"):format(SATCHEL_GUI))
		return
	end

	local function consider(icon: Instance)
		if icon.Name == "Icon" and icon:IsA("ImageLabel") then
			local slot = icon.Parent
			if slot and slot:IsA("GuiButton") and slot:FindFirstChild("ToolName") then
				self:_watchSlot(slot)
			end
		end
	end
	for _, descendant in gui:GetDescendants() do
		consider(descendant)
	end
	gui.DescendantAdded:Connect(consider)
end

return HotbarViewportController
