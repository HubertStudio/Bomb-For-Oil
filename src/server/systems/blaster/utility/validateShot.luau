local Workspace = game:GetService("Workspace")

local Constants = shared("Constants")
local shotDebug = shared("shotDebug")

local TIMESTAMP_BUFFER_CONSTANT = 1
local POSITION_BUFFER_CONSTANT = 5
local POSITION_BUFFER_FACTOR = 0.4

-- How far into the server's future a shot's timestamp may be, in seconds. The
-- client stamps shots with Workspace:GetServerTimeNow(), the engine's synced
-- estimate of this clock, which can still land a hair ahead of it. With no
-- allowance at all, a client a millisecond fast had every shot refused while
-- its hitmarker still showed. Small enough that it buys a cheater nothing.
local FUTURE_TOLERANCE = 0.25

-- Says why a shot was refused, and returns false so a check can end on it
local function reject(player: Player, reason: string, ...: any): boolean
	shotDebug(player, reason, ...)
	return false
end

local function validateShot(player: Player, timestamp: number, blaster: Tool, origin: CFrame): boolean
	-- Validate timestamp
	local now = Workspace:GetServerTimeNow()
	if timestamp > now + FUTURE_TOLERANCE then
		return reject(player, "timestamp %.3fs in the server's future (allowed %.2fs)", timestamp - now, FUTURE_TOLERANCE)
	end
	if timestamp < now - TIMESTAMP_BUFFER_CONSTANT then
		return reject(player, "timestamp %.3fs old (allowed %.2fs)", now - timestamp, TIMESTAMP_BUFFER_CONSTANT)
	end

	-- Make sure the character exists, is alive, and has a PrimaryPart
	local character = player.Character
	if not character then
		return reject(player, "no character")
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return reject(player, "no humanoid")
	end
	if humanoid.Health <= 0 then
		return reject(player, "shooter is dead on the server")
	end
	local primaryPart = character.PrimaryPart
	if not primaryPart then
		return reject(player, "no PrimaryPart")
	end

	-- Make sure the blaster is equipped
	if blaster.Parent ~= character then
		return reject(player, "blaster not equipped on the server (parent: %s)", blaster.Parent and blaster.Parent:GetFullName() or "nil")
	end

	-- Make sure the blaster is not being reloaded
	local isReloading = blaster:GetAttribute(Constants.RELOADING_ATTRIBUTE)
	if isReloading then
		return reject(player, "blaster is reloading on the server")
	end

	-- Make sure the blaster has enough ammo
	local ammo = blaster:GetAttribute(Constants.AMMO_ATTRIBUTE)
	if type(ammo) ~= "number" or ammo <= 0 then
		return reject(player, "no ammo on the server (ammo = %s)", tostring(ammo))
	end

	-- Make sure the origin position is within a reasonable distance from the character
	local distance = (primaryPart.Position - origin.Position).Magnitude
	local maxDistance = POSITION_BUFFER_CONSTANT + primaryPart.AssemblyLinearVelocity.Magnitude * POSITION_BUFFER_FACTOR
	if distance > maxDistance then
		return reject(player, "shot origin %.1f studs from the character (max %.1f)", distance, maxDistance)
	end

	return true
end

return validateShot
