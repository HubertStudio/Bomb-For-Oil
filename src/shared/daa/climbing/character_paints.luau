--!nocheck
--!native
--
-- Self-contained character painting. Drop this in a LocalScript.
--
-- Hold the left mouse button and drag over the target to paint. The brush is
-- a sphere on the mesh surface, not a circle in the texture, so a stroke
-- crossing a UV seam paints both sides of it and never bleeds onto a limb
-- that merely sits nearby in the atlas.
--
-- Paints the model named by TARGET_NAME in Workspace (not the local player's
-- own character), which must contain a MeshPart named "Mesh". If that MeshPart
-- has a SurfaceAppearance, its ColorMap must be empty for TextureContent to
-- show -- delete the SurfaceAppearance while testing if nothing appears.

local AssetService = game:GetService("AssetService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

-- Case sensitive, and this package is named "pigeon" in some places and
-- "Pigeon" in others -- a wrong capital yields here forever and takes the
-- whole script, painting included, down with it.
local packages = ReplicatedStorage:WaitForChild("Packages")

local Meteor = require(ReplicatedStorage.my)

local pigeonModule = packages:FindFirstChild("Pigeon")
	or packages:FindFirstChild("pigeon")
	or packages:WaitForChild("pigeon", 10)

assert(
	pigeonModule ~= nil,
	"[Paint] no Pigeon module under ReplicatedStorage.Packages"
)

local Pigeon = require(pigeonModule)

-- Shared with the server relay so the wire layout can't drift between them
local PaintCodec = require(ReplicatedStorage:WaitForChild("CharacterPaintCodec"))

local CARRIER_NAME = "CharacterPaint"
local carrier = Pigeon.new(CARRIER_NAME)

local TARGET_NAME = "HiderCharacter" -- the model in Workspace we paint on
local TOGGLE_BUTTON_PATH = { "ScreenGui", "TextButton" } -- under PlayerGui
local FILL_BUTTON_PATH = { "ScreenGui", "FillButton" }
local START_ACTIVE = false -- whether painting is live before the button is hit
local TEXTURE_SIZE = 1024
local BRUSH_RADIUS = 57 -- in texels; converted to studs per-face when painting
local PAINT_RAY_DISTANCE = 1024
local BASE_COLOR = Color3.fromRGB(255, 255, 255)

local PAINT_COLOR = Color3.fromRGB(220, 40, 40)

-- Holding still re-hits the same spot every frame. Below this much movement
-- (in studs, across the mesh surface) the stroke would repaint identical
-- texels, so skip the whole walk rather than rediscovering it changed nothing.
local MIN_TRAVEL = 0.01

-- A fast flick moves the cursor a long way between two frames, leaving a gap
-- between stamps. Fill it by stamping along the way, spaced at this fraction
-- of the brush radius so consecutive dots overlap into a solid line.
local STEP_SPACING = 0.4
-- Ceiling on the fill-in, so one huge jump (or the cursor leaving and
-- re-entering the model) can't stall a frame stamping hundreds of times
local MAX_STEPS = 32

-- A texel is only painted when its centre lands inside a triangle, so texels
-- straddling an island's edge never get painted -- and the GPU blends them in
-- when it renders that edge, drawing a hairline of base colour along every
-- seam. Pushing colour this far out into the gutter gives filtering something
-- matching to blend against. 2 covers plain bilinear; raise it if the seam
-- still shows at a distance, where lower mips sample wider.
local DILATE_MARGIN = 3

-- Cached per mesh -------------------------------------------------------

local editableMesh = nil
local editableImage = nil
local imagePixels = nil -- RGBA, what EditableImage consumes directly
local boundMeshPart = nil

-- 1 where some triangle claims the texel, 0 for the gutter between islands.
-- Dilation is only ever allowed to write into the 0s.
local coverage = nil

-- One scale for the whole mesh, so the brush is the same physical size
-- wherever you paint. Taken per-face this collapses on UV-stretched geometry
-- (a band round the head, say) and the brush shrinks to nothing there.
local studsPerTexel = 1

local faceCount = 0
local faceVertex0, faceVertex1, faceVertex2 = {}, {}, {}
local faceU0, faceV0 = {}, {}
local faceU1, faceV1 = {}, {}
local faceU2, faceV2 = {}, {}
local faceIndexByMeshFaceId = {}

local positionX, positionY, positionZ = {}, {}, {}

-- Faces touching each vertex, flattened (starts[v]+1 .. starts[v+1] indexes
-- into indices). A UV seam splits a vertex's UVs but not the vertex, so both
-- sides of a seam stay connected here -- that's what lets the brush cross it.
local vertexFaceStarts = {}
local vertexFaceIndices = {}

-- Reused per stamp so a drag doesn't churn allocations
local faceQueue = {}
local faceVisit = {}
local visitVersion = 0

local painting = false

-- What the fill button repaints the whole character with. Change it directly
-- or via setFillColor -- a colour picker can drive either.
local fillColor = Color3.fromRGB(255, 255, 255)

-- Whether the system is accepting input at all. Dots from other players are
-- still applied while stopped, so the model stays current either way.
local active = START_ACTIVE

-- Dots painted locally this frame, batched into one message at the end of it
local outgoingDots = {}
local outgoingCount = 0

-- Dots from other players that arrived before the mesh finished loading.
-- Replayed once it is ready, so nothing painted during our load is lost.
local deferredDots = {}
local deferredCount = 0
local deferredFill = nil
local meshReady = false

-- Mesh setup ------------------------------------------------------------

local function buildMeshData(mesh)
	local vertexIds = mesh:GetVertices()
	local vertexIndexById = {}

	table.clear(positionX)
	table.clear(positionY)
	table.clear(positionZ)

	for index = 1, #vertexIds do
		local vertexId = vertexIds[index]
		local position = mesh:GetPosition(vertexId)

		vertexIndexById[vertexId] = index
		positionX[index] = position.X
		positionY[index] = position.Y
		positionZ[index] = position.Z
	end

	table.clear(faceVertex0)
	table.clear(faceVertex1)
	table.clear(faceVertex2)
	table.clear(faceIndexByMeshFaceId)

	faceCount = 0

	for _, faceId in mesh:GetFaces() do
		local corners = mesh:GetFaceVertices(faceId)

		if #corners >= 3 then
			local index0 = vertexIndexById[corners[1]]
			local index1 = vertexIndexById[corners[2]]
			local index2 = vertexIndexById[corners[3]]

			local uvId0 = mesh:GetVertexFaceUV(corners[1], faceId)
			local uvId1 = mesh:GetVertexFaceUV(corners[2], faceId)
			local uvId2 = mesh:GetVertexFaceUV(corners[3], faceId)

			if index0 and index1 and index2 and uvId0 and uvId1 and uvId2 then
				local uv0 = mesh:GetUV(uvId0)
				local uv1 = mesh:GetUV(uvId1)
				local uv2 = mesh:GetUV(uvId2)

				faceCount += 1
				faceIndexByMeshFaceId[faceId] = faceCount

				faceVertex0[faceCount] = index0
				faceVertex1[faceCount] = index1
				faceVertex2[faceCount] = index2

				faceU0[faceCount], faceV0[faceCount] = uv0.X, uv0.Y
				faceU1[faceCount], faceV1[faceCount] = uv1.X, uv1.Y
				faceU2[faceCount], faceV2[faceCount] = uv2.X, uv2.Y
			end
		end
	end

	-- Vertex -> faces, as counts turned into offsets then filled
	local vertexCount = #vertexIds
	local counts = table.create(vertexCount, 0)

	for face = 1, faceCount do
		counts[faceVertex0[face]] += 1
		counts[faceVertex1[face]] += 1
		counts[faceVertex2[face]] += 1
	end

	table.clear(vertexFaceStarts)
	table.clear(vertexFaceIndices)

	local total = 0

	for vertex = 1, vertexCount do
		vertexFaceStarts[vertex] = total
		total += counts[vertex]
	end

	vertexFaceStarts[vertexCount + 1] = total

	local cursors = table.create(vertexCount)

	for vertex = 1, vertexCount do
		cursors[vertex] = vertexFaceStarts[vertex]
	end

	local function add(vertex, face)
		cursors[vertex] += 1
		vertexFaceIndices[cursors[vertex]] = face
	end

	for face = 1, faceCount do
		add(faceVertex0[face], face)
		add(faceVertex1[face], face)
		add(faceVertex2[face], face)
	end

	-- Totals rather than an average of per-face ratios: summing first means a
	-- handful of stretched or near-degenerate faces can't skew the result.
	local total3D = 0
	local totalUV = 0

	for face = 1, faceCount do
		local v0, v1, v2 = faceVertex0[face], faceVertex1[face], faceVertex2[face]

		local ox, oy, oz = positionX[v0], positionY[v0], positionZ[v0]

		local e1x, e1y, e1z = positionX[v1] - ox, positionY[v1] - oy, positionZ[v1] - oz
		local e2x, e2y, e2z = positionX[v2] - ox, positionY[v2] - oy, positionZ[v2] - oz

		local crossX = e1y * e2z - e1z * e2y
		local crossY = e1z * e2x - e1x * e2z
		local crossZ = e1x * e2y - e1y * e2x

		total3D += math.sqrt(crossX * crossX + crossY * crossY + crossZ * crossZ)

		local x0, y0 = faceU0[face] * TEXTURE_SIZE, faceV0[face] * TEXTURE_SIZE
		local x1, y1 = faceU1[face] * TEXTURE_SIZE, faceV1[face] * TEXTURE_SIZE
		local x2, y2 = faceU2[face] * TEXTURE_SIZE, faceV2[face] * TEXTURE_SIZE

		totalUV += math.abs((x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0))
	end

	studsPerTexel = if totalUV > 0 then math.sqrt(total3D / totalUV) else 1

	return faceCount > 0
end

-- Which texels any triangle actually claims. Same centre-sample rule the
-- painting uses, so the 0s are exactly the texels a stroke can never reach.
local function buildCoverage()
	coverage = buffer.create(TEXTURE_SIZE * TEXTURE_SIZE)

	for face = 1, faceCount do
		local x0, y0 = faceU0[face] * TEXTURE_SIZE, faceV0[face] * TEXTURE_SIZE
		local x1, y1 = faceU1[face] * TEXTURE_SIZE, faceV1[face] * TEXTURE_SIZE
		local x2, y2 = faceU2[face] * TEXTURE_SIZE, faceV2[face] * TEXTURE_SIZE

		local doubleArea = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)

		if doubleArea ~= 0 then
			local inverseArea = 1 / doubleArea

			local minX = math.max(0, math.floor(math.min(x0, x1, x2)))
			local maxX = math.min(TEXTURE_SIZE - 1, math.ceil(math.max(x0, x1, x2)))
			local minY = math.max(0, math.floor(math.min(y0, y1, y2)))
			local maxY = math.min(TEXTURE_SIZE - 1, math.ceil(math.max(y0, y1, y2)))

			for pixelY = minY, maxY do
				local sampleY = pixelY + 0.5
				local rowOffset = pixelY * TEXTURE_SIZE

				for pixelX = minX, maxX do
					local sampleX = pixelX + 0.5

					local w1 = ((sampleX - x0) * (y2 - y0) - (sampleY - y0) * (x2 - x0)) * inverseArea
					local w2 = ((sampleY - y0) * (x1 - x0) - (sampleX - x0) * (y1 - y0)) * inverseArea

					if w1 >= 0 and w2 >= 0 and w1 + w2 <= 1 then
						buffer.writeu8(coverage, rowOffset + pixelX, 1)
					end
				end
			end
		end
	end
