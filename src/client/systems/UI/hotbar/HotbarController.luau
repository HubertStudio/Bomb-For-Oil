--!nonstrict

--[=[
	Keeps Satchel's hotbar packed: an item gone for good -- a totem placed, a
	defence dropped -- takes its slot with it, and every item after it moves
	up one. Totem 4th and tesla gun 5th, the totem placed: the tesla gun is 4th.

	Satchel, like Roblox's own bar, leaves the slot of a lost item empty and
	puts each new item in the first empty slot. So the tools are taken out of
	the backpack and put back in their order, on this client only -- the
	server's backpack is never touched -- and they fill the slots from the
	first again.

	An item replaced -- a bomb or totem swapped for another, the old one gone
	and the new one given straight after -- keeps its slot: one arriving
	within REPLACE_WAIT of one going takes the place it left, as Satchel puts
	it there too. Only a place still empty after that closes up.

	The order is the order the items came in, as Satchel numbers them; one
	dragged elsewhere in the inventory by hand is put back in that order when
	the bar next closes up.
]=]

local Players = game:GetService("Players")

local LocalPlayer = Players.LocalPlayer

-- How long a lost item's place is kept for the one replacing it, seconds
local REPLACE_WAIT = 0.3

local HotbarController = {
	-- Every tool this player holds, in the order they came: a lost one's
	-- place is a hole ({ at = os.clock() }) until filled or closed up
	_order = {},
	_backpack = nil :: Backpack?,
	_character = nil :: Model?,
	-- Set while the tools are being taken out and put back, so that is not
	-- read as them being lost
	_packing = false,
	-- Set while a close-up is waiting on REPLACE_WAIT
	_pending = false,
}

local function isHole(entry): boolean
	return type(entry) == "table"
end

-- Alive, so a tool leaving is lost rather than the character dying with it
function HotbarController:_alive(): boolean
	local character = self._character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

-- A tool come in: into the place of one just lost, if there is one, or last
function HotbarController:_arrived(tool: Instance)
	if not tool:IsA("Tool") or table.find(self._order, tool) then
		return
	end
	local now = os.clock()
	for index, entry in self._order do
		if isHole(entry) and now - entry.at <= REPLACE_WAIT then
			self._order[index] = tool
			return
		end
	end
	table.insert(self._order, tool)
end

-- A tool gone from the backpack or the hands: lost, unless it only moved
-- between the two
function HotbarController:_left(tool: Instance)
	if self._packing or not tool:IsA("Tool") then
		return
	end
	local parent = tool.Parent
	if parent ~= nil and (parent == self._backpack or parent == self._character) then
		return
	end
	local index = table.find(self._order, tool)
	if not index then
		return
	end
	if not self:_alive() then
		table.remove(self._order, index)
		return
	end

	self._order[index] = { at = os.clock() }
	if not self._pending then
		self._pending = true
		task.delay(REPLACE_WAIT, function()
			self._pending = false
			self:_closeUp()
		end)
	end
end

--[=[
	Every place still empty closed up: the tools taken out of the backpack and
	put back in their order, so Satchel numbers them from the first slot
	again. The one in hand is put away first and taken out again after, if it
	is one that moves.
]=]
function HotbarController:_closeUp()
	local order = self._order
	local firstHole = nil
	for index = #order, 1, -1 do
		if isHole(order[index]) then
			table.remove(order, index)
			firstHole = index
		end
	end
	-- Only the last places were empty, or none: nothing after them to move
	if not firstHole or firstHole > #order or not self:_alive() then
		return
	end

	local backpack = self._backpack
	local character = self._character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (backpack and backpack.Parent and humanoid) then
		return
	end

	self._packing = true

	local held = character:FindFirstChildOfClass("Tool")
	local heldAt = held and table.find(order, held)
	if heldAt and heldAt >= firstHole then
		humanoid:UnequipTools()
	else
		held = nil
	end

	-- Out, a frame for Satchel to empty their slots, and back in their order
	-- from the first gap on; the ones before it stay where they are
	local moving = {}
	for index = firstHole, #order do
		local tool = order[index]
		if tool.Parent == backpack then
			tool.Parent = nil
			table.insert(moving, tool)
		end
	end
	task.wait()
	for _, tool in moving do
		if tool.Parent == nil and backpack.Parent then
			tool.Parent = backpack
		end
	end
	task.wait()

	self._packing = false
	if held and held.Parent == backpack and self:_alive() then
		humanoid:EquipTool(held)
	end
end

-- Watches `holder` (the backpack or the character) for tools coming and going
function HotbarController:_watch(holder: Instance)
	for _, child in holder:GetChildren() do
		self:_arrived(child)
	end
	holder.ChildAdded:Connect(function(child)
		self:_arrived(child)
	end)
	holder.ChildRemoved:Connect(function(child)
		self:_left(child)
	end)
end

function HotbarController:onStart()
	-- A new character comes with a new backpack, and its items given afresh
	local function characterAdded(character: Model)
		self._character = character
		self:_watch(character)
	end
	local function backpackAdded(child: Instance)
		if child:IsA("Backpack") then
			table.clear(self._order)
			self._backpack = child
			self:_watch(child)
		end
	end

	LocalPlayer.ChildAdded:Connect(backpackAdded)
	local backpack = LocalPlayer:FindFirstChildOfClass("Backpack")
	if backpack then
		backpackAdded(backpack)
	end
	LocalPlayer.CharacterAdded:Connect(characterAdded)
	if LocalPlayer.Character then
		characterAdded(LocalPlayer.Character)
	end
end

return HotbarController
