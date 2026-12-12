--!nonstrict

--[=[
	The lobby's guide (the user, 11-22): the tutorial's path of glowing arrows
	along the ground (guidePath, the tutorial branch's own), from the player to
	where they should go next.

	  through the Tutorial (their      to the guns shop (its walk-in square,
	  save's TutorialDone), with only  GunPrompt), to buy the next Tier 1 gun --
	  the guns everyone starts with    the Tutorial pays enough for it
	  (STARTING_GUNS)                  (TutorialConfig.DoneTickets, in the
	                                   Cutscene place). With the shop open,
	                                   that gun's price in the tutorial's
	                                   spotlight, as it shows Gun Tier 2 in
	                                   the upgrade tree (guideSpotlight).
	  then, that gun bought on the     to the rooms (LOBBY_ROOM, roomPlace):
	  same visit                       the nearest one nobody has taken, kept
	                                   till it is taken or another is
	                                   ROOM_SWITCH studs nearer. Not while they
	                                   stand in a room (inRoom).
	  anything else                    nothing

	The rooms come after the gun (the user, 12-09: "arrows pointing at the guns
	shop, buy first gun and then pointing at matchmaking"), on the visit it is
	bought on. The save has nothing that says a player has been in a game yet
	(the Cutscene place writes Kills and Waves too), so what counts is having
	come in with only the starting guns (cameWithStartingGuns) and owning more
	since: someone who bought it and left before playing is not sent to a room
	the next time. Till 12-09 the rooms were for a player not through the
	Tutorial yet, their first room taking them there; the tutorial is in the
	Cutscene place now, before the Lobby.

	It steps aside under the loading screens (LobbyCover, IntroUI, as the
	hotbar does) and while a menu is open -- any of the screens' popups: a
	shop, a room's menu, the party; a room's menu opens as the player steps
	into the room, a shop as they step into its square -- and is back as soon
	as none is, should it still be wanted.
]=]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

-- In Studio only: "Room" or "Shop" sends the guide there whatever the save says, to see it from any account.
-- Live servers ignore it.
local PREVIEW: string? = nil

local Me = shared("Data")
local Guns = shared("Guns")
local gearShop = shared("gearShop")
local guidePath = shared("guidePath")
local guideSpotlight = shared("guideSpotlight")
local roomZone = shared("roomZone")

local LocalPlayer = Players.LocalPlayer

-- How many guns everyone starts with: one a tier (OwnedGuns in Schema)
local STARTING_GUNS = 5
-- The tier the next gun is bought from; the guns shop's square (its stall's
-- tag, as gearShop has it) and its screen
local GUN_TIER = "T1"
local SHOP_TAG = "GunPrompt"
local SHOP_SCREEN = "Weapons"
-- The rooms (LobbyRoom); the one gone to is kept till another free one is
-- this many studs nearer
local ROOM_TAG = "LOBBY_ROOM"
local ROOM_SWITCH = 10
-- The loading screens it stays away under, by their names in PlayerGui
local LOADING_SCREENS = { "LobbyCover", "IntroUI" }
-- Over a place's ground: the bobbing arrow this high, and the path's end
local MARKER_HEIGHT = 6
local END_HEIGHT = 2
-- How often what is wanted is looked at, in seconds
local CHECK_EVERY = 0.2

local GuideController = {}

-- The room the path goes to
local currentRoom: Instance? = nil
-- Whether the player came in on this visit with only the guns everyone starts with: noted once, as their save comes
-- in (nil till then). A gun bought on such a visit is what sends the guide on to the rooms.
local cameWithStartingGuns: boolean? = nil

-- Whether a loading screen is up in `playerGui`
local function loading(playerGui: PlayerGui): boolean
	for _, name in LOADING_SCREENS do
		local screen = playerGui:FindFirstChild(name)
		if screen and screen:IsA("ScreenGui") and screen.Enabled then
			return true
		end
	end
	return false
end

local function firstTagged(tag: string): Instance?
	for _, instance in CollectionService:GetTagged(tag) do
		if instance:IsDescendantOf(workspace) then
			return instance
		end
	end
	return nil
end

-- How many guns the player owns, of every tier
local function gunCount(): number
	local owned = Me:get("OwnedGuns")
	local count = 0
	if type(owned) == "table" then
		for _, list in owned do
			if type(list) == "table" then
				count += #list
			end
		end
	end
	return count
end

-- The next gun of GUN_TIER to buy: the first in the shop's order not owned that is sold for tickets -- not a premium
-- one (sold for Robux by its pass, and first in the shop's order), nor one with no price
local function nextGun(): string?
	local owned = Me:get("OwnedGuns")
	local list = if type(owned) == "table" and type(owned[GUN_TIER]) == "table" then owned[GUN_TIER] else {}
	for _, entry in gearShop.sorted(Guns[GUN_TIER] or {}) do
		if not entry.Entry.Premium and entry.Entry.Price and not table.find(list, entry.Id) then
			return entry.Id
		end
	end
	return nil
end

-- Notes, the first time the save is in, whether the player came with only the starting guns
local function noteArrival()
	if cameWithStartingGuns == nil and Me:isReady() then
		cameWithStartingGuns = gunCount() <= STARTING_GUNS
	end
end

-- What the guide is for now: "Shop", then "Room" once the gun is bought, or nil (nil too until the save is in)
local function wanted(): string?
	if PREVIEW and RunService:IsStudio() then
		return PREVIEW
	end
	if Me:get("TutorialDone") ~= true then
		return nil
	end
	if gunCount() <= STARTING_GUNS then
		return if nextGun() then "Shop" else nil
	end
	return if cameWithStartingGuns then "Room" else nil
end

-- A place on the ground under `position`: the path ends just over it, the
-- bobbing arrow MARKER_HEIGHT over it
local function placeAt(position: Vector3)
	local ground = guidePath.ground(position) or position
	return {
		centre = ground + Vector3.new(0, END_HEIGHT, 0),
		marker = ground + Vector3.new(0, MARKER_HEIGHT, 0),
		foot = ground,
	}
end

-- The guns shop: the middle of its walk-in square (its stall's PrimaryPart)
local function shopPlace(_from: Vector3)
	local stall = firstTagged(SHOP_TAG)
	local root = if stall and stall:IsA("Model") then stall.PrimaryPart else stall
	if not (root and root:IsA("BasePart")) then
		return nil
	end
	return placeAt(root.Position)
end

-- Whether nobody has `room`: no owner, nobody in its party (LobbyRoom:publish)
local function isFree(room: Instance): boolean
	return (room:GetAttribute("Owner") or 0) == 0 and (room:GetAttribute("Party") or "") == ""
end

-- The room to go to: the nearest free one -- the one gone to already counted
-- ROOM_SWITCH nearer, so two about as near do not have it flick between them
-- -- or, with none free, the nearest; the middle of its zone (its PrimaryPart)
local function roomPlace(from: Vector3)
	local best, bestDistance, bestFree = nil, math.huge, false
	for _, room in CollectionService:GetTagged(ROOM_TAG) do
		local zone = if room:IsA("Model") then room.PrimaryPart else nil
		if zone and room:IsDescendantOf(workspace) then
			local free = isFree(room)
			local distance = (zone.Position - from).Magnitude
			if room == currentRoom then
				distance -= ROOM_SWITCH
			end
			if (free and not bestFree) or (free == bestFree and distance < bestDistance) then
				best, bestDistance, bestFree = room, distance, free
			end
		end
	end
	currentRoom = best
	return if best then placeAt(best.PrimaryPart.Position) else nil
end

-- Whether the player stands in a room: in its space, the one LobbyController opens the room's menu on (roomZone:
-- its glowing square, and the air over it, so mid-jump too) -- there, the way to the rooms is done
local function inRoom(): boolean
	local character = LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return false
	end
	for _, room in CollectionService:GetTagged(ROOM_TAG) do
		local zone = if room:IsA("Model") then room.PrimaryPart else nil
		if zone and room:IsDescendantOf(workspace) then
			if roomZone.contains(zone, root.Position) then
				return true
			end
		end
	end
	return false
end

-- The price button of gun `gunId`'s row in the guns shop, once its rows are in (the guns' list, in the window's
-- Content: its skins page has a list of its own). Whether it can be seen -- its tier's tab showing -- is the
-- spotlight's to tell.
local function priceOf(manager, gunId: string): GuiObject?
	local gui = manager:Get(SHOP_SCREEN)
	local window = gui and gui:FindFirstChild("Window", true)
	local content = window and window:FindFirstChild("Content")
	local list = content and content:FindFirstChild("List")
	local row = list and list:FindFirstChild(gunId)
	local buy = row and row:FindFirstChild("Buy")
	return if buy and buy:IsA("GuiObject") then buy else nil
end

-- What to do to it on this device, in the tutorial's words for Gun Tier 2
local function pressHint(): string
	if UserInputService.KeyboardEnabled then
		return "Click it"
	elseif UserInputService.TouchEnabled then
		return "Tap it"
	end
	return "Select it"
end

function GuideController:onInit() end

function GuideController:onStart()
	guidePath.start()
	task.spawn(function()
		local UI = ReplicatedStorage:WaitForChild("UI")
		local manager = require(UI:WaitForChild("App")).await()
		local playerGui = LocalPlayer:WaitForChild("PlayerGui")
		local spotlit: string? = nil -- the gun whose price is in the spotlight
		while true do
			noteArrival()
			local goal = wanted()
			local menu = manager.Popup
			local away = menu ~= nil or loading(playerGui) or (goal == "Room" and inRoom())
			guidePath.set(if away or not goal then nil elseif goal == "Room" then roomPlace else shopPlace)
			-- In the guns shop, sent there to buy: the gun's price in the spotlight
			local gun = if goal == "Shop" and menu == SHOP_SCREEN then nextGun() else nil
			if gun ~= spotlit then
				spotlit = gun
				if gun then
					guideSpotlight.show(function()
						return priceOf(manager, gun)
					end, pressHint)
				else
					guideSpotlight.hide()
				end
			end
			task.wait(CHECK_EVERY)
		end
	end)
end

return GuideController