end

-- Fills gutter texels around the touched region with the nearest painted
-- colour. Returns the region including what it wrote, so the caller uploads it.
local function dilate(minX, minY, maxX, maxY)
	local outMinX = math.max(0, minX - DILATE_MARGIN)
	local outMinY = math.max(0, minY - DILATE_MARGIN)
	local outMaxX = math.min(TEXTURE_SIZE - 1, maxX + DILATE_MARGIN)
	local outMaxY = math.min(TEXTURE_SIZE - 1, maxY + DILATE_MARGIN)

	for pixelY = outMinY, outMaxY do
		local rowOffset = pixelY * TEXTURE_SIZE

		for pixelX = outMinX, outMaxX do
			if buffer.readu8(coverage, rowOffset + pixelX) == 0 then
				local bestDistance = math.huge
				local bestOffset = nil

				for offsetY = -DILATE_MARGIN, DILATE_MARGIN do
					local neighborY = pixelY + offsetY

					if neighborY >= 0 and neighborY < TEXTURE_SIZE then
						local neighborRow = neighborY * TEXTURE_SIZE

						for offsetX = -DILATE_MARGIN, DILATE_MARGIN do
							local neighborX = pixelX + offsetX
							local distance = offsetX * offsetX + offsetY * offsetY

							if neighborX >= 0
								and neighborX < TEXTURE_SIZE
								and distance < bestDistance
								and buffer.readu8(coverage, neighborRow + neighborX) ~= 0
							then
								bestDistance = distance
								bestOffset = (neighborRow + neighborX) * 4
							end
						end
					end
				end

				if bestOffset ~= nil then
					local target = (rowOffset + pixelX) * 4

					buffer.writeu8(imagePixels, target, buffer.readu8(imagePixels, bestOffset))
					buffer.writeu8(imagePixels, target + 1, buffer.readu8(imagePixels, bestOffset + 1))
					buffer.writeu8(imagePixels, target + 2, buffer.readu8(imagePixels, bestOffset + 2))
				end
			end
		end
	end

	return outMinX, outMinY, outMaxX, outMaxY
