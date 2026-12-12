--!nonstrict

--[=[
	Hands every player their gun: one at a time, of the tier they are at.

	Every round starts at T1. Each gun tier bought from the upgrade tree
	(GunTierConfig, published as the GunTier attribute on the Player) takes the
	gun they have away and hands them that tier's in its place, up to T5 -- into
	their hand if they were holding the old one. And again every time they
	spawn -- the start of a round, and every respawn or revive after it, since
	dying empties the backpack -- the way their equipped bomb and totem are
	(BombsService, TotemsService).

	Which gun of the tier: the one they have equipped for it in the lobby's gun
	shop (EquippedGuns), if they own it; otherwise the first of that tier they
	do own; otherwise the tier's own first gun (G1T2, ...), the one every player
	starts out owning -- never nothing, for a tier they paid bones to reach.

	Or a lower tier's, picked from the column over the hotbar
	(GunTierPickerController, through PickTier): any tier they have reached,
	never one above it. Their pick holds through every spawn, till they pick
	again or buy the next tier, which hands them that one.

	It wears its skin: the one the player has on that gun (EquippedSkins), if
	they own it for that gun (OwnedSkins) -- checked again here every time,
	never taken from anything a client says: skins are bought with Robux. Put
	on here, on the server's own gun, before it reaches the player (gunSkin),
	so every client sees it as the server made it and it never shows a frame
	without it. The gun carries what it wears (SkinTexture, SkinBase) for its
	owner's client to dress its first-person model the same
	(ViewModelController). The same rules as the lobby's GunsService.

	The guns come from ServerStorage.Guns, a folder per tier (T1 .. T5), each
	gun a Tool named by its id (G1T1, ...), its own script on: it shoots as any
	gun does (BlasterService). Only the guns handed out here are ever taken
	back (MARK): never the Tesla gun (TeslaGunService), nor one given any
	other way.
]=]

local Players = game:GetService("Players")
local ServerStorage = game:GetService("ServerStorage")

local Net = shared("Net")
local Users = shared("Data")
local OnboardingPhase = shared("OnboardingPhase")
local Skins = shared("Skins")
local gunSkin = shared("gunSkin")
local GunTierConfig = shared("GunTierConfig")

-- How many gun tiers there are
local TIER_COUNT = 5

-- What the upgrade tree publishes a player's gun tier as (UpgradeTreeService)
local TIER_ATTRIBUTE = "GunTier"

-- Marked on every gun handed out here
local MARK = "IsEquippedGun"

-- A pick of a lower tier (PickTier) at most this often, in seconds: each one
-- takes a gun away and makes another
local PICK_WAIT = 1

local pickRequest = Net.Server("Guns"):Rpc("PickTier")

local GunsService = {}

-- [gunId] = true, once warned that it is not in ServerStorage.Guns
local warned = {}

-- [player] = the tier they picked, under the one they have reached (tierOf)
local picked: { [Player]: number } = {}
-- [player] = os.clock() at their last pick
local lastPick: { [Player]: number } = {}

-- The Tool for the gun `gunId`, from its tier's folder, or nil
local function template(gunId: string): Tool?
	local guns = ServerStorage:FindFirstChild("Guns")
	local tier = guns and guns:FindFirstChild(string.sub(gunId, -2))
	local gun = tier and tier:FindFirstChild(gunId)
	if gun and gun:IsA("Tool") then
		return gun
	end
	if not warned[gunId] then
		warned[gunId] = true
		warn(("[Guns] no ServerStorage.Guns.%s.%s to hand out"):format(string.sub(gunId, -2), gunId))
	end
	return nil
end

--[=[
	The skin `user` has on the gun `gunId`, or nil: the one whose EquippedSkins
	names this gun -- and only if they own it for this gun.
]=]
local function skinOn(user, gunId: string): string?
	for skinId in Skins do
		local owned = user:get("OwnedSkins/" .. skinId)
		if user:get("EquippedSkins/" .. skinId) == gunId and type(owned) == "table" and table.find(owned, gunId) then
			return skinId
		end
	end
	return nil
end

-- The guns of `tier` ("T2") `user` owns, in the order they bought them
local function ownedIn(user, tier: string): { string }
	local owned = user:get("OwnedGuns")
	local forTier = type(owned) == "table" and owned[tier]
	return if type(forTier) == "table" then forTier else {}
end

-- The tier `player` has reached, 1 to TIER_COUNT: the highest bought
local function reachedOf(player: Player): number
	local tier = player:GetAttribute(TIER_ATTRIBUTE)
	if type(tier) ~= "number" then
		tier = GunTierConfig.Init
	end
	return math.clamp(math.floor(tier), 1, TIER_COUNT)
end

-- The tier whose gun `player` is to carry: the one they picked, while it is
-- under the one they have reached; else that one
local function tierOf(player: Player): number
	local reached = reachedOf(player)
	local pick = picked[player]
	if pick and pick >= 1 and pick < reached then
		return pick
	end
	return reached
