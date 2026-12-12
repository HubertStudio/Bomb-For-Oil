--!strict
--
-- Wire format for painted dots. Put this in ReplicatedStorage as a
-- ModuleScript -- both the client painter and the server relay require it, so
-- the layout lives in exactly one place and cannot drift between them.
--
-- A dot as a Lua table costs far more than it looks: every entry carries the
-- keys "face"/"at"/"colour" plus a boxed Vector3 and Color3. Packed here each
-- dot is a flat 19 bytes.
--
--   u16  count
--   per dot:
--     u32  face index
--     f32  x, y, z   (mesh-local hit position)
--     u8   r, g, b
--     u16  brush radius, in texels
--
-- Colour and radius are stored per dot rather than once per batch. A batch is
-- one frame, so today they are always identical and it would pack smaller --
-- but the few extra bytes keep this correct once brush size and colour are
-- per-player, and let the server encode a whole mixed history as one batch.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local packages = ReplicatedStorage:WaitForChild("mylittlepackage")

local bufferizeModule = packages:FindFirstChild("Bufferize")
	or packages:FindFirstChild("bufferize")

assert(
	bufferizeModule ~= nil,
	"[PaintCodec] no Bufferize module under ReplicatedStorage.Packages"
)

local Bufferize = require(bufferizeModule) :: any

local HEADER_BYTES = 2
local DOT_BYTES = 21

-- u16 count is the hard ceiling; callers should batch well below this
local MAX_DOTS = 65535

-- Radius drives a breadth-first walk over the mesh on every client that
-- applies the dot, so an absurd value from a tampered client would be a way to
-- make everyone else do enormous work. Clamped on the way in and out.
local MAX_RADIUS = 512

export type Dot = {
	face: number,
	at: Vector3,
	colour: Color3,
	radius: number,
}

local codec = {}

codec.MAX_DOTS = MAX_DOTS
codec.MAX_RADIUS = MAX_RADIUS

local function channel(value: number): number
	return math.clamp(math.floor(value * 255 + 0.5), 0, 255)
end

function codec.encode(dots: { Dot }): buffer?
	local count = #dots

	if count == 0 or count > MAX_DOTS then
		return nil
	end

	-- Sized exactly up front: BufferStream grows by reallocating and copying,
	-- so letting it expand per write would be quadratic
	local stream = Bufferize.stream(buffer.create(HEADER_BYTES + count * DOT_BYTES))

	stream:writeu16(count)

	for index = 1, count do
		local dot = dots[index]
		local at = dot.at
		local colour = dot.colour

		stream:writeu32(dot.face)

		stream:writef32(at.X)
		stream:writef32(at.Y)
		stream:writef32(at.Z)

		stream:writeu8(channel(colour.R))
		stream:writeu8(channel(colour.G))
		stream:writeu8(channel(colour.B))

		stream:writeu16(math.clamp(math.floor(dot.radius), 0, MAX_RADIUS))
	end

	return stream.b
end

-- Returns nil on anything malformed rather than erroring, since the server
-- feeds this straight from an untrusted client.
function codec.decode(encoded: buffer): { Dot }?
	if typeof(encoded) ~= "buffer" or buffer.len(encoded) < HEADER_BYTES then
		return nil
	end

	local stream = Bufferize.stream(encoded)
	local count = stream:readu16()

	-- Check the length matches before reading a single dot, so a truncated or
	-- padded payload can't read past the end or smuggle trailing data
	if count == 0 or buffer.len(encoded) ~= HEADER_BYTES + count * DOT_BYTES then
		return nil
	end

	local dots = table.create(count)

	for index = 1, count do
		local face = stream:readu32()

		local x = stream:readf32()
		local y = stream:readf32()
		local z = stream:readf32()

		local red = stream:readu8()
		local green = stream:readu8()
		local blue = stream:readu8()

		local radius = stream:readu16()

		-- NaN survives a type check and would poison the brush search on every
		-- client that applied it
		if x ~= x or y ~= y or z ~= z then
			return nil
		end

		dots[index] = {
			face = face,
			at = Vector3.new(x, y, z),
			colour = Color3.fromRGB(red, green, blue),
			-- Clamped again on the way out: the u16 alone still allows values
			-- far past anything a real brush would use
			radius = math.min(radius, MAX_RADIUS),
		}
	end

	return dots
end

return codec
