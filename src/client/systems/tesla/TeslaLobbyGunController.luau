--!nonstrict

--[=[
	The Tesla gun firing in the lobby. The blaster leaves the Tesla gun alone
	(BlasterController: its gameplay chain lightning needs the gameplay place's
	zombies and towers), so in the lobby this fires it instead: the same bolt
	(teslaArcs, the tesla tower's LightningBolt look), the gun's own muzzle
	particles, its shoot sound and its Shoot animation. The lobby has no
	zombies, so a strike hurts nothing: the bolt just lands where the player
	aims (the first thing the crosshair is on, or its range out).

	  aiming       as every other gun: the blaster's own reticle and ammo box
	               (GuiController, ammo "inf") and its over-the-shoulder aim
	               (ThirdPersonAimController: the reticle on the mouse, the
	               character turned to face it), up while the gun is in hand.
	               The bolt lands on the point that aim finds (getAimTarget),
	               or straight ahead of the camera in first person, as a
	               blaster's shot does.

	  holding it   only the copy the server handed out (GunsService marks it
	               IsTeslaGun, and only gives it to owners), held in the hand
	  firing       click / tap (held down: again every 60 / rateOfFire
	               seconds, the tool's own numbers), drawn here at once, and
	               sent to the server (Net "TeslaGun" Shoot), which checks it
	               and tells every other client to draw it (Chain)
]=]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Net = shared("Net")
local teslaArcs = shared("teslaArcs")
local GuiController = shared("GuiController")
local ThirdPersonAimController = shared("ThirdPersonAimController")
local castRays = shared("castRays")
local isThirdPerson = shared("isThirdPerson")

local LocalPlayer = Players.LocalPlayer

local TOOL_NAME = "TeslaGun"
-- Set by the server on the copy it hands out (GunsService)
local MARK = "IsTeslaGun"
-- Used when the tool does not say: shots a minute, and how far it reaches in studs
local DEFAULT_RATE_OF_FIRE = 300
local DEFAULT_RANGE = 60
-- Where the bolt leaves the gun: this attachment on its Body, else its MuzzleAttachment
local MUZZLE_NAME = "Shooting"
-- The gun going off (the gameplay place's TeslaGunShoot sound, as the Tesla video plays it)
local SHOOT_SOUND = { id = "rbxassetid://115191679499170", volume = 0.34, rollOff = { 8, 150 } }

local ns = Net.Client("TeslaGun")
-- Client -> server: (tool, where the bolt lands)
local shootEvent = ns:Event("Shoot")
-- Server -> every other client: (tool, where the bolt lands)
local chainEvent = ns:Event("Chain")

local TeslaLobbyGunController = {}

-- The point the bolt leaves `tool` from, or nil
local function muzzleOf(tool: Tool): Attachment?
	local body = tool:FindFirstChild("Body", true)
	local named = body and body:FindFirstChild(MUZZLE_NAME, true)
	if named and named:IsA("Attachment") then
		return named
	end
	local muzzle = tool:FindFirstChild("MuzzleAttachment", true)
	return if muzzle and muzzle:IsA("Attachment") then muzzle else nil
end

-- The strike, as anyone sees it: the bolt from the muzzle (following the gun as it moves) to `landing`,
-- the gun's own sparks and its sound
local function drawStrike(tool: Tool, landing: Vector3)
	if not tool:IsDescendantOf(workspace) then
		return
	end
	local muzzle = muzzleOf(tool)
	local handle = tool:FindFirstChild("Handle")
	teslaArcs.draw(function()
		if muzzle and muzzle.Parent then
			return muzzle.WorldPosition
		end
		return if handle and handle.Parent then handle.Position else nil
	end, function()
		return landing
	end, 1)

	-- Every one-shot particle the gun carries (its muzzle flash and lightning sparks)
	for _, emitter in tool:GetDescendants() do
		if emitter:IsA("ParticleEmitter") then
			emitter:Emit(emitter:GetAttribute("EmitCount") or 1)
		end
	end

	local sound = Instance.new("Sound")
	sound.SoundId = SHOOT_SOUND.id
	sound.Volume = SHOOT_SOUND.volume
	sound.RollOffMinDistance = SHOOT_SOUND.rollOff[1]
	sound.RollOffMaxDistance = SHOOT_SOUND.rollOff[2]
	sound.Parent = muzzle or handle
	sound.Ended:Once(function()
		sound:Destroy()
	end)
	sound:Play()
end

-- Where a shot lands, as a blaster's would: in third person the point under the reticle (`aim`'s
-- getAimTarget, up to `range`), in first person the first thing straight ahead of the camera
local function aimPoint(aim, range: number): Vector3?
	if not LocalPlayer.Character then
		return nil
	end
	if isThirdPerson() then
		return aim:getAimTarget(range)
	end
	local view = workspace.CurrentCamera.CFrame
	local result = castRays(LocalPlayer, view.Position, { view.LookVector * range }, 0.05)[1]
	return result and result.position
end

-- Fires `tool`, held, while the trigger is down, at its own rate; its Idle while held
function TeslaLobbyGunController:_hold(tool: Tool)
	local character = tool.Parent
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	local tracks = {}
	local animations = tool:FindFirstChild("Animations")
	if animator and animations then
		for _, name in { "Idle", "Shoot" } do
			local animation = animations:FindFirstChild(name)
			if animation and animation:IsA("Animation") then
				tracks[name] = animator:LoadAnimation(animation)
			end
		end
	end
	if tracks.Idle then
		tracks.Idle.Looped = true
		tracks.Idle:Play()
	end

	-- The reticle and the over-the-shoulder aim, as a blaster shows them while drawn
	local gui = GuiController.new(tool)
	gui:setAmmo(math.huge)
	gui:setReloading(false)
	gui:setEndless(true)
	gui:enable()
	local aim = ThirdPersonAimController.new(tool, gui)
	aim:enable()

	local down = false
	local lastShot = 0
	local function shoot()
		local rate = tonumber(tool:GetAttribute("rateOfFire")) or DEFAULT_RATE_OF_FIRE
		local now = os.clock()
		if now - lastShot < 60 / math.max(rate, 1) then
			return
		end
		local landing = aimPoint(aim, tonumber(tool:GetAttribute("range")) or DEFAULT_RANGE)
		if not landing then
			return
		end
		lastShot = now
		if tracks.Shoot then
			tracks.Shoot:Play(0)
		end
		gui:kick()
		drawStrike(tool, landing)
		shootEvent:Fire(tool, landing)
	end

	local connections = {}
	table.insert(connections, tool.Activated:Connect(function()
		down = true
		shoot()
	end))
	table.insert(connections, tool.Deactivated:Connect(function()
		down = false
	end))
	table.insert(connections, RunService.Heartbeat:Connect(function()
		if down then
			shoot()
		end
	end))
	-- Put away (or gone with the character): everything above taken down, once
	local done = false
	local function putAway()
		if done then
			return
		end
		done = true
		down = false
		for _, connection in connections do
			connection:Disconnect()
		end
		for _, track in tracks do
			track:Stop()
		end
		aim:destroy()
		gui:destroy()
	end
	table.insert(connections, tool.Unequipped:Connect(putAway))
	table.insert(connections, tool.Destroying:Connect(putAway))
end

function TeslaLobbyGunController:onInit() end

function TeslaLobbyGunController:onStart()
	-- Another player's strike, checked by the server
	chainEvent:On(function(tool, landing)
		if typeof(tool) == "Instance" and tool:IsA("Tool") and typeof(landing) == "Vector3" then
			drawStrike(tool, landing)
		end
	end)

	-- The Tesla gun taken in hand
	local function watch(character: Model)
		character.ChildAdded:Connect(function(child)
			if child:IsA("Tool") and child.Name == TOOL_NAME and child:GetAttribute(MARK) then
				self:_hold(child)
			end
		end)
	end
	if LocalPlayer.Character then
		watch(LocalPlayer.Character)
	end
	LocalPlayer.CharacterAdded:Connect(watch)
end

return TeslaLobbyGunController
