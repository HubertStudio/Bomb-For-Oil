--!nonstrict

--[=[
	Which faces of a part a board is drawn on, one SurfaceGui each -- the
	boards on the drill's model (ModelUpgradePanel, ProductionInfoBoard):
	the one face its Face attribute names ("Front", "Back", "Left" or
	"Right"), else both of its broad upright faces, so the board reads from
	either side.

	  surfaceFaces.of(part)          -> { Enum.NormalId }
	  surfaceFaces.size(part, face)  -> Vector2: how wide and tall, in studs
]=]

local FACE_ATTRIBUTE = "Face"
local FACES = {
	Front = Enum.NormalId.Front,
	Back = Enum.NormalId.Back,
	Left = Enum.NormalId.Left,
	Right = Enum.NormalId.Right,
}

-- [part] = true once said that its Face attribute names no face
local warned = setmetatable({}, { __mode = "k" })
-- [part] = true once said that it lies flat
local warnedFlat = setmetatable({}, { __mode = "k" })
-- A part this many times thinner up its own Y than across lies flat: its
-- upright faces are slivers, and a board on them all but unseen
local FLAT = 3

local surfaceFaces = {}

function surfaceFaces.of(part: BasePart): { Enum.NormalId }
	local named = part:GetAttribute(FACE_ATTRIBUTE)
	if named ~= nil then
		local face = FACES[tostring(named)]
		if face then
			return { face }
		end
		if not warned[part] then
			warned[part] = true
			warn(
				("surfaceFaces: %s's Face attribute is %q -- it takes Front, Back, Left or Right"):format(
					part:GetFullName(),
					tostring(named)
				)
			)
		end
	end
	local size = part.Size
	if size.Y * FLAT < math.min(size.X, size.Z) and not warnedFlat[part] then
		warnedFlat[part] = true
		warn(
			(
				"surfaceFaces: %s lies flat -- thinnest along its own Y (%.2f studs) -- so the board on its upright "
				.. "faces is only that tall: size it thin along X or Z instead, and turn it upright"
			):format(part:GetFullName(), size.Y)
		)
	end
	if size.X < size.Z then
		return { Enum.NormalId.Right, Enum.NormalId.Left }
	end
	return { Enum.NormalId.Front, Enum.NormalId.Back }
end

function surfaceFaces.size(part: BasePart, face: Enum.NormalId): Vector2
	local size = part.Size
	if face == Enum.NormalId.Left or face == Enum.NormalId.Right then
		return Vector2.new(size.Z, size.Y)
	end
	return Vector2.new(size.X, size.Y)
end

return surfaceFaces
