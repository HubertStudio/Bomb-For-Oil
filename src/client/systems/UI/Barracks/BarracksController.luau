--!nonstrict

--[=[
	The Barracks (the user, 12-06: "i have BarrackModel, this should be like a shop"): Workspace.BarrackModel, with
	its BARRACKS sign, is where the player boosts each of their defences, up to BarracksBoostConfig.MaxBoost levels,
	for tickets. A shop like the totems' one (the user, 12-06: "the shop should be like the totem one, where the
	specific defence is placed down, when selected, the same way as in totems").

	Walking into the glowing square at its door (Workspace.LobbySpots.BarracksPrompt, tagged BarracksPrompt, its
	WalkIn and WalkInAlong attributes) opens it through gearShop, as every stall opens: the camera goes to the shops'
	podium, and the Barracks screen (ReplicatedStorage.UI.Screens.Barracks, the gameplay place's barracks card)
	docks on the right. The defence picked in its list drops onto the podium the way a totem does
	(HudController.showModelOnPodium, through Meteor); the last one picked stands there again next time. Closing it
	brings the camera back.

	The screen shows the player's saved boosts (BarracksBoost) and tickets; its BOOST button asks the server
	(BarracksService, the Barracks Rpc "Boost"), one request at a time, and a boost bought bursts off the podium.
]=]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = shared("Net")
local Me = shared("Data")
local Meteor = shared("Meteor")
local gearShop = shared("gearShop")
local BarracksBoostConfig = shared("BarracksBoostConfig")

local SCREEN = "Barracks"

-- How a defence stands on the podium (HudController.showModelOnPodium): this tall at the most, and reaching no
-- further than this from the podium's middle as it turns (the podium's top is 3.6 studs across), whatever size its
-- model was made at; turned this far round from facing the camera square on, for a three-quarter view
local DEFENCE_HEIGHT = 4
local DEFENCE_REACH = 3.2
local DEFENCE_TURN = 25
-- A defence of its own, in degrees, in place of DEFENCE_TURN: one whose model's front isn't its pivot's
local TURN: { [string]: number } = {}

local boostRpc = Net.Client("Barracks"):Rpc("Boost")

local Barracks = nil -- the screen's module, once the client starts
local onStand: string? = nil -- the defence on the podium: the last one picked, shown again next time

-- The defence's model in ReplicatedStorage.Assets (its Model path in BarracksBoostConfig), or nil
local function modelOf(defence): Instance?
	local node: Instance? = ReplicatedStorage:FindFirstChild("Assets")
	for _, step in string.split(defence.Model or "", "/") do
		node = node and node:FindFirstChild(step)
	end
	return node
end

-- The player's saved boost for defence `id`
local function levelOf(id: string): number
	local saved = Me:get(BarracksBoostConfig.DataKey)
	local level = type(saved) == "table" and saved[id]
	return if type(level) == "number" then level else 0
end

-- Defence `id` dropped onto the podium
local function stand(id: string?)
	local defence = id and BarracksBoostConfig.get(id)
	local asset = defence and modelOf(defence)
	if not asset then
		warn(("[Barracks] no model for %s to stand on the podium"):format(tostring(id)))
		return
	end
	onStand = id
	Meteor:Fire("ShowModelOnPodium", asset, {
		height = DEFENCE_HEIGHT,
		reach = DEFENCE_REACH,
		face = true,
		turn = TURN[id] or DEFENCE_TURN,
	})
	if Barracks then
		Barracks.setOnStand(id)
	end
end

local shop = gearShop.new({
	Screen = SCREEN,
	PromptTag = "BarracksPrompt",
	Kind = "Defence",
	-- (no gear rows: the screen lists the defences itself)
	Items = function()
		return {}
	end,
	Source = {
		money = function()
			return Me:get("Tickets")
		end,
	},
	OnOpen = function()
		if Barracks then
			Barracks.showList()
		end
		local first = BarracksBoostConfig.Defences[1]
		stand(onStand or (first and first.Id))
	end,
	OnClose = function()
		Meteor:Fire("HideModelOnPodium")
	end,
})

local BarracksController = {}

function BarracksController:onInit()
	shop:init()
end

function BarracksController:onStart()
	Barracks = require(ReplicatedStorage:WaitForChild("UI"):WaitForChild("Screens"):WaitForChild(SCREEN))

	-- Picked in the list: onto the podium, unless it's there already
	Barracks.onPick(function(defenceId)
		if defenceId ~= onStand then
			stand(defenceId)
		end
	end)

	local asking = false
	Barracks.onBoost(function(defenceId)
		if asking then
			return
		end
		asking = true
		local before = levelOf(defenceId)
		boostRpc:Request(defenceId)
			:andThen(function(ok)
				asking = false
				if ok then
					-- Said by the podium, the upgrade burst rising off the defence, when it's the one standing there
					local onPodium = defenceId == onStand
					Barracks.boosted(defenceId, onPodium)
					if onPodium then
						Meteor:Fire("CelebrateOnPodium", ("BOOST %d/%d"):format(before + 1, BarracksBoostConfig.MaxBoost))
					end
				else
					warn("[Barracks] the server turned the boost down:", defenceId)
				end
			end)
			:catch(function(err)
				asking = false
				warn("[Barracks] boost request failed:", err)
			end)
	end)

	shop:start()
	Me:observe(BarracksBoostConfig.DataKey, function(value)
		Barracks.setBoosts(value)
	end)
	Me:observe("Tickets", function(value)
		Barracks.setTickets(value)
	end)
end

return BarracksController
