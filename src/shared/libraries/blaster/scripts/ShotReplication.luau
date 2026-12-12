--!nocheck
local drawRayResults = shared("drawRayResults")
local castRays = shared("castRays")
local playRandomSoundFromSource = shared("playRandomSoundFromSource")
local muzzleFlash = shared("muzzleFlash")
local RecentShots = shared("RecentShots")

-- Same namespace BlasterController opens -- Net caches namespaces by name, so
-- this is the same channel rather than a second one
local Net = shared("Net")

local ns = Net.Client("Blaster")
local replicateShotEvent = ns:Event("ReplicateShot")

local function onReplicateShotEvent(blaster: Tool, position: Vector3, rayResults: { castRays.RayResult })
	-- A tier II+ gun's bullets throw the zombies they kill along their path,
	-- higher each tier (RecentShots): each one's line, from the shooter's eye
	-- -- where the server cast it from, not the muzzle drawn below -- to where
	-- it stopped
	if RecentShots.Throws(blaster) then
		for _, rayResult in rayResults do
			RecentShots.Ray(position, rayResult.position, blaster)
		end
	end

	-- Make sure that the blaster is currently streamed in
	if blaster and blaster:IsDescendantOf(game) then
		local handle = blaster.Handle
		local sounds = blaster.Sounds
		local emitter = handle.AudioEmitter
		local muzzle = blaster:FindFirstChild("MuzzleAttachment", true)

		-- If the blaster has a MuzzleAttachment, we'll use that as the laser starting point, otherwise
		-- default to the blaster's pivot position.
		if muzzle then
			position = muzzle.WorldPosition

			-- Play VFX: the flash, toward where the shot went
			muzzleFlash(muzzle, rayResults[1] and rayResults[1].position, false)
		else
			position = blaster:GetPivot().Position
		end

		-- Play SFX
		playRandomSoundFromSource(sounds.Shoot, emitter)
	end

	-- Out of their gun's muzzle as it moves while the tracers fly, when it has one
	local origin = nil
	local muzzle = blaster and blaster:IsDescendantOf(game) and blaster:FindFirstChild("MuzzleAttachment", true)
	if muzzle then
		origin = function()
			return muzzle.WorldPosition
		end
	end
	drawRayResults(position, rayResults, origin)
end

--[=[
	Starts drawing other players' shots, once per client.

	Same reason as AccessoryFiltering: this used to connect at require time and
	return nothing, which shared() cannot load at all -- and nothing required it,
	so it never ran and other players' shots were invisible.

	Guarded, so calling it from a tool script that runs once per blaster equips
	only ever connects the one listener.
]=]
local started = false

return function()
	if started then
		return
	end
	started = true

	replicateShotEvent:On(onReplicateShotEvent)
end
