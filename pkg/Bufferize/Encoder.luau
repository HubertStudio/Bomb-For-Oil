local packagesRoot = script.Parent.Parent

local DataTypes = require(script.Parent.DataTypes)
local BufferStream = require(script.Parent.BufferStream)

type CopyStackEntry<T> = {
	original: T,
	copy: T,
}

type CustomEncoder<T> = {
	read: (buffer) -> T,
	write: (T) -> buffer,
}

-- ============================================================================
-- Versioning (no Wally / no CargoSemver)
-- ============================================================================

local PROTOCOL_VERSION = "1.0.0" -- <- bump this when you change the encoding format

local function parseVersion(v: string): (number, number, number)
	-- Accepts "X", "X.Y", "X.Y.Z" (anything after 3 parts is ignored)
	local majorStr, minorStr, patchStr = v:match("^(%d+)%.?(%d*)%.?(%d*)")
	if not majorStr then
		return 0, 0, 0
	end

	local major = tonumber(majorStr) or 0
	local minor = tonumber(minorStr) or 0
	local patch = tonumber(patchStr) or 0
	return major, minor, patch
end

local function isSameMajor(a: string, b: string): boolean
	local am = parseVersion(a)
	local bm = parseVersion(b)
	return am == bm
end

local function isLessThanOrEqual(a: string, b: string): boolean
	-- a <= b
	local aMaj, aMin, aPat = parseVersion(a)
	local bMaj, bMin, bPat = parseVersion(b)

	if aMaj ~= bMaj then
		return aMaj < bMaj
	end
	if aMin ~= bMin then
		return aMin < bMin
	end
	return aPat <= bPat
end

local function makeHeader(versionStr: string): buffer
	local length = #versionStr
	assert(length <= 255, "Version cannot exceed 255 characters.")
	local stream = BufferStream.new(buffer.create(0))
	stream:writeu8(length)
	stream:writeString(versionStr, length)
	return stream.b
end

local PROTOCOL_HEADER = makeHeader(PROTOCOL_VERSION)

-- ============================================================================
-- Encode / Decode internals
-- ============================================================================

local function encodeInternal(rootTbl: { [any]: any }, encoders: { [string]: CustomEncoder<any> })
	if next(encoders) then
		local stack = {} :: { CopyStackEntry<any> }

		local pointerCount = 0
		local pointersByOriginal = {}
		local copiesByPointerIndex = {}

		local function stackCopyTbl(tbl: { [any]: any })
			local copy: { [any]: any } = {}
			pointerCount = pointerCount + 1
			pointersByOriginal[tbl] = pointerCount
			copiesByPointerIndex[pointerCount] = copy
			table.insert(stack, {
				original = tbl,
				copy = copy,
			})
			return copy
		end

		local rootTblCopy = stackCopyTbl(rootTbl)
		while #stack > 0 do
			local popped = table.remove(stack) :: CopyStackEntry<any>
			for key, value in popped.original do
				local newKey = key
				local typeofKey = typeof(key)
				if typeofKey == "table" then
					local pointerIndex = pointersByOriginal[key]
					newKey = copiesByPointerIndex[pointerIndex] or stackCopyTbl(key)
				else
					local encoder = encoders[typeofKey]
					if encoder then
						newKey = DataTypes.Userdata.Userdefined:create(typeofKey, encoder.write(key))
					end
				end

				local newValue = value
				local typeofValue = typeof(value)
				if typeofValue == "table" then
					local pointerIndex = pointersByOriginal[value]
					newValue = copiesByPointerIndex[pointerIndex] or stackCopyTbl(value)
				else
					local encoder = encoders[typeofValue]
					if encoder then
						newValue = DataTypes.Userdata.Userdefined:create(typeofValue, encoder.write(value))
					end
				end

				popped.copy[newKey] = newValue
			end
		end

		rootTbl = rootTblCopy
	end

	local stream = BufferStream.new(buffer.create(0))
	stream:writeBuffer(PROTOCOL_HEADER)
	DataTypes.Encoder:writeStream(stream, rootTbl)
	return stream.b
end

local function decodeInternal(b: buffer, encoders: { [string]: CustomEncoder<any> })
	local stream = BufferStream.new(b)
	local length = stream:readu8()
	local encodedVersion = stream:readString(length)

	assert(
		isSameMajor(encodedVersion, PROTOCOL_VERSION),
		(`Attempted to decode a buffer encoded with a different major version '%s'.`):format(encodedVersion)
	)

	assert(
		isLessThanOrEqual(encodedVersion, PROTOCOL_VERSION),
		(`Attempted to decode a buffer encoded with a newer version '%s'.`):format(encodedVersion)
	)

	local rootTbl = DataTypes.Encoder:readStream(stream)

	if next(encoders) then
		local stack = { rootTbl }
		while #stack > 0 do
			local popped = table.remove(stack) :: { [any]: any }
			for key, value in popped do
				local newKey = key
				if typeof(key) == "table" then
					table.insert(stack, key)
				elseif DataTypes.Userdata.Userdefined:isTypeOf(key) then
					local userdefined = DataTypes.Userdata.Userdefined:read(key)
					local encoder = encoders[userdefined.kind]
					if encoder then
						newKey = encoder.read(userdefined.b)
					end
				end

				local newValue = value
				if typeof(value) == "table" then
					table.insert(stack, value)
				elseif DataTypes.Userdata.Userdefined:isTypeOf(value) then
					local userdefined = DataTypes.Userdata.Userdefined:read(value)
					local encoder = encoders[userdefined.kind]
					if encoder then
						newValue = encoder.read(userdefined.b)
					end
				end

				popped[key] = nil
				popped[newKey] = newValue
			end
		end
	end

	return rootTbl
end

-- ============================================================================
-- Class
-- ============================================================================

local EncoderStatic = {}
EncoderStatic.VERSION = PROTOCOL_VERSION

local EncoderClass = {}
EncoderClass.__index = EncoderClass
EncoderClass.ClassName = "Encoder"

export type Encoder = typeof(setmetatable(
	{} :: {
		encoders: { [string]: CustomEncoder<any> },
	},
	EncoderClass
))

function EncoderStatic.new()
	local self = setmetatable({}, EncoderClass) :: Encoder
	self.encoders = {}
	return self
end

function EncoderStatic.readVersion(b: buffer)
	local stream = BufferStream.new(b)
	local length = stream:readu8()
	local encodedVersion = stream:readString(length)
	return encodedVersion
end

function EncoderClass.override<T>(self: Encoder, typeOf: string, encoder: CustomEncoder<T>)
	local definition = DataTypes.Encoder.definitionsByTypeOf[typeOf]
	if definition then
		assert(definition:isOverridable(), `Cannot override encoding for the '{typeOf}' type.`)
	end
	self.encoders[typeOf] = encoder
end

function EncoderClass.encode(self: Encoder, ...: any)
	-- we always wrap our inputs in a table b/c it will ensure
	-- pointers are being used for duplicated tables
	local packed = table.pack(...)

	local hasGap = false
	for i = 1, packed.n do
		if packed[i] == nil then
			hasGap = true
			break
		end
	end

	if not hasGap then
		local packedAny = packed :: any
		packedAny.n = nil
	end

	return encodeInternal(packed, self.encoders)
end

function EncoderClass.decode(self: Encoder, b: buffer)
	local packed = decodeInternal(b, self.encoders)
	local packedN = packed.n or #packed
	return table.unpack(packed, 1, packedN)
end

return EncoderStatic
