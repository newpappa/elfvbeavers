-- Trees, plots, the plant / pick up / decorate prompts, eaten trees and round rewards.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local Carry = require(script.Parent.Carry)
local Coins = require(script.Parent.Coins)
local Remotes = require(script.Parent.Remotes)
local Events = require(script.Parent.Events)
local Fx = require(script.Parent.Fx)
local TreeMesh = require(script.Parent.TreeMesh)
local PropMesh = require(script.Parent.PropMesh)

local Plots = {}

local template = ServerStorage:WaitForChild("TreeTemplate") :: Model
local plotsFolder = workspace:WaitForChild("GrayBox"):WaitForChild("Plots")

-- Every slot, in the order they open (PlotIndex 1..10). Slots that aren't open
-- yet wait in ServerStorage, so nobody sees them and nothing iterates them.
local slots: { Model } = plotsFolder:GetChildren() :: { Model }
table.sort(slots, function(a, b)
	return (a:GetAttribute("PlotIndex") or 0) < (b:GetAttribute("PlotIndex") or 0)
end)
local inactiveFolder = ServerStorage:FindFirstChild("InactivePlots") or Instance.new("Folder")
inactiveFolder.Name = "InactivePlots"
inactiveFolder.Parent = ServerStorage

local playerTree: { [Player]: Model } = {}
local heldLog: { [Player]: Model } = {} -- a chopped tree on its way to the King Beaver, kept across respawns
local ownedPlot: { [Player]: Model } = {}

-- Cone tiers of the gray box template tree, in its pivot space: base height, radius, height.
-- Used only when the Blender tree meshes aren't loaded (see TreeMesh / Shared.TreeShapes).
local TIERS = { { 4, 7, 10 }, { 10, 5.5, 9 }, { 16, 4, 9 } }
local TREE_HOLD_OFFSET = Vector3.new(0, -1, -0.6) -- trunk in the hand, tree upright
local TRUNK_RADIUS = 1.5
local TREE_HEIGHT = 25

local BULB_COLORS = {
	Color3.fromRGB(230, 40, 40),
	Color3.fromRGB(40, 120, 230),
	Color3.fromRGB(250, 200, 30),
	Color3.fromRGB(60, 200, 80),
	Color3.fromRGB(200, 70, 220),
	Color3.fromRGB(255, 140, 30),
}

-- Where the tree's pivot (trunk base) sits relative to the trunk, at scale 1.
-- A model without a PrimaryPart keeps a stale pivot once physics moves it,
-- so we rebuild the pivot from the trunk before scaling or moving.
local TRUNK_TO_PIVOT = (template:FindFirstChild("Trunk") :: BasePart).CFrame:Inverse() * template:GetPivot()

local function fixPivot(tree: Model)
	local trunk = tree:FindFirstChild("Trunk") :: BasePart
	local s = tree:GetScale()
	tree.WorldPivot = trunk.CFrame * CFrame.new(TRUNK_TO_PIVOT.Position * s) * TRUNK_TO_PIVOT.Rotation
end

local function pad(plot: Model): BasePart
	return plot:FindFirstChild("Pad") :: BasePart
end

local function center(plot: Model): Vector3
	local p = pad(plot).Position
	return Vector3.new(p.X, 0, p.Z)
end

local function label(plot: Model): TextLabel
	return pad(plot):FindFirstChild("Label"):FindFirstChild("TextLabel") :: TextLabel
end

-- Planted size of a tree (1 = the 25 stud template).
local function tierScale(tree: Model): number
	return tree:GetAttribute("Scale") or Config.TreeStartScale
end

local function healthFor(scale: number): number
	return math.floor(Config.TreeBaseHealth * (scale / Config.TreeStartScale) ^ Config.TreeHealthExponent + 0.5)
end

function Plots.feet(scale: number): number
	return math.floor(TREE_HEIGHT * scale * Config.FeetPerStud + 0.5)
end

-- The tree's displayed height. It climbs forever (Config.TreeGrowFeet a round);
-- the model's size follows it only up to the cap (see scaleForFeet).
function Plots.treeFeet(tree: Model): number
	return tree:GetAttribute("Feet") or Plots.feet(tree:GetAttribute("Scale") or Config.TreeStartScale)
end

-- Model scale for a displayed height: 1:1 up to the soft cap, then halving the
-- remaining gap to TreeMaxFeet every TreeHalvingFeet. Never reaches the max.
function Plots.scaleForFeet(feet: number): number
	local model = feet
	if feet > Config.TreeSoftCapFeet then
		local gap = Config.TreeMaxFeet - Config.TreeSoftCapFeet
		model = Config.TreeMaxFeet - gap * 0.5 ^ ((feet - Config.TreeSoftCapFeet) / Config.TreeHalvingFeet)
	end
	return model / (TREE_HEIGHT * Config.FeetPerStud)
end

-- Open plots only.
function Plots.all(): { Model }
	return plotsFolder:GetChildren() :: { Model }
end

-- Every slot, open or not, in opening order.
function Plots.slots(): { Model }
	return slots
end

function Plots.isActive(plot: Model): boolean
	return plot.Parent == plotsFolder
end

function Plots.center(plot: Model): Vector3
	return center(plot)
end

function Plots.treeOn(plot: Model): Model?
	return plot:FindFirstChild("Tree") :: Model?
end

function Plots.trunkRadius(tree: Model): number
	if tree:FindFirstChild("Visual") then
		local stage = TreeMesh.stageFor(tierScale(tree))
		return stage.trunk * 1.15 * TreeMesh.factor(stage) * tree:GetScale() -- a little flare at the base
	end
	return TRUNK_RADIUS * tree:GetScale()
end

-- First open, unclaimed plot (for NPC elves; players get one reserved for them).
function Plots.openPlot(): Model?
	for _, plot in slots do
		if Plots.isActive(plot) and plot:GetAttribute("Owner") == "" and not plot:GetAttribute("ReservedFor") then
			return plot
		end
	end
	return nil
end

function Plots.bulbCount(tree: Model): number
	local d = tree:FindFirstChild("Decorations")
	return d and #d:GetChildren() or 0
end

