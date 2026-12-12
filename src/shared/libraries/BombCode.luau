--!nonstrict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local ContextActionService = game:GetService("ContextActionService")

local Network = require(ReplicatedStorage.Packages.Net)
local Observers = require(ReplicatedStorage.Packages.Observers)
local Ratelimit = require(ReplicatedStorage.Packages.Ratelimit)

-- The explosion every other player already sees for this bomb. Resolved through
-- shared() rather than by path: this file runs from inside the tool, which has
-- no stable path to the client tree, and Aether puts its resolver on the global
-- shared table so any client script can reach it.
--
-- Client only, which is what makes the name unambiguous -- the server has a
-- different module of the same name, but it is not in this VM's index.
local Trap = shared("Trap")

local ns = Network.Client("Mine")
local dig = ns:Event("Dig")
local replicate = ns:Event("ReplicateBomb")

local limit = Ratelimit(1, 1)

local tool = script.Parent
local player = Players.LocalPlayer
local ACTION = "BombAction"

local character
local power = 60

local function setup()
	Observers.observeCharacter(function(plr, chr)
		if plr == player then
			character = chr
		end
		return function() end
	end)
end

local function throw()
	if not character or not character.PrimaryPart then return nil end

	local root = character.PrimaryPart
	local camera = workspace.CurrentCamera
	local cameraLook = camera.CFrame.LookVector
	local charLook = root.CFrame.LookVector.Unit

	-- cross product → character's right vector → strip lateral drift from camera aim
	local charRight = charLook:Cross(Vector3.new(0, 1, 0)).Unit
	local direction = (cameraLook - charRight * cameraLook:Dot(charRight)).Unit

	local bombClone = script.Parent.Handle:Clone()
	bombClone.CFrame = root.CFrame * CFrame.new(0, 1, -2)
	bombClone.Anchored = false
	bombClone.CanCollide = false
	bombClone.Parent = workspace.ThrownBombs

	bombClone.AssemblyLinearVelocity = direction * power

	-- turn collision on after it clears the character
	task.delay(0.15, function()
		if bombClone and bombClone.Parent then
			bombClone.CanCollide = true
		end
	end)

	local landed = false
	local landPos = nil
	local conn

	conn = bombClone.Touched:Connect(function(hit)
		if landed then return end
		if hit:IsDescendantOf(character) then return end
		if hit.Parent == workspace.ThrownBombs then return end
		-- Petrol pockets do not set it off: it flies on through them
		local pockets = workspace:FindFirstChild("PetrolPockets")
		if pockets and hit:IsDescendantOf(pockets) then return end
		landed = true
		conn:Disconnect()
		landPos = bombClone.Position

		-- Played here rather than waiting for the server to say so: the thrower
		-- is deliberately excluded from the replicated copy (MiningService fires
		-- it with FireExcept), so without this the one person who threw the bomb
		-- is the only one who never sees it go off.
		Trap.Play(landPos)
		bombClone:Destroy()
	end)
	replicate:Fire(bombClone.Position, direction, power, tool.Name)

	-- safety timeout so it doesn't fly forever
	task.delay(6, function()
		if not landed then
			landed = true
			pcall(function() conn:Disconnect() end)
			if bombClone and bombClone.Parent then
				landPos = bombClone.Position
				Trap.Play(landPos)
				bombClone:Destroy()
			end
		end
	end)

	while not landed do
		task.wait()
	end

	return landPos
end

local function handleAction(_, state)
	if state ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end
	if not limit() then return Enum.ContextActionResult.Sink end

	local pos = throw()
	if pos then
		dig:Fire(pos)
	end

	return Enum.ContextActionResult.Sink
end

tool.Equipped:Connect(function()
	setup()
	ContextActionService:BindAction(
		ACTION,
		handleAction,
		true,
		Enum.UserInputType.MouseButton1,
		Enum.UserInputType.Touch,
		Enum.KeyCode.ButtonR2
	)
end)

tool.Unequipped:Connect(function()
	ContextActionService:UnbindAction(ACTION)
end)
