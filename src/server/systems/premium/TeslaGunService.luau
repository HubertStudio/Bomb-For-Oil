--!nonstrict

--[=[
	The premium Tesla gun.

	Owned is a saved TeslaGun = true on the player's data: set by the lobby
	once its Game Pass is owned, and here too -- bought in the HUD's shop
	(PassShopController; the user, 12-03), or found owned as the player
	joins -- as the lobby sets it (TeslaGunConfig). An owner is handed a
	copy of ServerStorage.Guns.Premium.TeslaGun every time they spawn -- the
	start of a round, and every respawn or revive after it, since dying empties
	the backpack -- the same way GunsService hands out the equipped guns. Granted
	mid-round, it is handed over there and then.

	Shooting it is not the blaster's: it fires the tesla tower's chain
	lightning. The shooter's client (TeslaGunController) sends the zombie its
	crosshair is on -- cast against the models it draws, so height counts and
	aiming over their heads strikes nothing. The server checks that zombie is
	alive, in range and roughly where the aim points, strikes it, forks
	from it through the zombies around it exactly as the tower does -- each tier
	arcing to the nearest unhit ones, the damage falling off -- and tells every
	client the links, which they draw from the gun's muzzle. An owner of the 2x
	Bullet Damage pass strikes twice as hard, the whole chain
	(DoubleDamagePassService).

	Its numbers come off the tool, so the asset is where it is tuned:
	  damage, range, rateOfFire   the blaster's own attributes (rateOfFire is
	                              shots a minute)
	  ChainBranches, ChainDepth,  the fork, as the tower's; any left off the
	  ChainFalloff, ChainRange    tool fall back to the tesla tower's config
]=]

local ServerStorage = game:GetService("ServerStorage")

local Users = shared("Data")
local OnboardingPhase = shared("OnboardingPhase")
local Net = shared("Net")
local NPCService = shared("NPCService")
local TeslaTowerConfig = shared("TeslaTowerConfig")
local TeslaGunConfig = shared("TeslaGunConfig")
local Store = shared("Store")
local DoubleDamagePassService = shared("DoubleDamagePassService")
local toPlayer = shared("toPlayer")

local ns = Net.Server("TeslaGun")
-- Client -> server: (tool, camera CFrame) the trigger was pulled
local shootEvent = ns:Event("Shoot")
-- Server -> every client: (shooter, tool, links) a strike to draw
local chainEvent = ns:Event("Chain")

-- Used for what the tool does not say: the tesla tower's own numbers -- its
-- cadence, and its damage per strike (the config's damage spread across the
-- strikes in a second, as Turret does) -- so out of the box it hits exactly
-- like the tower
local TOWER = TeslaTowerConfig.Capacity[1]
local DEFAULT_RATE_OF_FIRE = TOWER.firerate * 60 -- shots a minute
local DEFAULT_DAMAGE = TOWER.damage / TOWER.firerate
local DEFAULT_RANGE = 60

-- How far off the line of aim, in degrees across the ground, the zombie a
-- client says it hit may be. Only a sanity check -- the client cast against
-- the real models -- so loose: a big zombie up close spans a wide angle.
local AIM_CONE = math.rad(35)

-- How far from the shooter's head the aim may claim to start, in studs
local MAX_ORIGIN_DRIFT = 12

-- A shot sooner than this share of the gun's interval after the last is
-- refused -- a little slack for network jitter
local RATE_SLACK = 0.8

local FIELD = "TeslaGun"

-- Marked on the copy handed out, so a second one is never given
local MARK = "IsTeslaGun"

-- Seconds after a spawn before it is handed over (see onStart)
local GIVE_DELAY = 0.25

local TeslaGunService = {}

local function template(): Tool?
	local guns = ServerStorage:FindFirstChild("Guns")
	local premium = guns and guns:FindFirstChild("Premium")
	local gun = premium and premium:FindFirstChild("TeslaGun")
	if not gun then
		warn("[TeslaGun] no ServerStorage.Guns.Premium.TeslaGun")
		return nil
	end
	return gun
end

-- Whether `player` already carries one, in hand or in the backpack
local function carries(player: Player): boolean
	for _, holder in { player.Character, player:FindFirstChildOfClass("Backpack") } do
		if holder then
			for _, tool in holder:GetChildren() do
				if tool:IsA("Tool") and tool:GetAttribute(MARK) then
					return true
				end
			end
		end
	end
	return false
end

-- Into the backpack of an owner with a living character, once
local function give(user)
	if user:get(FIELD) ~= true then
		return
	end
	-- None while the Cutscene place's cutscene plays: the gun in hand there is
	-- the cutscene's own (CutsceneService)
	if OnboardingPhase.isCutscene() then
		return
	end

	local player = user:getInstance()

	local character = player and player.Character
	local backpack = player and player:FindFirstChildOfClass("Backpack")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not (backpack and humanoid and humanoid.Health > 0) then
		return
	end

	if carries(player) then
		return
	end

	local gun = template()
	if not gun then
		return
	end

	local copy = gun:Clone()
	copy:SetAttribute(MARK, true)
	copy.Parent = backpack
end

-- os.clock() of each player's last accepted shot
local lastShot: { [Player]: number } = {}

-- Numbers off the tool, falling back on the defaults and the tower's chain
local function stats(tool: Tool)
	local chain = TeslaTowerConfig.Chain or {}
	local function number(name: string, fallback: number): number
		local value = tool:GetAttribute(name)
		return if type(value) == "number" then value else fallback
	end
	return {
		damage = number("damage", DEFAULT_DAMAGE),
		range = number("range", DEFAULT_RANGE),
		rateOfFire = math.max(number("rateOfFire", DEFAULT_RATE_OF_FIRE), 1),
		branches = number("ChainBranches", chain.branches or 2),
		depth = number("ChainDepth", chain.depth or 3),
		falloff = number("ChainFalloff", chain.falloff or 0.5),
		jump = number("ChainRange", chain.range or 18),
	}
