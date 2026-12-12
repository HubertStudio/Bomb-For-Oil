--!nonstrict

--[=[
	A gun skin is a palette swap. Every gun's meshes share one texture, its
	palette; a skin is another palette, put in its place on every mesh that
	shows it (TextureContent). Nothing else on the gun is touched: its
	invisible Handle, any mesh on another texture, the arms of a view model.

	The skins' palettes are StringValues in ReplicatedStorage.Assets.Skins, one
	folder a gun tier: Assets.Skins.T1 .. T5, each holding a StringValue named
	by the skin's id (skin1, ...) whose value is the texture ("rbxassetid://..."
	or the bare number).

	Who wears which skin is the server's alone to say (GunsService, from what
	they bought -- OwnedSkins -- and put on -- EquippedSkins). It skins the gun
	it hands out, which every client then sees as the server made it; a gun
	carries what it wears as attributes -- SkinBase, its own palette, and
	SkinTexture, the skin's -- for its owner's client to dress the gun's
	first-person view model the same. A client can only ever change what its
	own screen shows.

	  gunSkin.texture(gunId, skinId)       -> the skin's texture for that gun's tier, or nil
	  gunSkin.apply(model, texture?, base?) -- the skin on, or (no texture) off again
	  gunSkin.all()                        -> every skin texture, for preloading
]=]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local gunSkin = {}

-- [tier .. "/" .. skinId] = true, once said
local warned = {}

local function skinsFolder(): Instance?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	return assets and assets:FindFirstChild("Skins")
end

-- A StringValue's texture as a content URI: "123" and "rbxassetid://123" both
local function contentUri(value: string): string?
	local trimmed = string.match(value, "^%s*(.-)%s*$")
	if trimmed == "" then
		return nil
	end
	if string.match(trimmed, "^%d+$") then
		return "rbxassetid://" .. trimmed
	end
	return trimmed
end

-- `part` showing `texture`: as TextureContent, or as TextureID on an engine
-- without it
local function setTexture(part: MeshPart, texture: string)
	local ok = pcall(function()
		part.TextureContent = Content.fromUri(texture)
	end)
	if not ok then
		part.TextureID = texture
	end
end

-- The palette `model` is made in: the texture most of its meshes share
local function paletteOf(model: Instance): string?
	local counts = {}
	local best, most = nil, 0
	for _, part in model:GetDescendants() do
		if part:IsA("MeshPart") and part.TextureID ~= "" then
			local count = (counts[part.TextureID] or 0) + 1
			counts[part.TextureID] = count
			if count > most then
				best, most = part.TextureID, count
			end
		end
	end
	return best
end

-- The texture of skin `skinId` for the gun `gunId` -- by its tier, the last
-- two letters of its id (G1T3 is T3) -- or nil where that tier has none
function gunSkin.texture(gunId: string, skinId: string): string?
	if type(gunId) ~= "string" or type(skinId) ~= "string" then
		return nil
	end
	local tier = string.sub(gunId, -2)
	local skins = skinsFolder()
	local tierFolder = skins and skins:FindFirstChild(tier)
	local value = tierFolder and tierFolder:FindFirstChild(skinId)
	local texture = if value and value:IsA("StringValue") then contentUri(value.Value) else nil
	if not texture and not warned[tier .. "/" .. skinId] then
		warned[tier .. "/" .. skinId] = true
		warn(("[Skins] no texture for %s on %s guns: expected a StringValue at ReplicatedStorage.Assets.Skins.%s.%s"):format(skinId, tier, tier, skinId))
	end
	return texture
end

--[=[
	Puts the skin `texture` on `model` -- a gun, or a gun's view model -- or,
	with no texture, takes whatever skin it has off again.

	It goes on every mesh showing the palette `base`; without one given, the
	palette `model` was made in, remembered on it (SkinBase) the first time,
	since a skinned gun's meshes no longer show it. A view model is dressed
	with its gun's `base`, so only meshes in that same palette take the skin.
]=]
function gunSkin.apply(model: Instance, texture: string?, base: string?)
	base = base or model:GetAttribute("SkinBase") or paletteOf(model)
	if not base then
		return
	end
	model:SetAttribute("SkinBase", base)
	model:SetAttribute("SkinTexture", texture)

	local showing = texture or base
	for _, part in model:GetDescendants() do
		if part:IsA("MeshPart") and (part:GetAttribute("SkinPart") or part.TextureID == base) then
			-- Marked, to be found again once it no longer shows the palette
			part:SetAttribute("SkinPart", true)
			if part.TextureID ~= showing then
				setTexture(part, showing)
			end
		end
	end
end

-- Every skin texture there is, for preloading
function gunSkin.all(): { string }
	local textures = {}
	local skins = skinsFolder()
	if skins then
		for _, value in skins:GetDescendants() do
			if value:IsA("StringValue") then
				local texture = contentUri(value.Value)
				if texture and not table.find(textures, texture) then
					table.insert(textures, texture)
				end
			end
		end
	end
	return textures
end

return gunSkin
