-- Snow (art/snow, uploaded by `asphalt sync`):
--   * Snow.start (from Scenery, at server start): our own snow look on the ground. Two
--     MaterialVariants in the place file (game scripts can't create them; see
--     art/snow/setup_materials.luau): "EvBSnow" overrides Enum.Material.Snow everywhere, and
--     "EvBSnowChecker" is the same snow with the old 8-stud checker pressed in, on the Baseplate.
--     The gray plot and shop pads turn to packed snow.
--   * Snow.enableDrifts (from Crowd, once plots and shops are set up): low snow drifts (the
--     Drift_Mound and Drift_Long meshes) heaped round the beaver lodge and the leaderboards, and
--     round every open tree ring and open shop cart. Ring drifts come and go with their plot as
--     slots open and close; shop drifts with their cart (Snow.setShop).
--
-- Drifts are 0.3-1.2 studs high, most of them under 0.6, with edges sunk into the ground, so
-- players and player beavers just walk over them. AI beavers are placed by script, so Beavers
-- lifts them by Snow.groundAt. None sit on the train track, on the side of a ring that faces the
-- middle (where elves walk in, beavers run in and the plot sign stands), in front of a cart or
-- a leaderboard, or by the lodge doors.
local MaterialService = game:GetService("MaterialService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local AssetLoad = require(script.Parent.AssetLoad)

local Snow = {}

local GROUND_COLOR = Color3.fromRGB(255, 255, 255) -- the colour map carries the tint
local PAD_COLOR = Color3.fromRGB(214, 226, 240) -- packed snow, a touch cooler so plots still read
local DRIFT_COLOR = Color3.fromRGB(246, 249, 252)
local SINK = 0.04 -- the meshes' rim sits this far (of their height) under z = 0

local protos: { [string]: MeshPart } = {}
local folder: Folder? = nil -- workspace.SnowDrifts, made by enableDrifts
local gray: Instance? = nil
local shopOn: { [string]: boolean } = {} -- carts open before the drifts went down
local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Include

local function ids(): { [string]: string }?
	local lib = ReplicatedStorage.Shared:FindFirstChild("AssetLibrary")
	local mod = lib and lib:FindFirstChild("snow")
	if not mod then
		return nil
	end
	local ok, t = pcall(require, mod)
	return ok and t or nil
end

-- Loads the two drift meshes (AssetLoad runs this alongside the tree and prop loads).
function Snow.load()
	local t = ids()
	local wanted = {}
	for _, name in { "Mound", "Long" } do
		local v = t and t[`Drift_{name}.fbx`]
		wanted[name] = v and tonumber(string.match(tostring(v), "%d+"))
	end
	local loaded, failed = AssetLoad.many(wanted)
	for name in wanted do
		local res = loaded[name]
		local found = res and res:FindFirstChildWhichIsA("MeshPart", true)
		if not found then
			warn(`[Snow] couldn't load Drift_{name}: {failed[name] or "no MeshPart"}`)
			continue
		end
		local mesh = found:Clone()
		res:Destroy()
		mesh.Anchored = true
		mesh.CanCollide = true
		mesh.CanTouch = false
		mesh.CanQuery = true -- Snow.groundAt
		mesh.CastShadow = false
		mesh.Material = Enum.Material.Snow
		mesh.Color = DRIFT_COLOR
		mesh.TextureID = ""
		protos[name] = mesh
	end
end

-- Snowy checkered ground; false when the MaterialVariants aren't in the place.
local function ground(): boolean
	local mv = MaterialService:FindFirstChild("EvBSnowChecker", true)
	local base = workspace:FindFirstChild("Baseplate") :: BasePart?
	if not (mv and mv:IsA("MaterialVariant") and base) then
		warn("[Snow] no EvBSnowChecker MaterialVariant in the place (run art/snow/setup_materials.luau)")
		return false
	end
	for _, c in base:GetChildren() do
		if c:IsA("Texture") then
			c:Destroy()
		end
	end
	base.Material = Enum.Material.Snow
	base.MaterialVariant = "EvBSnowChecker"
	base.Color = GROUND_COLOR
	return true
end

local function packed(pad: Instance?)
	if pad and pad:IsA("BasePart") then
		pad.Material = Enum.Material.Snow
		pad.MaterialVariant = ""
		pad.Color = PAD_COLOR
	end
end

-- Most drifts are a quarter of the old height, the rest half.
local function pickHeight(rng: Random): number
	if rng:NextNumber() < 0.65 then
		return rng:NextNumber(0.3, 0.6)
	end
	return rng:NextNumber(0.6, 1.2)
end

-- One drift: `along` is the direction its long axis (mesh X) runs.
local function drift(parent: Instance, kind: string, at: Vector3, along: Vector3, w: number, l: number, h: number)
	local proto = protos[kind]
	if not proto then
		return
	end
	local m = proto:Clone()
	m.Size = Vector3.new(w, h, l)
	local x = Vector3.new(along.X, 0, along.Z).Unit
	m.CFrame = CFrame.fromMatrix(Vector3.new(at.X, h * (0.5 - SINK), at.Z), x, Vector3.yAxis)
	m.Parent = parent
end

-- A ragged line of drifts along an arc round `center` (angles in radians, 0 = +X toward +Z):
-- long ridges lying along the arc, with round mounds between.
local function arc(parent: Instance, rng: Random, center: Vector3, radius: number, a0: number, a1: number, step: number)
	local a = a0 + step * rng:NextNumber(0, 0.4)
	while a <= a1 do
		local out = Vector3.new(math.cos(a), 0, math.sin(a))
		local tangent = Vector3.new(-out.Z, 0, out.X)
		local h = pickHeight(rng)
		if rng:NextNumber() < 0.55 then
			local l = rng:NextNumber(8, 12)
			drift(parent, "Long", center + out * (radius + rng:NextNumber(0, 1.5)), tangent, l, rng:NextNumber(3.5, 5.5), h)
		else
			local s = rng:NextNumber(4.5, 7)
			drift(parent, "Mound", center + out * (radius + s * 0.15 + rng:NextNumber(0, 1.2)), tangent, s, s * rng:NextNumber(0.8, 1.1), h)
		end
		a += step * rng:NextNumber(0.8, 1.25)
	end
end

local function angleOf(v: Vector3): number
	return math.atan2(v.Z, v.X)
end

-- Outside a ring's track, leaving the side that faces the middle open.
local function ringDrifts(plot: Instance)
	local pad = plot:FindFirstChild("Pad")
	if not (folder and pad and pad:IsA("BasePart")) or folder:FindFirstChild(plot.Name) then
		return
	end
	local holder = Instance.new("Folder")
	holder.Name = plot.Name
	local rng = Random.new(1000 + (plot:GetAttribute("PlotIndex") or 0))
	local c = Vector3.new(pad.Position.X, 0, pad.Position.Z)
	local inward = angleOf(-c)
	local gap = math.rad(50)
	arc(holder, rng, c, Config.TrainRadius + 4.5, inward + gap, inward + 2 * math.pi - gap, math.rad(38))
	holder.Parent = folder
end

-- Behind and beside a cart (its front, with the prompt, faces LookVector).
local function shopDrifts(parent: Instance, shop: BasePart, rng: Random)
	local cf = shop.CFrame
	local look = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z).Unit
	local right = Vector3.new(cf.RightVector.X, 0, cf.RightVector.Z).Unit
	local c = Vector3.new(shop.Position.X, 0, shop.Position.Z)
	local back = c - look * (shop.Size.Z / 2 + 3.5)
	drift(parent, "Long", back - right * 3.5, right, rng:NextNumber(8, 10), 4.5, pickHeight(rng))
	drift(parent, "Long", back + right * 4 - look * 1.2, right, rng:NextNumber(7, 9), 4, pickHeight(rng))
	for _, s in { -1, 1 } do
		local side = c + right * s * (shop.Size.X / 2 + 3.5) - look * 1
		drift(parent, "Mound", side, look, rng:NextNumber(4.5, 6), rng:NextNumber(4.5, 6), pickHeight(rng))
	end
