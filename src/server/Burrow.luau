-- The beaver burrow sits in the middle of the ring of plots, with a door on
-- each side (DoorWest / DoorEast). Beavers come out of a door and go home to
-- whichever door is nearest.
local Burrow = {}

local folder = workspace:WaitForChild("GrayBox"):WaitForChild("BeaverBurrow")

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

function Burrow.center(): Vector3
	return flat((folder:WaitForChild("Burrow") :: BasePart).Position)
end

-- Ground positions of the doors.
function Burrow.doors(): { Vector3 }
	local list = {}
	for _, d in folder:GetChildren() do
		if d:IsA("BasePart") and d.Name:sub(1, 4) == "Door" then
			table.insert(list, flat(d.Position))
		end
	end
	return list
end

-- Unit vector pointing out of a door, away from the burrow.
function Burrow.outward(door: Vector3): Vector3
	local d = door - Burrow.center()
	return if d.Magnitude > 0.01 then d.Unit else Vector3.new(0, 0, 1)
end

function Burrow.randomDoor(): Vector3
	local doors = Burrow.doors()
	return doors[math.random(1, #doors)]
end

-- Ground positions of the holes in the lodge (HoleWest / HoleEast): where a stolen tree has
-- to be dragged to count as delivered. Each door pad sits a few studs out in front of its hole.
function Burrow.holes(): { Vector3 }
	local list = {}
	for _, d in folder:GetChildren() do
		if d:IsA("BasePart") and d.Name:sub(1, 4) == "Hole" then
			table.insert(list, flat(d.Position))
		end
	end
	return list
end

function Burrow.nearestHole(pos: Vector3): Vector3
	local best, bestDist = Burrow.center(), math.huge
	for _, hole in Burrow.holes() do
		local d = (hole - flat(pos)).Magnitude
		if d < bestDist then
			best, bestDist = hole, d
		end
	end
	return best
end

function Burrow.nearestDoor(pos: Vector3): Vector3
	local best, bestDist = Burrow.center(), math.huge
	for _, door in Burrow.doors() do
		local d = (door - flat(pos)).Magnitude
		if d < bestDist then
			best, bestDist = door, d
		end
	end
	return best
end

return Burrow
