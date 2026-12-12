--!nonstrict

--[=[
	The client's side of the Cutscene place's analytics: what only the client
	knows, told to the server (FunnelService), which checks it and logs it.
	No dependencies of its own, so any controller can call it.

	  FunnelClient.track("Button", "ToBase")   -- also "Grid2D"
	  FunnelClient.track("WakeStarted")
]=]

local Net = shared("Net")

local trackEvent = Net.Client("Funnels"):Event("Track")

local FunnelClient = {}

function FunnelClient.track(what: string, detail: string?)
	local ok, problem = pcall(trackEvent.Fire, trackEvent, what, detail)
	if not ok then
		warn("[Funnels] could not send " .. tostring(what) .. ": " .. tostring(problem))
	end
end

return FunnelClient
