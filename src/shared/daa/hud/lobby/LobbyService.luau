--!nonstrict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")
local LobbyPoint = workspace.Points.Lobby
local LobbyConfig = shared("LobbyConfig")
local Observers = shared("Observers")
local Trove = shared("Trove")

local Net = shared("Net")

local ns = Net.Server("Lobby")
local reqEnter = ns:Rpc("ReqEnter")
local reqJoin = ns:Rpc("ReqJoin")
local cancel = ns:Rpc("Cancel")
local create = ns:Rpc("Create")
local forceClose = ns:Event("ForceClose")
local startCounter = ns:Event("StartCounter")
local stopCounter = ns:Event("StopCounter")


local LobbyService = {
	_models = {},
	id = 0,
}

function LobbyService:startTeleporting(Id)
	task.spawn(function()
		local playersToTeleport = {}
        local goodPlayersToTeleport = {}
		for i, v in self._models[Id]._otherPlayers do
			table.insert(playersToTeleport, v)
		end
		table.insert(playersToTeleport, self._models[Id].leader)
        task.wait(LobbyConfig.ReadyTime)
        if self._models[Id]._numberOfPlayers == self._models[Id]._lobbySize then 
            for _, p in playersToTeleport do
			local character = p.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if not root then continue end

			local localPos = self._models[Id]._planePart.CFrame:PointToObjectSpace(root.Position)
			local half = self._models[Id]._planePart.Size / 2

			if math.abs(localPos.X) <= half.X
				and math.abs(localPos.Z) <= half.Z
				and localPos.Y >= 0
			then
				table.insert(goodPlayersToTeleport, p)
			end
		end
		if #goodPlayersToTeleport > 0 then
			local success, err = pcall(function()
				local options = Instance.new("TeleportOptions")
				options:SetTeleportData({ expectedCount = #goodPlayersToTeleport })
				TeleportService:TeleportAsync(LobbyConfig.Place_Id, goodPlayersToTeleport, options)
                self._models[Id].leader = nil
                self._models[Id]._otherPlayers = {}
                self._models[Id]._numberOfPlayers = 0
                self._models[Id].model:SetAttribute("State", "Empty")
                self._models[Id].model:SetAttribute("Occupancy", "Occupied")
            end)
			if not success then

                for i,plr in goodPlayersToTeleport do
                    local character = plr.Character or plr.CharacterAdded:Wait()
				    character:PivotTo(LobbyPoint:GetPivot())
                    forceClose:Fire(plr)
                end

                self._models[Id].leader = nil
                self._models[Id]._otherPlayers = {}
                self._models[Id]._numberOfPlayers = 0
                self._models[Id].model:SetAttribute("State", "Empty")
                self._models[Id].model:SetAttribute("Occupancy", "Occupied")
				warn("Teleport failed:", err)
			end
		end
        end
	end)
	-- The teleport above goes to LobbyConfig.Place_Id: a DEVELOPMENT PLACE ID on
	-- this branch (see the note at the top of src/shared/configs/LobbyConfig.luau)
end

function LobbyService:onInit()
	Observers.observeTag("Lobby", function(model)
		warn(model)
		model:SetAttribute("State", "Empty")
		model:SetAttribute("Id", self.id)
		self._models[self.id] = {
			model = model,
			leader = nil,
			_otherPlayers = {},
			_numberOfPlayers = 0,
			_lobbySize = 4,
            _planePart = model.Parent.PlanePart,
			tpPart = model.Parent.TpPart,
		}
		self.id = self.id + 1

		return function() end
	end)
end

function LobbyService:onStart()
	reqEnter:OnRequest(function(user, Id)
		-- print("enters server" .. Id)

		local player = user:getInstance()
		self._models[Id].leader = player
		self._models[Id].model:SetAttribute("State", "Full")
		self._models[Id]._numberOfPlayers = 1
		task.wait(0.3)
		local character = player.Character or player.CharacterAdded:Wait()
		character:PivotTo(self._models[Id].tpPart.CFrame)

		return true
	end)

	reqJoin:OnRequest(function(user, Id)
		local player = user:getInstance()
		if self._models[self.id]._numberOfPlayers + 1 < self._models[self.id]._lobbySize then
			table.insert(self._models[self.id]._otherPlayersher, player)
			self._models[self.id]._numberOfPlayers += 1
			self._models[Id].model:SetAttribute(
				"Occupancy",
				self._models[self.id]._numberOfPlayers .. "/" .. self._lobbySize
			)
			self._models[Id].model:SetAttribute("State", "Join")
			return true
		elseif self._models[self.id]._numberOfPlayers + 1 == self._models[self.id]._lobbySize then
			self._models[self.id]._numberOfPlayers += 1
			self._models[Id].model:SetAttribute(
				"Occupancy",
				self._models[self.id]._numberOfPlayers .. "/" .. self._lobbySize
			)
            self:startTeleporting(Id)
			self._models[Id].model:SetAttribute("State", "Full")
			return true
		end
		return false
	end)

	cancel:OnRequest(function(user, Id)
		local player = user:getInstance()
		if player == self._models[Id].leader then
			self._models[Id].model:SetAttribute("State", "Empty")
			self._models[Id].model:SetAttribute("Occupancy", "Occupied")
			self._models[Id]._numberOfPlayers = 0
			self._models[Id].leader = nil
			for i, v in self._models[Id]._otherPlayers do
				local character = player.Character or player.CharacterAdded:Wait()
				character:PivotTo(LobbyPoint:GetPivot())
				local t = self._models[Id].otherPlayers
				local index = table.find(t, player)
				if index then
					table.remove(t, index)
				end
                forceClose:Fire(v)
			end
		else
			if self._models[Id].leader == nil then
				return false
			end
			self._models[Id]._numberOfPlayers -= 1
			self._models[Id].model:SetAttribute("State", "Join")
			local t = self._models[Id].otherPlayers
			local index = table.find(t, player)
			if index then
				table.remove(t, index)
			end
            if self._models[Id]._numberOfPlayers == self._models[Id]._lobbySize - 1 then 
                for i, plr in self._models[Id]._otherPlayers do
                    stopCounter:Fire(plr)
                end
                stopCounter:Fire(self._models[Id].leader)
            end
		end

		local character = player.Character or player.CharacterAdded:Wait()
		character:PivotTo(LobbyPoint:GetPivot())
		return true
	end)

	create:OnRequest(function(user, Id, numberOfPlayer, diffficutly)
		local player = user:getInstance()
		if player == self._models[Id].leader then
			self._models[Id]._lobbySize = numberOfPlayer
			if numberOfPlayer > 1 then
				self._models[Id].model:SetAttribute("Occupancy", "1/" .. self._models[Id]._lobbySize)
				self._models[Id].model:SetAttribute("State", "Join")
				return true
			else
				self._models[Id].model:SetAttribute("Occupancy", "Occupied")

                for i, plr in self._models[Id]._otherPlayers do
                    startCounter:Fire(plr)
                end
                startCounter:Fire(self._models[Id].leader)
                self._models[Id].model:SetAttribute("Occupancy", "1/1")
				self:startTeleporting(Id)
				return true
			end
		end

		return false
	end)
end

return LobbyService
