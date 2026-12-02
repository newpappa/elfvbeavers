-- Draws and animates every plot's train on this client (the server only does hits).
-- Position comes from Shared.TrainPath + server time, so it matches the server exactly.
--
-- The Blender train (ReplicatedStorage.TrainAssets, from server TrainMesh) is animated the
-- way art/train/build_train.py previews it:
--   * every axle spins by distance / wheel radius,
--   * car trucks swivel to stay tangent to the rail,
--   * the coupling rods ride the crank pins (they never rotate), the main rods link the pins
--     to crossheads that slide straight in their guides, left and right cranks 90 deg apart,
--   * a puff of steam per chuff while the camera is close.
-- Without the assets it draws gray boxes.
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local TrainPath = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("TrainPath"))

local TrainRenderer = {}

local DRAW_DIST = 320 -- trains further than this from the camera stop updating
local DETAIL_DIST = 140 -- wheels, rods and steam only when this close
local WHEEL_R = { Driver = 0.75, Pilot = 0.375, Axle = 0.5 }
local CRANK = 0.40
local MAIN_ROD = 2.2
local AXLE_Y = 0.75 -- driver axle height
local MAIN_Z = 0.35 -- main driver position
local STACK = Vector3.new(0, 4.85, -2.15) -- smokestack top, engine space
local CHUFFS_PER_TURN = 4

type Mover = { part: BasePart, kind: string, rest: CFrame, r: number?, side: number?, truck: BasePart?, inTruck: CFrame? }
type VehicleState = { body: BasePart, movers: { Mover } }
type TrainState = { plot: Model, folder: Folder, vehicles: { VehicleState }, lastChuff: number, fancy: boolean }

local trains: { [Model]: TrainState } = {}
local root: Folder

local function assetsFolder(): Folder?
	return ReplicatedStorage:FindFirstChild("TrainAssets") :: Folder?
end

local function grayBox(name: string): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Size = name == "Engine" and Vector3.new(3.5, 4, 6) or Vector3.new(3.5, 3, 5)
	p.Color = name == "Engine" and Color3.fromRGB(90, 90, 90) or Color3.fromRGB(130, 130, 130)
	p.Material = Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.PivotOffset = CFrame.new(0, -p.Size.Y / 2, 0)
	return p
end

-- Clones one vehicle and works out what moves. Rest pivots are kept in body space.
local function makeVehicle(name: string, parent: Instance): VehicleState
	local folder = assetsFolder()
	local template = folder and folder:FindFirstChild(name) :: BasePart?
	local body = if template then template:Clone() else grayBox(name)
	body.Parent = parent
	local state: VehicleState = { body = body, movers = {} }
	local bodyPivot = body:GetPivot()
	local function rest(p: BasePart): CFrame
		return bodyPivot:ToObjectSpace(p:GetPivot())
	end
	for _, p in body:GetDescendants() do
		if not p:IsA("BasePart") then
			continue
		end
		local n = p.Name
		local m: Mover = { part = p, kind = "", rest = rest(p) }
		if string.find(n, "_Driver") then
			m.kind, m.r = "axle", WHEEL_R.Driver
		elseif string.find(n, "_Pilot") then
			m.kind, m.r = "axle", WHEEL_R.Pilot
		elseif string.find(n, "_Axle") then
			m.kind, m.r = "axle", WHEEL_R.Axle
			local truck = p.Parent :: BasePart
			m.truck = truck
			m.inTruck = rest(truck):Inverse() * m.rest
		elseif string.find(n, "_Truck%d$") then
			m.kind = "truck"
		elseif string.find(n, "CouplingRod") then
			m.kind = "coupling"
		elseif string.find(n, "MainRod") then
			m.kind = "main"
		elseif string.find(n, "Crosshead") then
			m.kind = "xhead"
		end
		-- Blender "_L" parts sit on Roblox +X and carry the leading crank
		m.side = if string.find(n, "_L$") then 0 elseif string.find(n, "_R$") then math.pi / 2 else nil
		if m.kind == "" then
			m.kind = "fixed" -- rides rigidly with the body
		end
		table.insert(state.movers, m)
	end
	-- truck movers first so axles can ride on them
	table.sort(state.movers, function(a, b)
		return (a.kind == "truck" and 0 or 1) < (b.kind == "truck" and 0 or 1)
	end)
	return state
end

local function build(plot: Model)
	local old = trains[plot]
	if old then
		old.folder:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = plot.Name
	folder.Parent = root
	local state: TrainState = { plot = plot, folder = folder, vehicles = {}, lastChuff = 0, fancy = false }
	for _, v in TrainPath.VEHICLES do
		table.insert(state.vehicles, makeVehicle(v.name, folder))
	end
	local a = assetsFolder()
	state.fancy = a ~= nil and a:FindFirstChild("Engine") ~= nil
	trains[plot] = state
end