end

-- The tier of the gun handed out here that `player` has now, held or in the
-- Backpack (G1T3 is 3), or nil
local function carriedTier(player: Player): number?
	for _, holder in { player:FindFirstChildOfClass("Backpack"), player.Character } do
		for _, tool in holder:GetChildren() do
			if tool:IsA("Tool") and tool:GetAttribute(MARK) then
				return tonumber(string.match(tool.Name, "T(%d+)$"))
			end
		end
	end
	return nil
end

--[=[
	The gun `user` gets at `tier` ("T2"), and why that one: the one equipped
	for it if owned, else the first owned of it, else the tier's first gun.
]=]
local function gunFor(user, tier: string): (string, string)
	local owned = ownedIn(user, tier)
	local equipped = user:get("EquippedGuns")
	local chosen = type(equipped) == "table" and equipped[tier]
	if type(chosen) == "string" and table.find(owned, chosen) then
		return chosen, "equipped"
	end
	for _, gunId in owned do
		if type(gunId) == "string" and gunId ~= "" then
			return gunId, "owned"
		end
	end
	return "G1" .. tier, "the tier's first"
end

-- The guns handed out here taken back from `player`, held or in the
-- Backpack. Returns whether one of them was in their hand.
local function removeGuns(player: Player): boolean
	local held = false
	for _, holder in { player:FindFirstChildOfClass("Backpack"), player.Character } do
		if holder then
			for _, tool in holder:GetChildren() do
				if tool:IsA("Tool") and tool:GetAttribute(MARK) then
					if holder == player.Character then
						held = true
					end
					tool:Destroy()
				end
			end
		end
	end
	return held
end

-- `user`'s gun for the tier they are at, in its skin, in place of whatever
-- was handed out before -- in their hand if the old one was
local function giveTierGun(user)
	-- None while the Cutscene place's cutscene plays: the gun in hand there is
	-- the cutscene's own (CutsceneService). Handed out with the character the
	-- tutorial starts with.
	if OnboardingPhase.isCutscene() then
		return
	end
	local player = user:getInstance()
	local backpack = player and player:FindFirstChildOfClass("Backpack")
	local character = player and player.Character
	if not (backpack and character) then
		return
	end

	local wasHeld = removeGuns(player)

	local tier = "T" .. tierOf(player)
	local gunId = gunFor(user, tier)
	local model = template(gunId)
	if not model then
		return
	end

	local gun = model:Clone()
	-- Nothing in it anchored, which would pin whoever holds it in place
	for _, part in gun:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = false
		end
	end
	gun:SetAttribute(MARK, true)
	local skinId = skinOn(user, gunId)
	local texture = if skinId then gunSkin.texture(gunId, skinId) else nil
	gunSkin.apply(gun, texture)
	gun.Parent = backpack

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if wasHeld and humanoid and humanoid.Health > 0 then
		humanoid:EquipTool(gun)
	end
end

function GunsService:onInit() end

function GunsService:onStart()
	Users:onReady(function(user)
		local player = user:getInstance()

		giveTierGun(user)
		player.CharacterAdded:Connect(function()
			-- A frame for the fresh Backpack, as the bomb's and totem's wait
			task.wait()
			giveTierGun(user)
		end)

		-- A tier bought: the gun swapped for that tier's, whatever was picked
		player:GetAttributeChangedSignal(TIER_ATTRIBUTE):Connect(function()
			picked[player] = nil
			giveTierGun(user)
		end)
	end)

	--[=[
		A tier picked from the column over the hotbar (GunTierPickerController):
		its gun in place of the one carried, if it is a tier they have reached
		-- bought with bones, so Tier V only with its pass (increaseGunTier).
		True, or false and why: "locked" (not reached), "wait" (picked again
		too soon).
	]=]
	pickRequest:OnRequest(function(caller, tier)
		-- Net hands over the wrapped user once their data is ready
		local user = if type(caller) == "table" and type(caller.getInstance) == "function" then caller else nil
		local player = user and user:getInstance()
		if not player or type(tier) ~= "number" or tier ~= math.floor(tier) then
			return false, "invalid"
		end
		local reached = reachedOf(player)
		if tier < 1 or tier > reached then
			return false, "locked"
		end
		-- Carried already: nothing to swap
		if tier == tierOf(player) and carriedTier(player) == tier then
			return true
		end
		local now = os.clock()
		local last = lastPick[player]
		if last and now - last < PICK_WAIT then
			return false, "wait"
		end
		lastPick[player] = now

		picked[player] = if tier < reached then tier else nil
		giveTierGun(user)
		return true
	end)

	Players.PlayerRemoving:Connect(function(player)
		picked[player] = nil
		lastPick[player] = nil
	end)
end

return GunsService
