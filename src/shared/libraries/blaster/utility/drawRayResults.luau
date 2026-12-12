--!nonstrict

local castRays = shared("castRays")
local laserBeamEffect = shared("laserBeamEffect")
local impactEffect = shared("impactEffect")
local taggedNpcFromRay = shared("taggedNpcFromRay")

-- `origin()`, if given, is the muzzle as it is now: the tracers come out of it
-- the whole way, however the shooter moves (laserBeamEffect)
local function drawRayResults(position: Vector3, rayResults, origin: (() -> Vector3)?)
	for _, rayResult in rayResults do
		local impact = nil
		if rayResult.instance then
			-- A zombie hit is a character hit. Zombies have no Humanoid on the
			-- client, so taggedHumanoid alone never caught them: found by their
			-- NPC tag instead, the way the shot's damage finds them
			local isCharacter = rayResult.taggedHumanoid ~= nil or taggedNpcFromRay(rayResult.instance) ~= nil
			local at, normal = rayResult.position, rayResult.normal
			impact = function()
				impactEffect(at, normal, isCharacter)
			end
		end

		-- The impact lands with the tracer, not as the shot is taken: the
		-- tracer takes a while to fly out there (laserBeamEffect)
		laserBeamEffect(position, rayResult.position, origin, impact)
	end
end

return drawRayResults
