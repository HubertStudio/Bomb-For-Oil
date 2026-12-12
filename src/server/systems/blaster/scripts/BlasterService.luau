local Constants = shared("Constants")
local Profiler = shared("Profiler")
local validateInstance = shared("validateInstance")
local validateShootArguments = shared("validateShootArguments")
local validateShot = shared("validateShot")
local validateTag = shared("validateTag")
local shotDebug = shared("shotDebug")
local validateReload = shared("validateReload")
local getRayDirections = shared("getRayDirections")
local castRays = shared("castRays")
local NPCService = shared("NPCService")
local BulletPowerConfig = shared("BulletPowerConfig")
local CryticalChanceConfig = shared("CryticalChanceConfig")
local ClassService = shared("ClassService")
local TotemsService = shared("TotemsService")
local InfiniteAmmoPassService = shared("InfiniteAmmoPassService")
local DoubleDamagePassService = shared("DoubleDamagePassService")

-- One generator for the whole service. A fresh Random per shot seeded from the
-- clock would correlate across players firing in the same frame.
local Randomize = Random.new()

--[=[
	`damage` nudged by up to DAMAGE_VARIANCE of itself either way, so hits are
	not all the same number. Rolled per hit, so the targets of one shot -- or of
	one shotgun blast -- each take a slightly different amount.
]=]
local function withVariance(damage: number): number
	local variance = Constants.DAMAGE_VARIANCE or 0
	if variance <= 0 then
		return damage
	end
	return damage * (1 + Randomize:NextNumber(-variance, variance))
end

-- The BulletPower perk's boost, as a share of the base damage. A percentage
-- on the gun's damage rather than a flat number, so it scales with whatever
-- is being held: worth more on a strong gun, and a new gun needs no
-- re-balancing against it.
local function bulletPowerShare(player: Player): number
	local bonus = player:GetAttribute("BulletPower")
	if type(bonus) ~= "number" then
		bonus = BulletPowerConfig.Init
	end
	return bonus / 100
end

-- The sniper class's boost, as a share of the base damage: its multiplier,
-- less the 1 it multiplies
local function classShare(player: Player): number
	return ClassService:GetMultiplier(player, "BulletDamage") - 1
end

--[=[
	The damage this player's shot does, before a crit: the gun's own damage,
	and on it every boost added together -- the BulletPower perk's share and
	the class's -- rather than each multiplying the last. A crit and a
	headshot then multiply the shot, as kinds of hit rather than boosts. A
	gun's skin is only its look: it adds no damage (the user, 11-20).

	The 2x Bullet Damage pass doubles the whole of it, boosts and all, not
	just the gun's own damage: an owner hits for twice what they would without
	it (DoubleDamagePassService).

	Worked out here, where the shot's damage is read, so everything downstream
	-- the damage dealt, the Tagged and Eliminated events, whatever reads them
	-- sees one number and agrees about it.
]=]
local function shotDamage(player: Player, blaster: Instance): number
	local base = blaster:GetAttribute(Constants.DAMAGE_ATTRIBUTE)
	if type(base) ~= "number" then
		return 0
	end
	return base * (1 + bulletPowerShare(player) + classShare(player)) * DoubleDamagePassService:Multiplier(player)
end

--[=[
	Rolls a critical hit, and returns the damage it does.

	Rolled once per shot rather than once per ray: a shotgun firing eight pellets
	would otherwise crit with part of its spread almost every time, which is not
	a critical hit so much as a slightly random gun.

	Applied on top of BulletPower, so a crit multiplies what the player already
	hits for rather than the weapon's base.

	@return the damage, and whether it crit
]=]
local function withCritical(player: Player, damage: number): (number, boolean)
	local multiplier = player:GetAttribute("CryticalChance")

	if type(multiplier) ~= "number" then
		multiplier = CryticalChanceConfig.Init
	end

	-- A multiplier of one is a crit worth nothing; skip the roll entirely
	if multiplier <= 1 then
		return damage, false
	end

	-- Placed totems add percent points to how often a shot crits
	local chance = CryticalChanceConfig.Chance + TotemsService:GetBonus("CriticalChance")

	if Randomize:NextNumber() * 100 >= chance then
		return damage, false
	end

	return damage * multiplier, true
end

-- Net rather than a Remotes folder: the framework owns the wire, and a namespace
-- is created on first use, so nothing has to exist in the place for these to
-- resolve. Same namespace name the client half opens.
local Net = shared("Net")

local ns = Net.Server("Blaster")
local shootEvent = ns:Event("Shoot")
local reloadEvent = ns:Event("Reload")
local replicateShotEvent = ns:Event("ReplicateShot")