end

-- Paints every texel a flat colour. Alpha stays opaque -- the mesh is lit by
-- the texture's rgb only, and a stray 0 here would punch holes in it.
local function fillPixels(colour)
	local red = math.floor(colour.R * 255 + 0.5)
	local green = math.floor(colour.G * 255 + 0.5)
	local blue = math.floor(colour.B * 255 + 0.5)

	local offset = 0

	for _ = 1, TEXTURE_SIZE * TEXTURE_SIZE do
		buffer.writeu8(imagePixels, offset, red)
		buffer.writeu8(imagePixels, offset + 1, green)
		buffer.writeu8(imagePixels, offset + 2, blue)
		buffer.writeu8(imagePixels, offset + 3, 255)
		offset += 4
	end
end

local function createImage()
	imagePixels = buffer.create(TEXTURE_SIZE * TEXTURE_SIZE * 4)

	fillPixels(BASE_COLOR)

	local image = AssetService:CreateEditableImage({
		Size = Vector2.new(TEXTURE_SIZE, TEXTURE_SIZE),
	})

	image:WritePixelsBuffer(
		Vector2.zero,
		Vector2.new(TEXTURE_SIZE, TEXTURE_SIZE),
		imagePixels
	)

	return image
end

local function setup(meshPart)
	if boundMeshPart == meshPart then
		return true
	end

	local ok, mesh = pcall(
		AssetService.CreateEditableMeshAsync,
		AssetService,
		meshPart.MeshContent,
		{ FixedSize = true }
	)

	if not ok or mesh == nil then
		warn("[Paint] could not read mesh:", mesh)
		return false
	end

	if not buildMeshData(mesh) then
		warn("[Paint] mesh has no usable faces")
		return false
	end

	editableMesh = mesh
	buildCoverage()
	editableImage = createImage()
	boundMeshPart = meshPart

	-- TextureContent is ignored if a SurfaceAppearance supplies a ColorMap
	meshPart.Color = Color3.new(1, 1, 1)
	meshPart.TextureContent = Content.fromObject(editableImage)

	meshReady = true

	-- print(
		-- "[Paint] ready --",
		-- faceCount,
		-- "faces, brush radius",
		-- string.format("%.3f studs", BRUSH_RADIUS * studsPerTexel)
	-- )

	return true
