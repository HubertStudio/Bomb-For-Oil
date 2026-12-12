--[[
	Aether.Leaderboards (Client)
	Observe replicated top-N boards. Access with shared("Leaderboards").

	  Leaderboards:observe(boardId, fn)  — fn(top) now + on refresh; returns disconnect
	      top: { { userId, value, name }, ... }
]]

local RunService = game:GetService("RunService")

assert(not RunService:IsServer(), "Aether.Leaderboards (client) can only be used on the client")

local NAMESPACE = "AetherLeaderboards"

local _boards: { [string]: { any } } = {}
local _observers: { [string]: { (top: { any }) -> () } } = {}

local Leaderboards = {}

function Leaderboards:observe(boardId: string, fn: (top: { any }) -> ()): () -> ()
	local list = _observers[boardId]
	if not list then
		list = {}
		_observers[boardId] = list
	end
	table.insert(list, fn)
	if _boards[boardId] then
		task.spawn(fn, _boards[boardId])
	end
	return function()
		local index = table.find(list, fn)
		if index then
			table.remove(list, index)
		end
	end
end

function Leaderboards._setup(net: any)
	local ns = net.Client(NAMESPACE)
	ns:Event("top"):On(function(payload: { board: string, top: { any } })
		_boards[payload.board] = payload.top
		local list = _observers[payload.board]
		if list then
			for _, fn in list do
				task.spawn(fn, payload.top)
			end
		end
	end)
	ns:Event("requestBoards"):Fire()
end

return Leaderboards
