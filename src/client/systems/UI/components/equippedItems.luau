--!nonstrict

--[=[
	What the local player has equipped, read off their data, and each of it
	fetched ahead -- meshes, textures, the skin's palette -- as soon as it is
	known, so that it goes into a ViewportFrame already drawn (the hotbar's,
	through itemViewport, or one of your own: equippedItems.model).

	  Gun       their gun of each tier: the one the server hands out
	            (GunsService) -- the one equipped for that tier if they own
	            it, else the first of it they own, else the tier's first gun
	            -- in the skin it wears: the one equipped on it, if owned for it
	  TeslaGun  the premium gun, if they own it
	  Bomb      EquippedBomb
	  Totem     EquippedTotem

	The gun of the tier they are at now, the bomb, the totem and the Tesla gun
	first, as they are what a spawn hands over; their guns of the other tiers
	after, for when a tier is bought. Fetched again whenever any of it changes
	-- something equipped in the shop -- and only what has not been yet.

	The models are the client's own copies in ReplicatedStorage: the guns in
	Assets.Guns (or a Guns folder straight in ReplicatedStorage), a folder per
	tier, T1 .. T5, and Premium; the bombs in Assets.Bombs; the totems in
	Assets.Totems.
]=]

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")

local ReplicatedStorage = shared("ReplicatedStorage")
local Me = shared("Data")
local Skins = shared("Skins")
local GunTierConfig = shared("GunTierConfig")
local gunSkin = shared("gunSkin")
local toolToModel = shared("toolToModel")

local LocalPlayer = Players.LocalPlayer

-- How many gun tiers there are (GunsService)
local TIER_COUNT = 5
-- The tier a player is at, as the upgrade tree publishes it (GunsService)
local TIER_ATTRIBUTE = "GunTier"
-- The premium gun: its name, in the guns' Premium folder
local TESLA_GUN = "TeslaGun"
local PREMIUM = "Premium"

-- What they have equipped is in these: a change to any of them may change
-- what is to be fetched
local WATCHED = { "EquippedGuns", "OwnedGuns", "EquippedSkins", "OwnedSkins", "EquippedBomb", "EquippedTotem", "TeslaGun" }

local equippedItems = {}

-- [instance or texture] = true once asked for, so each is only fetched once
local fetched = {}
local refreshQueued = false
local warnedNoGuns = false

-- The guns' folder, as the client has it, or nil
local function gunsFolder(): Instance?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local guns = (assets and assets:FindFirstChild("Guns")) or ReplicatedStorage:FindFirstChild("Guns")
	if not guns and not warnedNoGuns then
		warnedNoGuns = true
		warn("[Equipped] no Guns folder in ReplicatedStorage.Assets (or ReplicatedStorage): guns are not fetched ahead")
	end
	return guns
end

local function tierName(tier: number | string): string
	return if type(tier) == "number" then "T" .. tier else tier
end

-- The client's copy of the gun `gunId`: from its tier's folder, by the last
-- two letters of its id (G1T3 is T3), or the Premium folder. Nil if it has none.
function equippedItems.gunAsset(gunId: string): Instance?
	local guns = gunsFolder()
	if not (guns and type(gunId) == "string") then
		return nil
	end
	local tier = guns:FindFirstChild(string.sub(gunId, -2))
	local premium = guns:FindFirstChild(PREMIUM)
	return (tier and tier:FindFirstChild(gunId)) or (premium and premium:FindFirstChild(gunId))
end

-- The tier they are at now, 1 to TIER_COUNT
function equippedItems.tier(): number
	local tier = LocalPlayer:GetAttribute(TIER_ATTRIBUTE)
	if type(tier) ~= "number" then
		tier = GunTierConfig.Init
	end
	return math.clamp(math.floor(tier), 1, TIER_COUNT)
end

-- The skin they have on `gunId`, if they own it for that gun
local function skinOn(gunId: string): string?
	local equipped = Me:get("EquippedSkins")
	local owned = Me:get("OwnedSkins")
	if type(equipped) ~= "table" or type(owned) ~= "table" then
		return nil
	end
	for skinId in Skins do
		local ownedFor = owned[skinId]
		if equipped[skinId] == gunId and type(ownedFor) == "table" and table.find(ownedFor, gunId) then
			return skinId
		end
	end
	return nil
end

