--!nonstrict

--[=[
	The mine: where its layers sit, and the parts that make them.

	Shared, because the mine is built by each client rather than the server.
	The server only ever works with the numbers -- Layout -- and hands the same
	config to every client, which builds the parts with Generate. Built from the
	same config, every client's mine is the same mine.
]=]

local MineGenerator = {}

-- Set on every layer part to its layer number, 1 at the top. The fragments
-- the part is broken into are clones of it and keep the attribute, so any
-- piece of rock can say which layer it came from -- which is what the bomb
-- tier checks against.
MineGenerator.LAYER_ATTRIBUTE = "Layer"

export type LayerConfig = {
	Name: string?,
	ThicknessY: number,
	Color: Color3,
	Material: Enum.Material?,
}

export type MineConfig = {
	TopStartPos: Vector3,
	SizeX: number,
	SizeZ: number,
	WallThickness: number,
	BottomBlockThickness: number,
	BottomBlockColor: Color3,
	BottomBlockMaterial: Enum.Material?,
	Layers: { LayerConfig },
	Parent: Instance?,
}

local function makePart(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = true
	p.Material = Enum.Material.Plastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.MaterialVariant = "Universal"
	for k, v in pairs(props) do
		(p :: any)[k] = v
	end
	return p
end

local function getOrCreateFolder(parent: Instance, name: string): Folder
	local existing = parent:FindFirstChild(name)
	if existing and existing:IsA("Folder") then
		existing:ClearAllChildren()
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

--[=[
	Where each layer sits, top to bottom, without building anything: what the
	server needs to place petrol pockets inside the layers. Any other fields a
	layer config carries (spawn chances, rarities) are passed through.
]=]
function MineGenerator.Layout(config: MineConfig)
	local top = config.TopStartPos
	local currentTopY = top.Y
	local layerBounds = {}

	for _, layer in ipairs(config.Layers) do
		local tY = layer.ThicknessY

		table.insert(layerBounds, {
			yTop = currentTopY,
			yBottom = currentTopY - tY,
			minRarity = layer.MinRarity or 1,
			maxRarity = layer.MaxRarity or 1,
			spawnChances = layer.SpawnChances or nil,
		})

		currentTopY -= tY
	end

	return layerBounds
end

--[=[
	Builds the mine's parts: the layers (workspace._MINE.LAYERS, the model that
	is blasted) and the walls and floor around them (workspace.GeneratedMine).
	Returns the walls' folder, the layers model, and where each layer sits.
]=]
function MineGenerator.Generate(config: MineConfig)
	assert(typeof(config.TopStartPos) == "Vector3")
	local folder = getOrCreateFolder(workspace, "GeneratedMine")
	local mineDir = getOrCreateFolder(workspace, "_MINE")
	local mineGroup = Instance.new("Model")

	mineGroup.Name = "LAYERS"

	local top = config.TopStartPos
	local sizeX = config.SizeX
	local sizeZ = config.SizeZ
	local wallT = config.WallThickness

	local currentTopY = top.Y
	local totalLayerDepth = 0
	local layerBounds = MineGenerator.Layout(config)

	for i, layer in ipairs(config.Layers) do
		local tY = layer.ThicknessY
		local centerY = currentTopY - (tY / 2)

		local part = makePart({
			Name = layer.Name or ("Layer_%02d"):format(i),
			Size = Vector3.new(sizeX, tY, sizeZ),
			Position = Vector3.new(top.X, centerY, top.Z),
			Color = layer.Color,
			Parent = mineGroup,
		})
		if layer.Material then
			part.Material = layer.Material
		end
		part:SetAttribute(MineGenerator.LAYER_ATTRIBUTE, i)
		layerBounds[i].part = part

		currentTopY -= tY
		totalLayerDepth += tY
	end

	local bottomT = config.BottomBlockThickness
	local bottomCenterY = currentTopY - (bottomT / 2)
	local totalDepthWithBottom = totalLayerDepth + bottomT

	local bottom = makePart({
		Name = "BottomBlock",
		Size = Vector3.new(sizeX + wallT * 2, bottomT, sizeZ + wallT * 2),
		Position = Vector3.new(top.X, bottomCenterY, top.Z),
		Color = config.BottomBlockColor,
		Parent = folder,
	})
	if config.BottomBlockMaterial then
		bottom.Material = config.BottomBlockMaterial
	end

	local wallCenterY = top.Y - (totalDepthWithBottom / 2)
	local halfX = sizeX / 2
	local halfZ = sizeZ / 2

	local function makeWall(name, size, pos)
		makePart({
			Name = name,
			Size = size,
			Position = pos,
			Color = Color3.fromRGB(60, 60, 60),
			Parent = folder,
		})
	end

	makeWall(
		"Wall_Left",
		Vector3.new(wallT, totalDepthWithBottom, sizeZ),
		Vector3.new(top.X - halfX - wallT / 2, wallCenterY, top.Z)
	)
	makeWall(
		"Wall_Right",
		Vector3.new(wallT, totalDepthWithBottom, sizeZ),
		Vector3.new(top.X + halfX + wallT / 2, wallCenterY, top.Z)
	)
	makeWall(
		"Wall_Front",
		Vector3.new(sizeX, totalDepthWithBottom, wallT),
		Vector3.new(top.X, wallCenterY, top.Z - halfZ - wallT / 2)
	)
	makeWall(
		"Wall_Back",
		Vector3.new(sizeX, totalDepthWithBottom, wallT),
		Vector3.new(top.X, wallCenterY, top.Z + halfZ + wallT / 2)
	)

	local cornerSize = Vector3.new(wallT, totalDepthWithBottom, wallT)
	makeWall("Corner_LF", cornerSize, Vector3.new(top.X - halfX - wallT / 2, wallCenterY, top.Z - halfZ - wallT / 2))
	makeWall("Corner_LB", cornerSize, Vector3.new(top.X - halfX - wallT / 2, wallCenterY, top.Z + halfZ + wallT / 2))
	makeWall("Corner_RF", cornerSize, Vector3.new(top.X + halfX + wallT / 2, wallCenterY, top.Z - halfZ - wallT / 2))
	makeWall("Corner_RB", cornerSize, Vector3.new(top.X + halfX + wallT / 2, wallCenterY, top.Z + halfZ + wallT / 2))

	mineGroup.Parent = mineDir
	return folder, mineGroup, layerBounds
