-- When using Deferred signal mode: scripts parented to objects are not able to listen to their own .Destroying event.
-- This script is cloned and used to listen to the .Destroying event in a separate thread.

local Meteor = shared("Meteor")

-- Every handler listens on the one channel, so each message names which clone it
-- is for and the rest ignore it. Cheap: there is one of these per blaster being
-- held, not per shot.
local BIND_CHANNEL = "BlasterDestructionBind"

local bindConnection
bindConnection = Meteor[BIND_CHANNEL]:Connect(function(target: Instance, instance: Instance, callback: () -> ())
	if target ~= script then
		return
	end

	-- This clone has its instructions and will never need another. Dropped now
	-- rather than left to script:Destroy() below, which does not disconnect a
	-- Meteor signal -- nothing owns these connections but the closure itself.
	bindConnection:Disconnect()

	local destroyingConnection
	local ancestryChangedConnection

	-- Listen to AncestryChanged as well as Destroying, since some events like falling into the void
	-- do not actually Destroy instances.
	ancestryChangedConnection = instance.AncestryChanged:Connect(function()
		if not instance:IsDescendantOf(game) then
			destroyingConnection:Disconnect()
			ancestryChangedConnection:Disconnect()
			callback()
			script:Destroy()
		end
	end)

	destroyingConnection = instance.Destroying:Once(function()
		-- No need to disconnect destroyingConnection since we're only connecting to it :Once
		ancestryChangedConnection:Disconnect()
		callback()
		script:Destroy()
	end)
end)
