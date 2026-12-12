local Players = game:GetService("Players")

local Meteor = shared("Meteor")

local player = Players.LocalPlayer

-- One channel for every handler ever cloned. Meteor creates a Signal per name on
-- first use and never reclaims one, so a name per clone would leak a Signal per
-- blaster the player has ever held -- the clone itself is the address instead,
-- passed along and matched on the far side.
local BIND_CHANNEL = "BlasterDestructionBind"

-- The sibling in this folder. Cloned into PlayerScripts and run rather than
-- required, which is why it is a .client.luau -- a plain .luau would compile to
-- a ModuleScript, and a ModuleScript parented into PlayerScripts does nothing at
-- all, silently.
--
-- It takes its work over Meteor rather than through a BindableEvent child, so
-- the template is a bare script with nothing to assemble around it.
local destructionHandlerTemplate = script.Parent.DestructionHandler

-- When using Deferred signal mode: scripts parented to an object cannot listen to that object's Destroying event, since it is
-- disconnected up before being executed.
-- To avoid this, we'll use a hacky solution and clone a listener script into PlayerScripts.
-- This script will continue running after the instance is destroyed and allow us to run e.g. cleanup code when it gets destroyed.
local function bindToInstanceDestroyed(instance: Instance, callback: () -> ())
	local destructionHandler = destructionHandlerTemplate:Clone()
	destructionHandler.Parent = player.PlayerScripts

	-- Deferred so the clone has run and subscribed before the message goes out.
	-- Meteor is a plain in-memory bus with no backlog: fire it first and nobody
	-- is listening yet, and the handler waits forever for work it already missed.
	task.defer(function()
		Meteor:Fire(BIND_CHANNEL, destructionHandler, instance, callback)
	end)
end

return bindToInstanceDestroyed
