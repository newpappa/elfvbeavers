-- The Blender train (art/train/build_train.py), uploaded by `asphalt sync`.
-- * Engine / Car1 / Car2 go to ReplicatedStorage.TrainAssets for clients to clone and animate
--   (TrainRenderer). Each is a MeshPart body with its trucks, axles and rods as child MeshParts,
--   every pivot on its Blender origin (axle centre, crank pin...).
-- * Track replaces the look of every plot's gray box Ring (the segments go invisible).
-- If the assets fail to load, clients fall back to gray boxes and the gray Ring stays.
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")

local TrainMesh = {}

local function libraryId(file: string): number?
	local lib = Shared:FindFirstChild("AssetLibrary")
	local mod = lib and lib:FindFirstChild("train")
	if not mod then
		return nil
	end
	local ok, ids = pcall(require, mod)
	local v = ok and ids[file]
	return v and tonumber(string.match(tostring(v), "%d+"))
end

local function loadMesh(file: string, texture: string?): MeshPart?
	local id = libraryId(file)
	if not id then
		warn("[TrainMesh] no asset id for " .. file .. " (run `asphalt sync`)")
		return nil
	end
	local ok, res = pcall(InsertService.LoadAsset, InsertService, id)
	local root = ok and res and res:FindFirstChildWhichIsA("MeshPart", true)
	if not root then
		warn("[TrainMesh] LoadAsset(" .. id .. ") failed: " .. tostring(res))
		return nil
	end
	root.Parent = nil
	res:Destroy()
	for _, p in { root, unpack(root:GetDescendants()) } do
		if p:IsA("MeshPart") then
			p.Anchored = true
			p.CanCollide = false
			p.CanTouch = false
			p.CanQuery = false
			p.Massless = true
			p.CastShadow = true
			-- the FBX importer folds a 90 deg X turn into the pivot; keep the point, drop the turn
			p.PivotOffset = CFrame.new(p.PivotOffset.Position)
			if texture then
				p.TextureID = texture
			end
		end
	end
	return root
end

function TrainMesh.load(slots: { Model })
	local tex = libraryId("TrainPaint.png")
	local texture = tex and ("rbxassetid://" .. tex) or nil

	local folder = ReplicatedStorage:FindFirstChild("TrainAssets") or Instance.new("Folder")
	folder.Name = "TrainAssets"
	folder:ClearAllChildren()
	local n = 0
	for _, name in { "Engine", "Car1", "Car2" } do
		local mesh = loadMesh(name .. ".fbx", texture)
		if mesh then
			mesh.Name = name
			mesh.Parent = folder
			n += 1
		end
	end
	folder.Parent = ReplicatedStorage

	local track = loadMesh("Track.fbx", texture)
	if track then
		for _, plot in slots do
			local ring = plot:FindFirstChild("Ring")
			local pad = plot:FindFirstChild("Pad") :: BasePart?
			if not ring or not pad then
				continue
			end
			local old = plot:FindFirstChild("TrackMesh")
			if old then
				old:Destroy()
			end
			local copy = track:Clone()
			copy.Name = "TrackMesh"
			copy:PivotTo(CFrame.new(pad.Position.X, 0, pad.Position.Z))
			copy.Parent = plot
			for _, seg in ring:GetDescendants() do
				if seg:IsA("BasePart") then
					seg.Transparency = 1
					seg.CanCollide = false
				end
			end
		end
	end
	print(`[TrainMesh] loaded {n}/3 train vehicles, track {track and "ok" or "missing"}`)
	-- the last of the server-side asset loading: the client loading screen waits for this
	ReplicatedStorage:SetAttribute("AssetsReady", true)
end

return TrainMesh