end


-- Painting --------------------------------------------------------------

-- Which face and where on it the cursor is pointing, in mesh-local space.
local function raycastMesh(viewportPosition)
	local camera = Workspace.CurrentCamera

	if camera == nil or editableMesh == nil or boundMeshPart == nil then
		return nil
	end

	local meshSize = boundMeshPart.MeshSize

	if meshSize.X == 0 or meshSize.Y == 0 or meshSize.Z == 0 then
		return nil
	end

	local renderScale = boundMeshPart.Size / meshSize
	local ray = camera:ViewportPointToRay(viewportPosition.X, viewportPosition.Y)
	local target = ray.Origin + ray.Direction * PAINT_RAY_DISTANCE

	local origin = boundMeshPart.CFrame:PointToObjectSpace(ray.Origin) / renderScale
	local finish = boundMeshPart.CFrame:PointToObjectSpace(target) / renderScale

	local faceId, hitPosition = editableMesh:RaycastLocal(origin, finish - origin)

	if faceId == nil or hitPosition == nil then
		return nil
	end

	local face = faceIndexByMeshFaceId[faceId]

	if face == nil then
		return nil
	end

	return face, hitPosition
end

-- radiusTexels comes from whoever painted the dot, so a remote stroke is
-- reproduced at the size its own painter used rather than ours.
local function paintAt(face, hitPosition, red, green, blue, radiusTexels)
	-- studsPerTexel is derived from the mesh, so it is identical on every
	-- client -- which is what makes a radius in texels mean the same thing
	-- everywhere. One physical size everywhere: deriving this from the face
	-- under the cursor made the brush collapse on UV-stretched geometry.
	local radius = radiusTexels * studsPerTexel
	local radiusSquared = radius * radius

	local hitX, hitY, hitZ = hitPosition.X, hitPosition.Y, hitPosition.Z

	visitVersion += 1
	local version = visitVersion

	faceQueue[1] = face
	faceVisit[face] = version

	local queueCount, queueHead = 1, 1
	local minX, minY = TEXTURE_SIZE - 1, TEXTURE_SIZE - 1
	local maxX, maxY = 0, 0
	local touched = false

	while queueHead <= queueCount do
		local current = faceQueue[queueHead]
		queueHead += 1

		local c0 = faceVertex0[current]
		local c1 = faceVertex1[current]
		local c2 = faceVertex2[current]

		local p0x, p0y, p0z = positionX[c0], positionY[c0], positionZ[c0]
		local p1x, p1y, p1z = positionX[c1], positionY[c1], positionZ[c1]
		local p2x, p2y, p2z = positionX[c2], positionY[c2], positionZ[c2]

		-- Test the triangle's bounding sphere, not its corners. A face larger
		-- than the brush has all three corners outside it even when the brush
		-- sits in the middle of the face -- testing corners dropped those
		-- faces entirely, including the one under the cursor, so a click on
		-- coarse geometry painted nothing at all.
		local centreX = (p0x + p1x + p2x) / 3
		local centreY = (p0y + p1y + p2y) / 3
		local centreZ = (p0z + p1z + p2z) / 3

		local r0x, r0y, r0z = p0x - centreX, p0y - centreY, p0z - centreZ
		local r1x, r1y, r1z = p1x - centreX, p1y - centreY, p1z - centreZ
		local r2x, r2y, r2z = p2x - centreX, p2y - centreY, p2z - centreZ

		local faceRadius = math.sqrt(math.max(
			r0x * r0x + r0y * r0y + r0z * r0z,
			r1x * r1x + r1y * r1y + r1z * r1z,
			r2x * r2x + r2y * r2y + r2z * r2z
		))

		local toCentreX = centreX - hitX
		local toCentreY = centreY - hitY
		local toCentreZ = centreZ - hitZ

		local centreDistance = math.sqrt(
			toCentreX * toCentreX
			+ toCentreY * toCentreY
			+ toCentreZ * toCentreZ
		)

		-- Generous on purpose: the exact shape of the brush is still decided
		-- per texel below, this only decides what's worth looking at
		if centreDistance <= radius + faceRadius then
			-- Spread through faces sharing a vertex. Nothing here knows about
			-- the atlas, so a seam is invisible to the search and a different
			-- limb is unreachable no matter how close it sits in UV space.
			for corner = 1, 3 do
				local vertex = corner == 1 and c0 or (corner == 2 and c1 or c2)

				for cursor = vertexFaceStarts[vertex] + 1, vertexFaceStarts[vertex + 1] do
					local neighbor = vertexFaceIndices[cursor]

					if faceVisit[neighbor] ~= version then
						faceVisit[neighbor] = version
						queueCount += 1
						faceQueue[queueCount] = neighbor
					end
				end
			end

			local px, py, pz = p0x, p0y, p0z

			local abx, aby, abz = p1x - px, p1y - py, p1z - pz
			local acx, acy, acz = p2x - px, p2y - py, p2z - pz

			local x0, y0 = faceU0[current] * TEXTURE_SIZE, faceV0[current] * TEXTURE_SIZE
			local x1, y1 = faceU1[current] * TEXTURE_SIZE, faceV1[current] * TEXTURE_SIZE
			local x2, y2 = faceU2[current] * TEXTURE_SIZE, faceV2[current] * TEXTURE_SIZE

			local doubleArea = (x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0)

			if doubleArea ~= 0 then
				local inverseArea = 1 / doubleArea

				local faceMinX = math.max(0, math.floor(math.min(x0, x1, x2)))
				local faceMaxX = math.min(TEXTURE_SIZE - 1, math.ceil(math.max(x0, x1, x2)))
				local faceMinY = math.max(0, math.floor(math.min(y0, y1, y2)))
				local faceMaxY = math.min(TEXTURE_SIZE - 1, math.ceil(math.max(y0, y1, y2)))

				for pixelY = faceMinY, faceMaxY do
					local sampleY = pixelY + 0.5
					local rowOffset = pixelY * TEXTURE_SIZE

					for pixelX = faceMinX, faceMaxX do
						local sampleX = pixelX + 0.5

						-- Signed area division handles either winding
						local w1 = ((sampleX - x0) * (y2 - y0) - (sampleY - y0) * (x2 - x0)) * inverseArea
						local w2 = ((sampleY - y0) * (x1 - x0) - (sampleX - x0) * (y1 - y0)) * inverseArea

						if w1 >= 0 and w2 >= 0 and w1 + w2 <= 1 then
							local dx = px + abx * w1 + acx * w2 - hitX
							local dy = py + aby * w1 + acy * w2 - hitY
							local dz = pz + abz * w1 + acz * w2 - hitZ

							if dx * dx + dy * dy + dz * dz <= radiusSquared then
								local offset = (rowOffset + pixelX) * 4

								-- Skip texels already at the target colour, so a
								-- stroke over ground it has covered uploads nothing
								if buffer.readu8(imagePixels, offset) ~= red
									or buffer.readu8(imagePixels, offset + 1) ~= green
									or buffer.readu8(imagePixels, offset + 2) ~= blue
								then
									buffer.writeu8(imagePixels, offset, red)
									buffer.writeu8(imagePixels, offset + 1, green)
									buffer.writeu8(imagePixels, offset + 2, blue)

									touched = true

									if pixelX < minX then minX = pixelX end
									if pixelX > maxX then maxX = pixelX end
									if pixelY < minY then minY = pixelY end
									if pixelY > maxY then maxY = pixelY end
								end
							end
						end
					end
				end
			end
		end
	end

	if not touched then
		return
	end

	-- Bleed into the gutter so filtering at an island edge has matching colour
	-- instead of untouched base colour, which is what draws the seam hairline
	minX, minY, maxX, maxY = dilate(minX, minY, maxX, maxY)

	-- Upload only what changed
	local width = maxX - minX + 1
	local height = maxY - minY + 1
	local patch = buffer.create(width * height * 4)

	local patchOffset = 0

	for pixelY = minY, maxY do
		buffer.copy(
			patch,
			patchOffset,
			imagePixels,
			(pixelY * TEXTURE_SIZE + minX) * 4,
			width * 4
		)

		patchOffset += width * 4
	end

	editableImage:WritePixelsBuffer(
		Vector2.new(minX, minY),
		Vector2.new(width, height),
		patch
	)
