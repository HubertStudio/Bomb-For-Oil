-- Bombs loadout (StarterGui > Bombs), docked on the right over the game (see Components/GearPanel.luau): a row
-- per bomb with its damage, cooldown and buy / equip / equipped state. Open it with manager:Show("Bombs"); it
-- hides the HUD while it is open, all but the wallet (KeepBehind), so the player's tickets stay in view.
-- The bombs below are placeholders, owned and equipped through Player attributes (EquippedBomb, see GearPanel).
-- Game code swaps in its real bombs and data with Bombs.Panel:Load({ Items = ..., Source = ... }).

local UI = script.Parent.Parent
local GearPanel = require(UI.Components.GearPanel)

local Bombs = { Name = "Bombs", Overlay = true, Blur = false, HideBehind = true, KeepBehind = { "Wallet" } }

local ITEMS = {
	{ Id = "B1", Name = "Black Powder Bomb", Art = "bomb", Damage = 6, Cooldown = 2, Price = 0 },
	{ Id = "B2", Name = "Dynamite", Art = "dynamite", Damage = 7, Cooldown = 3, Price = 50 },
	{ Id = "B3", Name = "Cluster Bomb", Art = "bomb_cluster", Damage = 7, Cooldown = 2, Price = 75 },
	{ Id = "B4", Name = "Powder Keg", Art = "powder_keg", Damage = 8, Cooldown = 1.8, Price = 100 },
}

Bombs.Items = ITEMS
Bombs.Panel = nil -- the GearPanel, once the screen is bound

function Bombs.Bind(manager, gui)
	Bombs.Panel = GearPanel.bind(manager, gui, {
		Kind = "Bomb",
		Items = ITEMS,
	})
end

return Bombs
