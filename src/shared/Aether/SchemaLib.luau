--[[
	Aether.SchemaLib  (Schema v2)
	The schema *library*. Your game's data shape lives in `Schema.luau`, which
	requires this and returns `Schema.define({ ... })`.

	Field constructors:
	  Schema.int(default?)            — integer number field
	  Schema.float(default?)          — float number field
	  Schema.string(default?)         — string field
	  Schema.bool(default?)           — boolean field
	  Schema.bignum(default?)         — arbitrary-precision number (APint-backed),
	                                    stored as a string; no 2^53 float cap
	  Schema.list(itemField, default?)— array of `itemField`
	  Schema.map(shapeTable)          — nested table of named fields
	  Schema.array(itemType, default?)— legacy alias: list of a primitive string type

	Modifiers (chain after any constructor):
	  :min(n)        — minimum (numbers) / min length (strings, lists)
	  :max(n)        — maximum (numbers) / max length (strings, lists) — a cap guard
	  :serverOnly()  — stored but NEVER replicated to the client

	Definition:
	  return Schema.define({
	      version = 3,
	      fields = {
	          coins = Schema.int(0):min(0):max(1e15),
	          stats = Schema.map({ kills = Schema.int(0) }),
	      },
	      migrations = {
	          [2] = function(data) ...; return data end,
	          [3] = function(data) ...; return data end,
	      },
	  })

	Legacy flat form is still accepted:  Schema.define({ coins = Schema.int(0) })
]]

local SCHEMA_VERSION_KEY = "__schemaVersion"

-- ── Field metatable ───────────────────────────────────────────────

local FieldMeta = {}
FieldMeta.__index = FieldMeta

function FieldMeta:min(n: number)
	self._min = n
	return self
end

function FieldMeta:max(n: number)
	self._max = n
	return self
end

function FieldMeta:serverOnly()
	self._serverOnly = true
	return self
end

-- Validate a value against this field. Returns (ok, err?).
-- Range violations are reported as errors; the caller (Data layer) decides
-- whether to reject strictly or clamp via `:clamp`.
function FieldMeta:validate(value: any): (boolean, string?)
	local kind = self._kind

	if kind == "int" or kind == "float" then
		if type(value) ~= "number" then
			return false, "expected number, got " .. typeof(value)
		end
		if value ~= value or value == math.huge or value == -math.huge then
			return false, "non-finite number"
		end
		if kind == "int" and value % 1 ~= 0 then
			return false, "expected integer"
		end
		if self._min and value < self._min then
			return false, ("below min %s"):format(tostring(self._min))
		end
		if self._max and value > self._max then
			return false, ("above max %s"):format(tostring(self._max))
		end
		return true
	elseif kind == "string" then
		if type(value) ~= "string" then
			return false, "expected string, got " .. typeof(value)
		end
		if self._max and #value > self._max then
			return false, ("string longer than max %d"):format(self._max)
		end
		if self._min and #value < self._min then
			return false, ("string shorter than min %d"):format(self._min)
		end
		return true
	elseif kind == "bool" then
		if type(value) ~= "boolean" then
			return false, "expected boolean, got " .. typeof(value)
		end
		return true
	elseif kind == "bignum" then
		-- Accepted at rest as a numeric string; a number or APint table is also fine
		-- (the Data layer normalizes to the stored string form).
		if type(value) == "string" or type(value) == "number" or type(value) == "table" then
			return true
		end
		return false, "expected bignum (string/number/APint), got " .. typeof(value)
	elseif kind == "list" then
		if type(value) ~= "table" then
			return false, "expected list (table), got " .. typeof(value)
		end
		local count = #value
		if self._max and count > self._max then
			return false, ("list longer than max %d"):format(self._max)
		end
		for index, item in value do
			if type(index) ~= "number" then
				return false, "list contains a non-array key"
			end
			local ok, err = self._item:validate(item)
			if not ok then
				return false, ("item %d: %s"):format(index, err or "invalid")
			end
		end
		return true
	elseif kind == "map" then
		if type(value) ~= "table" then
			return false, "expected map (table), got " .. typeof(value)
		end
		for key, subField in self._shape do
			local ok, err = subField:validate(value[key])
			if not ok then
				return false, ("field '%s': %s"):format(tostring(key), err or "invalid")
			end
		end
		return true
	end

	return false, "unknown field kind '" .. tostring(kind) .. "'"
end

-- Return `value` coerced into this field's bounds (numbers clamped, strings/lists
-- truncated). Used when the caller opts into clamping instead of rejecting.
function FieldMeta:clamp(value: any): any
	local kind = self._kind

	if (kind == "int" or kind == "float") and type(value) == "number" then
		if self._min and value < self._min then
			value = self._min
		end
		if self._max and value > self._max then
			value = self._max
		end
		if kind == "int" then
			value = math.floor(value)
		end
		return value
	elseif kind == "string" and type(value) == "string" and self._max and #value > self._max then
		return string.sub(value, 1, self._max)
	elseif kind == "list" and type(value) == "table" and self._max and #value > self._max then
		local trimmed = {}
		for index = 1, self._max do
			trimmed[index] = value[index]
		end
		return trimmed
	end

	return value
end

-- ── Constructors ──────────────────────────────────────────────────

