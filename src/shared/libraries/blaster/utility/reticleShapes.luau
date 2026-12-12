--[=[
	The white reticle each gun tier draws, shaped like the way that gun shoots,
	in place of the template's plain cross (ReticleGui.Reticle). The pistol's
	dot in a small, tight cross is the look; the other bullet guns are it with
	one thing changed, and the shotgun stands apart:

	  T1  pistol            a dot in a small, tight cross: one careful shot
	  T2  uzi               the same, looser -- shorter arms, a wider gap: spray
	  T3  shotgun           a box of four thick bars round a dot: the blast
	  T4  rifle             the same with longer arms: reach
	  T5  big machine gun   the rifle's with longer arms again (8, 12, 16 px)

	A gun's tier is in its name (G<number>T<tier>, GunsService). A gun named
	otherwise -- the Tesla gun -- keeps the template's cross.

	Every piece is a clone of the template's own first arm, so its colour,
	rounding and thin dark outline carry over, made `size` pixels across and
	set with its middle `at` pixels off the reticle's middle (x right, y down).
	Every edge falls on a whole pixel, so the thin lines are not blended across
	two. Each piece kicks out from the middle on its own way with every shot
	(GuiController:kick): the shotgun's box blows wide.

	  reticleShapes.tierOf(gun)          its tier, or nil
	  reticleShapes.build(reticle, tier) the tier's shape put in; false (the
	                                     template left as it is) for none
]=]

local function piece(x: number, y: number, width: number, height: number)
	return { at = Vector2.new(x, y), size = Vector2.new(width, height) }
end

local SHAPES = {
	[1] = {
		piece(0, 0, 4, 4),
		piece(0, -10, 2, 8),
		piece(0, 10, 2, 8),
		piece(-10, 0, 8, 2),
		piece(10, 0, 8, 2),
	},
	[2] = {
		piece(0, 0, 4, 4),
		piece(0, -12.5, 2, 7),
		piece(0, 12.5, 2, 7),
		piece(-12.5, 0, 7, 2),
		piece(12.5, 0, 7, 2),
	},
	[3] = {
		piece(0, 0, 4, 4),
		piece(-22.5, 0, 3, 20),
		piece(22.5, 0, 3, 20),
		piece(0, -22.5, 20, 3),
		piece(0, 22.5, 20, 3),
	},
	[4] = {
		piece(0, 0, 4, 4),
		piece(0, -12, 2, 12),
		piece(0, 12, 2, 12),
		piece(-12, 0, 12, 2),
		piece(12, 0, 12, 2),
	},
	[5] = {
		piece(0, 0, 4, 4),
		piece(0, -14, 2, 16),
		piece(0, 14, 2, 16),
		piece(-14, 0, 16, 2),
		piece(14, 0, 16, 2),
	},
}

local reticleShapes = {}

function reticleShapes.tierOf(gun: Instance?): number?
	local tier = string.match(if gun then gun.Name else "", "^G%d+T(%d+)$")
	return if tier then tonumber(tier) else nil
end

-- A piece made from scratch, if the template has no arm to clone: white,
-- fully rounded, with the template's thin dark outline
local function newPiece(): Frame
	local frame = Instance.new("Frame")
	frame.BackgroundColor3 = Color3.new(1, 1, 1)
	frame.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = frame
	local outline = Instance.new("UIStroke")
	outline.Color = Color3.new(0, 0, 0)
	outline.Thickness = 1
	outline.Transparency = 0.75
	outline.Parent = frame
	return frame
end

function reticleShapes.build(reticle: Instance?, tier: number?): boolean
	local shape = if tier then SHAPES[tier] else nil
	if not (reticle and shape) then
		return false
	end

	local template = nil
	for _, child in reticle:GetChildren() do
		if child:IsA("GuiObject") then
			template = template or child:Clone()
			child:Destroy()
		end
	end

	for index, spec in shape do
		local part = if template then template:Clone() else newPiece()
		part.Name = "Piece" .. index
		part.AnchorPoint = Vector2.new(0.5, 0.5)
		part.Position = UDim2.new(0.5, spec.at.X, 0.5, spec.at.Y)
		part.Size = UDim2.fromOffset(spec.size.X, spec.size.Y)
		part.Rotation = 0
		part.Parent = reticle
	end
	if template then
		template:Destroy()
	end
	return true
end

return reticleShapes