--[=[
	Their gun of `tier` (1 to 5, or "T3"; the one they are at, if none), as
	the server hands it out, and the skin it wears: (gunId, skinId?).
]=]
function equippedItems.gun(tier: (number | string)?): (string, string?)
	local name = tierName(tier or equippedItems.tier())
	local ownedGuns = Me:get("OwnedGuns")
	local owned = type(ownedGuns) == "table" and ownedGuns[name]
	owned = if type(owned) == "table" then owned else {}

	local equippedGuns = Me:get("EquippedGuns")
	local chosen = type(equippedGuns) == "table" and equippedGuns[name]
	local gunId = nil
	if type(chosen) == "string" and table.find(owned, chosen) then
		gunId = chosen
	else
		for _, owns in owned do
			if type(owns) == "string" and owns ~= "" then
				gunId = owns
				break
			end
		end
	end
	gunId = gunId or "G1" .. name
	return gunId, skinOn(gunId)
end

function equippedItems.bomb(): string?
	local bombId = Me:get("EquippedBomb")
	return if type(bombId) == "string" and bombId ~= "" then bombId else nil
end

function equippedItems.totem(): string?
	local totemId = Me:get("EquippedTotem")
	return if type(totemId) == "string" and totemId ~= "" then totemId else nil
end

function equippedItems.hasTeslaGun(): boolean
	return Me:get("TeslaGun") == true
end

--[=[
	The client's copy of an equipped item, as it is in ReplicatedStorage (a
	Tool: copy it before changing anything), and the skin texture a gun is to
	wear, if any. `kind` as for model.
]=]
function equippedItems.asset(kind: string, tier: (number | string)?): (Instance?, string?)
	if kind == "Gun" then
		local gunId, skinId = equippedItems.gun(tier)
		return equippedItems.gunAsset(gunId), if skinId then gunSkin.texture(gunId, skinId) else nil
	elseif kind == "TeslaGun" then
		return if equippedItems.hasTeslaGun() then equippedItems.gunAsset(TESLA_GUN) else nil, nil
	end
	local folderName = if kind == "Bomb" then "Bombs" elseif kind == "Totem" then "Totems" else nil
	local id = if kind == "Bomb" then equippedItems.bomb() elseif kind == "Totem" then equippedItems.totem() else nil
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and folderName and assets:FindFirstChild(folderName)
	return folder and id and folder:FindFirstChild(id), nil
end

--[=[
	A fresh copy of an equipped item, to put in a ViewportFrame of your own:
	a Model (the Tool's contents, scripts out), every part anchored, a gun in
	its skin. `kind` is "Gun" (of `tier`, else the tier they are at),
	"TeslaGun", "Bomb" or "Totem". Nil if there is none, or no copy of it in
	ReplicatedStorage. Already fetched (see the top), so it shows at once.
]=]
function equippedItems.model(kind: string, tier: (number | string)?): Model?
	local asset, texture = equippedItems.asset(kind, tier)
	if not asset then
		return nil
	end
	local model = if asset:IsA("Tool") then toolToModel(asset) else asset:Clone()
	if texture then
		gunSkin.apply(model, texture)
	end
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
		end
	end
	return model
end

-- What to fetch, in the order it is wanted: what a spawn hands over first,
-- the other tiers' guns after. Each item's model, and a gun's skin texture.
local function wanted(): ({ any }, { any })
	local now, later = {}, {}
	local function add(list, asset, texture)
		if asset and not fetched[asset] then
			table.insert(list, asset)
		end
		if texture and not fetched[texture] then
			table.insert(list, texture)
		end
	end

	local current = equippedItems.tier()
	add(now, equippedItems.asset("Gun", current))
	add(now, equippedItems.asset("Bomb"))
	add(now, equippedItems.asset("Totem"))
	add(now, equippedItems.asset("TeslaGun"))
	for tier = 1, TIER_COUNT do
		if tier ~= current then
			add(later, equippedItems.asset("Gun", tier))
		end
	end
	return now, later
end

-- Fetches whatever of it has not been yet. Coalesced: several changes at once
-- -- the first snapshot, a skin and its gun equipped together -- fetch once.
local function refresh()
	if refreshQueued then
		return
	end
	refreshQueued = true
	task.defer(function()
		refreshQueued = false
		local now, later = wanted()
		for _, list in { now, later } do
			for _, item in list do
				fetched[item] = true
			end
		end
		task.spawn(function()
			for _, list in { now, later } do
				if #list > 0 then
					ContentProvider:PreloadAsync(list)
				end
			end
		end)
	end)
end

Me:onReady(function()
	for _, key in WATCHED do
		Me:observe(key, refresh)
	end
	LocalPlayer:GetAttributeChangedSignal(TIER_ATTRIBUTE):Connect(refresh)
	refresh()
end)

return equippedItems
