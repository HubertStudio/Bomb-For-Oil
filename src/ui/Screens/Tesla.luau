-- The Tesla gun's screen (StarterGui > Tesla, built by tools/make-tesla-screen.luau): a popup with a preview of the
-- gun, what it does, and a big gold Robux button to buy it.
--   Preview  Item (the gun's picture) until the game shows its model turning in Stage or a live demo in VideoFrame
--   Buy      calls every function passed to Tesla.onBuy(fn); Tesla.setPrice(robux) puts the price on it, and
--            Tesla.setOwned(true) turns it into a green OWNED with a check that does nothing
-- Game code opens it with manager:Show("Tesla"); Tesla.Preview is the preview box once the screen is bound.

local UI = script.Parent.Parent
local Draw = require(UI.Draw)
local Art = require(UI.Art)
local GameButton = require(UI.Components.GameButton)

local Tesla = { Name = "Tesla", Overlay = true }

local C = Draw.Colors

local listeners = {}
local state = { price = nil, owned = false }
local refresh = function() end

function Tesla.onBuy(callback: () -> ())
	table.insert(listeners, callback)
end

function Tesla.setPrice(robux: number?)
	state.price = robux
	refresh()
end

function Tesla.setOwned(owned: boolean)
	state.owned = owned == true
	refresh()
end

function Tesla.Bind(manager, gui: ScreenGui)
	local window = gui.Fade.Root.Holder.Window
	local content = window.Content
	local buy = content.Buy
	local row = buy.Cap.Face.Row
	local icon = row.IconSlot:FindFirstChildWhichIsA("ImageLabel")
	local lead = row:FindFirstChild("Lead")
	Tesla.Preview = content.Preview

	refresh = function()
		if state.owned then
			GameButton.setStyle(buy, "Green")
			if icon then
				Art.swap(icon, "g_check")
				icon.ImageColor3 = C.White
			end
			row.Word.Text = "OWNED"
			if lead then
				lead.Visible = false
			end
		else
			GameButton.setStyle(buy, "Gold")
			if icon then
				Art.swap(icon, "g_robux")
				icon.ImageColor3 = C.Dark
			end
			row.Word.Text = if state.price then Draw.commas(state.price) else "..."
			if lead then
				lead.Visible = true
				lead.TextColor3 = C.Dark
			end
		end
		buy.Active = not state.owned
		buy.AutoButtonColor = false
	end

	GameButton.bind(buy, function()
		if state.owned then
			return
		end
		for _, callback in listeners do
			task.spawn(callback)
		end
	end)
	GameButton.bind(window.Close, function()
		manager:Close()
	end)

	refresh()
end

return Tesla