local function puff(at: Vector3, outward: Vector3)
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.one * 0.9
	p.Color = Color3.fromRGB(245, 242, 236)
	p.Material = Enum.Material.SmoothPlastic
	p.Transparency = 0.1
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.CFrame = CFrame.new(at)
	p.Parent = root:FindFirstChild("Steam") or root
	local info = TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(p, info, {
		Size = Vector3.one * (2.6 + math.random() * 0.8),
		CFrame = CFrame.new(at + Vector3.new(0, 2.8, 0) + outward * 0.8),
		Transparency = 1,
	}):Play()
	Debris:AddItem(p, 1.2)
end

local function crankPin(a: number): (number, number)
	return AXLE_Y + CRANK * math.sin(a), MAIN_Z + CRANK * math.cos(a)
end

local function update(state: TrainState, t: number, camPos: Vector3, parts: { BasePart }, cframes: { CFrame })
	local plot = state.plot
	local pad = plot:FindFirstChild("Pad") :: BasePart?
	if not pad then
		return
	end
	local center = Vector3.new(pad.Position.X, 0, pad.Position.Z)
	local dist = (camPos - center).Magnitude
	if dist > DRAW_DIST then
		return
	end
	local steam = state.fancy and dist < DETAIL_DIST
	local s = TrainPath.distance(plot, t)
	for i, v in state.vehicles do
		local bodyCF, thF, thR = TrainPath.place(center, i, s)
		table.insert(parts, v.body)
		table.insert(cframes, bodyCF * v.body.PivotOffset:Inverse())
		local truckCF: { [BasePart]: CFrame } = {}
		for _, m in v.movers do
			local pivot: CFrame
			if m.kind == "fixed" then
				pivot = bodyCF * m.rest
			elseif m.kind == "truck" then
				local th = if m.rest.Position.Z < 0 then thF else thR
				local at = (bodyCF * m.rest).Position
				pivot = CFrame.lookAt(at, at + TrainPath.tangent(th))
				truckCF[m.part] = pivot
			elseif m.kind == "axle" then
				local spin = CFrame.Angles(-s / (m.r :: number), 0, 0)
				local tcf = m.truck and truckCF[m.truck]
				if tcf then
					pivot = tcf * (m.inTruck :: CFrame) * spin
				else
					pivot = bodyCF * m.rest * spin
				end
			else
				local a = s / WHEEL_R.Driver + (m.side or 0)
				local py, pz = crankPin(a)
				local x = m.rest.Position.X
				if m.kind == "coupling" then
					pivot = bodyCF * CFrame.new(x, py, pz)
				else
					local dy = AXLE_Y - py
					local zx = pz - math.sqrt(MAIN_ROD * MAIN_ROD - dy * dy)
					if m.kind == "main" then
						pivot = bodyCF * CFrame.new(x, py, pz) * CFrame.Angles(math.atan2(dy, -(zx - pz)), 0, 0)
					else
						pivot = bodyCF * CFrame.new(x, AXLE_Y, zx)
					end
				end
			end
			table.insert(parts, m.part)
			table.insert(cframes, pivot * m.part.PivotOffset:Inverse())
		end
		if i == 1 and steam and TrainPath.running(plot) then
			local turns = s / (2 * math.pi * WHEEL_R.Driver)
			local chuff = math.floor(turns * CHUFFS_PER_TURN / 2) -- one puff every other chuff
			if chuff ~= state.lastChuff then
				state.lastChuff = chuff
				local outward = Vector3.new(bodyCF.X - center.X, 0, bodyCF.Z - center.Z)
				puff(bodyCF * STACK, if outward.Magnitude > 0 then outward.Unit else Vector3.zero)
			end
		end
	end
end

function TrainRenderer.start()
	root = Instance.new("Folder")
	root.Name = "ClientTrains"
	root.Parent = workspace
	local steamFolder = Instance.new("Folder")
	steamFolder.Name = "Steam"
	steamFolder.Parent = root

	local plotsFolder = workspace:WaitForChild("GrayBox"):WaitForChild("Plots")
	local function onPlot(plot: Instance)
		if plot:IsA("Model") then
			build(plot)
		end
	end
	for _, plot in plotsFolder:GetChildren() do
		onPlot(plot)
	end
	plotsFolder.ChildAdded:Connect(onPlot)
	plotsFolder.ChildRemoved:Connect(function(plot)
		local st = trains[plot :: Model]
		if st then
			st.folder:Destroy()
			trains[plot :: Model] = nil
		end
	end)

	-- the server loads the Blender train a moment after start: rebuild when it lands
	local function watch(folder: Instance)
		folder.ChildAdded:Connect(function()
			task.defer(function()
				for plot in trains do
					build(plot)
				end
			end)
		end)
		for plot in trains do
			build(plot)
		end
	end
	local f = assetsFolder()
	if f then
		watch(f)
	end
	ReplicatedStorage.ChildAdded:Connect(function(c)
		if c.Name == "TrainAssets" then
			watch(c)
		end
	end)

	RunService.RenderStepped:Connect(function()
		local cam = workspace.CurrentCamera
		if not cam then
			return
		end
		local t = workspace:GetServerTimeNow()
		local parts, cframes = {}, {}
		for _, state in trains do
			update(state, t, cam.CFrame.Position, parts, cframes)
		end
		if #parts > 0 then
			workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
		end
	end)
end

return TrainRenderer
