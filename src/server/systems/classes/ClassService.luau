--!nonstrict

--[=[
	Classes. Each one gives a single bonus, scaled by its Multiplicator in
	Classes.luau.

	Read once, when a player's data loads: the class is picked in the lobby, so
	it can't change during a round. Until then every multiplier is 1, which is
	why ClassChanged exists -- the speed and health perks are applied on join,
	before the data is in, and have to be applied again once the class is known.

	The systems a class affects ask here rather than keeping their own copy, so
	a class's bonus is decided in one place:
	  ClassService:GetMultiplier(player, "Speed")
]=]

local Players = game:GetService("Players")

local Data = shared("Data")
local Signal = shared("Signal")
local Classes = shared("Classes")

-- The bonus each class gives, keyed by the class id stored in EquippedClass
local EFFECTS = {
	Class1 = "Speed", -- athletic: walk speed
	Class2 = "DefencePrice", -- engineer: the price defences are bought at
	Class3 = "Barrels", -- strong man: petrol carried per barrel
	Class4 = "Dollars", -- entrepreneur: dollars earned
	Class5 = "Regen", -- medic: health regen for every player
	Class6 = "Health", -- tank: max health
	Class7 = "BulletDamage", -- sniper: bullet damage
}

-- Roblox's own regen heals 1% of MaxHealth a second. The medic adds on top of
-- that rather than replacing it, so a Multiplicator of 1.5 heals at 1.5x.
local BASE_REGEN = 0.01
local REGEN_STEP = 1

local ClassService = {
	-- [player] = class id
	_classOf = {},
}

-- Fires (player, classId) once a player's class is known
ClassService.ClassChanged = Signal.new()

function ClassService:GetClass(player: Player?): string?
	return player and self._classOf[player]
end

--[=[
	The multiplier `player` gets for `effect`, or 1 if their class doesn't give
	that bonus. Also 1 for no player, and before their data has loaded.
]=]
function ClassService:GetMultiplier(player: Player?, effect: string): number
	local classId = self:GetClass(player)
	if not classId or EFFECTS[classId] ~= effect then
		return 1
	end

	local class = Classes[classId]
	local multiplier = class and class.Multiplicator

	if type(multiplier) ~= "number" or multiplier <= 0 then
		return 1
	end

	return multiplier
end

--[=[
	The medic bonus the whole server gets: the best medic's, once. Two medics
	don't add together -- a second one only matters if its multiplier is higher.
]=]
function ClassService:_regenMultiplier(): number
	local best = 1

	for player, classId in self._classOf do
		if EFFECTS[classId] == "Regen" and player.Parent then
			best = math.max(best, self:GetMultiplier(player, "Regen"))
		end
	end

	return best
end

function ClassService:_regen()
	local multiplier = self:_regenMultiplier()

	-- The medic's extra healing as a percent of max health a second, for the
	-- health bar to show. Nil with no medic in the server, so it shows nothing.
	local percent = math.floor(BASE_REGEN * (multiplier - 1) * 100 * 100 + 0.5) / 100
	workspace:SetAttribute("MedicRegen", if percent > 0 then percent else nil)

	if multiplier <= 1 then
		return
	end

	-- Only the part above Roblox's own regen, which is still running
	local extra = BASE_REGEN * (multiplier - 1) * REGEN_STEP

	for _, player in Players:GetPlayers() do
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")

		if humanoid and humanoid.Health > 0 and humanoid.Health < humanoid.MaxHealth then
			humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + humanoid.MaxHealth * extra)
		end
	end
end

function ClassService:onInit()
	Data:onReady(function(user)
		local player = user:getInstance()
		local classId = user:get("EquippedClass")

		-- No class: a new player has none until they buy one in the lobby (Schema), and plays without a
		-- class's bonus (GetMultiplier gives 1)
		if classId == nil or classId == "" then
			return
		end

		if type(classId) ~= "string" or not Classes[classId] then
			warn(("[Class] %s has class %s, which isn't in Classes.luau"):format(player.Name, tostring(classId)))
			return
		end

		self._classOf[player] = classId

		if player.Parent then
			player:SetAttribute("Class", classId)

			-- Which bonus the class gives, so the client can show its effects
			-- (a defence's price on its prompt, say) without its own copy of
			-- EFFECTS drifting from this one
			player:SetAttribute("ClassEffect", EFFECTS[classId])
		end

		self.ClassChanged:Fire(player, classId)
	end)

	Players.PlayerRemoving:Connect(function(player)
		self._classOf[player] = nil
	end)
end

function ClassService:onStart()
	task.spawn(function()
		while true do
			task.wait(REGEN_STEP)
			self:_regen()
		end
	end)
end

return ClassService