end

-- Banked against the back of a leaderboard and heaped at its posts (text is on -RightVector).
local function boardDrifts(parent: Instance, board: BasePart, rng: Random)
	local cf = board.CFrame
	local back = Vector3.new(cf.RightVector.X, 0, cf.RightVector.Z).Unit
	local along = Vector3.new(cf.LookVector.X, 0, cf.LookVector.Z).Unit
	local c = Vector3.new(board.Position.X, 0, board.Position.Z)
	local half = board.Size.Z / 2
	for _, t in { -half / 2, half / 2 } do
		drift(parent, "Long", c + back * 3 + along * (t + rng:NextNumber(-1, 1)), along, rng:NextNumber(11, 14), 5, pickHeight(rng))
	end
	for _, s in { -1, 1 } do
		drift(parent, "Mound", c + along * s * (half - 0.5) + back * 0.8, along, 5, 5, rng:NextNumber(0.7, 1.1))
	end
end

-- Round the lodge, leaving both doors (±X) clear.
local function burrowDrifts(parent: Instance, dome: BasePart, rng: Random)
	local c = Vector3.new(dome.Position.X, 0, dome.Position.Z)
	local radius = dome.Size.X / 2 + 2.5
	local gap = math.rad(45)
	arc(parent, rng, c, radius, gap, math.pi - gap, math.rad(30)) -- +Z side
	arc(parent, rng, c, radius, math.pi + gap, 2 * math.pi - gap, math.rad(30)) -- -Z side
