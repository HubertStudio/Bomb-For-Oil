--!nonstrict
local Net = shared("Net")
local Users = shared("Data")
local Guns = shared("Guns")
local Skins = shared("Skins")
local gunSkin = shared("gunSkin")
local toPlayer = shared("toPlayer")
local ReplicatedStorage = shared("ReplicatedStorage")
-- Gun Tier 5 is the Tier V Pass's: its guns are neither bought nor equipped without it, nor handed out (the
-- hotbar shows none of them)
local GunTierPassService = shared("GunTierPassService")
local GunTierPassConfig = shared("GunTierPassConfig")
local onPassOwned = shared("onPassOwned")

-- What the guns' own script (each Tool's Scripts.Blaster, the blaster library)
-- needs from the place, as the gameplay place has it: Assets.Blaster's
-- reticle and touch UI, its first-person view models, and the objects its
-- lasers and impacts are made from
local NEEDED_BLASTER = { "Ui", "ViewModels", "Objects" }

-- The Tesla gun: bought on its own (its Game Pass, saved as TeslaGun on the player's data by ShopService), not one
-- of the tiers. Its owners get it in the hotbar too, after their tier guns, to hold like the others (in the lobby
-- it is only held, not fired: BlasterController). Decided here from the saved data alone, never from the client.
local TESLA_TOOL = "TeslaGun"
local TESLA_FOLDER = "Premium" -- ReplicatedStorage.Assets.Guns.Premium
local TESLA_KEY = "TeslaGun"
-- Marked on the copy handed out: the only Tesla gun the lobby's firing accepts (TeslaLobbyGunController)
local TESLA_MARK = "IsTeslaGun"
-- Firing it in the lobby: the client says where its bolt landed; this checks the gun is that player's marked
-- copy in hand, the landing within the gun's range (+ TESLA_RANGE_SLACK studs from the head), and the gun's rate
-- (a shot sooner than TESLA_RATE_SLACK of its interval is refused), then tells every other client to draw it.
-- No damage: the lobby has no zombies, and lobby guns don't hurt players.
local TESLA_RANGE_SLACK = 12
local TESLA_RATE_SLACK = 0.8
local TESLA_DEFAULT_RANGE = 60
local TESLA_DEFAULT_RATE = 300 -- shots a minute

local ns = Net.Server("Guns")
local buyGunRpc = ns:Rpc("BuyGun")
local equipGunRpc = ns:Rpc("EquipGun")

local teslaNs = Net.Server("TeslaGun")
-- Client -> server: (tool, where the bolt landed)
local teslaShootEvent = teslaNs:Event("Shoot")
-- Server -> every other client: (tool, where the bolt landed)
local teslaChainEvent = teslaNs:Event("Chain")

local GunsService = {}

-- The tier of `tool` when it is one of the guns, nil when it is not. Known by
-- its name, a gun id in the catalog: the Tools in Assets.Guns carry no mark
-- of their own to tell them by.
local function gunTier(tool: Instance): string?
	if not tool:IsA("Tool") then
		return nil
	end
	local tier = string.sub(tool.Name, -2)
	return if Guns[tier] and Guns[tier][tool.Name] then tier else nil
end

-- Takes `player`'s guns away -- every one, or only `tier`'s -- held or in the
-- Backpack
local function removeGuns(player: Player, tier: string?)
	local containers = { player:FindFirstChildOfClass("Backpack") }
	if player.Character then
		table.insert(containers, player.Character)
	end
	for _, container in containers do
		for _, tool in container:GetChildren() do
			local toolTier = gunTier(tool)
			if toolTier and (tier == nil or toolTier == tier) then
				tool:Destroy()
			end
		end
	end
end

--[=[
	The skin `user` has on the gun `gunId`, or nil: the one whose EquippedSkins
	names this gun -- and only if they own it for this gun. Ownership is
	checked again here rather than trusted from when it was put on: skins are
	bought with Robux, and what a gun wears is decided by this alone.
]=]
local function skinOn(user, gunId: string): string?
	if type(user) ~= "table" then
		-- The raw Player: their data isn't in, so they have no skins yet
		return nil
	end
	for skinId in Skins do
		local owned = user:get("OwnedSkins/" .. skinId)
		if user:get("EquippedSkins/" .. skinId) == gunId and type(owned) == "table" and table.find(owned, gunId) then
			return skinId
		end
	end
	return nil
end

-- `gun`, a copy of the gun `gunId`, wearing `user`'s skin on it -- or, with
-- none, its own palette (gunSkin). Done here on the server, on the server's
-- own gun: every client sees what this put on it, and nothing a client does
-- changes that for anyone else.
local function dress(gun: Instance, gunId: string, user)
	local skinId = skinOn(user, gunId)
	gunSkin.apply(gun, if skinId then gunSkin.texture(gunId, skinId) else nil)
end

-- Hands `player` the gun `gunId`, its own script on: it shoots as in the
-- gameplay place (BlasterService). Nothing in it anchored, which would pin
-- whoever holds it in place. Wearing `user`'s skin for it, put on before it
-- reaches them, so it never shows without it.
local function giveGun(player: Player, gunId: string, user)
	local tierFolder = ReplicatedStorage.Assets.Guns:FindFirstChild(string.sub(gunId, -2))
	local model = tierFolder and tierFolder:FindFirstChild(gunId)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if model and backpack then
		local gun = model:Clone()
		for _, part in gun:GetDescendants() do
			if part:IsA("BasePart") then
				part.Anchored = false
			end
		end
		dress(gun, gunId, user)
		gun.Parent = backpack
	end
end

-- Takes `player`'s Tesla gun away, held or in the Backpack
local function removeTesla(player: Player)
	for _, container in { player:FindFirstChildOfClass("Backpack"), player.Character } do
		for _, tool in container:GetChildren() do
			if tool:IsA("Tool") and tool.Name == TESLA_TOOL then
				tool:Destroy()
			end
		end
	end
end

-- Hands `player` the Tesla gun if `user` owns it (and takes it away if not): one copy, nothing in it anchored
local function giveTesla(player: Player, user)
	removeTesla(player)
	if user:get(TESLA_KEY) ~= true then
		return
	end
	local folder = ReplicatedStorage.Assets.Guns:FindFirstChild(TESLA_FOLDER)
	local model = folder and folder:FindFirstChild(TESLA_TOOL)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if model and backpack then
		local gun = model:Clone()
		for _, part in gun:GetDescendants() do
			if part:IsA("BasePart") then
				part.Anchored = false
			end
		end
		gun:SetAttribute(TESLA_MARK, true)
		gun.Parent = backpack
	end
end

-- When each player last fired the Tesla gun (os.clock), for its rate
local lastTeslaShot: { [Player]: number } = {}

-- A Tesla gun shot from `user`, checked, then drawn for everyone else
local function onTeslaShot(user, tool, landing)
	local player = toPlayer(user)
	if not player or typeof(tool) ~= "Instance" or typeof(landing) ~= "Vector3" then
		return
	end
	if landing ~= landing then -- NaN
		return
	end
	-- Their own marked copy, in their hand
	local character = player.Character
	if not (character and tool:IsA("Tool") and tool.Name == TESLA_TOOL and tool:GetAttribute(TESLA_MARK) and tool.Parent == character) then
		return
	end
	-- Owned, when their data is in (the copy is only ever given to owners)
	if type(user) == "table" and user:get(TESLA_KEY) ~= true then
		return
	end
	-- Within reach of where they stand
	local head = character:FindFirstChild("Head") or character.PrimaryPart
	local range = tonumber(tool:GetAttribute("range")) or TESLA_DEFAULT_RANGE
	if not head or (landing - head.Position).Magnitude > range + TESLA_RANGE_SLACK then
		return
	end
	-- No faster than the gun fires
	local rate = tonumber(tool:GetAttribute("rateOfFire")) or TESLA_DEFAULT_RATE
	local now = os.clock()
	if now - (lastTeslaShot[player] or 0) < (60 / math.max(rate, 1)) * TESLA_RATE_SLACK then
		return
	end
	lastTeslaShot[player] = now
	teslaChainEvent:FireExcept(player, tool, landing)
end

-- Warns once, by name, about anything of Assets.Blaster this place is missing,
-- to be copied over from the gameplay place
local function checkPlaceAssets()
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local blaster = assets and assets:FindFirstChild("Blaster")
	local missing = {}
	for _, name in NEEDED_BLASTER do
		if not (blaster and blaster:FindFirstChild(name)) then
			table.insert(missing, "Blaster." .. name)
		end
	end
	if #missing > 0 then
		warn(("[Guns] the guns' script needs these in ReplicatedStorage.Assets, copied from the gameplay place: %s")
			:format(table.concat(missing, ", ")))
	end
end

--[=[
	Puts `user`'s skins, as they are now, on the guns they have now, held or in
	the Backpack: after they put a skin on (ShopService), so the gun in their
	hands changes with it rather than at their next spawn.
]=]
function GunsService:RefreshSkins(user)
	local player = toPlayer(user)
	if not player then
		return
	end
	for _, container in { player:FindFirstChildOfClass("Backpack"), player.Character } do
		for _, tool in container:GetChildren() do
			if gunTier(tool) then
				dress(tool, tool.Name, user)
			end
		end
	end
end

--[=[
	The premium guns (IsPremium on their Tool), as the premium bombs are
	(BombsService): each sold for Robux by a game pass of its own (its Id
	attribute, the catalog's PassId), never for tickets -- BuyGun turns them
	down, having no price. Owning the pass -- bought just now from the shop, or
	found owned as the player joins -- puts the gun in their OwnedGuns for its
	tier, as buying one with tickets does, so it is equipped the same way here
	and handed out in the gameplay place. Asked again on every join
	(onPassOwned), so a pass bought anywhere else still counts.

	Only the shop's tiers (T1, T2, ...: the folders OwnedGuns keeps a list for),
	not Assets.Guns.Premium, the Tesla gun's, which its own pass sells
	(ShopService). A premium gun of a locked tier (Tier 5 without the Tier V
	Pass) is owned with its pass all the same, and equipped once the tier is
	unlocked.

	Registered in onInit, before any player's data is ready: the Store looks at
	the passes it knows of as each player's data comes in.
]=]
local function sellPremiumGuns()
	for tier, guns in Guns do
		if string.match(tier, "^T%d+$") then
			for gunId, gun in guns do
				if gun.Premium and gun.PassId then
					onPassOwned(gun.PassId, function(user)
						local owned = user:get("OwnedGuns/" .. tier)
						if type(owned) == "table" and not table.find(owned, gunId) then
							user:push("OwnedGuns/" .. tier, gunId)
						end
					end)
				end
			end
		end
	end
end

--[=[
	The hotbar's order (the user, 12-04): top to bottom, and keys 1, 2, 3...,
	the Tier 1 gun to the Tier 5 gun, then the Tesla gun, then the bombs (and
	anything else, by name). A tier the player has no gun in is skipped, not
	left as a hole.

	The hotbar (Satchel) puts each new tool in its lowest empty slot, so the
	order is the order tools arrive in -- which was whatever order the data
	handed them out in. So whenever a new tool reaches a player's Backpack (a
	spawn, a gun equipped in the shop, a bomb, the Tesla gun), once things
	have settled (ARRANGE_DELAY), every tool is taken out of the hotbar and put
	back in this order. The one in hand goes back into the hand.
]=]
local ARRANGE_DELAY = 0.2
-- Seconds between taking the tools out and putting them back, so every
-- client sees the hotbar emptied before it is filled again
local ARRANGE_GAP = 0.1

-- Where `tool` goes in the hotbar: its tier's number for a tier gun, then the Tesla gun, then the rest
local function hotbarRank(tool: Tool): number
	local tier = gunTier(tool)
	if tier then
		return tonumber(string.sub(tier, 2)) or 50
	end
	if tool.Name == TESLA_TOOL then
		return 90
	end
	return 100
end

local arranging: { [Player]: boolean } = {}
local known = setmetatable({}, { __mode = "k" }) -- tools already arranged, so their moves aren't new

local function arrange(player: Player)
	local backpack = player:FindFirstChildOfClass("Backpack")
	local character = player.Character
	if not backpack or arranging[player] then
		return
	end
	arranging[player] = true
	local tools, held = {}, nil
	for _, container in { backpack, character } do
		for _, tool in container:GetChildren() do
			if tool:IsA("Tool") then
				table.insert(tools, tool)
				known[tool] = true
				if container == character then
					held = tool
				end
			end
		end
	end
	table.sort(tools, function(a, b)
		local ra, rb = hotbarRank(a), hotbarRank(b)
		if ra ~= rb then
			return ra < rb
		end
		return a.Name < b.Name
	end)
	for _, tool in tools do
		tool.Parent = nil
	end
	task.wait(ARRANGE_GAP)
	for _, tool in tools do
		-- (one taken away meanwhile -- an equip, a throw -- stays away)
		if known[tool] and backpack.Parent == player then
			tool.Parent = backpack
		end
	end
	-- The one that was in hand, back in hand once every client has its slot (straight into the hand, it
	-- would take the hotbar's first free slot out of turn)
	if held and held.Parent == backpack then
		task.wait(ARRANGE_GAP)
		local humanoid = character and character.Parent and character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 and held.Parent == backpack then
			humanoid:EquipTool(held)
		end
	end
	arranging[player] = nil
end

-- Arranges `player`'s hotbar a moment after a new tool reaches their Backpack
local function watchHotbar(player: Player)
	local pending = false
	local function onTool(tool: Instance)
		if not tool:IsA("Tool") or known[tool] or arranging[player] then
			return
		end
		known[tool] = true
		if pending then
			return
		end
		pending = true
		task.delay(ARRANGE_DELAY, function()
			pending = false
			if player.Parent then
				arrange(player)
			end
		end)
	end
	local function watchBackpack(backpack: Instance)
		if backpack:IsA("Backpack") then
			backpack.ChildAdded:Connect(onTool)
			for _, tool in backpack:GetChildren() do
				onTool(tool)
			end
		end
	end
	player.ChildAdded:Connect(watchBackpack)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		watchBackpack(backpack)
	end
end

function GunsService:onInit()
	sellPremiumGuns()
end

function GunsService:onStart()
	checkPlaceAssets()

	teslaShootEvent:On(onTeslaShot)
	local Players = game:GetService("Players")
	Players.PlayerRemoving:Connect(function(player)
		lastTeslaShot[player] = nil
		arranging[player] = nil
	end)

	-- The hotbar kept in tier order
	Players.PlayerAdded:Connect(watchHotbar)
	for _, player in Players:GetPlayers() do
		watchHotbar(player)
	end

	buyGunRpc:OnRequest(function(player, gunId)
		local user = Users:get(player.UserId)
		if not user then
			return false
		end

		local owned = user:get("OwnedGuns")
		for i, guns in owned do
			if table.find(guns, gunId) then
				return false -- already owns it
			end
		end

		local tier = string.sub(gunId, -2)
		-- A tier the player hasn't unlocked (Tier 5 without the Tier V Pass): not theirs to buy
		if not GunTierPassService:Allows(toPlayer(player), tier) then
			return false
		end
		-- Not in Assets.Guns, or no price attribute on its Tool: not for sale. A premium gun has none either: only
		-- its game pass sells it (sellPremiumGuns)
		local gunData = Guns[tier] and Guns[tier][gunId]
		if not gunData or not gunData.Price then
			return false
		end

		local tickets = user:get("Tickets")
		if tickets < gunData.Price then
			return false
		end

		user:take("Tickets", gunData.Price)
		user:push("OwnedGuns/" .. tier, gunId)
		return true
	end)

	equipGunRpc:OnRequest(function(player, gunId)
		-- player is the Aether wrapped user (Net resolves it via _userResolver)
		local user = player
		if not user then
			return false
		end

		local rawPlayer = player:getInstance()

		local owned = user:get("OwnedGuns")
		local ownsGun = false
		for _, guns in owned do
			if table.find(guns, gunId) then
				ownsGun = true
				break
			end
		end
		if not ownsGun then
			return false
		end

		local tier = string.sub(gunId, -2)
		-- A tier the player hasn't unlocked: they keep what it has, and change nothing in it
		if not GunTierPassService:Allows(rawPlayer, tier) then
			return false
		end

		-- Update equipped data regardless of whether a model exists yet
		user:set("EquippedGuns/" .. tier, gunId)

		-- One gun a tier: that tier's old one goes, held or not, and the new one
		-- takes its place. The other tiers' guns stay as they are.
		removeGuns(rawPlayer, tier)
		giveGun(rawPlayer, gunId, user)

		return true
	end)

	Users:onReady(function(player)
		local rawPlayer = player:getInstance()

		-- Exactly the equipped guns, one a tier, and nothing else: none of a tier the player hasn't unlocked (Tier 5
		-- without the Tier V Pass -- everyone starts with one equipped, G1T5), which stays equipped in their data only
		local function giveEquippedGuns()
			if not rawPlayer.Character then return end

			removeGuns(rawPlayer)
			for _, gunId in player:get("EquippedGuns") do
				if gunId and gunId ~= "" and GunTierPassService:Allows(rawPlayer, string.sub(gunId, -2)) then
					giveGun(rawPlayer, gunId, player)
				end
			end
			-- The Tesla gun last, after the tier guns, for its owners
			giveTesla(rawPlayer, player)
		end

		giveEquippedGuns()

		-- The Tesla gun's pass found owned or bought while they're here: theirs at once, without a respawn
		local hadTesla = player:get(TESLA_KEY) == true
		player:observe(TESLA_KEY, function(owned)
			if (owned == true) ~= hadTesla then
				hadTesla = owned == true
				if rawPlayer.Character then
					giveTesla(rawPlayer, player)
				end
			end
		end)
		rawPlayer.CharacterAdded:Connect(function()
			task.wait()
			giveEquippedGuns()
		end)

		-- The Tier V Pass known to be theirs after the guns were handed out (it's looked up as they join, and can be
		-- bought here): the gun equipped for its tier joins the others at once
		rawPlayer:GetAttributeChangedSignal(GunTierPassConfig.Attribute):Connect(function()
			if not rawPlayer.Character then return end

			local tier = GunTierPassConfig.Tier
			local gunId = player:get("EquippedGuns/" .. tier)
			removeGuns(rawPlayer, tier)
			if type(gunId) == "string" and gunId ~= "" and GunTierPassService:Allows(rawPlayer, tier) then
				giveGun(rawPlayer, gunId, player)
			end
		end)
	end)
end

return GunsService
