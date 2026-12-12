--!nonstrict

local Observers = shared("Observers")
local UIController = shared("UIController")
local ButtonsController = shared("ButtonsController")
local AnimationBasic = shared("AnimationBasic")
local Me = shared("Data")

local Trove = shared("Trove")
local BlurController = shared("BlurController")
local FOVController = shared("FOVController")
local Meteor = shared("Meteor")

local Net = shared("Net")

local TicketsController = {}

function TicketsController:onInit()

end

function TicketsController:onStart()
    self._leftBottom = UIController:GetUI("LeftBottom")
    self._shop = UIController:GetUI("Shop")

    local plusButton = self._leftBottom.Plus
    local friendBoost = self._leftBottom.FriendBoost
    local cash = self._leftBottom.Cash
    local trove = {}

    trove["Plus"] = Trove.new()
    ButtonsController:AnimateUIButton(plusButton, AnimationBasic)
    trove["Plus"]:Connect(plusButton.MouseButton1Down, function()
        self._shop.Visible = true
    end)

    Me:observe("Tickets", function(value)
        cash.Text = value
    end)

    Me:observe("FriendBoost", function(value)
        friendBoost.Text = "Friend Boost:+" .. value .. "%"
    end)

end

return TicketsController