--!nonstrict

--[=[
	The game's collision groups.

	  Players         every part of every character
	  TycoonVisuals   the tycoon's level models -- the tank, the drill, the
	                  towers on display -- which players walk through
	  PlacedDefences  the part the server stands where a defence was placed:
	                  solid to everything but players, who walk through it

	TycoonVisuals collides with everything except Players. That is the point of
	a group rather than switching CanCollide off: the models still rest on the
	ground and on each other, so nothing unanchored in them falls through the
	floor, while a player walks straight through.

	Registered here on the server, which replicates the groups to every client;
	the clients put their own copies of the models into TycoonVisuals.
]=]

local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")

local PLAYERS_GROUP = "Players"
local TYCOON_VISUALS_GROUP = "TycoonVisuals"
local PLACED_DEFENCES_GROUP = "PlacedDefences"

local CollisionGroupsService = {}

local function registerGroup(name: string)
	if not PhysicsService:IsCollisionGroupRegistered(name) then
		PhysicsService:RegisterCollisionGroup(name)
	end
end

-- Puts a character, and anything added to it later -- an accessory loading in,
-- a tool -- into the Players group
local function adoptCharacter(character: Model)
	for _, descendant in character:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.CollisionGroup = PLAYERS_GROUP
		end
	end

	character.DescendantAdded:Connect(function(descendant)
		if descendant:IsA("BasePart") then
			descendant.CollisionGroup = PLAYERS_GROUP
		end
	end)
end

function CollisionGroupsService:onInit()
	registerGroup(PLAYERS_GROUP)
	registerGroup(TYCOON_VISUALS_GROUP)
	registerGroup(PLACED_DEFENCES_GROUP)
	PhysicsService:CollisionGroupSetCollidable(TYCOON_VISUALS_GROUP, PLAYERS_GROUP, false)
	PhysicsService:CollisionGroupSetCollidable(PLACED_DEFENCES_GROUP, PLAYERS_GROUP, false)
end

function CollisionGroupsService:onStart()
	local function watch(player: Player)
		if player.Character then
			adoptCharacter(player.Character)
		end
		player.CharacterAdded:Connect(adoptCharacter)
	end

	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerAdded:Connect(watch)
end

return CollisionGroupsService
