--!nonstrict

--[=[
	The train track's three markers: TrainStart (where the train comes in
	from), TrainStation (where it stops) and TrainStop (where it drives off
	to). They stand in the workspace model tagged TrainPos (the user, 12-03,
	after a bug on Roblox Player where the train was behind: the map streams,
	so markers far from the player were not on the client). workspace.Base,
	where they stood before, is still looked in when no TrainPos model has
	them.

	  trainMarkers.find("TrainStation")   -> the part, or nil (not here yet)
	  trainMarkers.waitAll(10)            -> TrainStart, TrainStation, TrainStop,
	                                         waiting up to 10 s for them all
	  trainMarkers.onAdded(callback)      -> callback(name, part) as one streams
	                                         in; hands back what stops it

	On a client a marker can come after the code that needs it, as anything
	in the map can: whatever was placed without it should be placed again on
	onAdded.
]=]

local CollectionService = game:GetService("CollectionService")

local TAG = "TrainPos"
local NAMES = { "TrainStart", "TrainStation", "TrainStop" }
local IS_MARKER = { TrainStart = true, TrainStation = true, TrainStop = true }

-- How often waitAll looks again, in seconds
local WAIT_STEP = 0.2

local trainMarkers = {}
trainMarkers.TAG = TAG

-- The marker `name` in the TrainPos model, at any depth in it, else directly
-- in workspace.Base. Only a part counts, and only one in the workspace (the
-- server also sees tagged copies kept in storage).
function trainMarkers.find(name: string): BasePart?
	for _, holder in CollectionService:GetTagged(TAG) do
		if holder:IsDescendantOf(workspace) then
			local part = holder:FindFirstChild(name, true)
			if part and part:IsA("BasePart") then
				return part
			end
		end
	end

	local base = workspace:FindFirstChild("Base")
	local old = base and base:FindFirstChild(name)
	return if old and old:IsA("BasePart") then old else nil
end

-- The three, waiting up to `timeout` seconds for all of them; any not found
-- by then is nil. For the server, which has the whole map from the start.
function trainMarkers.waitAll(timeout: number): (BasePart?, BasePart?, BasePart?)
	local deadline = os.clock() + timeout
	local found = {}
	while true do
		local missing = false
		for _, name in NAMES do
			found[name] = found[name] or trainMarkers.find(name)
			missing = missing or found[name] == nil
		end
		if not missing or os.clock() >= deadline then
			break
		end
		task.wait(WAIT_STEP)
	end
	return found.TrainStart, found.TrainStation, found.TrainStop
end

--[=[
	Calls `callback(name, part)` each time a marker comes into the workspace
	from now on: put in a TrainPos model, or a TrainPos model coming with it
	in, or put straight in workspace.Base. Not for the ones already here,
	which find() gives. Hands back what stops it.
]=]
function trainMarkers.onAdded(callback: (string, BasePart) -> ()): () -> ()
	local connections = {}
	local watched = {}

	local function seen(instance: Instance)
		if instance:IsA("BasePart") and IS_MARKER[instance.Name] and instance:IsDescendantOf(workspace) then
			callback(instance.Name, instance)
		end
	end

	-- `arriving`: the model has just come in, with whatever was in it
	local function watch(holder: Instance, arriving: boolean)
		if not watched[holder] then
			watched[holder] = true
			table.insert(connections, holder.DescendantAdded:Connect(seen))
		end
		if arriving then
			for _, descendant in holder:GetDescendants() do
				seen(descendant)
			end
		end
	end

	for _, holder in CollectionService:GetTagged(TAG) do
		watch(holder, false)
	end
	table.insert(
		connections,
		CollectionService:GetInstanceAddedSignal(TAG):Connect(function(holder)
			watch(holder, true)
		end)
	)

	local base = workspace:FindFirstChild("Base")
	if base then
		table.insert(connections, base.ChildAdded:Connect(seen))
	end

	return function()
		for _, connection in connections do
			connection:Disconnect()
		end
		table.clear(connections)
		table.clear(watched)
	end
end

return trainMarkers
