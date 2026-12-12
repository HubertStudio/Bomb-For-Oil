-- Totems loadout (StarterGui > Totems), the Bombs screen's layout (see Components/GearPanel.luau): a row per totem
-- with its power, cooldown and buy / equip / equipped state. Open it with manager:Show("Totems"); it hides the
-- HUD while it is open, all but the wallet (KeepBehind), so the player's tickets stay in view.
-- The totems below are placeholders, owned and equipped through Player attributes (EquippedTotem). Game code
-- swaps in its real totems and data with Totems.Panel:Load({ Items = ..., Source = ... }).

local UI = script.Parent.Parent
local GearPanel = require(UI.Components.GearPanel)

local Totems = { Name = "Totems", Overlay = true, Blur = false, HideBehind = true, KeepBehind = { "Wallet" } }

local ITEMS = {
	{ Id = "Totem1", Name = "Totem 1", Art = "ic_totem", Damage = 2, Cooldown = 3, Price = 0 },
	{ Id = "Totem2", Name = "Totem 2", Art = "ic_totem", Damage = 4, Cooldown = 3, Price = 250 },
	{ Id = "Totem3", Name = "Totem 3", Art = "ic_totem", Damage = 6, Cooldown = 2.5, Price = 500 },
}

Totems.Items = ITEMS
Totems.Panel = nil -- the GearPanel, once the screen is bound

function Totems.Bind(manager, gui)
	Totems.Panel = GearPanel.bind(manager, gui, {
		Kind = "Totem",
		Items = ITEMS,
	})
end

return Totems