end

-- Reports what the cursor is actually over. Set false once the head band is
-- sorted -- it prints on every click.
local DEBUG_CLICK = true

local function debugHit()
	local camera = Workspace.CurrentCamera

	if camera == nil or editableMesh == nil or boundMeshPart == nil then
		-- print("[Probe] nothing bound yet")
		return
	end

	local meshSize = boundMeshPart.MeshSize
	local renderScale = boundMeshPart.Size / meshSize
	local screen = UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(screen.X, screen.Y)
	local target = ray.Origin + ray.Direction * PAINT_RAY_DISTANCE

	local origin = boundMeshPart.CFrame:PointToObjectSpace(ray.Origin) / renderScale
	local finish = boundMeshPart.CFrame:PointToObjectSpace(target) / renderScale

	local faceId, _, barycentric =
		editableMesh:RaycastLocal(origin, finish - origin)

	if faceId == nil then
		-- print("[Probe] miss -- ray hit no triangle")
		return
	end

	local face = faceIndexByMeshFaceId[faceId]

	-- A face missing from the map was skipped at load, which only happens when
	-- it had no usable UVs. Those are invisible to painting entirely.
	if face == nil then
		-- print("[Probe] face", faceId, "was DROPPED at load (no UVs) -- unpaintable")
		return
	end

	local v0, v1, v2 = faceVertex0[face], faceVertex1[face], faceVertex2[face]

	local ox, oy, oz = positionX[v0], positionY[v0], positionZ[v0]
	local e1x, e1y, e1z = positionX[v1] - ox, positionY[v1] - oy, positionZ[v1] - oz
	local e2x, e2y, e2z = positionX[v2] - ox, positionY[v2] - oy, positionZ[v2] - oz

	local crossX = e1y * e2z - e1z * e2y
	local crossY = e1z * e2x - e1x * e2z
	local crossZ = e1x * e2y - e1y * e2x

	local area3D = math.sqrt(crossX * crossX + crossY * crossY + crossZ * crossZ)

	local x0, y0 = faceU0[face] * TEXTURE_SIZE, faceV0[face] * TEXTURE_SIZE
	local x1, y1 = faceU1[face] * TEXTURE_SIZE, faceV1[face] * TEXTURE_SIZE
	local x2, y2 = faceU2[face] * TEXTURE_SIZE, faceV2[face] * TEXTURE_SIZE

	local areaUV = math.abs((x1 - x0) * (y2 - y0) - (x2 - x0) * (y1 - y0))

	-- The number that matters: how this face's density compares to the mesh
	-- average. Far from 1 here means the brush would have been mis-sized on it.
	local faceScale = if areaUV > 0 then math.sqrt(area3D / areaUV) else math.huge
	local ratio = faceScale / studsPerTexel

	local u, v = 0, 0

	if barycentric then
		u = faceU0[face] * barycentric.X
			+ faceU1[face] * barycentric.Y
			+ faceU2[face] * barycentric.Z
		v = faceV0[face] * barycentric.X
			+ faceV1[face] * barycentric.Y
			+ faceV2[face] * barycentric.Z
	end

	local texelX = math.clamp(math.floor(u * TEXTURE_SIZE), 0, TEXTURE_SIZE - 1)
	local texelY = math.clamp(math.floor(v * TEXTURE_SIZE), 0, TEXTURE_SIZE - 1)
	local texelIndex = texelY * TEXTURE_SIZE + texelX

	local covered = coverage ~= nil and buffer.readu8(coverage, texelIndex) or 0
	local pixelOffset = texelIndex * 4

	-- print(string.format(
		-- "[Probe] face %d | uv %.4f, %.4f | texel %d,%d | covered %d | rgb %d,%d,%d | density x%.2f",
		-- face,
		-- u,
		-- v,
		-- texelX,
		-- texelY,
		-- covered,
		-- buffer.readu8(imagePixels, pixelOffset),
		-- buffer.readu8(imagePixels, pixelOffset + 1),
		-- buffer.readu8(imagePixels, pixelOffset + 2),
		-- ratio
	-- ))