end

-- Angle across the ground between `direction` and the way to `to` from `from`
local function flatAngle(from: Vector3, direction: Vector3, to: Vector3): number?
	local a = Vector3.new(direction.X, 0, direction.Z)
	local b = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	if a.Magnitude < 1e-4 or b.Magnitude < 1e-4 then
		return nil
	end
	return math.acos(math.clamp(a.Unit:Dot(b.Unit), -1, 1))
end

--[=[
	One pull of the trigger from `player`, aimed along `aim`: strikes the zombie
	nearest the line within the gun's range, then forks through the wave the way
	the tesla tower does (Turret:_chainFrom) -- inside the gun's range around the
	shooter, a zombie hit once at most.
]=]
local function shoot(player: Player, tool: Tool, aim: CFrame, aimedId: number)
	local system = NPCService:GetSystem()
	if not (system and system.RegisterDamage and system.QueryInRangeDetailed) then
		return
	end

	local character = player.Character
	local head = character and character:FindFirstChild("Head")
	if not head then
		return
	end
	if (aim.Position - head.Position).Magnitude > MAX_ORIGIN_DRIFT then
		return
	end

	local gun = stats(tool)
	local candidates = system:QueryInRangeDetailed(head.Position, gun.range)
	if #candidates == 0 then
		return
	end

	local positions = {}
	for _, candidate in candidates do
		positions[candidate.id] = candidate.position
	end

	-- The strike: the zombie the client's crosshair was on, if it is one this
	-- gun could have hit -- alive, in range, and roughly where the aim points
	local target = aimedId
	local targetPos = positions[target]
	if not targetPos or not system:IsAlive(target) then
		return
	end
	local angle = flatAngle(aim.Position, aim.LookVector, targetPos)
	if angle and angle > AIM_CONE then
		return
	end

	local hit = { [target] = true }
	-- Link 0 is the gun, so the clients know where the first arc starts
	local links = { { 0, target, 1 } }
	-- Twice as hard with the 2x Bullet Damage pass, all the way down the
	-- chain (DoubleDamagePassService)
	local damage = gun.damage * DoubleDamagePassService:Multiplier(player)
	-- What it kills, along the whole chain, are the shooter's (KillsService)
	system:RegisterDamage(target, damage, nil, player.UserId)

	local tier = { target }
	local jumpSq = gun.jump * gun.jump

	for depth = 2, gun.depth do
		damage *= gun.falloff
		local nextTier = {}

		for _, fromId in tier do
			local fromPos = positions[fromId]
			if not fromPos then
				continue
			end

			for _ = 1, gun.branches do
				local best, bestDistance = nil, jumpSq
				for _, candidate in candidates do
					if hit[candidate.id] then
						continue
					end
					local dx = candidate.position.X - fromPos.X
					local dz = candidate.position.Z - fromPos.Z
					local distance = dx * dx + dz * dz
					if distance <= bestDistance then
						best, bestDistance = candidate.id, distance
					end
				end
				if not best then
					break
				end

				hit[best] = true
				system:RegisterDamage(best, damage, nil, player.UserId)
				table.insert(links, { fromId, best, depth })
				table.insert(nextTier, best)
			end
		end

		if #nextTier == 0 then
			break
		end
		tier = nextTier
	end

	chainEvent:FireAll(player, tool, links)
end

function TeslaGunService:onInit() end

function TeslaGunService:onStart()
	shootEvent:On(function(user, tool, aim, aimedId)
		local player = toPlayer(user)
		if not player then
			return
		end

		-- Their own Tesla gun, in hand
		if typeof(tool) ~= "Instance" or not tool:IsA("Tool") or not tool:GetAttribute(MARK) then
			return
		end
		if not player.Character or tool.Parent ~= player.Character then
			return
		end
		if typeof(aim) ~= "CFrame" then
			return
		end

		local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 then
			return
		end

		-- No faster than the gun fires
		local now = os.clock()
		local interval = 60 / stats(tool).rateOfFire
		if lastShot[player] and now - lastShot[player] < interval * RATE_SLACK then
			return
		end
		lastShot[player] = now

		-- Nothing under the crosshair: a shot at the sky, which strikes nothing
		if type(aimedId) ~= "number" then
			return
		end

		shoot(player, tool, aim, aimedId)
	end)

	game:GetService("Players").PlayerRemoving:Connect(function(player)
		lastShot[player] = nil
	end)

	-- The pass, bought here (the HUD's shop) or found owned as the player
	-- joins: saved as TeslaGun, as the lobby saves it (its ShopService), and
	-- so handed over at once (the observer below)
	Store.gamepass(TeslaGunConfig.GamePassId):onOwned(function(user)
		if user:get(FIELD) ~= true then
			user:set(FIELD, true)
		end
	end)

	Users:onReady(function(user)
		local player = user:getInstance()

		-- Every spawn: a fresh character starts with an empty backpack. A
		-- moment after it, once the loadout has been dealt: GunsService clears
		-- every gun out of the backpack before giving the equipped ones, and
		-- would take this with them if it got there first.
		player.CharacterAdded:Connect(function()
			task.delay(GIVE_DELAY, give, user)
		end)

		-- Already spawned, and bought or granted mid-round: handed over now
		user:observe(FIELD, function()
			task.delay(GIVE_DELAY, give, user)
		end)
	end)
end

return TeslaGunService