local Schema = {}

local function newField(kind: string, default: any)
	return setmetatable({ _kind = kind, _default = default, _serverOnly = false }, FieldMeta)
end

function Schema.int(default: number?)
	return newField("int", if default ~= nil then default else 0)
end

function Schema.float(default: number?)
	return newField("float", if default ~= nil then default else 0)
end

function Schema.string(default: string?)
	return newField("string", if default ~= nil then default else "")
end

function Schema.bool(default: boolean?)
	return newField("bool", if default ~= nil then default else false)
end

function Schema.bignum(default: (string | number)?)
	return newField("bignum", if default ~= nil then tostring(default) else "0")
end

function Schema.list(itemField: any, default: { any }?)
	assert(getmetatable(itemField) == FieldMeta, "Schema.list expects a Schema field as its item type")
	local field = newField("list", if default ~= nil then default else {})
	field._item = itemField
	return field
end

function Schema.map(shape: { [string]: any })
	assert(type(shape) == "table", "Schema.map expects a table of fields")
	local default = {}
	for key, subField in shape do
		assert(
			getmetatable(subField) == FieldMeta,
			("Schema.map: field '%s' must be a Schema field"):format(tostring(key))
		)
		default[key] = subField._default
	end
	local field = newField("map", default)
	field._shape = shape
	return field
end

-- Legacy alias: Schema.array("string", {}) → list of a primitive.
function Schema.array(itemType: string, default: { any }?)
	local ctor = (Schema :: any)[itemType]
	local itemField = if type(ctor) == "function" then ctor() else Schema.string()
	return Schema.list(itemField, default)
end

-- ── Define ────────────────────────────────────────────────────────

local PRIMITIVE_LUAU = {
	int = "number",
	float = "number",
	string = "string",
	bool = "boolean",
	bignum = "string",
}

--- Build the schema object from a definition. Read by the Data layer and the
--- type generator. Accepts the v2 `{ version, fields, migrations }` form or a
--- legacy flat `{ key = field }` map.
function Schema.define(spec: { [string]: any })
	assert(type(spec) == "table", "Schema.define expects a table")

	local fields, version, migrations
	if spec.fields ~= nil then
		fields = spec.fields
		version = spec.version or 1
		migrations = spec.migrations or {}
	else
		fields = spec
		version = 1
		migrations = {}
	end

	assert(type(version) == "number" and version >= 1 and version % 1 == 0, "Schema.define: version must be a positive integer")
	assert(type(migrations) == "table", "Schema.define: migrations must be a table")

	local defaults: { [string]: any } = {}
	local serverOnlyKeys: { [string]: boolean } = {}
	local replicatedKeys: { [string]: boolean } = {}
	local fieldMap: { [string]: any } = {}
	local typeMap: { [string]: string } = {}

	for key, field in fields do
		assert(
			getmetatable(field) == FieldMeta,
			("Schema.define: field '%s' must be created with a Schema constructor"):format(tostring(key))
		)
		defaults[key] = field._default
		fieldMap[key] = field
		typeMap[key] = PRIMITIVE_LUAU[field._kind] or "any"
		if field._serverOnly then
			serverOnlyKeys[key] = true
		else
			replicatedKeys[key] = true
		end
	end

	-- Framework-internal version marker, stored with the profile, never replicated.
	defaults[SCHEMA_VERSION_KEY] = version
	serverOnlyKeys[SCHEMA_VERSION_KEY] = true

	local definition = {
		_version = version,
		_migrations = migrations,
		_fields = fieldMap,
		_defaults = defaults,
		_serverOnlyKeys = serverOnlyKeys,
		_replicatedKeys = replicatedKeys,
		_typeMap = typeMap,
		_versionKey = SCHEMA_VERSION_KEY,
	}

	--- Validate one top-level field's value. Returns (ok, err?).
	function definition.validate(key: string, value: any): (boolean, string?)
		local field = fieldMap[key]
		if not field then
			return false, ("unknown field '%s'"):format(tostring(key))
		end
		return field:validate(value)
	end

	--- Clamp one top-level field's value into bounds.
	function definition.clamp(key: string, value: any): any
		local field = fieldMap[key]
		if not field then
			return value
		end
		return field:clamp(value)
	end

	--- Run migrations on a loaded `data` table from its stored version up to the
	--- current one, in order. Returns (migratedData, ok, err?). On a migration
	--- error it stops and reports, leaving the data at the last good version so
	--- the caller can quarantine rather than persist a corrupt shape.
	function definition.migrate(data: { [string]: any }): ({ [string]: any }, boolean, string?)
		local from = data[SCHEMA_VERSION_KEY] or 1
		if type(from) ~= "number" then
			from = 1
		end
		if from >= version then
			data[SCHEMA_VERSION_KEY] = version
			return data, true
		end

		for target = from + 1, version do
			local fn = migrations[target]
			if fn then
				local ok, result = pcall(fn, data)
				if not ok then
					return data, false, ("migration to v%d errored: %s"):format(target, tostring(result))
				end
				if type(result) ~= "table" then
					return data, false, ("migration to v%d must return the data table"):format(target)
				end
				data = result
			end
			data[SCHEMA_VERSION_KEY] = target
		end

		return data, true
	end

	return definition
end

return Schema