end

-- Paints and queues the dot for the server. Only local painting goes through
-- here -- dots arriving from other players call paintAt directly, or they
-- would be echoed straight back out again.
local function paintAndShare(face, hitPosition, red, green, blue)
	paintAt(face, hitPosition, red, green, blue, BRUSH_RADIUS)

	outgoingCount += 1
	outgoingDots[outgoingCount] = {
		face = face,
		at = hitPosition,
		colour = PAINT_COLOR,
		-- Sent with the dot: brush size is per player, so the receiver can't
		-- assume its own
		radius = BRUSH_RADIUS,
	}
end

local function flushOutgoing()
	if outgoingCount == 0 then
		return
	end

	local batch = table.move(outgoingDots, 1, outgoingCount, 1, {})

	table.clear(outgoingDots)
	outgoingCount = 0

	-- 19 packed bytes a dot, rather than a table carrying three string keys
	-- plus a boxed Vector3 and Color3 each
	local encoded = PaintCodec.encode(batch)

	if encoded ~= nil then
		carrier:Emit("Dots", encoded)
	end
end

-- Repaints the whole character a flat colour. `share` is false when this came
-- from someone else, so it isn't echoed back out.
local function fillAll(colour, share)
	if editableImage == nil or imagePixels == nil then
		return false
	end

	if share then
		-- Send anything already queued first. Otherwise those dots would reach
		-- everyone else *after* the fill and reappear on their copy, while
		-- locally they were painted over -- a silent desync.
		flushOutgoing()
	end

	fillPixels(colour)

	editableImage:WritePixelsBuffer(
		Vector2.zero,
		Vector2.new(TEXTURE_SIZE, TEXTURE_SIZE),
		imagePixels
	)

	if share then
		carrier:Emit("Fill", colour)
	end

	return true
