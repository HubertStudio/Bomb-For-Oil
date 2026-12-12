--!nonstrict

local UIController = shared("UIController")
local ReplicatedStorage = shared("ReplicatedStorage")
local ButtonsController = shared("ButtonsController") 
local AnimationBasic = shared("AnimationBasic")
local Observers = shared("Observers")
local Players = shared("Players")
local BlurController = shared("BlurController")
local FOVController = shared("FOVController")
local Meteor = shared("Meteor")
local Trove = shared("Trove")
local SocialService = game:GetService("SocialService")
local LocalPlayer = Players.LocalPlayer


local FriendsController = {}

function FriendsController:onStart()
    self._freindsHud = UIController:GetUI("Friends")
    self._freindsHud.Visible = false
    local close = self._freindsHud.Top.Main.Close
    local add = self._freindsHud.Add

    ButtonsController:AnimateUIButton(close, AnimationBasic)
    ButtonsController:AnimateUIButton(add, AnimationBasic)

    local trove = {}
    trove["Close"] = Trove.new()
    trove["Add"] = Trove.new()

    trove["Close"]:Connect(close.MouseButton1Down, function() 
        self._freindsHud.Visible = false
    end)

    trove["Add"]:Connect(add.MouseButton1Down, function() 
        pcall(function()
            SocialService:PromptGameInvite(LocalPlayer)
        end)
    end)

end

function FriendsController:onInit()

end

return FriendsController