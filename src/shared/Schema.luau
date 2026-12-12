--!nonstrict

--[[
    Your game's player-data shape — edit this file.

    This is where you declare every field a player's save holds. The Data layer
    reads it for defaults, validation, replication rules, and migrations; the type
    generator reads it so `Data:get("coins")` is typed.

    The field constructors and modifiers come from Aether.SchemaLib (see that file
    for the full list). Keep the local named `Schema` so the type generator can
    find your `Schema.define({ ... })` call.

    Every place shares the one save (the "PlayerData" store), so this same file
    is on each place's branch -- Lobby, Gameplay, tutorial, cutscene. Change it
    on one, change it on all of them.
]]

local Schema = require(script.Parent.Aether.SchemaLib)

return Schema.define({
	version = 3,

	fields = {
		-- The way a new player is taken in (Onboarding), a flag for each place
		-- on it, set there as their visit ends: when they die, or the tank falls
		-- -- or, in the Tutorial, as they get to its last step.
		-- Been through the Cutscene: set there (CutsceneService). The Lobby
		-- sends anyone without it on to the Cutscene, reading it before their
		-- save loads (Onboarding).
		CutsceneDone = Schema.bool(false),
		-- Been through the Tutorial: set there (TutorialService). The first room
		-- anyone without it makes in the Lobby takes them to the Tutorial
		-- instead (LobbyOnboarding).
		TutorialDone = Schema.bool(false),

		-- None to start with (the user, 11-22: "new players should have 0 tickets instead of 100k")
		Tickets = Schema.int(0),
		Days = Schema.int(1),
		Kills = Schema.int(0),
		Waves = Schema.int(0),

		FriendBoost = Schema.int(0),

		OwnedGuns = Schema.map({
			T1 = Schema.list(Schema.string(), { "G1T1" }),
			T2 = Schema.list(Schema.string(), { "G1T2" }),
			T3 = Schema.list(Schema.string(), { "G1T3" }),
			T4 = Schema.list(Schema.string(), { "G1T4" }),
			T5 = Schema.list(Schema.string(), { "G1T5" }),
		}),
		OwnedBombs = Schema.list(Schema.string(), { "B1" }),
		-- Nothing to start with: totems and classes are bought (the user, 11-22: "player should start with no
		-- class and no totem")
		OwnedTotems = Schema.list(Schema.string(), {}),
		OwnedClasses = Schema.list(Schema.string(), {}),

		-- The premium Tesla gun (ServerStorage.Guns.Premium.TeslaGun): owned or
		-- not. Set in the Lobby when its Game Pass is owned (ShopService,
		-- TeslaGunConfig), and in the gameplay place too, bought in its shop
		-- or owned on joining (TeslaGunService); owned, the gameplay place
		-- hands it out with the rest of the loadout every time the player
		-- spawns (TeslaGunService).
		TeslaGun = Schema.bool(false),

		-- Barracks boosts: for each defence, the boost level bought in the Lobby's Barracks, from 0 (none) up to
		-- BarracksBoostConfig.MaxBoost (BarracksService). One line per defence in BarracksBoostConfig.Defences. The
		-- Tesla Tower has no boost (12-06); a save that still holds TeslaTower = 0 loads fine, keys not listed are kept.
		BarracksBoost = Schema.map({
			Fence = Schema.int(0):min(0):max(7),
			Trap = Schema.int(0):min(0):max(7),
			MachineGun = Schema.int(0):min(0):max(7),
			ArcherTower = Schema.int(0):min(0):max(7),
			Canon = Schema.int(0):min(0):max(7),
			Mortar = Schema.int(0):min(0):max(7),
		}),

		EquippedBomb = Schema.string("B1"),
		-- "" while none is equipped: a new player has neither a totem nor a class
		EquippedTotem = Schema.string(""),
		EquippedClass = Schema.string(""),
		EquippedGuns = Schema.map({
			T1 = Schema.string("G1T1"),
			T2 = Schema.string("G1T2"),
			T3 = Schema.string("G1T3"),
			T4 = Schema.string("G1T4"),
			T5 = Schema.string("G1T5"),
		}),

		-- For each skin, the guns you own it for, by gun id (G1T1, G2T3, ...).
		-- One list per skin in Skins.luau: add a skin there, add its line here.
		OwnedSkins = Schema.map({
			skin1 = Schema.list(Schema.string(), {}),
			skin2 = Schema.list(Schema.string(), {}),
			skin3 = Schema.list(Schema.string(), {}),
			skin4 = Schema.list(Schema.string(), {}),
			skin5 = Schema.list(Schema.string(), {}),
			skin6 = Schema.list(Schema.string(), {}),
			skin7 = Schema.list(Schema.string(), {}),
		}),

		-- For each skin, the gun wearing it (G1T1, ...), or "" if it's on none.
		-- A gun wears one skin at a time: equipping a skin clears any other skin
		-- that was on the same gun.
		EquippedSkins = Schema.map({
			skin1 = Schema.string(""),
			skin2 = Schema.string(""),
			skin3 = Schema.string(""),
			skin4 = Schema.string(""),
			skin5 = Schema.string(""),
			skin6 = Schema.string(""),
			skin7 = Schema.string(""),
		}),

		-- The gun a skin purchase is for, recorded just before its prompt opens.
		-- A Developer Product grant only knows who paid, not which gun they meant,
		-- and Roblox can re-deliver a purchase after a rejoin -- so it's saved,
		-- not held in memory. Never sent to the client.
		SkinIntent = Schema.map({
			skin1 = Schema.string(""),
			skin2 = Schema.string(""),
			skin3 = Schema.string(""),
			skin4 = Schema.string(""),
			skin5 = Schema.string(""),
			skin6 = Schema.string(""),
			skin7 = Schema.string(""),
		}):serverOnly(),

		-- Bomb VFX: the same three fields as skins, keyed by VFX, holding bomb ids.
		-- One line per VFX in BombVFX.luau: add one there, add it here too.
		OwnedBombVFX = Schema.map({
			vfx1 = Schema.list(Schema.string(), {}),
			vfx2 = Schema.list(Schema.string(), {}),
			vfx3 = Schema.list(Schema.string(), {}),
			vfx4 = Schema.list(Schema.string(), {}),
			vfx5 = Schema.list(Schema.string(), {}),
			vfx6 = Schema.list(Schema.string(), {}),
			vfx7 = Schema.list(Schema.string(), {}),
		}),

		-- For each VFX, the bomb wearing it (B1, ...), or "" if it's on none
		EquippedBombVFX = Schema.map({
			vfx1 = Schema.string(""),
			vfx2 = Schema.string(""),
			vfx3 = Schema.string(""),
			vfx4 = Schema.string(""),
			vfx5 = Schema.string(""),
			vfx6 = Schema.string(""),
			vfx7 = Schema.string(""),
		}),

		-- The bomb a VFX purchase is for, recorded just before its prompt opens.
		-- Saved rather than held in memory, and never sent to the client.
		BombVFXIntent = Schema.map({
			vfx1 = Schema.string(""),
			vfx2 = Schema.string(""),
			vfx3 = Schema.string(""),
			vfx4 = Schema.string(""),
			vfx5 = Schema.string(""),
			vfx6 = Schema.string(""),
			vfx7 = Schema.string(""),
		}):serverOnly(),
	},

	-- Example: when you bump `version`, add the transform here.
	migrations = {
		-- Saves from before onboarding existed: those players have played
		-- already, and are never sent through it
		[2] = function(data)
			if data.Onboarded == nil then
				data.Onboarded = true
			end
			return data
		end,
		-- Onboarded, split in two: a player who had it is past both places.
		-- Each flag only filled in when missing, never overwritten: a place
		-- still on v2 stamps the save back to it, and this runs again
		[3] = function(data)
			local onboarded = data.Onboarded ~= false
			if data.CutsceneDone == nil then
				data.CutsceneDone = onboarded
			end
			if data.TutorialDone == nil then
				data.TutorialDone = onboarded
			end
			data.Onboarded = nil
			return data
		end,
	},
})
