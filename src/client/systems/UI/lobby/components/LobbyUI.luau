--!nonstrict


local ButtonsController = shared("ButtonsController")
local AnimationBasic = shared("AnimationBasic")
local Spr = shared("Spr")

local POSITIONS = {
    OPEN = UDim2.fromScale(0.5, 0.475),
    CLOSED = UDim2.fromScale(0.5, 1.5),
}

local SELECTED_TRANSPARENCY = 0
local UNSELECTED_TRANSPARENCY = 0.5

-- Highlights `selected` among `allFrames` via background transparency
local function selectPlayerCountFrame(selected, allFrames)
    for _, frame in allFrames do
        frame.BackgroundTransparency = if frame == selected then SELECTED_TRANSPARENCY else UNSELECTED_TRANSPARENCY
    end
end

local GRADIENTS = {
    EASY = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(161, 255, 10)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(36, 85, 1)),
    }),
    MEDIUM = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(251, 255, 21)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 106, 0)),
    }),
    HARD = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 103, 103)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(121, 27, 30)),
    }),
}

local LobbyUI = {}
LobbyUI.__index = LobbyUI

-- `lobbyController` is passed in (not required via shared()) to avoid a
-- circular dependency, since LobbyController itself requires LobbyUI.
function LobbyUI.new(lobbyController, screen)
    local self = setmetatable({}, LobbyUI)
    self._lobbyController = lobbyController
    self._activeRoomId = nil :: string?
    self._selectedPlayerCount = 1
    self._screen = screen
    self:_Init()
    return self
end

function LobbyUI:_Init()
    --[[ self._mainFrame = self._screen:FindFirstChild("MainFrame", true)

    self._template = self._screen:FindFirstChild("Template", true)
    self._contentFrame = self._screen:FindFirstChild("Content", true)

    local confirmFrame = self._screen:FindFirstChild("ConfirmFrame", true)
    ButtonsController:AnimateUIButton(confirmFrame, AnimationBasic)
    confirmFrame.MouseButton1Down:Connect(function()
        if self._activeRoomId then
            self._lobbyController:ConfirmRoom(self._activeRoomId, self._selectedPlayerCount)
        end
        self:Close()
    end)

    local leftArrow = self._screen:FindFirstChild("LeftArrow", true)
    local rightArrow = self._screen:FindFirstChild("RightArrow", true)

    ButtonsController:AnimateUIButton(leftArrow, AnimationBasic)
    leftArrow.MouseButton1Down:Connect(function()
        print("Left arrow clicked.")
    end)

    ButtonsController:AnimateUIButton(rightArrow, AnimationBasic)
    rightArrow.MouseButton1Down:Connect(function()
        print("Right arrow clicked.")
    end)

    self._playerCountFrames = {}
    for i = 1, 4 do
        local newFrame = self._template:Clone()
        newFrame.Parent = self._contentFrame
        newFrame.LayoutOrder = i
        newFrame.Visible = true

        self._playerCountFrames[i] = newFrame
        newFrame.Text = tostring(i)
        ButtonsController:AnimateUIButton(newFrame, AnimationBasic)
        local capturedI = i
        newFrame.MouseButton1Down:Connect(function()
            self._selectedPlayerCount = capturedI
            selectPlayerCountFrame(newFrame, self._playerCountFrames)
        end)
    end

    selectPlayerCountFrame(self._playerCountFrames[1], self._playerCountFrames)

    self:Close() ]]
end

function LobbyUI:Open(roomId: string)
    self._activeRoomId = roomId
    self._screen.Visible = true

    
end

function LobbyUI:Close()
    self._activeRoomId = nil
    self._screen.Visible = false
    --self._mainFrame.Position = POSITIONS.CLOSED
end

return LobbyUI