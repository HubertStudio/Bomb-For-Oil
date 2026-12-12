--!nonstrict
local Net = shared("Net")
local Users = shared("Data")
local Bombs = shared("Bombs")
local Players = shared("Players")
local ReplicatedStorage = shared("ReplicatedStorage")
local toPlayer = shared("toPlayer")
local onPassOwned = shared("onPassOwned")

local ns = Net.Server("Bombs")
local buyBombRpc = ns:Rpc("BuyBomb")
local equipBombRpc = ns:Rpc("EquipBomb")

-- The bombs are thrown here as in the gameplay place: each bomb Tool's own
-- script throws it and tells the server (ReplicateBomb), which passes it on so
-- everyone else sees it fly (RunBomb, BombsReplicationController) -- the same
-- events, in the same namespace, as the gameplay place's MiningService. Its
-- Dig is not taken up: the lobby has no mine to carve.
local mine = Net.Server("Mine")
local replicate = mine:Event("ReplicateBomb")
local runBomb = mine:Event("RunBomb")

-- Slack on the reload check, in seconds. Covers the wire, not the cadence: a
-- throw that took an unusually long time to arrive must not be refused for it.
local THROW_GRACE = 0.2

-- Longest a thrower's hand is shown empty to everyone else after a throw. The
-- thrower says how long; this keeps a bad figure from hiding the bomb for good.
local MAX_EMPTY_HAND = 10

-- What the bombs' script needs from the place, beside the bombs themselves:
-- the holds, runs and throws it plays (Assets.Anims), its blast (Assets.VFX)
-- and its bang (Assets.Sounds). Without one, a bomb waits forever for an
-- animation or errors as it lands.
local NEEDED_ANIMS = {
	"SmallBombHandle", "RunSmallBomb", "SmallBombThrowFront", "SmallBombThrowUp",
	"BigBombHandle", "RunBigBomb", "BigBombThrowFront", "BigBombThrowUp",
}

local BombsService = {}

-- Whether `tool` is one of the bombs. Known by its name, a bomb id in the
-- catalog: the Tools in Assets.Bombs carry no mark of their own to tell them by.
local function isBomb(tool: Instance): boolean
	return tool:IsA("Tool") and Bombs[tool.Name] ~= nil
end

-- Takes `player`'s bombs away, held or in the Backpack
local function removeBombs(player: Player)
	local containers = { player:FindFirstChildOfClass("Backpack") }
	if player.Character then
		table.insert(containers, player.Character)
	end
	for _, container in containers do
		for _, tool in container:GetChildren() do
			if isBomb(tool) then
				tool:Destroy()
			end
		end
	end
end

-- Hands `player` the bomb `bombId`, its own script on: held, carried and
-- thrown as in the gameplay place. Nothing in it anchored, which would pin
-- whoever holds it in place.
local function giveBomb(player: Player, bombId: string)
	local model = ReplicatedStorage.Assets.Bombs:FindFirstChild(bombId)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if model and backpack then
		local bomb = model:Clone()
		for _, part in bomb:GetDescendants() do
			if part:IsA("BasePart") then
				part.Anchored = false
			end
		end
		bomb.Parent = backpack
	end
end

-- Warns once, by name, about anything the bombs' script needs that this place
-- is missing, to be copied over from the gameplay place's Assets
local function checkPlaceAssets()
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local anims = assets and assets:FindFirstChild("Anims")
	local vfx = assets and assets:FindFirstChild("VFX")
	local sounds = assets and assets:FindFirstChild("Sounds")

	local missing = {}
	for _, name in NEEDED_ANIMS do
		if not (anims and anims:FindFirstChild(name)) then
			table.insert(missing, "Anims." .. name)
		end
	end
	if not (vfx and vfx:FindFirstChild("BombVFX")) then
		table.insert(missing, "VFX.BombVFX")
	end
	if not (sounds and sounds:FindFirstChild("BOMBEXPLOSION", true)) then
		table.insert(missing, "Sounds.BOMBEXPLOSION")
	end
	if #missing > 0 then
		warn(("[Bombs] the bombs' script needs these in ReplicatedStorage.Assets, copied from the gameplay place: %s")
			:format(table.concat(missing, ", ")))
	end
end

