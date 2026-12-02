-- The Blender beaver (art/beaver/build_beaver.py), uploaded by `asphalt sync`.
-- Loads the skinned mesh once and dresses gray box beaver models with it. The gray
-- box parts stay as the (invisible) body so movement, hits and dragging don't change.
-- The client animates the bones (src/client/BeaverAnimator.luau).
-- If the asset isn't uploaded yet or fails to load, beavers stay gray boxes.
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Anim = require(Shared:WaitForChild("BeaverAnim"))

local BeaverMesh = {}

local TAG = "AnimatedBeaver"
local template: Model? = nil -- holds the MeshPart, already scaled to BeaverScale 1
local baseScale = 1
local rootRest = Vector3.zero -- the rig origin (between the feet, on the ground) in mesh space

local function libraryId(file: string): number?
	local lib = Shared:FindFirstChild("AssetLibrary")
	local mod = lib and lib:FindFirstChild("beaver")
	if not mod then
		return nil
	end
	local ok, ids = pcall(require, mod)
	local v = ok and ids[file]
	return v and tonumber(string.match(tostring(v), "%d+"))
end

-- Rest positions of every bone in the mesh's own space (Transforms ignored).
local function restPositions(mesh: MeshPart): { [string]: Vector3 }
	local out = {}
	local function walk(parent: Instance, cf: CFrame)
		for _, b in parent:GetChildren() do
			if b:IsA("Bone") then
				local c = cf * b.CFrame
				out[b.Name] = c.Position
				walk(b, c)
			end
		end
	end
	walk(mesh, CFrame.identity)
	return out
end

function BeaverMesh.load()
	local id = libraryId("Beaver.fbx")
	if not id then
		warn("[BeaverMesh] no beaver asset id yet (run `asphalt sync`): beavers stay gray boxes")
		return
	end
	local ok, res = pcall(InsertService.LoadAsset, InsertService, id)
	if not ok or not res then
		warn("[BeaverMesh] LoadAsset(" .. id .. ") failed: " .. tostring(res))
		return
	end
	local found = res:FindFirstChildWhichIsA("MeshPart", true)
	if not found then
		warn("[BeaverMesh] asset " .. id .. " holds no MeshPart")
		res:Destroy()
		return
	end
	local mesh = found:Clone()
	res:Destroy()
	mesh.Name = "BeaverMesh"
	mesh.CanCollide = false
	mesh.CanQuery = false
	mesh.CanTouch = false
	mesh.Massless = true
	mesh.Anchored = true
	local tex = libraryId("BeaverPaint.png")
	if tex then
		mesh.TextureID = "rbxassetid://" .. tex
	end

	-- normalise to studs whatever unit the importer picked: pelvis->head should be
	-- (Blender distance x Anim.Studs) at scale 1
	local model = Instance.new("Model")
	model.Name = "BeaverTemplate"
	mesh.Parent = model
	model.PrimaryPart = mesh
	local rest = restPositions(mesh)
	local a, b = Anim.Rest.pelvis, Anim.Rest.head
	local want = (Vector3.new(a[1], a[2], a[3]) - Vector3.new(b[1], b[2], b[3])).Magnitude * Anim.Studs
	local have = rest.pelvis and rest.head and (rest.pelvis - rest.head).Magnitude
	if not have or have < 1e-3 then
		warn("[BeaverMesh] beaver mesh has no pelvis/head bones; bone names: check the import")
		return
	end
	baseScale = want / have
	if math.abs(baseScale - 1) > 0.02 then
		model:ScaleTo(baseScale)
	end
	rootRest = restPositions(mesh).root or Vector3.zero
	template = model
	print(string.format("[BeaverMesh] loaded beaver %d (import scale fix x%.3f)", id, baseScale))
end

function BeaverMesh.ready(): boolean
	return template ~= nil
end

-- Adds the mesh to a gray box beaver. `groundHeight`: how far the Body part's centre sits
-- above the ground. The mesh is anchored (NPCs are moved with PivotTo); callers that weld
-- the parts (player beavers) unanchor it like any other part.
function BeaverMesh.dress(model: Model, scale: number, groundHeight: number)
	if not template then
		return
	end
	local body = model:FindFirstChild("Body") :: BasePart
	local copy = template:Clone()
	copy:ScaleTo(copy:GetScale() * scale)
	local mesh = copy.PrimaryPart :: MeshPart
	local rootAt = rootRest * scale
	mesh.CFrame = body.CFrame * CFrame.new(0, -groundHeight, 0) * CFrame.new(-rootAt)
	mesh.Parent = model
	copy:Destroy()
	CollectionService:AddTag(mesh, TAG)
	for _, p in model:GetChildren() do
		if p:IsA("BasePart") and p ~= mesh then
			p.Transparency = 1
		end
	end
end

return BeaverMesh
