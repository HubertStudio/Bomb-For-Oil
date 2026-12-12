--[[
	Aether.Ops (Client)
	Observe live announcements pushed by the server. Access with shared("Ops").

	  Ops:onAnnouncement(fn)   — fn(text); returns a disconnect function
]]

local RunService = game:GetService("RunService")

assert(not RunService:IsServer(), "Aether.Ops (client) can only be used on the client")

local NAMESPACE = "AetherOps"

local _observers: { (text: string) -> () } = {}

local Ops = {}

function Ops:onAnnouncement(fn: (text: string) -> ()): () -> ()
	table.insert(_observers, fn)
	return function()
		local index = table.find(_observers, fn)
		if index then
			table.remove(_observers, index)
		end
	end
end

function Ops._setup(net: any)
	local ns = net.Client(NAMESPACE)
	ns:Event("announce"):On(function(payload: { text: string })
		for _, fn in _observers do
			task.spawn(fn, payload.text)
		end
	end)
end

return Ops