end

-- Pieces thinner than this are not worth keeping: a sliver left where a cut
-- all but meets a wall's face
local MIN_PIECE = 0.05

--[=[
	Cuts the box `cutCFrame`/`cutSize` out of every wall in `folder`, leaving an
	opening there: nothing to see and nothing to bump into.

	Done for real rather than by hiding the walls it touches -- each wall the box
	overlaps is replaced by the pieces of it the box leaves standing, up to six
	of them, so what is left still looks and collides exactly as the wall did.

	The walls are square to the world, and the cut is taken as the box that
	squarely holds the part given: exact for a cutter turned only in quarter
	turns, as a cutter laid in Studio against these walls will be.
]=]
function MineGenerator.Cut(folder: Instance, cutCFrame: CFrame, cutSize: Vector3)
	-- The box the cutter covers, square to the world
	local right, up, back = cutCFrame.RightVector, cutCFrame.UpVector, cutCFrame.LookVector
	local half = Vector3.new(
		math.abs(right.X) * cutSize.X + math.abs(up.X) * cutSize.Y + math.abs(back.X) * cutSize.Z,
		math.abs(right.Y) * cutSize.X + math.abs(up.Y) * cutSize.Y + math.abs(back.Y) * cutSize.Z,
		math.abs(right.Z) * cutSize.X + math.abs(up.Z) * cutSize.Y + math.abs(back.Z) * cutSize.Z
	) / 2
	local cutMin = cutCFrame.Position - half
	local cutMax = cutCFrame.Position + half

	for _, wall in folder:GetChildren() do
		if not wall:IsA("BasePart") then
			continue
		end

		local wallMin = wall.Position - wall.Size / 2
		local wallMax = wall.Position + wall.Size / 2

		-- Where the two overlap; nothing to cut if they do not
		local lo = wallMin:Max(cutMin)
		local hi = wallMax:Min(cutMax)

		if lo.X >= hi.X or lo.Y >= hi.Y or lo.Z >= hi.Z then
			continue
		end

		-- What is left, as boxes: the slabs either side of the overlap on X, then
		-- within that, either side on Y, then within both, either side on Z
		local pieces = {
			{ wallMin, Vector3.new(lo.X, wallMax.Y, wallMax.Z) },
			{ Vector3.new(hi.X, wallMin.Y, wallMin.Z), wallMax },
			{ Vector3.new(lo.X, wallMin.Y, wallMin.Z), Vector3.new(hi.X, lo.Y, wallMax.Z) },
			{ Vector3.new(lo.X, hi.Y, wallMin.Z), Vector3.new(hi.X, wallMax.Y, wallMax.Z) },
			{ Vector3.new(lo.X, lo.Y, wallMin.Z), Vector3.new(hi.X, hi.Y, lo.Z) },
			{ Vector3.new(lo.X, lo.Y, hi.Z), Vector3.new(hi.X, hi.Y, wallMax.Z) },
		}

		for _, piece in pieces do
			local size = piece[2] - piece[1]

			if size.X > MIN_PIECE and size.Y > MIN_PIECE and size.Z > MIN_PIECE then
				local part = wall:Clone()
				part.Size = size
				part.CFrame = CFrame.new((piece[1] + piece[2]) / 2)
				part.Parent = folder
			end
		end

		wall:Destroy()
	end
end

return MineGenerator