-- Sent to the shooter alone. A crit is decided here, so nothing on their screen
-- can know about it otherwise -- their own client fired its hitmarker before this
-- roll even happened.
--
-- Carries either a model or an NPC id, because the two things a shot can hit are
-- not the same kind of thing on this side: a character is an instance the server
-- can point at, while a zombie is a row of data whose model lives only on the
-- clients.
local criticalEvent = ns:Event("Critical")

-- Server-internal signals, for anything that wants to score hits or kills.
-- Signal rather than the BindableEvents under ServerScriptService this used to
-- reach for: those instances do not exist in this place, and a Signal is what
-- the rest of the server already uses for the same job -- NPCSystem exposes
-- EnemyDefeated the same way.
--
-- Exposed on the service, so a listener finds them through shared("BlasterService")
-- rather than through an instance path.
local Signal = shared("Signal")

local BlasterService = {
	-- Fired when a shot tags a humanoid, and again when that tag kills it.
	-- (player, humanoid, damage)
	Tagged = Signal.new(),
	Eliminated = Signal.new(),
}

local function onShootEvent(
	player: Player,
	timestamp: number,
	blaster: Tool,
	origin: CFrame,
	tagged: { [string]: Humanoid },
	taggedNpcs: { [string]: number },
	headshots: { [string]: boolean }
)
	-- Validate the received arguments
	if not validateShootArguments(timestamp, blaster, origin, tagged, taggedNpcs, headshots) then
		shotDebug(
			player,
			"malformed shot packet (timestamp %s, blaster %s, origin %s, tagged %s, taggedNpcs %s, headshots %s)",
			typeof(timestamp),
			typeof(blaster),
			typeof(origin),
			typeof(tagged),
			typeof(taggedNpcs),
			typeof(headshots)
		)
		return
	end

	-- With the Infinite Ammo pass the magazine never empties: one emptied
	-- before the pass was bought is full again, so the ammo check passes
	local endless = InfiniteAmmoPassService:Owns(player)
	if endless and blaster.Parent == player.Character then
		local magazineSize = blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)
		local ammo = blaster:GetAttribute(Constants.AMMO_ATTRIBUTE)
		if type(magazineSize) == "number" and magazineSize > 0 and (type(ammo) ~= "number" or ammo < 1) then
			blaster:SetAttribute(Constants.AMMO_ATTRIBUTE, magazineSize)
		end
	end

	-- Validate that the player can make this shot
	if not validateShot(player, timestamp, blaster, origin) then
		return
	end

	local spread = blaster:GetAttribute(Constants.SPREAD_ATTRIBUTE)
	local raysPerShot = blaster:GetAttribute(Constants.RAYS_PER_SHOT_ATTRIBUTE)
	local range = blaster:GetAttribute(Constants.RANGE_ATTRIBUTE)
	local rayRadius = blaster:GetAttribute(Constants.RAY_RADIUS_ATTRIBUTE)
	local damage, critical = withCritical(player, shotDamage(player, blaster))
	if damage <= 0 then
		shotDebug(
			player,
			"shot does no damage: %s's '%s' attribute is %s",
			blaster.Name,
			Constants.DAMAGE_ATTRIBUTE,
			tostring(blaster:GetAttribute(Constants.DAMAGE_ATTRIBUTE))
		)
	end
	-- Subtract ammo -- none with the Infinite Ammo pass
	if not endless then
		local ammo = blaster:GetAttribute(Constants.AMMO_ATTRIBUTE)
		blaster:SetAttribute(Constants.AMMO_ATTRIBUTE, ammo - 1)
	end

	-- The timestamp that was passed by the client also serves as the seed for the blaster's random spread.
	-- This allows us to recalculate the spread accurately on the server relative to the look direction, rather than simply
	-- accepting a direction or directions from the client.
	local spreadAngle = math.rad(spread)
	local rayDirections = getRayDirections(origin, raysPerShot, spreadAngle, timestamp)
	for index, direction in rayDirections do
		rayDirections[index] = direction * range
	end
	-- Raycast against static geometry only
	local rayResults = castRays(player, origin.Position, rayDirections, rayRadius, true)

	-- Validate hits
	for indexString, taggedHumanoid in tagged do
		-- The tagged table contains a client-reported list of the humanoids hit by each of the rays that was fired.
		-- Strings are used for the indices since non-contiguous arrays do not get passed over the network correctly.
		-- (This may be non-contiguous in the case of firing a shotgun, where not all of the rays hit a target)
		-- For each humanoid that the client reports it tagged, we'll validate against the ray that was recast on the server.
		local index = tonumber(indexString)
		if not index then
			continue
		end
		local rayResult = rayResults[index]
		if not rayResults[index] then
			continue
		end
		local rayDirection = rayDirections[index]
		if not rayDirection then
			continue
		end

		-- Validate that the player is able to tag this humanoid based on the server raycast
		if not validateTag(player, taggedHumanoid, origin.Position, rayDirection, rayResult) then
			shotDebug(player, "hit on humanoid %s refused by validateTag", taggedHumanoid:GetFullName())
			continue
		end

		rayResult.taggedHumanoid = taggedHumanoid

		-- Align the rayResult position to the tagged humanoid. This is necessary so that when we replicate
		-- this shot to the other clients they don't see lasers going through characters they should be hitting.
		local model = taggedHumanoid:FindFirstAncestorOfClass("Model")
		if model then
			local modelPosition = model:GetPivot().Position
			local distance = (modelPosition - origin.Position).Magnitude
			rayResult.position = origin.Position + rayDirection.Unit * distance
		end

		if taggedHumanoid.Health <= 0 then
			continue
		end

		-- This hit's own amount, a little either side of the shot's damage
		local hitDamage = withVariance(damage)

		-- Apply damage and fire any relevant events
		taggedHumanoid:TakeDamage(hitDamage)

		-- The crit flag rides along with the hit. Nothing listens yet, but a crit
		-- that looks exactly like a normal hit is invisible to the player, and
		-- this is where a hitmarker or a coloured damage number would read it.
		BlasterService.Tagged:Fire(player, taggedHumanoid, hitDamage, critical)

		if critical then
			-- The model too, so the shooter's client can put the number on the
			-- thing that was hit rather than on their reticle
			criticalEvent:Fire(player, hitDamage, taggedHumanoid:FindFirstAncestorOfClass("Model"), nil)
		end

		if taggedHumanoid.Health <= 0 then
			BlasterService.Eliminated:Fire(player, taggedHumanoid, hitDamage, critical)
		end
	end

	-- Apply physics impulse
	-- This is the most straightforward way to do this, although there will be some latency since the impulse is being applied on the server
	local force = blaster:GetAttribute(Constants.UNANCHORED_IMPULSE_FORCE_ATTRIBUTE)
	if force ~= 0 then
		for index, rayResult in rayResults do
			-- We don't want to apply impulses to characters, so we'll skip if we tagged a humanoid
			if rayResult.taggedHumanoid then
				continue
			end

			if rayResult.instance and rayResult.instance:IsA("BasePart") and not rayResult.instance.Anchored then
				local direction = rayDirections[index]
				local impulse = direction * force
				rayResult.instance:ApplyImpulseAtPosition(impulse, rayResult.position)
			end
		end
	end

	-- NPC hits, which cannot be checked the way the humanoid ones above were.
	--
	-- An NPC exists on this side as a row in an ECS world and nothing else: no
	-- parts, no model, nothing a ray could ever return. So there is no
	-- re-simulating the shot against it -- the client says what it hit and this
	-- checks the claim against what the server knows independently: that the NPC
	-- is alive, and that it is close enough to the shot to have been in it.
	--
	-- Deliberately loose. It cannot catch a client lying about which of several
	-- NPCs in front of it was hit; it can catch one claiming a kill across the
	-- map, or on something already dead.
	-- NPCService starts with an empty table here and swaps in the real system on
	-- start, so a truthiness check alone would pass and then throw on the first
	-- call. Ask for the method that is about to be used instead.
	local npcSystem = NPCService:GetSystem()
	if next(taggedNpcs) ~= nil and not (npcSystem and npcSystem.RegisterDamage) then
		shotDebug(player, "zombie hits dropped: NPC system not started on the server")
	end
	if npcSystem and npcSystem.RegisterDamage then
		local hits = 0

		for indexString, netId in taggedNpcs do
			-- No more hits than the shot had rays, whatever the client sent
			hits += 1
			if hits > raysPerShot then
				shotDebug(player, "more zombie hits than the blaster has rays (%d)", raysPerShot)
				break
			end

			if not npcSystem:IsAlive(netId) then
				shotDebug(player, "hit on zombie %d dropped: already dead or unknown on the server", netId)
				continue
			end

			local npcPosition = npcSystem:QueryPosition(netId)
			if not npcPosition then
				shotDebug(player, "hit on zombie %d dropped: server has no position for it", netId)
				continue
			end

			-- Flat, because an NPC keeps the height it spawned at for its whole
			-- life -- the server never moves one vertically, so a spawn pad above
			-- the ground would put a floor under every one of these distances.
			--
			-- Against the blaster's own range plus the ray radius, since a
			-- spherecast tags things it passes near rather than only what is
			-- dead centre.
			local dx = npcPosition.X - origin.Position.X
			local dz = npcPosition.Z - origin.Position.Z
			local reach = range + rayRadius

			if dx * dx + dz * dz <= reach * reach then
				-- This hit's own amount, a little either side of the shot's
				local hitDamage = withVariance(damage)

				-- The rig's headshot part hits harder. Which part the ray
				-- landed on is only knowable on the client, so this is its word.
				if headshots[indexString] then
					hitDamage *= Constants.HEADSHOT_MULTIPLIER
				end

				-- The kill, if this is it, is the shooter's (KillsService)
				npcSystem:RegisterDamage(netId, hitDamage, nil, player.UserId)

				-- A zombie has no Humanoid on the server -- it is pure data, and
				-- its model exists only on the clients -- so the crit is sent by
				-- id and the shooter's client finds what to draw it on. Without
				-- this, crits against zombies still hit harder but say nothing,
				-- which is every crit in the game.
				if critical then
					criticalEvent:Fire(player, hitDamage, nil, netId)
				end
			else
				shotDebug(
					player,
					"hit on zombie %d dropped: %.1f studs from the shot origin (reach %.1f)",
					netId,
					math.sqrt(dx * dx + dz * dz),
					reach
				)
			end
		end
	end

	-- Replicate shot to every other player. FireExcept rather than a loop with a
	-- skip: it is the same thing, said once.
	replicateShotEvent:FireExcept(player, blaster, origin.Position, rayResults)