end

local function applyDots(dots)
	for _, dot in dots do
		-- Faces are indices into this client's own mesh data. They only line
		-- up because every client loads the same mesh; a mismatch would paint
		-- somewhere arbitrary, so drop anything out of range.
		if type(dot) == "table"
			and type(dot.face) == "number"
			and dot.face >= 1
			and dot.face <= faceCount
			and typeof(dot.at) == "Vector3"
			and typeof(dot.colour) == "Color3"
			and type(dot.radius) == "number"
			and dot.radius > 0
		then
			paintAt(
				dot.face,
				dot.at,
				math.floor(dot.colour.R * 255 + 0.5),
				math.floor(dot.colour.G * 255 + 0.5),
				math.floor(dot.colour.B * 255 + 0.5),
				-- Already clamped by the codec, but this is the value that
				-- sizes a surface walk on our machine, so bound it here too
				math.min(dot.radius, PaintCodec.MAX_RADIUS)
			)
		end
	end
end

-- Catches a client up that joined after painting had already started, then
-- replays anything that arrived while the mesh was still loading. Runs in its
-- own thread because Call yields.
local function syncFromServer()
	task.spawn(function()
		-- The base colour is whatever the last fill set, and the dots are only
		-- those painted since -- a fill clears the history behind it
		local ok, baseColour, encoded = pcall(function()
			return carrier:Call("History")
		end)

		if ok then
			if typeof(baseColour) == "Color3" then
				fillAll(baseColour, false)
			end

			local dots = PaintCodec.decode(encoded)

			if dots ~= nil then
				applyDots(dots)
			end
		else
			warn("[Paint] could not fetch history:", baseColour)
		end

		-- Replayed in the order they happened: a fill that landed mid-load
		-- supersedes the history, and the held dots came after that fill
		if deferredFill ~= nil then
			fillAll(deferredFill, false)
			deferredFill = nil
		end

		if deferredCount > 0 then
			applyDots(deferredDots)
			table.clear(deferredDots)
			deferredCount = 0
		end
	end)
end

local function receiveDots(encoded)
	local dots = PaintCodec.decode(encoded)

	if dots == nil then
		return
	end

	-- Hold anything that lands while the mesh is still loading; face indices
	-- are meaningless until buildMeshData has run
	if not meshReady then
		for _, dot in dots do
			deferredCount += 1
			deferredDots[deferredCount] = dot
		end

		return
	end

	applyDots(dots)
end

local function receiveFill(colour)
	if typeof(colour) ~= "Color3" then
		return
	end

	if not meshReady then
		-- A fill wipes everything before it, so drop what we were holding
		-- rather than replaying it on top afterwards
		table.clear(deferredDots)
		deferredCount = 0
		deferredFill = colour

		return
	end

	fillAll(colour, false)
end

local lastHitPosition = nil
local lastScreenPosition = nil

local function paintFromCursor()
	if editableImage == nil then
		return
	end

	local screenPosition = UserInputService:GetMouseLocation()
	local face, hitPosition = raycastMesh(screenPosition)

	if face == nil then
		lastHitPosition = nil
		lastScreenPosition = nil
		return
	end

	-- The expensive part is walking the surface and rasterizing faces, and it
	-- produces the same texels until the cursor actually moves. Bail before
	-- any of that when it hasn't.
	if lastHitPosition ~= nil
		and (hitPosition - lastHitPosition).Magnitude < MIN_TRAVEL
	then
		return
	end

	local red = math.floor(PAINT_COLOR.R * 255 + 0.5)
	local green = math.floor(PAINT_COLOR.G * 255 + 0.5)
	local blue = math.floor(PAINT_COLOR.B * 255 + 0.5)

	-- Bridge the gap the cursor jumped since the last frame. The step count
	-- comes from how far the hit travelled across the surface, but each step
	-- is re-cast through the screen rather than interpolated in 3D -- a
	-- straight line between two hits cuts through the model wherever the
	-- surface curves, and would paint the wrong side of an arm or a jaw.
	if lastHitPosition ~= nil and lastScreenPosition ~= nil then
		local gap = (hitPosition - lastHitPosition).Magnitude
		local spacing = BRUSH_RADIUS * studsPerTexel * STEP_SPACING

		if spacing > 0 and gap > spacing then
			local steps = math.min(math.ceil(gap / spacing), MAX_STEPS)

			for step = 1, steps - 1 do
				local between = lastScreenPosition:Lerp(screenPosition, step / steps)
				local stepFace, stepHit = raycastMesh(between)

				-- Misses are fine and expected: the straight screen path can
				-- pass off the silhouette between two points that both hit
				if stepFace ~= nil then
					paintAndShare(stepFace, stepHit, red, green, blue)
				end
			end
		end
	end

	lastHitPosition = hitPosition
	lastScreenPosition = screenPosition

	paintAndShare(face, hitPosition, red, green, blue)
