-- Where every train is, from server time alone. The server uses it for hits, the client
-- (TrainRenderer) to draw the Blender train, so both always agree and nothing has to
-- replicate per frame.
--
-- Vehicle numbers come from art/train/build_train.py (Roblox axes: forward = -Z, Y up,
-- origin on the rail-top plane). Each vehicle sits with both pivots on the circle (the body
-- is a chord); car trucks swivel to stay tangent to the rail.
local Config = require(script.Parent:WaitForChild("Config"))

local TrainPath = {}

TrainPath.RADIUS = Config.TrainRadius
TrainPath.RAIL_TOP = 0.40 -- rail head above the ground (Track mesh: ties on the ground, no ballast)
TrainPath.GAP = 0.05 -- slack between couplers

export type Vehicle = {
	name: string,
	pivots: { number }, -- local Z of the front and rear pivot (front is negative)
	ends: { number }, -- local Z of the front and rear coupler tips
	center: number, -- local Z of the body's middle (hit test)
}

TrainPath.VEHICLES = {
	{ name = "Engine", pivots = { -3.3, 1.95 }, ends = { -4.05, 3.45 }, center = -0.3 },
	{ name = "Car1", pivots = { -1.6, 1.6 }, ends = { -2.8, 2.8 }, center = 0 },
	{ name = "Car2", pivots = { -1.6, 1.6 }, ends = { -2.8, 2.8 }, center = 0 },
} :: { Vehicle }

-- arc distance from the engine's front pivot back to each vehicle's front pivot
local offsets = { 0 }
for i = 2, #TrainPath.VEHICLES do
	local prev, cur = TrainPath.VEHICLES[i - 1], TrainPath.VEHICLES[i]
	local gap = (prev.ends[2] - prev.pivots[2]) + (cur.pivots[1] - cur.ends[1]) + TrainPath.GAP
	offsets[i] = offsets[i - 1] - (prev.pivots[2] - prev.pivots[1]) - gap
end
TrainPath.OFFSETS = offsets

-- Distance travelled (studs) along the ring by a plot's train at server time t.
-- A train sits parked until its plot has a tree. The server sets, on the plot:
--   TrainPhase    where the train parks at first (radians)
--   TrainParkedAt distance it was parked at when it last (re)started or stopped
--   TrainRunSince server time it pulled away (nil while parked)
-- It eases up to speed over Config.TrainStartupTime (constant acceleration).
function TrainPath.distance(plot: Instance, t: number): number
	local parked = plot:GetAttribute("TrainParkedAt") or (plot:GetAttribute("TrainPhase") or 0) * TrainPath.RADIUS
	local since = plot:GetAttribute("TrainRunSince")
	if not since then
		return parked
	end
	local dt = math.max(0, t - since)
	local T = Config.TrainStartupTime
	local v = Config.TrainSpeed
	if dt < T then
		return parked + 0.5 * v / T * dt * dt
	end
	return parked + v * (dt - T / 2)
end

function TrainPath.running(plot: Instance): boolean
	return plot:GetAttribute("TrainRunSince") ~= nil
end

local function onCircle(center: Vector3, theta: number, y: number): Vector3
	return center + Vector3.new(math.cos(theta) * TrainPath.RADIUS, y, math.sin(theta) * TrainPath.RADIUS)
end

-- Forward (direction of travel) at angle theta: counter-clockwise seen from above.
function TrainPath.tangent(theta: number): Vector3
	return Vector3.new(-math.sin(theta), 0, math.cos(theta))
end

-- Body CFrame of vehicle i (forward = -Z) when the engine has travelled s, plus the
-- angles of its front and rear pivots.
function TrainPath.place(center: Vector3, i: number, s: number): (CFrame, number, number)
	local v = TrainPath.VEHICLES[i]
	local R = TrainPath.RADIUS
	local wb = v.pivots[2] - v.pivots[1]
	local thF = (s + offsets[i]) / R
	local thR = thF - 2 * math.asin(wb / (2 * R))
	local y = TrainPath.RAIL_TOP
	local pf, pr = onCircle(center, thF, y), onCircle(center, thR, y)
	local back = (pr - pf) / wb
	local origin = pf - back * v.pivots[1]
	return CFrame.lookAt(origin, origin - back), thF, thR
end

return TrainPath
