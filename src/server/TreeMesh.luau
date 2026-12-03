-- The Blender Christmas tree (art/tree/build_tree.py), six growth stages uploaded by `asphalt sync`.
-- Every tree keeps its gray box Trunk as the (invisible) logic part; its look is one stage
-- MeshPart named "Visual", picked from the tree's planted size and swapped as it grows.
-- Stage shapes (tiers, trunk, bare trunk height) come from the generated Shared.TreeShapes.
-- If the assets aren't uploaded or fail to load, trees stay gray boxes.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Shapes = require(Shared:WaitForChild("TreeShapes"))
local AssetLoad = require(script.Parent.AssetLoad)

local TreeMesh = {}

local TEMPLATE_HEIGHT = 25 -- the gray box template is 25 studs tall at scale 1
local meshes: { [string]: MeshPart } = {}
local texture: string? = nil

local function libraryId(file: string): number?
	local lib = Shared:FindFirstChild("AssetLibrary")
	local mod = lib and lib:FindFirstChild("tree")
	if not mod then
		return nil
	end
	local ok, ids = pcall(require, mod)
	local v = ok and ids[file]
	return v and tonumber(string.match(tostring(v), "%d+"))
end

function TreeMesh.load()
	local tex = libraryId("TreePaint.png")
	texture = tex and ("rbxassetid://" .. tex) or nil
	local ids = {}
	for _, stage in Shapes do
		ids[stage.name] = libraryId(`Tree_{stage.name}.fbx`)
		if not ids[stage.name] then
			warn("[TreeMesh] no asset id for stage " .. stage.name .. " (run `asphalt sync`)")
		end
	end
	local loaded, failed = AssetLoad.many(ids)
	for _, stage in Shapes do
		local res = loaded[stage.name]
		local found = res and res:FindFirstChildWhichIsA("MeshPart", true)
		if not found then
			if ids[stage.name] then
				warn(`[TreeMesh] LoadAsset({ids[stage.name]}) failed: {failed[stage.name] or "no MeshPart"}`)
			end
			continue
		end
		local mesh = found:Clone()
		res:Destroy()
		mesh.Name = "Visual"
		mesh.Anchored = true
		mesh.CanCollide = false
		mesh.CanTouch = false
		mesh.CanQuery = false
		mesh.Massless = true
		-- the FBX importer folds a 90 deg X turn into the pivot; keep the point, drop the turn
		mesh.PivotOffset = CFrame.new(mesh.PivotOffset.Position)
		if texture then
			mesh.TextureID = texture
		end
		meshes[stage.name] = mesh
	end
	local n = 0
	for _ in meshes do
		n += 1
	end
	print(`[TreeMesh] loaded {n}/{#Shapes} tree stages`)
end

function TreeMesh.ready(): boolean
	return next(meshes) ~= nil
end

-- The stage that best matches a planted size (1 = the 25 stud template).
function TreeMesh.stageFor(scale: number)
	local h = TEMPLATE_HEIGHT * scale
	local best, bestErr = Shapes[1], math.huge
	for _, stage in Shapes do
		if meshes[stage.name] or not TreeMesh.ready() then
			local err = math.abs(math.log(stage.H / h))
			if err < bestErr then
				best, bestErr = stage, err
			end
		end
	end
	return best
end

-- Stage-space -> template-space factor (stage drawn 25 studs tall at scale 1).
function TreeMesh.factor(stage): number
	return TEMPLATE_HEIGHT / stage.H
end

-- Puts the right stage mesh on a tree for its planted size. Call with the tree's pivot
-- already fixed (Plots.fixPivot) and whenever the Scale attribute changes. Safe to call
-- repeatedly; it only swaps when the stage changes.
function TreeMesh.apply(tree: Model, plantedScale: number)
	if not TreeMesh.ready() then
		return
	end
	local stage = TreeMesh.stageFor(plantedScale)
	local current = tree:FindFirstChild("Visual") :: MeshPart?
	if current and current:GetAttribute("Stage") == stage.name then
		return
	end
	local source = meshes[stage.name]
	if not source then
		return
	end
	if current then
		current:Destroy()
	end
	-- size for the model's *current* scale so later ScaleTo calls keep it in step
	local k = TreeMesh.factor(stage) * tree:GetScale()
	local mesh = source:Clone()
	mesh.Size = source.Size * k
	mesh.PivotOffset = CFrame.new(source.PivotOffset.Position * k) * source.PivotOffset.Rotation
	mesh:SetAttribute("Stage", stage.name)
	local trunk = tree:FindFirstChild("Trunk") :: BasePart?
	if trunk then
		mesh.Anchored = trunk.Anchored
		mesh.Massless = true
	end
	mesh:PivotTo(tree:GetPivot())
	mesh.Parent = tree
	tree:SetAttribute("Stage", stage.name)
	-- the gray box tiers go; the trunk stays as the invisible part everything hangs off
	for _, child in tree:GetChildren() do
		if child:IsA("Model") and string.match(child.Name, "^Tier") then
			child:Destroy()
		end
	end
	if trunk then
		trunk.Transparency = 1
	end
end

return TreeMesh
