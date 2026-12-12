--!nonstrict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Observers = shared("Observers")
local UIController = shared("UIController")
local ButtonsController = shared("ButtonsController")
local AnimationBasic = shared("AnimationBasic")
local Players = shared("Players")
local LobbyConfig = shared("LobbyConfig")


local Trove = shared("Trove")
local BlurController = shared("BlurController")
local FOVController = shared("FOVController")
local Meteor = shared("Meteor")

local Net = shared("Net")

local ns = Net.Client("Lobby")
local reqEnter = ns:Rpc("ReqEnter")
local reqJoin = ns:Rpc("ReqJoin")
local cancel = ns:Rpc("Cancel")
local create = ns:Rpc("Create")
local forceClose = ns:Event("ForceClose")
local startCounter = ns:Event("StartCounter")
local stopCounter = ns:Event("StopCounter")

local LocalPlayer = Players.LocalPlayer

local LobbyController = {
	_character = nil,
	_lobbyHud = nil,
	_hud = nil,
	_optionsTrove = {},
	_joinedLobby = nil,
    _selectedPlayerCount = 1,
    _difficulty = 1,
}

function LobbyController:onInit()
	Observers.observeCharacter(function(player, character)
		if player == LocalPlayer then
			self._character = character
		end
		return function()
			self._character = nil
		end
	end)

	Observers.observeTag("Lobby", function(model)
		-- print(model)
		local billboard = ReplicatedStorage:WaitForChild("Assets"):WaitForChild("Billboards"):WaitForChild("LobbyBillboard"):Clone()

		billboard.Parent = model.Parent.TpPart
		Observers.observeAttribute(model, "Occupancy", function(value)
			
			if value == "Occupied" or value == nil then 
				billboard.TextLabel.Text = "Waiting"
			else
				--set visual to true and textlabel to value
				billboard.TextLabel.Text = value
			end

			return function()
			end
		end)

		local trove = {}

		for i, part in model:GetChildren() do
			if part:IsA("Part") then
				trove[i] = Trove.new()
				trove[i]:Connect(part.Touched, function()
					-- print("enters")
					part.CanQuery = false
					task.delay(1, function()
						part.CanQuery = true
					end) 

					if model:GetAttribute("State") == "Empty" then
						reqEnter
							:Request(model:GetAttribute("Id"))
							:andThen(function(success)
								if success then
									-- print("player is in lobby")
									self._lobbyHud.Visible = true
									self._lobbyHud.draw.Visible = true
									self._hud.Visible = false
									self._cancelLobby.Visible = false
									self._joinedLobby = model:GetAttribute("Id")
								else
									-- print("nono")
								end
							end)
							:catch(function(err)
								warn("Request failed:", err)
							end)
					end

					if model:GetAttribute("State") == "Join" then
						reqJoin
							:Request(model:GetAttribute("Id"))
							:andThen(function(success)
								if success then
									-- print("player is in lobby")
									self._cancelLobby.Visible = true
									self._cancelLobby.Cancel.Visible = true
									self._joinedLobby = model:GetAttribute("Id")
								else
									-- print("nono")
								end
							end)
							:catch(function(err)
								warn("Request failed:", err)
							end)
					end

					if model:GetAttribute("State") == "Full" then
						warn("no enter")
					end

					
				end)
			end
		end

		return function()
			for i, v in trove do
				v:Clean()
			end
		end
	end)
end

function LobbyController:solvePlayerCount(pc1, pc2, pc3, pc4, goodpc)
    pc1.Move.outline.Thickness = 0.015
    pc2.Move.outline.Thickness = 0.015
    pc3.Move.outline.Thickness = 0.015
    pc4.Move.outline.Thickness = 0.015

    pc1.Move.label.Text = "1"
    pc2.Move.label.Text = "2"
    pc3.Move.label.Text = "3"
    pc4.Move.label.Text = "4"

    goodpc.Move.label.Text = ">" ..goodpc.Move.label.Text .. "<"
    goodpc.Move.outline.Thickness = 0.05
end

function LobbyController:solveDifficulty(pc1, pc2, pc3, goodpc)
    pc1.Move.outline.Thickness = 0.015
    pc2.Move.outline.Thickness = 0.015
    pc3.Move.outline.Thickness = 0.015

    pc1.Move.label.Text = "EASY"
    pc2.Move.label.Text = "MEDIUM"
    pc3.Move.label.Text = "HARD"

    goodpc.Move.label.Text = ">" ..goodpc.Move.label.Text .. "<"
    goodpc.Move.outline.Thickness = 0.05
end

