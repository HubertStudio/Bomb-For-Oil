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

local itemViewport = shared("itemViewport")

local LocalPlayer = Players.LocalPlayer

-- Satchel's screen, and how long to wait for it before going without
local SATCHEL_GUI = "BackpackGui"
local WAIT = 30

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
}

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

-- `tool` in `slot`: its still picture (itemViewport.still), or its 3D model
-- where it has none -- a live view costs the GPU every frame it is up
local function showTool(slot: GuiObject, tool: Tool)
	if not itemViewport.still(slot, tool) then
		itemViewport.tool(slot, tool)
	end
end

-- Shows in `slot` the tool Satchel has put in it, or nothing once it is empty
function HotbarViewportController:_refresh(slot: GuiObject, label: TextLabel)
	local name = label.Text
	local tool = if name ~= "" then toolNamed(name) else nil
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
		return
	end

	self._showing[slot] = tool
	showTool(slot, tool)
	-- The model says what it is: no name written over it
	label.TextTransparency = 1

	-- Taken up: the model in its slot gives a quick turn
	self._equipWatch[slot] = tool.Equipped:Connect(function()
		itemViewport.flourish(slot)
	end)
	-- A gun shows the skin the server put on it (itemViewport.tool), and again
	-- whenever the server changes it -- a skin put on in the shop
	self._skinWatch[slot] = tool:GetAttributeChangedSignal("SkinTexture"):Connect(function()
		showTool(slot, tool)
	end)
	self._goneWatch[slot] = tool.AncestryChanged:Connect(function(_, parent)
		if parent == nil then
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
