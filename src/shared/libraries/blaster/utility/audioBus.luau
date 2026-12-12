--!nonstrict

--[=[
	Where the blaster's sounds are wired to, by bus ("UI", "World").

	The gameplay place has an audio graph of its own in SoundService.Audio: a
	compressor per bus, out through the main fader to the speakers, with a
	listener for sounds coming from the world. Used whenever the place has it.

	(Lobby) The lobby has none, and indexing it straight there failed every
	blaster as it loaded. So a plain one is built here the first time it is
	asked for, on this client only: each bus straight out to the speakers, and
	a listener on the camera, without which the sounds other players' shots make
	in the world (their guns' AudioEmitters) are heard by nobody.
]=]

local SoundService = game:GetService("SoundService")

local built = nil

local function build()
	local folder = Instance.new("Folder")
	folder.Name = "BlasterAudio"

	local output = Instance.new("AudioDeviceOutput")
	output.Parent = folder

	local buses = {}
	for _, name in { "UI", "World" } do
		local fader = Instance.new("AudioFader")
		fader.Name = name
		fader.Parent = folder
		local wire = Instance.new("Wire")
		wire.SourceInstance = fader
		wire.TargetInstance = output
		wire.Parent = fader
		buses[name] = fader
	end

	local camera = workspace.CurrentCamera
	if camera then
		local listener = Instance.new("AudioListener")
		listener.Parent = camera
		local wire = Instance.new("Wire")
		wire.SourceInstance = listener
		wire.TargetInstance = output
		wire.Parent = listener
	end

	folder.Parent = SoundService
	return buses
end

return function(bus: string): Instance
	local audio = SoundService:FindFirstChild("Audio")
	local busses = audio and audio:FindFirstChild("Busses")
	local placed = busses and busses:FindFirstChild(bus)
	local compressor = placed and placed:FindFirstChild("AudioCompressor")
	if compressor then
		return compressor
	end

	built = built or build()
	return built[bus]
end
