--!nonstrict

--[=[
	Plays the effects for things defences do.

	The server decides when a trap goes off and deals the damage; the bang
	itself is client work -- particles and a sound -- so it arrives as an event
	and is played here.

	Same explosion the bombs use, through the Trap component.
]=]

local RunService = game:GetService("RunService")
local Profiler = shared("Profiler")

local Net = shared("Net")
local Trap = shared("Trap")
local Projectile = shared("Projectile")
local RecentBlasts = shared("RecentBlasts")

local ns = Net.Client("Defence")
local defenceExploded = ns:Event("DefenceExploded")
local defenceTarget = ns:Event("DefenceTarget")
local defenceChain = ns:Event("DefenceChain")
local defenceShot = ns:Event("DefenceShot")

local DefenceEffectsController = {}

function DefenceEffectsController:onInit() end

function DefenceEffectsController:onStart()
	-- Textures down before the first explosion rather than during it. Returns
	-- immediately; the fetching happens on its own thread.
	Trap.Preload()

	defenceExploded:On(Profiler.wrap("Defence.Explosion", function(position)
		if typeof(position) ~= "Vector3" then
			return
		end

		-- The trap snapping, under the bang
		shared("SoundController"):Play("TrapTrigger", position, { gap = 0.1, max = 2 })
		Trap.Play(position)

		-- So whatever it kills is thrown away from it
		RecentBlasts.Record(position)
	end))

	-- Only sent when a tower's mark changes, not per shot. The arrows between
	-- are simulated locally off the part's FireRate.
	defenceTarget:On(Profiler.wrap("Defence.SetTarget", function(towerPart, netId)
		if typeof(towerPart) ~= "Instance" then
			return
		end

		Projectile.SetTarget(towerPart, netId)
	end))

	-- One message per mortar shell, the moment the server throws it: drawn
	-- then, rather than on a cadence guessed here
	defenceShot:On(Profiler.wrap("Defence.Shot", function(towerPart, netId, aimedAt)
		if typeof(towerPart) ~= "Instance" or type(netId) ~= "number" then
			return
		end

		Projectile.Shoot(towerPart, netId, if typeof(aimedAt) == "Vector3" then aimedAt else nil)
	end))

	-- One message per chain strike, carrying every link. Sent rather than
	-- simulated because which zombies a chain forks to is the server's decision.
	defenceChain:On(Profiler.wrap("Defence.Chain", function(towerPart, links)
		if typeof(towerPart) ~= "Instance" or type(links) ~= "table" then
			return
		end

		Projectile.Chain(towerPart, links)
	end))

	RunService.Heartbeat:Connect(Profiler.wrap("Defence.Projectiles", function(dt)
		Projectile.Update(dt)
	end))
end

return DefenceEffectsController