function LobbyController:onStart()
	self._optionsTrove["Cancel"] = Trove.new()
	self._optionsTrove["Create"] = Trove.new()
    self._optionsTrove["1"] = Trove.new()
    self._optionsTrove["2"] = Trove.new()
    self._optionsTrove["3"] = Trove.new()
    self._optionsTrove["4"] = Trove.new()
    self._optionsTrove["Easy"] = Trove.new()
    self._optionsTrove["Medium"] = Trove.new()
    self._optionsTrove["Hard"] = Trove.new()
	self._optionsTrove["CancelLobby"] = Trove.new()

	self._lobbyHud = UIController:GetUI("Lobby")

	self._hud = UIController:GetUI("Hud")
	self._cancelLobby = self._lobbyHud.InLobby
	self._lobbyHud.Visible = false

	local cancelButton = self._lobbyHud.draw.options.Cancel
	local createButton = self._lobbyHud.draw.options.Create

    local select1 = self._lobbyHud.draw.content.player_count.selection_frame["1"]
    local select2 = self._lobbyHud.draw.content.player_count.selection_frame["2"]
    local select3 = self._lobbyHud.draw.content.player_count.selection_frame["3"]
    local select4 = self._lobbyHud.draw.content.player_count.selection_frame["4"]

    local easy = self._lobbyHud.draw.content.difficulty.selection_frame["1easy"]
    local medium = self._lobbyHud.draw.content.difficulty.selection_frame["2medium"]
    local hard = self._lobbyHud.draw.content.difficulty.selection_frame["3hard"]

    ButtonsController:AnimateUIButton(select1, AnimationBasic)
    ButtonsController:AnimateUIButton(select2, AnimationBasic)
    ButtonsController:AnimateUIButton(select3, AnimationBasic)
    ButtonsController:AnimateUIButton(select4, AnimationBasic)

	ButtonsController:AnimateUIButton(cancelButton, AnimationBasic)
	ButtonsController:AnimateUIButton(createButton, AnimationBasic)
	ButtonsController:AnimateUIButton(self._cancelLobby.Cancel, AnimationBasic)

    ButtonsController:AnimateUIButton(easy, AnimationBasic)
    ButtonsController:AnimateUIButton(medium, AnimationBasic)
    ButtonsController:AnimateUIButton(hard, AnimationBasic)


    self._optionsTrove["1"]:Connect(select1.MouseButton1Down, function()
        self:solvePlayerCount(select1,select2,select3,select4,select1)
        self._selectedPlayerCount = 1
    end)

    self._optionsTrove["2"]:Connect(select2.MouseButton1Down, function()
        self:solvePlayerCount(select1,select2,select3,select4,select2)
        self._selectedPlayerCount = 2
    end)

    self._optionsTrove["3"]:Connect(select3.MouseButton1Down, function()
        self:solvePlayerCount(select1,select2,select3,select4,select3)
        self._selectedPlayerCount = 3
    end)

    self._optionsTrove["4"]:Connect(select4.MouseButton1Down, function()
        self:solvePlayerCount(select1,select2,select3,select4,select4)
        self._selectedPlayerCount = 4
    end)

    self._optionsTrove["Easy"]:Connect(easy.MouseButton1Down, function()
        self:solveDifficulty(easy,medium,hard, easy)
        self._difficulty = 1
    end)

    self._optionsTrove["Medium"]:Connect(medium.MouseButton1Down, function()
        self:solveDifficulty(easy,medium,hard, medium)
        self._difficulty = 2
    end)

    self._optionsTrove["Hard"]:Connect(hard.MouseButton1Down, function()
        self:solveDifficulty(easy,medium,hard, hard)
        self._difficulty = 3
    end)

	self._optionsTrove["Create"]:Connect(createButton.MouseButton1Down, function()
		create
			:Request(self._joinedLobby, self._selectedPlayerCount, self._difficulty)
			:andThen(function(success)
				if success then
					self._lobbyHud.draw.Visible = false
					self._cancelLobby.Visible = true
					self._cancelLobby.Cancel.Visible = true
					-- print("player is in lobby")
				else
					-- print("nono")
				end
			end)
			:catch(function(err)
				warn("Request failed:", err)
			end)
	end)

	self._optionsTrove["CancelLobby"]:Connect(self._cancelLobby.Cancel.MouseButton1Down, function()
		cancel
			:Request(self._joinedLobby)
			:andThen(function(success)
				if success then
					self._cancelLobby.Visible = false
					self._cancelLobby.StartLabel.Visible = false
					self._hud.Visible = true
					-- print("player is in lobby")
				else
					-- print("nono")
				end
			end)
			:catch(function(err)
				warn("Request failed:", err)
			end)
	end)


	self._optionsTrove["Cancel"]:Connect(cancelButton.MouseButton1Down, function()
		-- print("Youve just canceled")
		cancel
			:Request(self._joinedLobby)
			:andThen(function(success)
				if success then
					self._lobbyHud.Visible = false
					self._joinedLobby = nil
					self._hud.Visible = true
					self._cancelLobby.StartLabel.Visible = false
					-- print("player is in lobby")
				else
					-- print("nono")
				end
			end)
			:catch(function(err)
				warn("Request failed:", err)
			end)
	end)

	forceClose:On(function()
		self._lobbyHud.Visible = false
		self._cancelLobby.StartLabel.Visible = false
		self._hud.Visible = true
	end)
	startCounter:On(function()
		task.spawn(function()
			self._cancelLobby.StartLabel.Visible = true
			for i = LobbyConfig.ReadyTime ,1, -1 do
				self._cancelLobby.StartLabel.Text = "Game is starting in " .. i 
				task.wait(1)
			end
			self._cancelLobby.StartLabel.Text = "Teleporting..."
			self._cancelLobby.Cancel.Visible = false
		end)
	end)
	stopCounter:On(function()
		self._cancelLobby.StartLabel.Visible = false
	end)
end

return LobbyController