-- Gray box decorations. Each one carries its id and its end-of-round bonus.
function Plots.makeDecoration(id: string, color: Color3?): Instance
	local def = Events.find(Config.Decorations, id) or Config.Decorations[1]
	local function part(parent: Instance?, name: string, size: Vector3, cf: CFrame, c: Color3, shape: Enum.PartType?): BasePart
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size
		p.CFrame = cf
		p.Color = c
		p.Material = Enum.Material.Neon
		p.CanCollide = false
		p.Anchored = true
		if shape then
			p.Shape = shape
		end
		p.Parent = parent
		return p
	end

	local item: Instance
	local mesh = PropMesh.get(def.id)
	if mesh then
		-- Blender decoration (art/props). Bulbs keep their random colour on the glass.
		if def.id == "Bulb" then
			mesh.Color = color or BULB_COLORS[math.random(1, #BULB_COLORS)]
			mesh.Material = Enum.Material.SmoothPlastic
			mesh.Reflectance = 0.12
		elseif def.id == "Star" then
			local light = Instance.new("PointLight")
			light.Color = Color3.fromRGB(255, 215, 120)
			light.Range = 10
			light.Brightness = 1.5
			light.Parent = mesh
		elseif def.id == "Garland" then
			PropMesh.scale(mesh, 1.3) -- carried as a coil; addDecoration sizes it to the tree
		end
		item = mesh
	elseif def.id == "Garland" then
		item = part(nil, "Garland", Vector3.new(0.4, 2.6, 2.6), CFrame.new(), Color3.fromRGB(210, 215, 225), Enum.PartType.Cylinder)
	elseif def.id == "CandyCane" then
		local m = Instance.new("Model")
		local red = Color3.fromRGB(220, 30, 40)
		local white = Color3.fromRGB(245, 245, 245)
		local shaft = part(m, "Shaft", Vector3.new(0.7, 4.5, 0.7), CFrame.new(0, 0, 0), red)
		part(m, "Stripe1", Vector3.new(0.75, 0.5, 0.75), CFrame.new(0, -1, 0), white)
		part(m, "Stripe2", Vector3.new(0.75, 0.5, 0.75), CFrame.new(0, 0.6, 0), white)
		part(m, "Hook", Vector3.new(0.7, 0.7, 1.6), CFrame.new(0, 2.4, 0.5), red)
		part(m, "HookTip", Vector3.new(0.7, 1.1, 0.7), CFrame.new(0, 1.9, 1.1), white)
		m.PrimaryPart = shaft
		item = m
	elseif def.id == "Star" then
		local m = Instance.new("Model")
		local gold = Color3.fromRGB(255, 210, 40)
		local a = part(m, "PointsA", Vector3.new(3, 3, 0.6), CFrame.new(), gold)
		part(m, "PointsB", Vector3.new(3, 3, 0.6), CFrame.Angles(0, 0, math.rad(45)), gold)
		m.PrimaryPart = a
		item = m
	else
		item = part(nil, "Bulb", Vector3.new(2.5, 2.5, 2.5), CFrame.new(), color or BULB_COLORS[math.random(1, #BULB_COLORS)], Enum.PartType.Ball)
	end
	item.Name = def.id
	item:SetAttribute("DecorationId", def.id)
	item:SetAttribute("RoundBonus", def.roundBonus)
	return item
end

-- Coins a tree's decorations add at the end of each round it survives.
function Plots.decorationBonus(tree: Model): number
	local total = 0
	local d = tree:FindFirstChild("Decorations")
	if d then
		for _, item in d:GetChildren() do
			total += item:GetAttribute("RoundBonus") or 0
		end
	end
	return total
end

local function healthBar(tree: Model): BillboardGui?
	return tree:FindFirstChild("HealthBar", true) :: BillboardGui?
end

local function updateHealthBar(tree: Model)
	local bar = healthBar(tree)
	if not bar then
		return
	end
	local fill = bar:FindFirstChild("Fill", true) :: Frame
	local hp = tree:GetAttribute("Health") or 0
	local max = tree:GetAttribute("MaxHealth") or 1
	fill.Size = UDim2.fromScale(math.clamp(hp / max, 0, 1), 1)
end

local function newTree(): Model
	local tree = template:Clone()
	tree.Name = "Tree"
	tree:SetAttribute("Scale", Config.TreeStartScale)
	tree:SetAttribute("Feet", Plots.feet(Config.TreeStartScale))
	tree:SetAttribute("Growths", 0) -- rounds survived (wave size scales with this)
	tree:SetAttribute("MaxHealth", healthFor(Config.TreeStartScale))
	tree:SetAttribute("Health", healthFor(Config.TreeStartScale))
	local decorations = Instance.new("Folder")
	decorations.Name = "Decorations"
	decorations.Parent = tree

	local bb = Instance.new("BillboardGui")
	bb.Name = "HealthBar"
	bb.Size = UDim2.fromScale(8, 0.9)
	bb.LightInfluence = 0
	bb.Enabled = false
	local back = Instance.new("Frame")
	back.Size = UDim2.fromScale(1, 1)
	back.BackgroundColor3 = Color3.fromRGB(40, 40, 40)
	back.Parent = bb
	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(90, 200, 90)
	fill.BorderSizePixel = 0
	fill.Parent = back
	bb.Parent = tree:FindFirstChild("Trunk")

	fixPivot(tree)
	TreeMesh.apply(tree, Config.TreeStartScale)

	tree:GetAttributeChangedSignal("Health"):Connect(function()
		updateHealthBar(tree)
	end)
	tree:GetAttributeChangedSignal("MaxHealth"):Connect(function()
		updateHealthBar(tree)
	end)
	return tree
end

local function setTreePhysics(tree: Model, planted: boolean)
	for _, d in tree:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = planted
			-- Never solid: the tree appears right where the planting player is
			-- standing, and a solid tree shoved them down into the baseplate.
			d.CanCollide = false
			d.CanQuery = planted
			d.CanTouch = planted
			d.Massless = not planted
		end
	end
end

local function setOpen(plot: Model)
	plot:SetAttribute("Owner", "")
	plot:SetAttribute("HasTree", false)
	plot:SetAttribute("Npc", nil)
	plot:SetAttribute("LabelName", nil)
	plot:SetAttribute("Tutorial", nil)
	label(plot).Text = `Plot {plot:GetAttribute("PlotIndex")} · OPEN`
end

-- Slots --------------------------------------------------------------------

-- Opens slots in order until there is one per player (NPC elves count), never
-- fewer than StartSlots. Extra empty slots close again from the top down, so
-- the open plots stay clustered around the Decorations shop.
function Plots.refreshSlots()
	local want = math.clamp(#Players:GetPlayers() + Config.NpcElves, Config.StartSlots, #slots)
	local active = 0
	for i, plot in slots do
		if i <= want and not Plots.isActive(plot) then
			setOpen(plot)
			plot.Parent = plotsFolder
		end
		if Plots.isActive(plot) then
			active += 1
		end
	end
	for i = #slots, Config.StartSlots + 1, -1 do
		local plot = slots[i]
		if active <= want then
			break
		end
		if Plots.isActive(plot) and plot:GetAttribute("Owner") == "" and not plot:GetAttribute("ReservedFor") then
			plot.Parent = inactiveFolder
			active -= 1
		end
	end
end

function Plots.reservedFor(player: Player): Model?
	for _, plot in Plots.all() do
		if plot:GetAttribute("ReservedFor") == player.Name then
			if plot:GetAttribute("Owner") == "" then
				return plot
			end
			plot:SetAttribute("ReservedFor", nil) -- someone planted there after all
		end
	end
	return nil
end

-- Holds a plot for a player who doesn't have one, so they spawn next to it
-- and nobody else plants there first.
function Plots.reserve(player: Player): Model?
	if ownedPlot[player] then
		return ownedPlot[player]
	end
	local held = Plots.reservedFor(player)
	if held then
		return held
	end
	for attempt = 1, 2 do
		local plot = Plots.openPlot()
		if plot then
			plot:SetAttribute("ReservedFor", player.Name)
			return plot
		end
		Plots.refreshSlots()
	end
	return nil
end

-- Gives up a player's reserved plot (they went beaver, or left).
function Plots.release(player: Player)
	for _, plot in slots do
		if plot:GetAttribute("ReservedFor") == player.Name then
			plot:SetAttribute("ReservedFor", nil)
		end
	end
	Plots.refreshSlots()
end

-- Elves spawn at their own plot (or the one held for them), beside the trunk.
function Plots.spawnCFrame(player: Player): CFrame?
	local plot = Plots.reserve(player)
	if not plot then
		return nil
	end
	-- inside the ring, beside the burrow (map center), on the side of your plot
	-- and facing it, so you run straight out to your tree
	local c = center(plot)
	local out = Vector3.new(c.X, 0, c.Z)
	out = if out.Magnitude > 0.1 then out.Unit else Vector3.new(0, 0, -1)
	local at = out * Config.SpawnRadius + Vector3.new(0, 3.5, 0)
	return CFrame.lookAt(at, c + Vector3.new(0, 3.5, 0))
end

local function holdTree(player: Player, tree: Model, kind: string?)
	local s = tierScale(tree)
	fixPivot(tree)
	local carry = math.min(s, Config.CarryScale)
	tree:ScaleTo(carry)
	local bar = healthBar(tree)
	if bar then
		bar.Enabled = false
	end
	Carry.hold(player, tree, kind or "Tree", TREE_HOLD_OFFSET * carry / 0.35)
end

local function placeTree(tree: Model, plot: Model, ownerName: string, labelText: string)
	fixPivot(tree)
	tree:ScaleTo(tierScale(tree))
	setTreePhysics(tree, true)
	fixPivot(tree)
	tree:PivotTo(CFrame.new(center(plot)))
	tree.Parent = plot
	local bar = healthBar(tree)
	if bar then
		bar.Enabled = true
		bar.StudsOffset = Vector3.new(0, (TREE_HEIGHT - 2) * tree:GetScale(), 0)
	end
	updateHealthBar(tree)
	plot:SetAttribute("Owner", ownerName)
	plot:SetAttribute("HasTree", true)
	local planter = Players:FindFirstChild(ownerName)
	if planter then
		planter:SetAttribute("Recovering", nil) -- (the client music: back in the ground)
	end
	plot:SetAttribute("LabelName", labelText)
	label(plot).Text = `{labelText} · {Plots.treeFeet(tree)} ft`
end

-- Give the player a tree in hand (their existing one, or a new one).
function Plots.giveTree(player: Player)
	if Carry.kind(player) ~= "" or ownedPlot[player] or player:GetAttribute("Role") == "Beaver" or player:GetAttribute("AwaitingChoice") or player:GetAttribute("Chasing") or player:GetAttribute("Chopping") then
		return
	end
	local log = heldLog[player]
	if log then
		heldLog[player] = nil
		holdTree(player, log, "Log")
		return
	end
	local tree = playerTree[player]
	if not tree then
		tree = newTree()
		playerTree[player] = tree
	end
	holdTree(player, tree)
end

-- No planting, picking up or decorating mid-air: a train can fling you while
-- the prompt is still up, and pressing E then used to plant the tree.
local function busy(player: Player): boolean
	local character = player.Character
	return character == nil or character:GetAttribute("Ragdolled") == true
end

local function plant(player: Player, plot: Model)
	if busy(player) then
		return
	end
	if Carry.kind(player) ~= "Tree" or plot:GetAttribute("Owner") ~= "" or ownedPlot[player] then
		return
	end
	local heldFor = plot:GetAttribute("ReservedFor")
	if heldFor and heldFor ~= player.Name then
		return
	end
	-- planting here frees any other plot that was being held for this player
	for _, other in slots do
		if other:GetAttribute("ReservedFor") == player.Name then
			other:SetAttribute("ReservedFor", nil)
		end
	end
	local tree = Carry.release(player) :: Model
	placeTree(tree, plot, player.Name, `{player.Name}'s tree`)
	if Plots.bulbCount(tree) > 0 then
		Plots.rehang(tree) -- a rescued tree: put its decorations back at planted size
	end
	ownedPlot[player] = plot
	-- New players' trees are left alone by regular beavers until the tutorial's own beaver shows up.
	if (player:GetAttribute("TutorialStep") or 0) > 0 then
		plot:SetAttribute("Tutorial", true)
	end
	Events.fire(player, "Planted", plot)
	Events.fire(player, "TreeGrew", Plots.treeFeet(tree))
end

local function hasStar(tree: Model): boolean
	local d = tree:FindFirstChild("Decorations")
	return d ~= nil and d:FindFirstChild("Star") ~= nil
end

-- Put a decoration on a planted tree: the first star goes on top, everything
-- else somewhere on the cone surface.
local function addDecoration(tree: Model, item: Instance)
	local s = tree:GetScale()
	local pivot = tree:GetPivot()
	local cf
	if item.Name == "Star" and not hasStar(tree) then
		cf = pivot * CFrame.new(0, TREE_HEIGHT * s + 1.2, 0)
	elseif item.Name == "Garland" and item:IsA("BasePart") then
		-- wrap a branch skirt: ring centred on the trunk, sized to the skirt at that height
		local y, r
		if tree:FindFirstChild("Visual") then
			local stage = TreeMesh.stageFor(tierScale(tree))
			local f = TreeMesh.factor(stage)
			local tiers = stage.tiers
			local tier = tiers[math.random(1, math.max(1, #tiers - 2))]
			local t = 0.3
			y = (tier[1] + t * 0.74 * tier[3]) * f * s
			r = tier[2] * 0.93 * f * s -- out at the branch tips so the tinsel isn't buried in needles
		else
			local tier = TIERS[math.random(1, #TIERS)]
			y = (tier[1] + 0.35 * tier[3]) * s
			r = (tier[2] * 0.65 + 0.3) * s
		end
		if item:IsA("MeshPart") then
			PropMesh.scale(item, r / (item.Size.X / 2.21)) -- the Blender ring is 2.21 across per unit of radius
		else
			item.Size = Vector3.new(0.4, r * 2, r * 2)
		end
		cf = pivot * CFrame.new(0, y, 0) * CFrame.Angles(0, math.random() * math.pi * 2, 0)
		if not item:IsA("MeshPart") then
			cf *= CFrame.Angles(0, 0, math.pi / 2)
		end
	else
		local a = math.random() * math.pi * 2
		local localPos
		if tree:FindFirstChild("Visual") then
			-- on one of the mesh's branch skirts: their outer slope runs from the full radius
			-- at the base to ~40% at three quarters up (art/tree/build_tree.py tier())
			local stage = TreeMesh.stageFor(tierScale(tree))
			local f = TreeMesh.factor(stage)
			local tiers = stage.tiers
			local tier = tiers[math.random(1, math.max(1, #tiers - 1))]
			local t = 0.1 + math.random() * 0.5
			local r = tier[2] * (1 - 0.8 * t) + 0.15 * stage.H / 6
			localPos = Vector3.new(math.cos(a) * r, tier[1] + t * 0.74 * tier[3], math.sin(a) * r) * f * s
		else
			local tier = TIERS[math.random(1, #TIERS)]
			local t = 0.15 + math.random() * 0.6
			local r = tier[2] * (1 - t) + 0.8
			localPos = Vector3.new(math.cos(a) * r, tier[1] + t * tier[3], math.sin(a) * r) * s
		end
		-- face outward from the trunk, slightly tilted, so canes and stars read well
		local at = pivot * localPos
		local out = pivot.Rotation * Vector3.new(math.cos(a), 0, math.sin(a))
		cf = CFrame.lookAt(at, at + out) * CFrame.Angles(0, 0, math.rad(math.random(-20, 20)))
	end
	for _, d in item:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.Massless = false
		end
	end
	if item:IsA("BasePart") then
		item.Anchored = true
		item.CanCollide = false
		item.Massless = false
	end
	(item :: any):PivotTo(cf)
	item.Parent = tree:FindFirstChild("Decorations") or tree
end

local function decorate(player: Player, plot: Model)
	if busy(player) then
		return
	end
	local tree = Plots.treeOn(plot)
	if Carry.kind(player) ~= "Decoration" or plot:GetAttribute("Owner") ~= player.Name or not tree then
		return
	end
	-- Hang a fresh copy and throw away the held one. The held item was part of
	-- the player's physics (client owned), so moving it from the server left it
	-- stuck at the player's hand on their screen.
	local held = Carry.release(player) :: Instance
	local id = held:GetAttribute("DecorationId") or "Bulb"
	local color = held:IsA("BasePart") and held.Color or nil
	held:Destroy()
	addDecoration(tree, Plots.makeDecoration(id, color))
	-- (no coins up front: decorations pay at round end, if the tree is still standing)
	Events.fire(player, "Decorated", id)
end

-- NPC elves -------------------------------------------------------------

function Plots.npcPlant(name: string, plot: Model): boolean
	local heldFor = plot:GetAttribute("ReservedFor")
	if plot:GetAttribute("Owner") ~= "" or (heldFor and heldFor ~= name) or plot:GetAttribute("Stolen") or not Plots.isActive(plot) then
		return false
	end
	plot:SetAttribute("ReservedFor", nil)
	placeTree(newTree(), plot, name, `{name}'s tree`)
	plot:SetAttribute("Npc", true)
	return true
end

function Plots.npcDecorate(plot: Model)
	local tree = Plots.treeOn(plot)
	if tree then
		-- mostly bulbs, sometimes something fancier
		local r = math.random()
		addDecoration(tree, Plots.makeDecoration(r < 0.6 and "Bulb" or r < 0.82 and "CandyCane" or r < 0.93 and "Garland" or "Star"))
	end
end

-- Eaten trees -----------------------------------------------------------

-- Tips a tree over toward a point, pivoting on its base. Yields about 0.8 s.
function Plots.fallTree(tree: Model, toward: Vector3)
	local base = tree:GetPivot()
	local dir = Vector3.new(toward.X - base.X, 0, toward.Z - base.Z)
	if dir.Magnitude < 0.1 then
		dir = Vector3.new(0, 0, 1)
	end
	local axis = Vector3.yAxis:Cross(dir.Unit)
	local duration = Config.TreeFallTime
	-- Clients nearby do the slow-mo look and the camera shake on impact.
	Remotes.TreeFall:FireAllClients(base.Position, duration)
	local t0 = os.clock()
	while tree.Parent do
		local t = math.min((os.clock() - t0) / duration, 1)
		-- creeps over at first, then slams down
		tree:PivotTo(CFrame.new(base.Position) * CFrame.fromAxisAngle(axis, t * t * t * math.pi / 2) * base.Rotation)
		if t >= 1 then
			break
		end
		RunService.Heartbeat:Wait()
	end
	if tree.Parent then
		Fx.poof(base.Position + dir.Unit * 8 * tree:GetScale() + Vector3.new(0, 1, 0), Color3.fromRGB(230, 230, 230))
	end
end

-- After a tree grows, ScaleTo has blown its decorations up with it and they sit on the old
-- stage's branches. Hang fresh copies at their normal size on the new shape instead.
local function rehang(tree: Model)
	local folder = tree:FindFirstChild("Decorations")
	if not folder then
		return
	end
	local old = folder:GetChildren()
	-- the top star first so it claims the tip again
	table.sort(old, function(a, b)
		return (a.Name == "Star" and 0 or 1) < (b.Name == "Star" and 0 or 1)
	end)
	for _, item in old do
		local id = item:GetAttribute("DecorationId") or item.Name
		local color = if item:IsA("BasePart") and id == "Bulb" then item.Color else nil
		item:Destroy()
		addDecoration(tree, Plots.makeDecoration(id, color))
	end
end
Plots.rehang = rehang

-- Tree theft (core loop #6) -----------------------------------------------

-- Trees a beaver has felled and not yet got home: who they belong to and where they stood.
type Stolen = { plot: Model, owner: string, label: string, npc: boolean, player: Player? }
local stolen: { [Model]: Stolen } = {}

-- Decorations kept between trees (core loop #10), by id. Mirrored to the player as
-- attributes Inv_<id> plus InvTotal so the HUD can show the "Decorate all" button.
local inventory: { [Player]: { [string]: number } } = {}

local function syncInventory(player: Player)
	local inv = inventory[player] or {}
	local total = 0
	for _, def in Config.Decorations do
		local n = inv[def.id] or 0
		total += n
		player:SetAttribute("Inv_" .. def.id, n)
	end
	player:SetAttribute("InvTotal", total)
end

function Plots.addToInventory(player: Player, id: string, n: number?)
	local inv = inventory[player] or {}
	inventory[player] = inv
	inv[id] = (inv[id] or 0) + (n or 1)
	syncInventory(player)
end

-- Takes every decoration off a tree and into its owner's inventory.
-- (returns how many, and their ids)
local function stripDecorations(player: Player?, tree: Model): (number, { string })
	local folder = tree:FindFirstChild("Decorations")
	local ids = {}
	if folder then
		for _, item in folder:GetChildren() do
			local id = item:GetAttribute("DecorationId") or item.Name
			if player then
				Plots.addToInventory(player, id)
			end
			item:Destroy()
			table.insert(ids, id)
		end
	end
	return #ids, ids
end

-- "Decorate all": hang the whole inventory on your planted tree.
function Plots.decorateAll(player: Player): number
	local plot = ownedPlot[player]
	local tree = plot and Plots.treeOn(plot)
	local inv = inventory[player]
	if not tree or not inv or busy(player) then
		return 0
	end
	local n = 0
	-- stars first so one claims the tip
	for i = #Config.Decorations, 1, -1 do
		local id = Config.Decorations[i].id
		for _ = 1, inv[id] or 0 do
			addDecoration(tree, Plots.makeDecoration(id))
			n += 1
		end
		inv[id] = 0
	end
	syncInventory(player)
	if n > 0 then
		Events.fire(player, "Decorated", "All")
	end
	return n
end

-- Bag: take one decoration into your hands (then hang it at your tree like a bought one).
-- Picking another while holding one swaps them.
function Plots.takeDecoration(player: Player, id: string): boolean
	local inv = inventory[player]
	if not inv or (inv[id] or 0) <= 0 or busy(player) or player:GetAttribute("Role") == "Beaver" then
		return false
	end
	if Carry.kind(player) == "Decoration" then
		local held = Carry.release(player)
		if held then
			Plots.addToInventory(player, held:GetAttribute("DecorationId") or "Bulb")
			held:Destroy()
		end
	end
	if Carry.kind(player) ~= "" then
		Remotes.Toast:FireClient(player, "Your hands are full")
		return false
	end
	local item = Plots.makeDecoration(id)
	if not Carry.hold(player, item, "Decoration", Vector3.new(0, 0.4, -1.6)) then
		item:Destroy()
		return false
	end
	inv[id] -= 1
	syncInventory(player)
	return true
end

function Plots.isStolen(tree: Model): boolean
	return stolen[tree] ~= nil
end

-- "Jason's tree" floating over a stolen tree, for everyone, so anyone can help get it back.
local function tagStolen(tree: Model, text: string)
	local trunk = tree:FindFirstChild("Trunk")
	if not trunk or trunk:FindFirstChild("StolenTag") then
		return
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "StolenTag"
	bb.Size = UDim2.fromOffset(220, 44)
	bb.StudsOffsetWorldSpace = Vector3.new(0, 7, 0)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	bb.MaxDistance = 250
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.FredokaOne
	t.TextScaled = true
	t.Text = text
	t.TextColor3 = Color3.fromRGB(255, 235, 120)
	t.TextStrokeColor3 = Color3.fromRGB(120, 20, 10)
	t.TextStrokeTransparency = 0
	t.Parent = bb
	bb.Parent = trunk
end

local function clearDown(tree: Model)
	tree:SetAttribute("Down", nil)
	for _, name in { "StolenTag", "PickUpPoint" } do
		local d = tree:FindFirstChild(name, true)
		if d then
			d:Destroy()
		end
	end
end

-- A beaver finished a tree. Frees the plot (held for the owner), starts the chase on
-- the owner's screen, and hands the tree model back so the beaver can drag it home.
function Plots.eatTree(plot: Model): Model?
	local tree = Plots.treeOn(plot)
	if not tree then
		return nil
	end
	local ownerName = plot:GetAttribute("Owner") or ""
	local labelText = plot:GetAttribute("LabelName") or `{ownerName}'s tree`
	local npc = plot:GetAttribute("Npc") == true
	local bar = healthBar(tree)
	if bar then
		bar.Enabled = false
	end
	for _, d in tree:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
		end
	end
	tree.Parent = workspace
	setOpen(plot)
	plot:SetAttribute("ReservedFor", ownerName ~= "" and ownerName or nil) -- nobody else plants here mid-chase
	plot:SetAttribute("Stolen", true)

	local owner = Players:FindFirstChild(ownerName) :: Player?
	if owner and not owner:IsA("Player") then
		owner = nil
	end
	stolen[tree] = { plot = plot, owner = ownerName, label = labelText, npc = npc, player = owner }
	tree:SetAttribute("StolenFrom", ownerName)
	tagStolen(tree, labelText)
	if owner then
		ownedPlot[owner] = nil
		playerTree[owner] = nil
		if Carry.kind(owner) == "Decoration" then
			-- empty your hands for the chase: the decoration goes to your inventory
			local held = Carry.release(owner)
			if held then
				Plots.addToInventory(owner, held:GetAttribute("DecorationId") or "Bulb")
				held:Destroy()
			end
		end
		owner:SetAttribute("Chasing", true)
		Remotes.Chase:FireClient(owner, "start", tree)
		Events.fire(owner, "TreeStolen", Plots.treeFeet(tree))
	end
	return tree
end

-- The thief was caught and nobody took over: the tree goes back where it stood, a bit chewed.
function Plots.recoverTree(tree: Model)
	local info = stolen[tree]
	if not info then
		return
	end
	stolen[tree] = nil
	tree:SetAttribute("StolenFrom", nil)
	tree:SetAttribute("LodgeEta", nil)
	clearDown(tree)
	local plot = info.plot
	plot:SetAttribute("Stolen", nil)
	local owner = info.player
	local ownerGone = not info.npc and (owner == nil or owner.Parent == nil)
	if ownerGone or not Plots.isActive(plot) or plot:GetAttribute("Owner") ~= "" then
		plot:SetAttribute("ReservedFor", nil)
		Fx.poof(tree:GetPivot().Position, Color3.fromRGB(120, 160, 120))
		tree:Destroy()
		return
	end
	plot:SetAttribute("ReservedFor", nil)
	placeTree(tree, plot, info.owner, info.label)
	if info.npc then
		plot:SetAttribute("Npc", true)
	end
	tree:SetAttribute("Health", math.max(1, math.floor((tree:GetAttribute("MaxHealth") or 1) * Config.RecoveredHealth)))
	rehang(tree)
	Fx.poof(Plots.center(plot) + Vector3.new(0, 2, 0), Color3.fromRGB(120, 220, 120))
	if owner then
		ownedPlot[owner] = plot
		playerTree[owner] = tree
		owner:SetAttribute("Chasing", false)
		Remotes.Chase:FireClient(owner, "saved", tree)
		Events.fire(owner, "TreeRecovered")
	end
end

-- The thief let go (bonked, frozen, knocked out) and nobody else has it. A player's tree
-- stays on the ground right there until they pick it up and replant it; an NPC's (or an
-- owner who left) goes straight back. `relayComing`: a beaver is running over to grab it
-- (it may still beat the owner to it).
function Plots.dropTree(tree: Model, relayComing: boolean)
	local info = stolen[tree]
	if not info then
		return
	end
	tree:SetAttribute("LodgeEta", nil)
	local owner = info.player
	if info.npc or not owner or not owner.Parent then
		if not relayComing then
			Plots.recoverTree(tree)
		end
		return
	end
	if tree:GetAttribute("Down") then
		return
	end
	tree:SetAttribute("Down", true)
	local trunk = tree:FindFirstChild("Trunk") :: BasePart?
	if trunk then
		local att = Instance.new("Attachment")
		att.Name = "PickUpPoint"
		att.Parent = trunk
		local p = Instance.new("ProximityPrompt")
		p.Name = "PickUpTree"
		p:SetAttribute("Action", "PickUpTree")
		p:SetAttribute("Owner", owner.Name)
		p.ActionText = "Pick up your tree"
		p.ObjectText = "Press E"
		p.KeyboardKeyCode = Enum.KeyCode.E
		p.HoldDuration = 0
		p.MaxActivationDistance = 16
		p.RequiresLineOfSight = false
		p.Parent = att
		p.Triggered:Connect(function(player)
			Plots.pickUpTree(player, tree)
		end)
	end
	Remotes.Chase:FireClient(owner, "dropped", tree)
	-- never strand it: an owner who wanders off gets it replanted after a while
	task.delay(Config.DroppedTreeTimeout, function()
		if stolen[tree] == info and tree:GetAttribute("Down") then
			Plots.recoverTree(tree)
		end
	end)
end

-- A relay beaver got to a dropped tree first: the chase is back on.
function Plots.regrab(tree: Model)
	local info = stolen[tree]
	if not info then
		return
	end
	local wasDown = tree:GetAttribute("Down")
	clearDown(tree)
	tagStolen(tree, info.label)
	if wasDown and info.player and info.player.Parent then
		Remotes.Chase:FireClient(info.player, "start", tree)
	end
end

-- The owner picked their dropped tree up: it's theirs again, in their hands, a bit chewed.
-- They carry it back and replant it (the plot is still held for them).
function Plots.pickUpTree(player: Player, tree: Model)
	local info = stolen[tree]
	if not info or info.player ~= player or not tree:GetAttribute("Down") or busy(player) then
		return
	end
	if Carry.kind(player) == "Decoration" then
		local held = Carry.release(player)
		if held then
			Plots.addToInventory(player, held:GetAttribute("DecorationId") or "Bulb")
			held:Destroy()
		end
	end
	if Carry.kind(player) ~= "" then
		Remotes.Toast:FireClient(player, "Your hands are full")
		return
	end
	stolen[tree] = nil
	clearDown(tree)
	tree:SetAttribute("StolenFrom", nil)
	info.plot:SetAttribute("Stolen", nil) -- still ReservedFor them
	tree:SetAttribute("Health", math.max(1, math.floor((tree:GetAttribute("MaxHealth") or 1) * Config.RecoveredHealth)))
	playerTree[player] = tree
	player:SetAttribute("Chasing", false)
	player:SetAttribute("Recovering", true) -- carrying your own tree home (not a new sapling)
	holdTree(player, tree)
	Remotes.Chase:FireClient(player, "picked", info.plot)
	Events.fire(player, "TreeRecovered")
end

-- The thief got the tree into the lodge. The decorations go to the owner's inventory,
-- the tree is gone, and the owner chooses: replant as an elf, or play as a beaver.
-- Returns the tree's height (for the beaver's leaderboard).
function Plots.treeDelivered(tree: Model): number
	local feet = Plots.treeFeet(tree)
	local info = stolen[tree]
	stolen[tree] = nil
	if info then
		info.plot:SetAttribute("Stolen", nil)
		local owner = info.player
		local _, saved = stripDecorations(if owner and owner.Parent then owner else nil, tree)
		if owner and owner.Parent then
			owner:SetAttribute("Chasing", false)
			owner:SetAttribute("Recovering", nil)
			owner:SetAttribute("AwaitingChoice", true) -- plot stays held for them while they choose
			local coins = math.max(Config.TreeLostCoinsMin, feet * Config.TreeLostCoinsPerFoot)
			Remotes.Chase:FireClient(owner, "lost", nil)
			Remotes.TreeEaten:FireClient(owner, { saved = saved, coins = coins })
			task.delay(0.9, function() -- after the sad sting: the consolation coin shower
				if owner.Parent then
					Coins.add(owner, coins)
				end
			end)
			Events.fire(owner, "TreeLost", info.plot)
		else
			info.plot:SetAttribute("ReservedFor", nil) -- NPC (it replants there) or a player who left
			if info.npc then
				info.plot:SetAttribute("ReservedFor", info.owner)
			end
		end
	end
	tree:Destroy()
	return feet
end

-- Cash in (core loop #10) ----------------------------------------------------

-- Axe swing next to your own tree: it comes down, its decorations go to your
-- inventory, and you carry the trunk to the King Beaver to sell it.
function Plots.chop(player: Player): boolean
	local plot = ownedPlot[player]
	local tree = plot and Plots.treeOn(plot)
	if not plot or not tree or busy(player) or Carry.kind(player) ~= "" then
		return false
	end
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root or (Vector3.new(root.Position.X, 0, root.Position.Z) - center(plot)).Magnitude > Plots.trunkRadius(tree) + 10 then
		return false
	end
	-- (the decorations ride along on the log until it's sold)
	tree.Parent = workspace
	setOpen(plot)
	plot:SetAttribute("ReservedFor", player.Name)
	ownedPlot[player] = nil
	playerTree[player] = nil
	local bar = healthBar(tree)
	if bar then
		bar.Enabled = false
	end
	player:SetAttribute("Chopping", true) -- no fresh sapling on a respawn mid-fall
	Plots.fallTree(tree, root.Position + root.CFrame.LookVector * 10)
	player:SetAttribute("Chopping", nil)
	if not player.Parent then
		tree:Destroy()
		plot:SetAttribute("ReservedFor", nil)
		return false
	end
	if not tree.Parent then
		return false
	end
	setTreePhysics(tree, false)
	if Carry.kind(player) ~= "" or not player.Character then
		heldLog[player] = tree -- picked up when they next spawn (giveTree)
		tree.Parent = nil
		return true
	end
	holdTree(player, tree, "Log")
	return true
end

-- At the King Beaver with a chopped tree: coins for every foot.
function Plots.sellLog(player: Player): number
	if Carry.kind(player) ~= "Log" then
		return 0
	end
	local tree = Carry.release(player) :: Model
	local feet = Plots.treeFeet(tree)
	local coins = feet * Config.CashInCoinsPerFoot
	local kept = stripDecorations(player, tree) -- the decorations go in your bag for the next tree
	Fx.poof(tree:GetPivot().Position, Color3.fromRGB(255, 210, 60))
	tree:Destroy()
	Coins.add(player, coins)
	Events.fire(player, "CashIn", feet)
	if kept > 0 then
		Remotes.Toast:FireClient(player, `{kept} decoration{kept == 1 and "" or "s"} saved to your bag`)
	end
	-- a fresh sapling for the plot that's held for you, once you've walked away from the desk
	-- (or after a moment if you stay put)
	player:SetAttribute("Chopping", true)
	task.spawn(function()
		local function at(): Vector3?
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			return root and Vector3.new(root.Position.X, 0, root.Position.Z)
		end
		local start = at()
		local t0 = os.clock()
		while player.Parent and os.clock() - t0 < Config.SaplingAfterSellMax do
			local now = at()
			if os.clock() - t0 > 0.6 and start and now and (now - start).Magnitude >= Config.SaplingAfterSellStuds then
				break
			end
			task.wait(0.1)
		end
		player:SetAttribute("Chopping", nil)
		if player.Parent then
			Plots.giveTree(player)
		end
	end)
	return coins
end

-- Where an eaten tree sits while a beaver drags it: trunk end in the beaver's
-- mouth, the tree trailing back and off to one side, nearly flat. Call every
-- frame; it also shrinks a big tree down to Config.DragScale over a moment.
local DRAG_YAW = math.rad(55) -- how far off straight-back the tree trails
local DRAG_TILT = math.rad(6) -- tip slightly up so the branches skim the ground
function Plots.dragTree(tree: Model, mouth: Vector3, facing: Vector3, dt: number)
	local s = tree:GetScale()
	if s > Config.DragScale + 0.001 then
		tree:ScaleTo(math.max(Config.DragScale, s - (s - Config.DragScale) * math.min(1, dt * 6) - 0.005))
	end
	local back = Vector3.new(-facing.X, 0, -facing.Z)
	back = if back.Magnitude > 0.01 then back.Unit else Vector3.zAxis
	local along = CFrame.fromAxisAngle(Vector3.yAxis, DRAG_YAW):VectorToWorldSpace(back)
	local up = (along + Vector3.new(0, math.tan(DRAG_TILT), 0)).Unit
	tree:PivotTo(CFrame.fromMatrix(mouth, Vector3.yAxis:Cross(up).Unit, up))
end

-- Player picked "Get a new tree" on the popup.
function Plots.chooseNewTree(player: Player)
	player:SetAttribute("AwaitingChoice", false)
	if Carry.kind(player) == "Decoration" then
		-- bought one mid-chase: into the bag, so their hands are free for the new tree
		local held = Carry.release(player)
		if held then
			Plots.addToInventory(player, held:GetAttribute("DecorationId") or "Bulb")
			held:Destroy()
		end
	end
	Plots.giveTree(player)
end

-- Round end -------------------------------------------------------------

function Plots.endRound()
	local rewarded: { [Player]: boolean } = {}
	for _, plot in Plots.all() do
		local tree = Plots.treeOn(plot)
		if tree then
			-- the feet counter climbs forever; the model creeps toward the cap (Plots.scaleForFeet)
			local before = tierScale(tree)
			local feetBefore = Plots.treeFeet(tree)
			local feet = feetBefore + Config.TreeGrowFeet
			local after = Plots.scaleForFeet(feet)
			tree:SetAttribute("Feet", feet)
			tree:SetAttribute("Growths", (tree:GetAttribute("Growths") or 0) + 1)
			tree:SetAttribute("Scale", after)
			if after ~= before then
				fixPivot(tree)
				tree:ScaleTo(after)
				TreeMesh.apply(tree, after)
				rehang(tree)
			end
			local bar = healthBar(tree)
			if bar then
				bar.StudsOffset = Vector3.new(0, (TREE_HEIGHT - 2) * tree:GetScale(), 0)
			end
			-- no free heal: the damage already chewed carries over to the bigger tree
			local damage = (tree:GetAttribute("MaxHealth") or 0) - (tree:GetAttribute("Health") or 0)
			tree:SetAttribute("MaxHealth", healthFor(after))
			tree:SetAttribute("Health", math.max(1, healthFor(after) - damage))
			label(plot).Text = `{plot:GetAttribute("LabelName") or "Tree"} · {feet} ft`

			local owner = Players:FindFirstChild(plot:GetAttribute("Owner") or "") :: Player?
			if owner and owner:IsA("Player") then
				-- the only tree payout: height plus decorations, for a tree that made it
				local coins = feetBefore * Config.CoinsPerFoot + Plots.decorationBonus(tree)
				Coins.add(owner, coins)
				rewarded[owner] = true
				Remotes.RoundResult:FireClient(owner, { survived = true, coins = coins, grew = true, feet = feet, grewBy = feet - feetBefore })
				Events.fire(owner, "TreeGrew", feet) -- leaderboard (tallest tree)
				Events.fire(owner, "RoundSurvived", feet) -- analytics funnel
			end
		end
	end
	for _, player in Players:GetPlayers() do
		if not rewarded[player] then
			Remotes.RoundResult:FireClient(player, { survived = false, beaver = player:GetAttribute("Role") == "Beaver" })
		end
	end
end

-- Setup -----------------------------------------------------------------

local function prompt(plot: Model, action: string, text: string)
	local att = Instance.new("Attachment")
	att.Name = action .. "Point"
	att.Parent = pad(plot)
	att.WorldPosition = center(plot) + Vector3.new(0, 3, 0)
	local p = Instance.new("ProximityPrompt")
	p.Name = action
	p:SetAttribute("Action", action)
	p.ActionText = text
	p.ObjectText = "Press E"
	p.KeyboardKeyCode = Enum.KeyCode.E
	p.HoldDuration = 0
	p.MaxActivationDistance = 14
	p.RequiresLineOfSight = false
	p.Parent = att
	return p
end

function Plots.start()
	for _, plot in slots do
		for _, old in pad(plot):GetChildren() do
			if old:IsA("Attachment") then
				old:Destroy()
			end
		end
		local existing = Plots.treeOn(plot)
		if existing then
			existing:Destroy()
		end
		setOpen(plot)
		plot:SetAttribute("ReservedFor", nil)
		prompt(plot, "Plant", "Plant tree").Triggered:Connect(function(player)
			plant(player, plot)
		end)
		-- (no "Pick up tree": a planted tree stays put until a beaver takes it)
		prompt(plot, "Decorate", "Hang bulb").Triggered:Connect(function(player)
			decorate(player, plot)
		end)
	end

	-- open the starting slots, park the rest
	for _, plot in slots do
		plot.Parent = inactiveFolder
	end
	Plots.refreshSlots()
	Players.PlayerAdded:Connect(Plots.refreshSlots)

	Players.PlayerRemoving:Connect(function(player)
		Plots.forget(player)
		task.delay(0.5, Plots.refreshSlots) -- after they're gone from GetPlayers
	end)
end

-- Clear everything this player has in the world: their plot (tree and decorations go), the
-- tree they carry, their bag, a held log, plots held for them. On leave, and for the admin
-- FTU reset (src/server/Admin.luau).
function Plots.forget(player: Player)
	do
		if Carry.kind(player) ~= "" then
			local item = Carry.release(player)
			if item and item ~= playerTree[player] then
				item:Destroy()
			end
		end
		for _, held in slots do
			if held:GetAttribute("ReservedFor") == player.Name then
				held:SetAttribute("ReservedFor", nil)
			end
		end
		local plot = ownedPlot[player]
		if plot then
			local tree = Plots.treeOn(plot)
			if tree then
				tree:Destroy()
			end
			setOpen(plot)
		end
		local tree = playerTree[player]
		if tree then
			tree:Destroy()
		end
		ownedPlot[player] = nil
		playerTree[player] = nil
		inventory[player] = nil
		for tree, info in stolen do
			if info.player == player and tree:GetAttribute("Down") then
				task.defer(Plots.recoverTree, tree) -- (owner gone by then: it's cleared away)
			end
		end
		if heldLog[player] then
			heldLog[player]:Destroy()
			heldLog[player] = nil
		end
		syncInventory(player)
	end
end

-- Keep a carried tree safe across respawns.
function Plots.onCharacterRemoving(player: Player)
	if Carry.kind(player) ~= "" then
		local kind = Carry.kind(player)
		local item = Carry.release(player)
		if item then
			if kind == "Log" then
				item.Parent = nil
				heldLog[player] = item :: Model
			elseif item == playerTree[player] then
				item.Parent = nil
			else
				item:Destroy()
			end
		end
	end
end

return Plots
