-- The party panel (StarterGui > Party, built by tools/make-party-screen.luau): docked on the right over the HUD
-- (no blur, no shade) while the player is in a room's party.
--   Party.show(party)   fills it in and opens it; party = { seats = { userId... }, owner = userId?, max = 1..4,
--                       difficulty = "Easy" | "Medium" | "Hard" | nil, ends = server time the run starts at or nil,
--                       launched = true once it's going }
--   Party.hide()
--   Party.onStart(fn)   START pressed, shown to the room's owner only (game code: the run starts now)
--   Party.onInvite(fn)  INVITE pressed, shown while a party bigger than one has open seats (game code: Roblox's
--                       invite prompt)
--   Party.onLeave(fn)   LEAVE pressed, shown until the party launches (game code: off the room)

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local UI = script.Parent.Parent
local Draw = require(UI.Draw)
local GameButton = require(UI.Components.GameButton)
local Touch = require(UI.Touch)

-- On a touch screen: the pixels between the top bar and the panel under it, and the panel's size there
local TOUCH_GAP = 8
local TOUCH_SIZE = 0.85

local Party = { Name = "Party", Overlay = true, Blur = false }

local C = Draw.Colors

local SIZES = { "SOLO", "DUO", "TRIO", "SQUAD" }
local DIFFICULTY_COLOURS = { Easy = "#7ee26a", Medium = "#ffaa28", Hard = "#ff5a4a" }
local HEADSHOT = "rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150"
local SEATS = 4

local startListeners, inviteListeners, leaveListeners = {}, {}, {}
local current = nil
local manager = nil
local draw = function() end

function Party.onStart(callback: () -> ())
	table.insert(startListeners, callback)
end

function Party.onInvite(callback: () -> ())
	table.insert(inviteListeners, callback)
end

function Party.onLeave(callback: () -> ())
	table.insert(leaveListeners, callback)
end

function Party.show(party)
	current = party
	draw()
	if manager and not manager:IsOpen(Party.Name) then
		manager:Show(Party.Name)
	end
end

function Party.hide()
	current = nil
	if manager and manager:IsOpen(Party.Name) then
		manager:Close()
	end
end

-- Names by user id, looked up once
local names: { [number]: string } = {}
local function nameOf(userId: number, onKnown: (string) -> ())
	if names[userId] then
		onKnown(names[userId])
		return
	end
	task.spawn(function()
		local ok, name = pcall(Players.GetNameFromUserIdAsync, Players, userId)
		names[userId] = if ok and name then name else ("#" .. userId)
		onKnown(names[userId])
	end)
end

local function fire(listeners)
	for _, callback in listeners do
		task.spawn(callback)
	end
end

function Party.Bind(screenManager, gui: ScreenGui)
	manager = screenManager
	-- On a touch screen (Touch) docked up under the top bar and a little smaller, so its foot -- LEAVE and START --
	-- stays clear of Roblox's jump button in the corner under it. Its own spot otherwise.
	local holder = gui.Fade.Root.Holder
	local spot, anchor, size = holder.Position, holder.AnchorPoint, holder.Size
	Touch.watch(function()
		local touch = Touch.only()
		holder.AnchorPoint = if touch then Vector2.new(anchor.X, 0) else anchor
		holder.Position = if touch then UDim2.new(spot.X.Scale, spot.X.Offset, 0, Touch.barFoot() + TOUCH_GAP) else spot
		holder.Size = if touch
			then UDim2.new(size.X.Scale * TOUCH_SIZE, size.X.Offset, size.Y.Scale * TOUCH_SIZE, size.Y.Offset)
			else size
	end)
	local content = holder.Window.Content
	local seats = content.Seats
	local mode, timer = content.Mode, content.Timer
	local buttons = content.Buttons
	local me = Players.LocalPlayer and Players.LocalPlayer.UserId

	draw = function()
		local party = current
		if not party then
			return
		end
		local max = math.clamp(party.max or 1, 1, SEATS)
		local difficulty = party.difficulty
		mode.Text = string.format(
			"%s %d/%d%s",
			SIZES[max],
			#party.seats,
			max,
			if difficulty
				then string.format(' · <font color="%s">%s</font>', DIFFICULTY_COLOURS[difficulty] or "#ffffff", string.upper(difficulty))
				else ""
		)
		-- START for the owner while it hasn't launched; INVITE while a bigger party has room; LEAVE until it
		-- launches (a teleport under way can't be called back)
		buttons.StartSlot.Visible = party.owner == me and not party.launched
		buttons.InviteSlot.Visible = max > 1 and #party.seats < max and not party.launched
		buttons.LeaveSlot.Visible = not party.launched
		for i = 1, SEATS do
			local seat = seats["Seat" .. i]
			local userId = party.seats[i]
			seat.Visible = i <= max
			seat.Avatar.Visible = userId ~= nil
			seat.Plus.Visible = userId == nil
			seat.Owner.Visible = userId ~= nil and userId == party.owner
			local mine = userId ~= nil and userId == me
			seat.PlayerName.TextColor3 = if userId == nil then C.Muted elseif mine then C.Gold else C.White
			seat.Avatar.Ring.Color = if mine then C.Gold else C.Title
			if userId then
				seat.Avatar.Image = HEADSHOT:format(userId)
				nameOf(userId, function(name)
					if current == party and party.seats[i] == userId then
						seat.PlayerName.Text = name
					end
				end)
			else
				seat.PlayerName.Text = "Open seat"
			end
		end
	end

	-- The countdown, every frame while it's open
	RunService.Heartbeat:Connect(function()
		local party = current
		if not (party and gui.Fade.Visible) then
			return
		end
		if party.launched then
			timer.Text = "LAUNCHING!"
		elseif party.ends then
			local left = math.max(0, math.ceil(party.ends - workspace:GetServerTimeNow()))
			timer.Text = "STARTS IN " .. left
			timer.TextColor3 = if left <= 3 then C.Red else C.White
		else
			timer.Text = "WAITING..."
		end
	end)

	GameButton.bind(buttons.StartSlot.Start, function()
		fire(startListeners)
	end)
	GameButton.bind(buttons.InviteSlot.Invite, function()
		fire(inviteListeners)
	end)
	GameButton.bind(buttons.LeaveSlot.Leave, function()
		fire(leaveListeners)
	end)
end

return Party