end

local function onReloadEvent(player: Player, blaster: Tool)
	-- Validate the received argument
	if not validateInstance(blaster, "Tool") then
		return
	end

	-- Make sure the player is able to reload this blaster
	if not validateReload(player, blaster) then
		return
	end

	local reloadTime = blaster:GetAttribute(Constants.RELOAD_TIME_ATTRIBUTE)
	local magazineSize = blaster:GetAttribute(Constants.MAGAZINE_SIZE_ATTRIBUTE)

	local character = player.Character
	blaster:SetAttribute(Constants.RELOADING_ATTRIBUTE, true)

	local reloadTask
	local ancestryChangedConnection

	reloadTask = task.delay(reloadTime, function()
		blaster:SetAttribute(Constants.AMMO_ATTRIBUTE, magazineSize)
		blaster:SetAttribute(Constants.RELOADING_ATTRIBUTE, false)
		ancestryChangedConnection:Disconnect()
	end)

	ancestryChangedConnection = blaster.AncestryChanged:Connect(function()
		if blaster.Parent ~= character then
			blaster:SetAttribute(Constants.RELOADING_ATTRIBUTE, false)

			task.cancel(reloadTask)
			ancestryChangedConnection:Disconnect()
		end
	end)
end

function BlasterService:onInit() end

