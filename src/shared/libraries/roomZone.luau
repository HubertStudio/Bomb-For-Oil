--!strict

--[=[
	Where a lobby room's players stand: the square they see -- its glow (GLOW, the floor that lights up) as laid
	on the room's box, the room model's PrimaryPart (ZoneArea); the box's own square should it have no glow --
	from the box's foot up to HEIGHT studs, the height of the walls a party is held in on it (LobbyController's
	cage, which stands on the glow's edges too). One answer for the server's zone (LobbyRoom, LobbyService) and
	the client's (LobbyController, GuideController).

	The glow, not the box (the user, 12-11: "on lobby place the matchamaking can be a bit buggy"): the box reaches
	about three studs past the glow on every side, and to within a stud of the next room's, so a player walking
	past the pads was in one room or another nearly all the way -- an empty room's menu opening on them, or a
	party taking them in off its square (its countdown cut short as if it had filled), its walls going up with
	them outside.

	The box itself ends 9 studs over the floor, and a jump takes a character's root part 10 studs up: out through
	the room's top, which the server took for the owner walking off -- the room let go, and its countdown with it
	(the user, 12-09: "if the player jumps during matchmaking, the search cancels, you cancel it only by pressing
	cancel button"). Nothing stands over the squares within HEIGHT, so no one walks into a room up there.
]=]

local roomZone = {}

-- How far up from its box's foot a room reaches, in studs
roomZone.HEIGHT = 40
-- The room model's child holding the parts that light up its square
roomZone.GLOW = "ZoneVFX"

-- The room's square on `zone` (the room's PrimaryPart), in the box's own space -- x from and to, z from and to:
-- its glow's footprint, never out past the box; the box's own square without a glow
function roomZone.square(zone: BasePart): (number, number, number, number)
	local half = zone.Size / 2
	local model = zone.Parent
	local glow = model and model:FindFirstChild(roomZone.GLOW)
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	if glow then
		for _, part in glow:GetDescendants() do
			if part:IsA("BasePart") then
				-- the part's box seen from the zone, whatever way it is turned
				local rel = zone.CFrame:ToObjectSpace(part.CFrame)
				local r, s = rel.Position, part.Size / 2
				local ex = math.abs(rel.XVector.X) * s.X + math.abs(rel.YVector.X) * s.Y + math.abs(rel.ZVector.X) * s.Z
				local ez = math.abs(rel.XVector.Z) * s.X + math.abs(rel.YVector.Z) * s.Y + math.abs(rel.ZVector.Z) * s.Z
				minX, maxX = math.min(minX, r.X - ex), math.max(maxX, r.X + ex)
				minZ, maxZ = math.min(minZ, r.Z - ez), math.max(maxZ, r.Z + ez)
			end
		end
	end
	minX, maxX = math.max(minX, -half.X), math.min(maxX, half.X)
	minZ, maxZ = math.max(minZ, -half.Z), math.min(maxZ, half.Z)
	if minX >= maxX or minZ >= maxZ then
		return -half.X, half.X, -half.Z, half.Z
	end
	return minX, maxX, minZ, maxZ
end

-- The room's space, as a box: its square (roomZone.square) from the foot of `zone` (the room's PrimaryPart) up to
-- HEIGHT -- never lower than the box itself
function roomZone.box(zone: BasePart): (CFrame, Vector3)
	local size = zone.Size
	local height = math.max(size.Y, roomZone.HEIGHT)
	local minX, maxX, minZ, maxZ = roomZone.square(zone)
	local middle = Vector3.new((minX + maxX) / 2, (height - size.Y) / 2, (minZ + maxZ) / 2)
	return zone.CFrame * CFrame.new(middle), Vector3.new(maxX - minX, height, maxZ - minZ)
end

-- Whether `position` is in the room of `zone`, give or take `slack` studs every way (none unless given)
function roomZone.contains(zone: BasePart, position: Vector3, slack: number?): boolean
	local cframe, size = roomZone.box(zone)
	local offset = cframe:PointToObjectSpace(position)
	local reach = size / 2 + Vector3.one * (slack or 0)
	return math.abs(offset.X) <= reach.X and math.abs(offset.Y) <= reach.Y and math.abs(offset.Z) <= reach.Z
end

return roomZone
