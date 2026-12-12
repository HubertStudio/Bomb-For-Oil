-- Create lobby popup (StarterGui > CreateLobby): pick how many players (1 to 4) and the difficulty, then CREATE.
--   Players     four keys, each a big number over that many player icons; the chosen one is gold
--   Difficulty  three cards, color-coded green / gold / red with one to three skulls; the chosen one is framed
--               in bright gold with a check
-- The choice is summed up in gold beside each heading, so it reads at a glance.
-- The HUD's START NIGHT objective opens it (or call manager:Show("CreateLobby")). CREATE calls every function
-- passed to CreateLobby.onCreated(fn) with (players, difficulty): the HUD uses it to start the night; add your
-- own to fire a RemoteEvent that makes the real lobby.
--   CreateLobby.setMultiplayerLocked(on, message?)  only one player can be picked, with why under the keys (game
--                                                   code: a player who hasn't finished the tutorial yet)

local TweenService = game:GetService("TweenService")

local UI = script.Parent.Parent
local Draw = require(UI.Draw)
local Art = require(UI.Art)
local Assets = require(UI.Assets)
local Sound = require(UI.Sound)
local GameButton = require(UI.Components.GameButton)

local CreateLobby = { Name = "CreateLobby", Overlay = true }

local C = Draw.Colors

local MAX_PLAYERS = 4
-- The difficulty cards in the screen, in order, with the color their name is written in.
local DIFFICULTIES = {
	{ Name = "Easy", Color = C.Green },
	{ Name = "Medium", Color = C.Gold },
	{ Name = "Hard", Color = C.Red },
}

local DIM = 0.45 -- how far an unchosen difficulty card's contents fade
local LOCKED_FADE = 0.6 -- how far a locked party size's key fades

local SETTLE = TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
-- A locked size picked: the reason under the keys swells a touch and settles back
local NUDGE = TweenInfo.new(0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, true)

local listeners = {}

-- Only one player can be picked while this is on, the reason written under the keys (setMultiplayerLocked)
local locked = false
local lockMessage = "Finish the tutorial to unlock multiplayer"
local applyLock = function() end

function CreateLobby.onCreated(callback: (players: number, difficulty: string) -> ())
	table.insert(listeners, callback)
end

-- Locks the party sizes over one player, saying why under their keys, or lets them go again. Picking a locked
-- size is refused (the denied sound, and a nudge of the reason); the choice drops back to one player.
function CreateLobby.setMultiplayerLocked(on: boolean, message: string?)
	locked = on
	lockMessage = message or lockMessage
	applyLock()
end

local function created(players: number, difficulty: string)
	print(string.format("Create lobby: %d player%s, %s", players, if players == 1 then "" else "s", difficulty))
	for _, callback in listeners do
		task.spawn(callback, players, difficulty)
	end
end

function CreateLobby.Bind(manager, gui: ScreenGui)
	local window = gui.Fade.Root.Holder.Window
	local content = window.Content
	local players, difficulty = 1, 1

	-- Why the bigger parties are locked: one line with a lock, under their keys (2 to 4), above the difficulty
	-- heading. Made here, in design pixels like the rest (PixelScale sizes it as it arrives).
	local notice = Instance.new("Frame")
	notice.Name = "MultiplayerLock"
	notice.AnchorPoint = Vector2.new(0.5, 0.5)
	notice.Position = UDim2.fromScale(0.618, 0.434)
	notice.Size = UDim2.fromScale(0.72, 0.042)
	notice.BackgroundTransparency = 1
	notice.Visible = false
	local nudge = Instance.new("UIScale")
	nudge.Parent = notice
	local row = Instance.new("UIListLayout")
	row.FillDirection = Enum.FillDirection.Horizontal
	row.HorizontalAlignment = Enum.HorizontalAlignment.Center
	row.VerticalAlignment = Enum.VerticalAlignment.Center
	row.SortOrder = Enum.SortOrder.LayoutOrder
	row.Padding = UDim.new(0.012, 0)
	row.Parent = notice
	local padlock = Instance.new("ImageLabel")
	padlock.Name = "Lock"
	padlock.BackgroundTransparency = 1
	padlock.Image = Assets.g_lock.Id
	padlock.ImageColor3 = C.Gold
	padlock.SizeConstraint = Enum.SizeConstraint.RelativeYY
	padlock.Size = UDim2.fromScale(1, 1)
	padlock.LayoutOrder = 1
	padlock.Parent = notice
	local reason = Instance.new("TextLabel")
	reason.Name = "Text"
	reason.BackgroundTransparency = 1
	reason.AutomaticSize = Enum.AutomaticSize.X
	reason.Size = UDim2.fromScale(0, 1)
	reason.FontFace = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.ExtraBold)
	reason.TextColor3 = C.Gold
	reason.TextSize = 15
	reason:SetAttribute("PxTextSize", 15)
	reason.LayoutOrder = 2
	local outline = Instance.new("UIStroke")
	outline.Color = C.Ink
	outline.LineJoinMode = Enum.LineJoinMode.Round
	outline:SetAttribute("PxThickness", 1.5)
	outline.Parent = reason
	reason.Parent = notice
	notice.Parent = content

	-- And a lock on each of those keys
	local keyLocks = {}
	for n = 2, MAX_PLAYERS do
		local keyLock = Instance.new("ImageLabel")
		keyLock.Name = "Lock"
		keyLock.BackgroundTransparency = 1
		keyLock.Image = Assets.g_lock.Id
		keyLock.ImageColor3 = C.Gold
		keyLock.AnchorPoint = Vector2.new(0.5, 0.5)
		keyLock.Position = UDim2.fromScale(0.84, 0.2)
		keyLock.SizeConstraint = Enum.SizeConstraint.RelativeYY
		keyLock.Size = UDim2.fromScale(0.3, 0.3)
		keyLock.ZIndex = 10
		keyLock.Visible = false
		keyLock.Parent = content["Players" .. n]
		keyLocks[n] = keyLock
	end

	local function refresh()
		for n = 1, MAX_PLAYERS do
			local key = content["Players" .. n]
			local chosen = n == players
			GameButton.setStyle(key, if chosen then "Gold" else "Dark")
			for _, icon in key.Cap.Face.Icons:GetDescendants() do
				if icon:IsA("ImageLabel") then
					icon.ImageColor3 = if chosen then C.Dark else C.Title
				end
			end
			-- A locked size fades under its lock
			local shut = locked and n > 1
			if keyLocks[n] then
				keyLocks[n].Visible = shut
				for _, item in key.Cap.Face:GetDescendants() do
					if item:IsA("ImageLabel") then
						item.ImageTransparency = if shut then LOCKED_FADE else 0
					elseif item:IsA("TextLabel") then
						item.TextTransparency = if shut then LOCKED_FADE else 0
					elseif item:IsA("UIStroke") and shut then
						item.Transparency = LOCKED_FADE
					end
				end
			end
		end
		Draw.setText(content.PlayersChoice, string.format("%d PLAYER%s", players, if players == 1 then "" else "S"))

		for i, def in DIFFICULTIES do
			local card = content[def.Name]
			local chosen = i == difficulty
			Art.swap(card, if chosen then "card_hot" else "card_locked")
			card.Check.Visible = chosen
			for _, item in card.Icons:GetDescendants() do
				if item:IsA("ImageLabel") then
					TweenService:Create(item, SETTLE, { ImageTransparency = if chosen then 0 else DIM }):Play()
				end
			end
			TweenService:Create(card.DifficultyName.Text, SETTLE, { TextTransparency = if chosen then 0 else DIM }):Play()
			TweenService:Create(card.DifficultyName.Shadow, SETTLE, { TextTransparency = if chosen then 0.45 else 0.85 }):Play()
		end
		Draw.setText(content.DifficultyChoice, string.upper(DIFFICULTIES[difficulty].Name))
		Draw.setColor(content.DifficultyChoice, DIFFICULTIES[difficulty].Color)
	end

	applyLock = function()
		if locked then
			players = 1
		end
		reason.Text = string.upper(lockMessage)
		notice.Visible = locked
		refresh()
	end

	for n = 1, MAX_PLAYERS do
		GameButton.bind(content["Players" .. n], function()
			if locked and n > 1 then
				Sound.play("denied")
				nudge.Scale = 1
				TweenService:Create(nudge, NUDGE, { Scale = 1.08 }):Play()
				return
			end
			players = n
			refresh()
		end)
	end
	for i, def in DIFFICULTIES do
		Draw.hoverable(content[def.Name], function()
			difficulty = i
			refresh()
		end)
	end

	GameButton.bind(content.Cancel, function()
		manager:Close()
	end)
	GameButton.bind(content.Create, function()
		created(players, DIFFICULTIES[difficulty].Name)
		manager:Close()
	end)
	GameButton.bind(window.Close, function()
		manager:Close()
	end)

	applyLock()
end

return CreateLobby
