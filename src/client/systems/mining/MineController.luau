--!nonstrict

--[=[
	The mine, built and carved on this client.

	The server keeps no mine parts. Its spec -- the pit and the layers -- is in
	ReplicatedStorage.MineState, so the whole mine is built here the moment this
	starts. The blasts are the server's: once Aether has loaded (this runs in
	onStart, after every system is up) the client says MineReady, and the server
	answers with MineHistory, every blast so far in order, which is carved in
	one go. From then on each MineBlast is carved as it comes.

	Every client does the same with the same numbers, so every client's mine is
	the same mine, and a player joining late has theirs carved to match.

	Blasts are numbered in the order the server took them and carved strictly in
	that order. One that arrives early -- before the history, or ahead of a blast
	still on its way -- waits for the ones before it.
]=]

local CollectionService = game:GetService("CollectionService")
local Profiler = shared("Profiler")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Net = shared("Net")
local Frag = shared("Frag")
local MineGenerator = shared("MineGenerator")
local BombTierConfig = shared("BombTierConfig")

local ns = Net.Client("Mine")
local mineReady = ns:Event("MineReady")
local mineHistory = ns:Event("MineHistory")
local mineBlast = ns:Event("MineBlast")

local MINE_STATE_NAME = "MineState"

-- Parts tagged this cut an opening through the mine's walls and floor
local CUTTER_TAG = "MineCutter"

-- Seconds between saying MineReady while no history has come back: the first
-- can reach the server before it is listening, and is then simply lost
local READY_RETRY = 2

local MineController = {
	_frag = nil,
	_historyLoaded = false,
	-- The number of the last blast carved
	_applied = 0,
	-- Blasts waiting for the ones before them: { [index]: { pos, radius, tier } }
	_pending = {},
}

-- Which rock a blast may break: its bomb's tier and every layer above it.
-- Pieces split off a layer part keep its Layer attribute, so they answer the
-- same way the part did.
local function breakableBy(tier: number)
	return function(part: BasePart): boolean
		local layer = part:GetAttribute(MineGenerator.LAYER_ATTRIBUTE)
		return type(layer) ~= "number" or layer <= tier
	end
end

-- How much more of each layer above its tier a bomb breaks, a share of its
-- power for every tier past the layer (BombTierConfig.LayerPowerBonus)
local LAYER_BONUS = tonumber(BombTierConfig.LayerPowerBonus) or 0

--[=[
	How far a blast of `radius` reaches into a layer, thrown at `tier` (the
	user, 11-20: "for bomb tier 2, then mine layer 1 should have 10% more
	power. For bomb tier 3, then mine layer 2 should have +10% more power, and
	for mine layer 1 should have +20%"): its own layer and anything with no
	layer at the bomb's power, each layer above it that much farther. The same
	numbers on every client, so every client's mine stays the same mine.
]=]
local function reachIn(radius: number, tier: number, layer: any): number
	if type(layer) ~= "number" then
		return radius
	end
	return radius * (1 + LAYER_BONUS * math.max(tier - layer, 0))
end

-- The blast's reach into each part it may break: by the part's layer
local function reachBy(radius: number, tier: number)
	return function(part: BasePart): number
		return reachIn(radius, tier, part:GetAttribute(MineGenerator.LAYER_ATTRIBUTE))
	end
end

-- The spec MineGenerator builds from, read off MineState
local function readSpec(state: Instance)
	local layers = {}
	for _, entry in state:WaitForChild("Layers"):GetChildren() do
		local index = tonumber(entry.Name)
		if index then
			layers[index] = {
				Name = entry:GetAttribute("Name"),
				ThicknessY = entry:GetAttribute("ThicknessY"),
				Color = entry:GetAttribute("Color"),
			}
		end
	end

	return {
		TopStartPos = state:GetAttribute("TopStartPos"),
		SizeX = state:GetAttribute("SizeX"),
		SizeZ = state:GetAttribute("SizeZ"),
		WallThickness = state:GetAttribute("WallThickness"),
		BottomBlockThickness = state:GetAttribute("BottomBlockThickness"),
		BottomBlockColor = state:GetAttribute("BottomBlockColor"),
		Layers = layers,
	}
end

-- Carves every waiting blast that is next in line
function MineController:_carveReady()
	while true do
		local blast = self._pending[self._applied + 1]
		if not blast then
			return
		end
		self._pending[self._applied + 1] = nil
		self._applied += 1

		if typeof(blast.pos) == "Vector3" and type(blast.radius) == "number" and type(blast.tier) == "number" then
			-- Looked for as far as it reaches anywhere: into the top layer
			local farthest = reachIn(blast.radius, blast.tier, 1)
			self._frag:FragmentAsync(
				blast.pos,
				farthest,
				nil,
				breakableBy(blast.tier),
				reachBy(blast.radius, blast.tier)
			)
		end
	end
end

function MineController:_onHistory(flat)
	if self._historyLoaded or type(flat) ~= "table" then
		return
	end
	self._historyLoaded = true

	-- Position, radius, tier, position, radius, tier...
	local index = 0
	for i = 1, #flat, 3 do
		index += 1
		if index > self._applied and not self._pending[index] then
			self._pending[index] = { pos = flat[i], radius = flat[i + 1], tier = flat[i + 2] }
		end
	end

	-- The whole night so far at once, then anything that came in meanwhile
	self:_carveReady()
	self._frag:Flush()
end

function MineController:onStart()
	local state = ReplicatedStorage:WaitForChild(MINE_STATE_NAME)

	-- The whole mine, as it stood before anyone bombed it
	local walls, layers = MineGenerator.Generate(readSpec(state))
	self._frag = Frag.new(layers)

	-- Openings in the walls: a part tagged MineCutter -- or every part inside a
	-- model tagged it -- takes its own box out of them, whenever it arrives, so
	-- one streamed in late is still cut. A cutter is only a marker, so it is
	-- neither seen nor bumped into either.
	local function cutWithPart(part: BasePart)
		part.Transparency = 1
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false

		MineGenerator.Cut(walls, part.CFrame, part.Size)
	end

	local function cutWith(cutter: Instance)
		if cutter:IsA("BasePart") then
			cutWithPart(cutter)
			return
		end

		for _, descendant in cutter:GetDescendants() do
			if descendant:IsA("BasePart") then
				cutWithPart(descendant)
			end
		end

		-- A model streams in a piece at a time: its parts can land after it does
		cutter.DescendantAdded:Connect(function(descendant)
			if descendant:IsA("BasePart") then
				cutWithPart(descendant)
			end
		end)
	end

	for _, cutter in CollectionService:GetTagged(CUTTER_TAG) do
		cutWith(cutter)
	end
	CollectionService:GetInstanceAddedSignal(CUTTER_TAG):Connect(cutWith)

	mineBlast:On(Profiler.wrap("Mine.Blast", function(index, pos, radius, tier)
		if type(index) ~= "number" or index <= self._applied then
			return
		end
		self._pending[index] = { pos = pos, radius = radius, tier = tier }
		-- The rock giving way: a blast happening now, not the history's
		if typeof(pos) == "Vector3" then
			shared("SoundController"):Play("RockBreak", pos, { gap = 0.1, max = 3, pitch = 0.08 })
		end
		-- Held until the history is in: it may sit behind blasts only it has
		if self._historyLoaded then
			self:_carveReady()
		end
	end))

	mineHistory:On(function(flat)
		self:_onHistory(flat)
	end)

	-- Aether has loaded: ask for the history, until it comes
	task.spawn(function()
		while not self._historyLoaded do
			mineReady:Fire()
			task.wait(READY_RETRY)
		end
	end)
end

return MineController
