--!nonstrict

--[=[
	A glowing gold arrowhead hanging over something, pointing down at it: the
	tutorial's marker over a point of interest (TutorialController, on the
	tutorial branch), the same look, made a piece of its own -- for a tycoon
	upgrade the money is there for, over its panel (UpgradePanel; the user,
	11-23).

	Two WedgeParts meeting along its middle, edge to edge -- one triangle --
	turned as far towards the camera as it can be while it points down: full
	on from the side, from above a ^ leading down.

	  local arrow = markerArrow.new(parent, length, width, thickness)
	  arrow:place(at, eye)   its middle at `at`, its tip length / 2 under it,
	                         turned towards `eye`; out in the world
	  arrow:hide()           out of it
	  arrow:destroy()
]=]

-- The tutorial's own gold, and how see-through
local COLOR = Color3.fromRGB(255, 214, 102)
local TRANSPARENCY = 0.15

-- One half of the arrowhead `length` long and `width` across, `thickness`
-- thin: a wedge with its right angle at the middle of the arrow's back
local function makeHalf(name: string, length: number, width: number, thickness: number): WedgePart
	local part = Instance.new("WedgePart")
	part.Name = name
	part.Size = Vector3.new(thickness, width / 2, length)
	part.Color = COLOR
	part.Material = Enum.Material.Neon
	part.Transparency = TRANSPARENCY
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	return part
end

--[=[
	Where the two halves go: a triangle at `at`, its tip half its length along
	`forward` (a unit) and its back `width` across, turned as far towards
	`eye` as it can be while it points along `forward`. Each half's right angle
	sits where the middle of the back is: one leg along the arrow to the tip,
	the other out to its corner of the back.
]=]
local function arrowhead(at: Vector3, forward: Vector3, eye: Vector3, width: number): (CFrame, CFrame)
	local toEye = eye - at
	local facing = toEye - forward * toEye:Dot(forward)
	if facing.Magnitude < 1e-3 then
		-- Looked at straight along it: lie it flat, or upright if it points up
		facing = Vector3.yAxis - forward * forward.Y
		if facing.Magnitude < 1e-3 then
			facing = Vector3.xAxis
		end
	end
	local side = forward:Cross(facing.Unit)
	-- A wedge's right angle is at its back (+Z) and bottom (-Y): its back made
	-- the arrow's, its bottom the arrow's middle line, its X whatever makes the
	-- frame a turn rather than a mirror
	local back = -forward
	local left = CFrame.fromMatrix(at + side * (width / 4), side:Cross(back), side, back)
	local right = CFrame.fromMatrix(at - side * (width / 4), (-side):Cross(back), -side, back)
	return left, right
end

local markerArrow = {}
markerArrow.__index = markerArrow

function markerArrow.new(parent: Instance, length: number, width: number, thickness: number)
	local self = setmetatable({
		parent = parent,
		width = width,
		shown = false,
		left = makeHalf("ArrowLeft", length, width, thickness),
		right = makeHalf("ArrowRight", length, width, thickness),
	}, markerArrow)
	return self
end

function markerArrow:place(at: Vector3, eye: Vector3)
	local left, right = arrowhead(at, -Vector3.yAxis, eye, self.width)
	self.left.CFrame = left
	self.right.CFrame = right
	if not self.shown then
		self.shown = true
		self.left.Parent = self.parent
		self.right.Parent = self.parent
	end
end

function markerArrow:hide()
	if self.shown then
		self.shown = false
		self.left.Parent = nil
		self.right.Parent = nil
	end
end

function markerArrow:destroy()
	self.left:Destroy()
	self.right:Destroy()
end

return markerArrow