--[=[
	The Player behind whatever Net handed the callback.

	Net passes the wrapped user once that player's data has loaded, and the raw
	Player before then -- or for the whole session, if the data never loads, as
	happens in Studio without data store access. Shooting has nothing to do with
	saved data, so it takes either rather than erroring on every shot until the
	data arrives.
]=]
local function toPlayer(user): Player?
	if typeof(user) == "Instance" then
		return if user:IsA("Player") then user else nil
	end

	if type(user) == "table" and type(user.getInstance) == "function" then
		return user:getInstance()
	end

	return nil
end

function BlasterService:onStart()
	-- Connected here rather than at require time. Aether requires every system
	-- during its LoadingSystems phase, before any onInit has run -- so a
	-- connection made at the top of the file can take a packet and reach into
	-- another system that has not started yet.
	--
	-- Net hands the callback a wrapped user rather than a Player. Everything
	-- below works in real Players -- Character, Backpack, GetPlayerFromCharacter
	-- -- and reads nil off the wrapper, so it is unwrapped once here at the edge.
	shootEvent:On(Profiler.wrap("Blaster.Shot", function(user, timestamp, blaster, origin, tagged, taggedNpcs, headshots)
		local player = toPlayer(user)
		if player then
			onShootEvent(player, timestamp, blaster, origin, tagged, taggedNpcs, headshots)
		end
	end))

	reloadEvent:On(function(user, blaster)
		local player = toPlayer(user)
		if player then
			onReloadEvent(player, blaster)
		end
	end)

	-- Nothing else loads this: it has no "service" in its name, so Aether never
	-- requires it. Without this call, character parts never get tagged and every
	-- shot rays straight into the shooter's own accessories.
	local startAccessoryFiltering = shared("AccessoryFiltering")
	startAccessoryFiltering()
end

return BlasterService
