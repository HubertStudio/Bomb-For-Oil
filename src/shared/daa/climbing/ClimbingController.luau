--!nonstrict
local Players = game:GetService("Players")
local CollectionService = game:GetService("CollectionService")
local ContextActionService = game:GetService("ContextActionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Observers = require(ReplicatedStorage.mylittlepackage.Observers)
local Spr = require(ReplicatedStorage.mylittlepackage.Spr)

local LocalPlayer = Players.LocalPlayer

local DEBUG = true -- prints when a climb starts/ends; turn off once tuned

local WALL_CHECK_DISTANCE = 3 -- how far ahead a wall still counts as climbable
local CLIMB_SPEED = 13 -- studs/sec of upward movement while Space is held
local DESCEND_SPEED = 13 -- studs/sec of downward movement while Ctrl is held
local GROUND_PROBE_DEPTH = 500 -- how far down to look for the ground when X is pressed
local DROP_TIMEOUT = 3 -- seconds before a stalled X descent gives up and detaches
local STRAFE_SPEED = 13 -- studs/sec sideways along the wall face with A / D
local TOP_OUT_DISTANCE = 2 -- forward nudge once you rise past the wall's top
local TOP_OUT_SETTLE = 0.25 -- time for the spring to reach the ledge before detaching
local CLIMB_DAMPING = 3 -- critically damped: eases to a stop without overshooting
local CLIMB_FREQUENCY = 4 -- how tightly the character tracks the climb target
local DROP_FREQUENCY = 3 -- spring frequency for the X descent; higher = faster drop
local ROTATE_SPEED = 4 -- how quickly the body swings around; lower = lazier turn
local MAX_TURN_ANGLE = 60 -- degrees off the wall the body turns when strafing

local NO_CLIMB_TAG = "PlayBounds" -- parts tagged with this can't be climbed

local ACTION_NAME = "ClimbOrJump"

local ClimbingController = {}

local _character = nil
local _humanoid = nil
local _rootPart = nil
local _climbing = false
local _jumpHeld = false
local _climbId = 0
local _frozen = false -- while true, an active climb holds its exact spot and ignores all input

local function cast(origin: Vector3, direction: Vector3, ignore: Instance): RaycastResult?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { ignore }
	return workspace:Raycast(origin, direction, params)
end


local function flatLook(): Vector3?
	local root = _rootPart
	if not root then
		return nil
	end

	local look = root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-4 then
		return nil
	end
	return flat.Unit
end

local function wallAhead(direction: Vector3?): RaycastResult?
	local root = _rootPart
	if not root or not direction then
		return nil
	end

	local hit = cast(root.Position, direction * WALL_CHECK_DISTANCE, _character)
	if hit and CollectionService:HasTag(hit.Instance, NO_CLIMB_TAG) then
		return nil
	end
	return hit
end


local function startClimbing()
	if _climbing or _frozen then
		return
	end

	local root = _rootPart
	local humanoid = _humanoid
	if not root or not humanoid then
		return
	end

	_climbId += 1
	local climbId = _climbId
	_climbing = true


	humanoid.PlatformStand = true

	if DEBUG then
		-- print("[Climb] attached to wall")
	end

	local climbTarget = root.Position


	local groundHit = cast(root.Position, Vector3.new(0, -50, 0), _character)
	local standOffset = if groundHit then root.Position.Y - groundHit.Position.Y else 3

	
	local wallDirection = flatLook()

	local facingNow = wallDirection

	task.spawn(function()
	
		local ok, err = pcall(function()
			while _climbId == climbId do
				local dt = RunService.RenderStepped:Wait()
				if _climbId ~= climbId then
					return
				end

				if _frozen then
					-- Root stays unanchored, so gravity is still pulling; zero it
					-- out every frame to hold in place instead
					root.AssemblyLinearVelocity = Vector3.zero
					root.AssemblyAngularVelocity = Vector3.zero
					continue
				end


				if UserInputService:IsKeyDown(Enum.KeyCode.X) then
					local floor = cast(climbTarget, Vector3.new(0, -GROUND_PROBE_DEPTH, 0), _character)
					if floor then
						local groundPos =
							Vector3.new(climbTarget.X, floor.Position.Y + standOffset, climbTarget.Z)
						local face = facingNow or wallDirection
						climbTarget = groundPos
						Spr.target(root, CLIMB_DAMPING, DROP_FREQUENCY, {
							CFrame = if face
								then CFrame.lookAt(groundPos, groundPos + face)
								else CFrame.new(groundPos) * root.CFrame.Rotation,
						})

						
						local deadline = os.clock() + DROP_TIMEOUT
						while
							_climbId == climbId
							and os.clock() < deadline
							and (root.Position - groundPos).Magnitude > 0.5
						do
							RunService.RenderStepped:Wait()
							root.AssemblyLinearVelocity = Vector3.zero
							root.AssemblyAngularVelocity = Vector3.zero
						end
					end

					if DEBUG then
						-- print("[Climb] released -- descended to the ground")
					end
					return
				end

		
				local ascending = _jumpHeld or UserInputService:IsKeyDown(Enum.KeyCode.W)

				local hit = wallAhead(wallDirection)
				if not hit then
				
					if ascending and wallDirection then
						climbTarget += wallDirection * TOP_OUT_DISTANCE
						Spr.target(root, CLIMB_DAMPING, CLIMB_FREQUENCY, {
							CFrame = CFrame.lookAt(climbTarget, climbTarget + wallDirection),
						})
						task.wait(TOP_OUT_SETTLE)
					end
					if DEBUG then
						-- print("[Climb] detached -- no wall in front")
					end
					return
				end

		
				local normalFlat = Vector3.new(hit.Normal.X, 0, hit.Normal.Z)
				if normalFlat.Magnitude > 1e-4 then
					wallDirection = -normalFlat.Unit
				end

			
				if ascending then
					climbTarget += Vector3.new(0, CLIMB_SPEED * dt, 0)
				end

				if
					UserInputService:IsKeyDown(Enum.KeyCode.S)
					or UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
					or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
				then
					climbTarget -= Vector3.new(0, DESCEND_SPEED * dt, 0)

					local floor = cast(climbTarget, Vector3.new(0, -(standOffset + 0.5), 0), _character)
					if floor then
				
						root.CFrame = CFrame.new(climbTarget.X, floor.Position.Y + standOffset, climbTarget.Z)
							* root.CFrame.Rotation
						if DEBUG then
							-- print("[Climb] descended to the ground")
						end
						return
					end
				end

				local strafe = 0
				if UserInputService:IsKeyDown(Enum.KeyCode.A) then
					strafe -= 1
				end
				if UserInputService:IsKeyDown(Enum.KeyCode.D) then
					strafe += 1
				end

				local desiredFacing = wallDirection
				if strafe ~= 0 then
					local along = Vector3.yAxis:Cross(hit.Normal)
					if along.Magnitude > 1e-4 then
						local slide = along.Unit * strafe
						climbTarget += slide * (STRAFE_SPEED * dt)

					
						if wallDirection then
							local turn = math.rad(MAX_TURN_ANGLE)
							desiredFacing = (wallDirection * math.cos(turn) + slide * math.sin(turn)).Unit
						else
							desiredFacing = slide
						end
					end
				end

			
				if desiredFacing then
					if facingNow then
						local blended = facingNow:Lerp(desiredFacing, math.clamp(ROTATE_SPEED * dt, 0, 1))
						facingNow = if blended.Magnitude > 1e-3 then blended.Unit else desiredFacing
					else
						facingNow = desiredFacing
					end

					Spr.target(root, CLIMB_DAMPING, CLIMB_FREQUENCY, {
						CFrame = CFrame.lookAt(climbTarget, climbTarget + facingNow),
					})
				end

	
				root.AssemblyLinearVelocity = Vector3.zero
				root.AssemblyAngularVelocity = Vector3.zero
			end
		end)

	
		Spr.stop(root)
		humanoid.PlatformStand = false

		if _climbId == climbId then
			_climbing = false
		end

		if not ok then
			warn("[Climb] climb failed:", err)
		end
	end)
end

function _onJumpAction(_actionName, inputState)
	if inputState == Enum.UserInputState.End or inputState == Enum.UserInputState.Cancel then
		_jumpHeld = false
		return Enum.ContextActionResult.Pass
	end

	if inputState ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end

	_jumpHeld = true

	
	if _climbing then
		return Enum.ContextActionResult.Sink
	end

	if wallAhead(flatLook()) then
		startClimbing()
		return Enum.ContextActionResult.Sink
	end

	return Enum.ContextActionResult.Pass 
end

function ClimbingController.SetFrozen(frozen: boolean)
	_frozen = frozen
end

local FROZEN_COLOR = Color3.fromRGB(200, 60, 60)
local UNFROZEN_COLOR = Color3.fromRGB(60, 180, 75)

local function bindFreezeButton()
	local playerGui = LocalPlayer:WaitForChild("PlayerGui")
	local screenGui = playerGui:WaitForChild("ScreenGui")
	local frame = screenGui:WaitForChild("Frame")
	local button = frame:WaitForChild("TextButton")

	button.BackgroundColor3 = if _frozen then FROZEN_COLOR else UNFROZEN_COLOR

	button.MouseButton1Click:Connect(function()
		local frozen = not _frozen
		ClimbingController.SetFrozen(frozen)
		button.BackgroundColor3 = if frozen then FROZEN_COLOR else UNFROZEN_COLOR
	end)
end

function onInit()
	Observers.observeCharacter(function(player, character)
		if player ~= LocalPlayer then
			return function() end
		end

		_character = character
		_humanoid = character:WaitForChild("Humanoid")
		_rootPart = character:WaitForChild("HumanoidRootPart")

		return function()
		
			_climbId += 1
			_climbing = false
			_jumpHeld = false
			_character = nil
			_humanoid = nil
			_rootPart = nil
		end
	end)
end

function onStart()
	task.spawn(bindFreezeButton)

	ContextActionService:BindActionAtPriority(
		ACTION_NAME,
		function(...)
			return _onJumpAction(...)
		end,
		false,
		Enum.ContextActionPriority.High.Value,
		Enum.KeyCode.Space,
		Enum.KeyCode.ButtonA
	)
end

onInit()

onStart()

return ClimbingController