--[=[
	The premium bombs (IsPremium on their Tool): each sold for Robux by a game
	pass of its own (its Id attribute, the catalog's PassId), never for
	tickets -- BuyBomb turns them down, having no price. Owning the pass --
	bought just now from the shop, or found owned as the player joins -- puts
	the bomb in their OwnedBombs, as buying one with tickets does, so it is
	equipped the same way here, and handed out by EquippedBomb in the gameplay
	place. Asked again on every join (onPassOwned, the Store's gamepass check),
	so a pass bought anywhere else still counts.

	Registered in onInit, before any player's data is ready: the Store looks
	at the passes it knows of as each player's data comes in.
]=]
local function sellPremiumBombs()
	for bombId, bomb in Bombs do
		if bomb.Premium and bomb.PassId then
			onPassOwned(bomb.PassId, function(user)
				local owned = user:get("OwnedBombs")
				if type(owned) == "table" and not table.find(owned, bombId) then
					user:push("OwnedBombs", bombId)
				end
			end)
		end
	end
end

function BombsService:onInit()
	sellPremiumBombs()
end

function BombsService:onStart()
	checkPlaceAssets()

	-- Where every thrown bomb flies: the thrower's own, from the bomb's
	-- script, and everyone else's copy of it. The gameplay place has one in
	-- its map; made here when this one does not.
	if not workspace:FindFirstChild("ThrownBombs") then
		local thrown = Instance.new("Folder")
		thrown.Name = "ThrownBombs"
		thrown.Parent = workspace
	end

	-- When each player last threw, for the reload check
	local lastThrow: { [Player]: number } = {}
	Players.PlayerRemoving:Connect(function(player)
		lastThrow[player] = nil
	end)

	replicate:On(function(user, initialPosition, direction, power, bombName, emptyFor)
		local player = toPlayer(user)
		if not player then
			return
		end
		if typeof(initialPosition) ~= "Vector3" or typeof(direction) ~= "Vector3" or type(power) ~= "number" then
			return
		end

		-- The reload the server believes in: the thrown bomb's own ReloadTime,
		-- from the catalog rather than from the Tool the client is holding,
		-- since a client can edit its own copy's attributes
		local bomb = Bombs[bombName]
		if not bomb then
			return
		end
		local required = bomb.ReloadTime or 0

		-- The client runs its own Ratelimit on the same number, so an honest
		-- throw arrives a whole reload apart
		local now = os.clock()
		local last = lastThrow[player]
		if last and now - last < required - THROW_GRACE then
			return
		end
		lastThrow[player] = now

		-- Who threw it, and how long their hand stays empty after -- so
		-- everyone else takes the bomb out of their hand too
		emptyFor = math.clamp(tonumber(emptyFor) or required, 0, MAX_EMPTY_HAND)
		runBomb:FireExcept(player, initialPosition, direction, power, bombName, player, emptyFor)
	end)

	buyBombRpc:OnRequest(function(player, bombId)
		local user = player
		if not user then return false end

		local owned = user:get("OwnedBombs")
		if table.find(owned, bombId) then
			return false
		end

		-- Not in Assets.Bombs, or no price attribute on its Tool: not for sale. A premium bomb has none either:
		-- only its game pass sells it (sellPremiumBombs)
		local bombData = Bombs[bombId]
		if not bombData or not bombData.Price then return false end

		local tickets = user:get("Tickets")
		if tickets < bombData.Price then return false end

		user:take("Tickets", bombData.Price)
		user:push("OwnedBombs", bombId)
		return true
	end)

	equipBombRpc:OnRequest(function(player, bombId)
		-- player is the Aether wrapped user (Net resolves it via _userResolver)
		local user = player
		if not user then return false end

		local rawPlayer = player:getInstance()

		local owned = user:get("OwnedBombs")
		if not table.find(owned, bombId) then
			return false
		end

		-- Update equipped data regardless of whether a model exists yet
		user:set("EquippedBomb", bombId)

		-- One bomb: the old one goes, held or not, and the new one takes its place
		removeBombs(rawPlayer)
		giveBomb(rawPlayer, bombId)

		return true
	end)

	Users:onReady(function(player)
		local rawPlayer = player:getInstance()

		-- Exactly the equipped bomb, and nothing else
		local function giveEquippedBomb()
			if not rawPlayer.Character then return end

			removeBombs(rawPlayer)
			local bombId = player:get("EquippedBomb")
			if bombId and bombId ~= "" then
				giveBomb(rawPlayer, bombId)
			end
		end

		giveEquippedBomb()
		rawPlayer.CharacterAdded:Connect(function()
			task.wait()
			giveEquippedBomb()
		end)
	end)
end

return BombsService
