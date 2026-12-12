-- In-game HUD (StarterGui > HUD), laid out ignoring Roblox's top bar inset (IgnoreGuiInset, set as it binds), so
-- what's along the top sits up in the top bar's row. On a touch screen (Touch) the wallet and the menu column keep
-- their own spots, as on a computer: the wallet (boost + tickets) in the bottom-left corner, the menu on the left
-- (Axel, 2026-12-05: the wallet up under the top bar was in the way; same bottom-left as gameplay's HUD on phones):
--   top centre     the world bar: day or night, the in-game clock, and a teleport button (to the mine, or back
--                  to base); under it, the START NIGHT objective, which opens Create Lobby (creating one
--                  starts the night)
--   top right      Settings
--   left           big icon buttons: Shop, Rewards (with a badge while a reward is waiting), Weapons and Bombs;
--                  a place can also have Invite (invites friends)
--   right          the daily bounty: today's streak, a progress bar, and when the next reward unlocks
--   bottom left    gold and cash, each with a + that opens the shop on Cash; a place can show a friend boost
--                  (Boost) instead of gold
--   bottom centre  health and XP over the five-slot hotbar (keys 1-5 or click)
-- Every part is optional: a place's HUD can leave out what it has no use for (a lobby has no world bar or
-- hotbar), and this binds whatever is there.
--
-- Health follows the character's Humanoid. Cash, Gold, XP, MaxXP and FriendBoost (a percent) are read from
-- attributes on the Player (set them from the server, or mirror your own data into them on the client); until
-- then the numbers in DEFAULTS are shown. Amounts of cash start with Draw.Currency ("$"). Where the player is
-- comes from the Player attribute Location ("Base" or "Mine"). RewardDay and RewardReady come from the daily
-- rewards screen.
--
-- Game code can take over what a button does: HUD.onAction(name, fn) replaces the button's own behavior with
-- fn. Names: "Teleport" (fn gets where to go: "Mine" or "Base"), "StartNight", "Shop", "Rewards", "Weapons",
-- "Bombs", "Invite", "AddCash" (the wallet's + buttons), "Settings", and the play bar's "Play" and "Bombs" (or
-- "Classes", where a screen's play bar still has CLASSES).
--
-- The play bar (PlayBar, a lobby's: hidden in this HUD, where the hotbar is) is three big buttons docked along the
-- bottom of the screen -- the hotbar stands in a column at the right -- WEAPONS, PLAY and BOMBS (the screen's
-- CLASSES, made over as it binds), the side ones with their art standing up out of them, the game's messages
-- (Toasts) standing on it. HUD.setBadge("Weapons", true) shows the
-- red up-arrow badge on WEAPONS (and "Bombs" on BOMBS): game code shows it while there's something there the player
-- doesn't own yet and can afford.
--
-- While a shop is open (SHOP_SCREENS: the Weapons screen with its Skins page, Bombs, Totems, Classes, the Shop and
-- the Tesla stand) the HUD steps aside: everything on it but SHOP_KEEPS (the wallet, so the player sees what they
-- can spend) is hidden, and comes back when the last shop closes. Driven by the screen manager's Watch.

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local SocialService = game:GetService("SocialService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UI = script.Parent.Parent
local Draw = require(UI.Draw)
local Art = require(UI.Art)
local Sound = require(UI.Sound)
local GameButton = require(UI.Components.GameButton)
local Kit = require(UI.Components.Kit)
local Touch = require(UI.Touch)
local Toasts = require(UI.Components.Toasts)
local CreateLobby = require(script.Parent.CreateLobby)

local HUD = { Name = "HUD" }

local C = Draw.Colors

local DEFAULTS = { Cash = 1111111, Gold = 1000000, XP = 0, MaxXP = 500, FriendBoost = 0 }
HUD.Defaults = DEFAULTS -- shown until the server sets the attributes (the debug panel adds to these)

-- The hotbar: what each slot holds (the icons are in the screen).
local SLOTS = { "G6T4", "G6T1", "Totem7", "B1", "TeslaGun" }
local SLOT_KEYS = { Enum.KeyCode.One, Enum.KeyCode.Two, Enum.KeyCode.Three, Enum.KeyCode.Four, Enum.KeyCode.Five }

-- Motions, as shares of the box they move in: the selected slot rises 6 of the hotbar's 150 design pixels; the
-- reward badge bobs 4 of its button's 98.
local LIFT_SHARE = 6 / 150
local BOB_SHARE = 4 / 98

local LIFT = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local BEAT = TweenInfo.new(0.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)
local BOB = TweenInfo.new(0.9, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true)

-- The shop screens the HUD hides under, and the parts of the HUD (by name, children of Root) kept in view meanwhile
-- ({} hides the whole HUD, the wallet too)
local SHOP_SCREENS = { "Weapons", "Bombs", "Totems", "Classes", "Shop", "Tesla" }
local SHOP_KEEPS = { "Wallet" }

-- Teleport: where the button takes you from each place, with its icon.
local TELEPORT = {
	Base = { To = "Mine", Icon = "g_pickaxe" },
	Mine = { To = "Base", Icon = "g_home" },
}

local actions = {}
function HUD.onAction(name: string, callback: (...any) -> ())
	actions[name] = actions[name] or {}
	table.insert(actions[name], callback)
end
-- The play bar's up-arrow badges, by button name: shown while game code says so.
local badges = {} -- name -> function(on)
local badgeWanted = {} -- what game code asked for before the HUD was bound
function HUD.setBadge(name: string, on: boolean)
	badgeWanted[name] = on
	if badges[name] then
		badges[name](on)
	end
end

-- The teleport button's listener (HUD.onAction("Teleport", fn)).
function HUD.onTeleport(callback: (destination: string) -> ())
	HUD.onAction("Teleport", callback)
end

-- Runs the game's listeners for a button, or the button's own behavior when nothing listens.
local function act(name: string, default: () -> (), ...)
	local listeners = actions[name]
	if listeners and #listeners > 0 then
		for _, callback in listeners do
			task.spawn(callback, ...)
		end
	else
		default()
	end
end

-- The heart shown by health: one at every health (the user's HP icon, 11-23, Icons.luau), the beat saying when
-- it's low
local HEART = "ic_heart"

function HUD.Bind(manager, gui: ScreenGui)
	gui.IgnoreGuiInset = true
	local player = Players.LocalPlayer
	local root = gui.Fade.Root
	local commas = Draw.commas
	local updates = {} -- what refreshes when the Player's attributes change

	-- Wallet and menu: both stay where the screen has them on every device (the wallet in the bottom-left corner,
	-- left of the play bar; the menu column mid-left, above the wallet). On a phone the wallet may sit under Roblox's
	-- thumbstick: fine (Axel, 2026-12-05), the player lifts the thumb to read it. The old touch layout moved the
	-- wallet up under the top bar; backup in ServerStorage.Backups.MobileFixes_2026-12-05.

	-- Opens the shop at one of its sections.
	local function openShop(section: string)
		local shop = manager:Get("Shop")
		if shop then
			shop:SetAttribute("Tab", section)
		end
		manager:Show("Shop")
	end
	local function stat(name: string): number
		local value = player:GetAttribute(name)
		return if typeof(value) == "number" then value else DEFAULTS[name]
	end

	-------------------------------------------------------------------------------- World bar

	local world = root:FindFirstChild("World")
	local bar = world and world:FindFirstChild("WorldBar")
	local teleport = bar and bar:FindFirstChild("Teleport")
	if teleport then
		local teleportRow = teleport.Cap.Face.Row
		GameButton.bind(teleport, function()
			local here = player:GetAttribute("Location")
			local destination = TELEPORT[if here == "Mine" then "Mine" else "Base"].To
			Sound.play("teleport")
			act("Teleport", function()
				print("Teleport to " .. destination)
				player:SetAttribute("Location", destination)
			end, destination)
		end)
		local function showTeleport()
			local route = TELEPORT[if player:GetAttribute("Location") == "Mine" then "Mine" else "Base"]
			teleportRow.Word.Text = "TO " .. string.upper(route.To)
			Art.swap(teleportRow.IconSlot.Icon, route.Icon)
		end
		showTeleport()
		table.insert(updates, showTeleport)
	end

	-- The objective under the world bar: START NIGHT (or START DAY).
	local objective = world and world:FindFirstChild("StartNight")
	local night = false
	local function setNight(value: boolean)
		night = value
		if bar then
			Art.swap(bar.PhaseIcon, if night then "moon" else "sun")
			Draw.setText(bar.Phase, if night then "NIGHT" else "DAY")
		end
		if objective then
			Art.swap(objective.Icon, if night then "sun" else "moon")
			Draw.setText(objective.Words, if night then "Start Day" else "Start Night")
		end
		Sound.play(if night then "night" else "day")
		print(if night then "Night started" else "Day started")
	end
	if objective then
		-- Starting the night goes through Create Lobby; the day can be started straight away.
		Draw.hoverable(objective, function()
			act("StartNight", function()
				if night then
					setNight(false)
				else
					manager:Show("CreateLobby")
				end
			end)
		end)
		CreateLobby.onCreated(function()
			-- A game that handles START NIGHT itself starts its own night.
			if not actions.StartNight then
				setNight(true)
			end
		end)
	end

	-- The in-game clock follows Lighting.ClockTime.
	local clock = bar and bar:FindFirstChild("Clock")
	if clock then
		local function showClock()
			local hours = Lighting.ClockTime
			local h, m = math.floor(hours), math.floor((hours % 1) * 60)
			Draw.setText(clock.Time, string.format("%d:%02d %s", (h - 1) % 12 + 1, m, if h < 12 then "AM" else "PM"))
		end
		showClock()
		Lighting:GetPropertyChangedSignal("ClockTime"):Connect(showClock)
	end

	-------------------------------------------------------------------------------- Settings, big buttons, bounty

	local corner = root:FindFirstChild("Corner")
	local function openSettings()
		act("Settings", function()
			manager:Show("Settings")
		end)
	end
	if corner and corner:FindFirstChild("Settings") then
		Draw.hoverable(corner.Settings, openSettings)
	end
	-- Settings up in Roblox's top bar (the Topbar screen, src/gui/Topbar): when it's there, the corner one goes
	-- (StarterGui's screens all arrive together, so it's there already if the place has it; a place with its own
	-- top bar, such as TopbarPlus, leaves it out and binds Settings itself)
	local topbar = gui.Parent and gui.Parent:FindFirstChild("Topbar")
	local topbarSettings = topbar and topbar:FindFirstChild("Settings", true)
	if topbarSettings then
		if corner then
			corner.Visible = false
		end
		topbarSettings.MouseEnter:Connect(function()
			topbarSettings.BackgroundTransparency = 0.15
		end)
		topbarSettings.MouseLeave:Connect(function()
			topbarSettings.BackgroundTransparency = 0.3
		end)
		topbarSettings.Activated:Connect(function()
			Sound.play("press")
			openSettings()
		end)
	end

	local menu = root:FindFirstChild("Menu")
	local buttons = {
		Shop = function()
			openShop("Featured")
		end,
		Rewards = function()
			manager:Show("DailyRewards")
		end,
		Weapons = function()
			manager:Show("Weapons")
		end,
		Bombs = function()
			manager:Show("Bombs")
		end,
		Invite = function()
			local ok, err = pcall(SocialService.PromptGameInvite, SocialService, player)
			if not ok then
				warn("Couldn't open the invite prompt: " .. tostring(err))
			end
		end,
	}
	for name, default in buttons do
		local button = menu and menu:FindFirstChild(name)
		if button then
			Draw.hoverable(button, function()
				act(name, default)
			end)
		end
	end

	-------------------------------------------------------------------------------- Play bar

	local playBar = root:FindFirstChild("PlayBar")
	if playBar then
		-- Docked at the bottom, where the screen has it (the user, 11-23: "bring the up ui ... down the screen,
		-- instead of up"): the hotbar stands in a column at the right instead (HotbarLayoutController), and the
		-- game's messages stand on the bar
		Toasts.standOn(playBar)

		-- BOMBS where the screen has CLASSES (the user, 11-22: the bombs matter more), the classes being bought
		-- at their stand: the button, the art standing up out of it and its badge, renamed and redrawn before
		-- they're bound
		local classes = playBar:FindFirstChild("Classes")
		if classes and not playBar:FindFirstChild("Bombs") then
			classes.Name = "Bombs"
			local word = classes:FindFirstChild("Word", true)
			if word then
				Draw.setText(word, "BOMBS")
				-- Its face (the word's frame) shown, as on WEAPONS and PLAY: it had been left hidden on the screen
				local face = classes:FindFirstChild("Face", true)
				if face then
					face.Visible = true
				end
			end
			local art = playBar:FindFirstChild("ClassesArt")
			if art and (art:IsA("ImageLabel") or art:IsA("ImageButton")) then
				art.Name = "BombsArt"
				Art.swap(art, "bomb_cluster")
			end
			local mark = playBar:FindFirstChild("ClassesBadge")
			if mark then
				mark.Name = "BombsBadge"
			end
		end

		local playButtons = {
			Weapons = function()
				manager:Show("Weapons")
			end,
			Play = function()
				manager:Show("CreateLobby")
			end,
			Classes = function()
				manager:Show("Classes")
			end,
			Bombs = function()
				manager:Show("Bombs")
			end,
		}
		for name, default in playButtons do
			local button = playBar:FindFirstChild(name)
			if button then
				GameButton.bind(button, function()
					act(name, default)
				end)
			end
			-- Its badge bobs 4 design pixels while it shows
			local mark = playBar:FindFirstChild(name .. "Badge")
			if mark then
				local rest = mark.Position
				local design = playBar:GetAttribute("DesignSize")
				local share = 4 / (if typeof(design) == "Vector2" then design.Y else 190)
				local bob: Tween? = nil
				badges[name] = function(on: boolean)
					mark.Visible = on
					if on and not bob then
						bob = TweenService:Create(mark, BOB, { Position = rest - UDim2.fromScale(0, share) })
						bob:Play()
					elseif not on and bob then
						bob:Cancel()
						bob = nil
						mark.Position = rest
					end
				end
				badges[name](badgeWanted[name] == true)
			end
		end
	end

	local rewards = menu and menu:FindFirstChild("Rewards")
	local badge = rewards and rewards:FindFirstChild("Badge")
	local badgeRest = badge and badge.Position
	local bobbing: Tween? = nil
	local bounty = root:FindFirstChild("DailyBounty")
	local setBounty = bounty and Kit.bindBar(bounty.Bounty.Bar)
	if bounty then
		Draw.hoverable(bounty.Bounty, function()
			manager:Show("DailyRewards")
		end)
	end
	if badge or bounty then
		table.insert(updates, function()
			local day = player:GetAttribute("RewardDay")
			local ready = player:GetAttribute("RewardReady") == true
			day = if typeof(day) == "number" then day else 1
			if bounty then
				Draw.setText(bounty.Bounty.Bar.Day, string.format("DAY %d / 7", day))
				setBounty((day - (if ready then 1 else 0)) / 7)
			end
			if badge then
				badge.Visible = ready
				if ready and not bobbing then
					bobbing = TweenService:Create(badge, BOB, { Position = badgeRest - UDim2.fromScale(0, BOB_SHARE) })
					bobbing:Play()
				elseif not ready and bobbing then
					bobbing:Cancel()
					bobbing = nil
					badge.Position = badgeRest
				end
			end
		end)
	end
	if bounty then
		task.spawn(function()
			while gui.Parent do
				if player:GetAttribute("RewardReady") == true then
					Draw.setText(bounty.When, "Ready to claim!")
					Draw.setColor(bounty.When, C.Green)
				else
					Draw.setText(bounty.When, "Next in " .. Draw.duration(86400 - os.time() % 86400))
					Draw.setColor(bounty.When, C.White)
				end
				task.wait(1)
			end
		end)
	end

	-------------------------------------------------------------------------------- Wallet

	local wallet = root:FindFirstChild("Wallet")
	for _, row in { "Gold", "Cash" } do
		local plus = wallet and wallet:FindFirstChild(row) and wallet[row]:FindFirstChild("Plus")
		if plus then
			GameButton.bind(plus, function()
				act("AddCash", function()
					openShop("Cash")
				end)
			end)
		end
	end
	local cash = wallet and wallet:FindFirstChild("Cash")
	local gold = wallet and wallet:FindFirstChild("Gold")
	local boost = wallet and wallet:FindFirstChild("Boost")
	if boost then
		Art.swap(boost.Icon, "g_user")
		Draw.setColor(boost.Amount, C.Green)
	end
	table.insert(updates, function()
		if cash then
			Draw.setText(cash.Amount, Draw.Currency .. commas(stat("Cash")))
		end
		if gold then
			Draw.setText(gold.Amount, commas(stat("Gold")))
		end
		-- The friend boost shows only while it's doing something.
		if boost then
			local percent = stat("FriendBoost")
			boost.Visible = percent > 0
			Draw.setText(boost.Amount, string.format("+%d%% BOOST", percent))
		end
	end)

	-------------------------------------------------------------------------------- Health, XP and the hotbar

	local hotbar = root:FindFirstChild("Hotbar")
	if hotbar then
		local setHealth = Kit.bindBar(hotbar.Health)
		local setXP = Kit.bindBar(hotbar.XP)
		local heart = hotbar.Heart
		local heartScale = heart.UIScale

		local slots = {}
		for i in SLOTS do
			local button = hotbar["Slot" .. i]
			slots[i] = { Button = button, Plate = button.Plate, Key = button.Key, Rest = button.Position }
		end
		local selected = 0
		local function equip(index: number)
			if index == selected then
				return
			end
			selected = index
			for i, slot in slots do
				local on = i == index
				Art.swap(slot.Plate, if on then "plate_on" else "plate")
				Draw.setColor(slot.Key, if on then C.Gold else C.Muted)
				local goal = if on then slot.Rest - UDim2.fromScale(0, LIFT_SHARE) else slot.Rest
				TweenService:Create(slot.Button, LIFT, { Position = goal }):Play()
			end
			print("Equipped " .. SLOTS[index])
		end
		for i, slot in slots do
			Draw.hoverable(slot.Button, function()
				equip(i)
			end)
		end
		equip(1)

		UserInputService.InputBegan:Connect(function(input, processed)
			if processed then
				return
			end
			local index = table.find(SLOT_KEYS, input.KeyCode)
			if index then
				equip(index)
			end
		end)

		table.insert(updates, function()
			local xp, maxXp = stat("XP"), math.max(stat("MaxXP"), 1)
			Draw.setText(hotbar.XP.Value, string.format("%s / %s XP", commas(xp), commas(maxXp)))
			setXP(xp / maxXp)
		end)

		local beat: Tween? = nil
		local function showHealth(health: number, maxHealth: number)
			local ratio = health / math.max(maxHealth, 1)
			setHealth(ratio)
			Draw.setText(hotbar.Health.Value, string.format("%d / %d", math.ceil(health), math.round(maxHealth)))
			Art.swap(heart, HEART)

			-- The heart beats while health is low.
			local low = ratio > 0 and ratio <= 0.33
			if low and not beat then
				beat = TweenService:Create(heartScale, BEAT, { Scale = 1.15 })
				beat:Play()
			elseif not low and beat then
				beat:Cancel()
				beat = nil
				heartScale.Scale = 1
			end
		end
		showHealth(100, 100)

		local function watch(character: Model)
			local humanoid = character:WaitForChild("Humanoid") :: Humanoid
			local function update()
				showHealth(humanoid.Health, humanoid.MaxHealth)
			end
			update()
			humanoid.HealthChanged:Connect(update)
			humanoid:GetPropertyChangedSignal("MaxHealth"):Connect(update)
		end
		if player.Character then
			task.spawn(watch, player.Character)
		end
		player.CharacterAdded:Connect(watch)
	end

	-------------------------------------------------------------------------------- Out of the way of the shops

	-- The parts of the HUD this hid (only those it hid: whatever was hidden already stays as it was)
	local hiddenForShop = {}
	local function followShops()
		local shopOpen = false
		for _, name in SHOP_SCREENS do
			shopOpen = shopOpen or manager:IsOpen(name)
		end
		if shopOpen then
			for _, part in root:GetChildren() do
				if part:IsA("GuiObject") and part.Visible and not table.find(SHOP_KEEPS, part.Name) then
					part.Visible = false
					hiddenForShop[part] = true
				end
			end
		else
			for part in hiddenForShop do
				part.Visible = true
			end
			table.clear(hiddenForShop)
		end
	end
	for _, name in SHOP_SCREENS do
		manager:Watch(name, followShops)
	end

	-------------------------------------------------------------------------------- Live values

	local function refresh()
		for _, update in updates do
			update()
		end
	end
	refresh()
	player.AttributeChanged:Connect(refresh)
end

return HUD