end

-- Start / stop ----------------------------------------------------------

-- Only affects fills from here on; it does not repaint anything by itself
local function setFillColor(colour)
	if typeof(colour) ~= "Color3" then
		return false
	end

	fillColor = colour

	return true
end

local function onStart()
	if active then
		return
	end

	active = true
end

local function onStop()
	if not active then
		return
	end

	active = false

	-- Drop any stroke mid-flight, so resuming later doesn't try to bridge the
	-- gap back to wherever the cursor was when it was switched off
	painting = false
	lastHitPosition = nil
	lastScreenPosition = nil

	-- Ship whatever this frame already painted before going quiet, or the tail
	-- of the last stroke would never reach anyone else
	flushOutgoing()
end

-- Wiring ----------------------------------------------------------------

-- Activated rather than MouseButton1Click, so touch works too
local function bindButton(path, callback)
	local instance = Players.LocalPlayer:WaitForChild("PlayerGui")

	for _, name in path do
		instance = instance:WaitForChild(name, 10)

		if instance == nil then
			warn(
				("[Paint] no PlayerGui.%s -- button not bound"):format(
					table.concat(path, ".")
				)
			)
			return
		end
	end

	instance.Activated:Connect(callback)
end

local function bindButtons()
	bindButton(TOGGLE_BUTTON_PATH, function()
		if active then
			onStop()
		else
			onStart()
		end
	end)

	bindButton(FILL_BUTTON_PATH, function()
		fillAll(fillColor, true)
	end)
end

local function bindTarget(model)
	boundMeshPart = nil

	local meshPart = model:WaitForChild("Mesh", 10)

	if meshPart and meshPart:IsA("MeshPart") then
		if setup(meshPart) then
			syncFromServer()
		end
	else
		warn(
			("[Paint] no MeshPart named 'Mesh' in %s"):format(TARGET_NAME)
		)
	end
end

-- Watch for the target appearing or being replaced, so this works whether the
-- model is already in the place or gets streamed/spawned in later
local function watchTarget()
	local existing = Workspace:FindFirstChild(TARGET_NAME)

	if existing then
		bindTarget(existing)
	end

	Workspace.ChildAdded:Connect(function(child)
		if child.Name == TARGET_NAME then
			bindTarget(child)
		end
	end)

	Workspace.ChildRemoved:Connect(function(child)
		if child == boundMeshPart or (boundMeshPart and child == boundMeshPart.Parent) then
			boundMeshPart = nil
			editableImage = nil
		end
	end)
end

-- The button is polled rather than driven by InputBegan. That event can be
-- swallowed before it reaches us -- another script sinking input through
-- ContextActionService, a GUI consuming the press -- and when it is, painting
-- silently never starts. Reading the button state each frame depends on
-- nothing else in the game behaving.
--
-- The tradeoff is that gameProcessed is no longer available to tell us the
-- click landed on a GUI; isOverGui below covers that.
local function isOverGui()
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")

	if playerGui == nil then
		return false
	end

	local position = UserInputService:GetMouseLocation()
	local inset = game:GetService("GuiService"):GetGuiInset()

	local objects = playerGui:GetGuiObjectsAtPosition(
		math.floor(position.X - inset.X),
		math.floor(position.Y - inset.Y)
	)

	for _, object in objects do
		if object.Visible and object.Active then
			return true
		end
	end

	return false
end

RunService.RenderStepped:Connect(function()
	local pressed = active
		and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton1)

	if pressed and not painting then
		-- Only block the *start* of a stroke on a GUI. Dragging off a button
		-- and onto the model mid-stroke should keep painting.
		if not isOverGui() then
			painting = true
			lastHitPosition = nil
			lastScreenPosition = nil

			if DEBUG_CLICK then
				debugHit()
			end
		end
	elseif not pressed and painting then
		painting = false
		lastHitPosition = nil
		lastScreenPosition = nil
	end

	if painting then
		paintFromCursor()
	end

	-- Unconditional, so anything queued right before a stop still goes out.
	-- One message per frame rather than one per dot -- gap filling can produce
	-- a couple of dozen in a single frame.
	flushOutgoing()
end)

carrier:On("Dots", receiveDots)
carrier:On("Fill", receiveFill)

-- Required, and the whole reason server -> client looked broken: the server
-- only fires to players it has a "ready seat" for, and the only thing that
-- claims one is Init sending an auth packet. Without it every Broadcast is
-- buffered instead of delivered, while Emit keeps working -- which reads as
-- one-way networking. Called after On so nothing flushes into no listener.
carrier:Init()

local function MeteorHandle()
	Meteor:Subscribe("StartSignal", function(bool) 
		if true then 
			local char = workspace:WaitForChild(Players.LocalPlayer.Name)
			bindTarget(char)
		else

		end

	end)
end


--watchTarget()
MeteorHandle()

-- Yields on WaitForChild, so it must not block the wiring above it
task.spawn(bindButtons)