end

-- How high the snow is at a spot (0 on open ground): where AI beavers put their feet.
function Snow.groundAt(pos: Vector3): number
	if not folder then
		return 0
	end
	local hit = workspace:Raycast(Vector3.new(pos.X, 4, pos.Z), Vector3.new(0, -5, 0), rayParams)
	return hit and math.max(0, hit.Position.Y) or 0
end

-- Drifts round a shop cart, while it is open.
local function buildShop(name: string)
	local market = gray and gray:FindFirstChild("Market")
	local shop = market and market:FindFirstChild(name)
	if not (folder and shop and shop:IsA("BasePart")) or folder:FindFirstChild(name) then
		return
	end
	local holder = Instance.new("Folder")
	holder.Name = name
	shopDrifts(holder, shop, Random.new(#name * 97))
	holder.Parent = folder
end

-- Shops calls this as a cart opens or closes; its drifts go with it.
function Snow.setShop(name: string, open: boolean)
	shopOn[name] = open
	if not folder then
		return
	end
	if open then
		buildShop(name)
	else
		local held = folder:FindFirstChild(name)
		if held then
			held:Destroy()
		end
	end
end

-- Heaps the drifts: always round the lodge and leaderboards, and round whatever rings and
-- carts are open. Ring drifts follow their plot: built when it opens, gone when it closes.
function Snow.enableDrifts(grayBox: Instance)
	if folder or not next(protos) then
		return
	end
	gray = grayBox
	local f = Instance.new("Folder")
	f.Name = "SnowDrifts"
	folder = f
	rayParams.FilterDescendantsInstances = { f }
	local rng = Random.new(1225)

	local fixed = Instance.new("Folder")
	fixed.Name = "Scenery"
	local boards = grayBox:FindFirstChild("Leaderboards")
	for _, board in boards and boards:GetChildren() or {} do
		if board:IsA("BasePart") then
			boardDrifts(fixed, board, rng)
		end
	end
	local burrow = grayBox:FindFirstChild("BeaverBurrow")
	local dome = burrow and burrow:FindFirstChild("Burrow")
	if dome and dome:IsA("BasePart") then
		burrowDrifts(fixed, dome, rng)
	end
	fixed.Parent = f
	f.Parent = workspace

	for name, open in shopOn do
		if open then
			buildShop(name)
		end
	end

	local plots = grayBox:WaitForChild("Plots")
	for _, plot in plots:GetChildren() do
		ringDrifts(plot)
	end
	plots.ChildAdded:Connect(ringDrifts)
	plots.ChildRemoved:Connect(function(plot)
		local held = f:FindFirstChild(plot.Name)
		if held then
			held:Destroy()
		end
	end)
end

-- Ground and pads. True when the snowy ground is down (Scenery lays the plain checker otherwise).
function Snow.start(gray: Instance): boolean
	local snowy = ground()
	if snowy then
		for _, plot in gray:WaitForChild("Plots"):GetChildren() do
			packed(plot:FindFirstChild("Pad"))
		end
		local market = gray:WaitForChild("Market")
		packed(market:FindFirstChild("DecorationsPad"))
		packed(market:FindFirstChild("WeaponsPad"))
	end
	return snowy
end

return Snow
