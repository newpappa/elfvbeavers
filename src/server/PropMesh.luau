-- The Blender props (art/props/build_props.py), uploaded by `asphalt sync`:
-- decorations (Bulb, Star, CandyCane, Garland), clubs (Stick, Club, BigClub), shop consumables
-- (IceWand, TimeBomb, Coal, Axe), the King Beaver's Santa hat and desk, the beaver lodge
-- (Burrow), the two market carts and the checkered ground texture.
--
-- PropMesh.get(name) hands out a fresh copy (a MeshPart, children included) or nil when the
-- asset isn't loaded, so every caller keeps its gray box fallback. Decorations and clubs are
-- also published to ReplicatedStorage.PropAssets for the shop's 3D icons.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetLoad = require(script.Parent.AssetLoad)

local PropMesh = {}

local NAMES = {
	"Bulb", "Star", "CandyCane", "Garland", "Stick", "Club", "BigClub", "Burrow", "DecorationsCart", "WeaponsCart",
	"Leaderboard", "PlotSign", "IceWand", "TimeBomb", "Coal", "Axe", "SantaHat", "KingDesk",
}
local ICONS = {
	Bulb = true, Star = true, CandyCane = true, Garland = true, Stick = true, Club = true, BigClub = true,
	IceWand = true, TimeBomb = true, Coal = true, Axe = true,
}
local UNTEXTURED = { Bulb = true } -- the bulb glass is tinted per bulb with MeshPart.Color

local protos: { [string]: MeshPart } = {}

local function ids()
	local lib = Shared:FindFirstChild("AssetLibrary")
	local mod = lib and lib:FindFirstChild("props")
	if not mod then
		return nil
	end
	local ok, t = pcall(require, mod)
	return ok and t or nil
end

local function idOf(t, file: string): number?
	local v = t and t[file]
	return v and tonumber(string.match(tostring(v), "%d+"))
end

function PropMesh.textureId(file: string): string?
	local id = idOf(ids(), file)
	return id and ("rbxassetid://" .. id) or nil
end

function PropMesh.load()
	local t = ids()
	if not t then
		warn("[PropMesh] no props asset library (run `asphalt sync`)")
		return
	end
	local texture = PropMesh.textureId("PropsPaint.png")
	local icons = ReplicatedStorage:FindFirstChild("PropAssets") or Instance.new("Folder")
	icons.Name = "PropAssets"
	icons:ClearAllChildren()
	local wanted = {}
	for _, name in NAMES do
		wanted[name] = idOf(t, name .. ".fbx")
	end
	local loaded, failed = AssetLoad.many(wanted)
	for _, name in NAMES do
		local res = loaded[name]
		local root = res and res:FindFirstChild(name, true)
		if not (root and root:IsA("MeshPart")) then
			warn("[PropMesh] couldn't load " .. name .. ": " .. tostring(failed[name] or "no MeshPart"))
			continue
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
				-- the FBX importer folds a 90 deg X turn into the pivot; keep the point, drop the turn
				p.PivotOffset = CFrame.new(p.PivotOffset.Position)
				if texture and not (UNTEXTURED[p.Name]) then
					p.TextureID = texture
				end
			end
		end
		protos[name] = root
		if ICONS[name] then
			root:Clone().Parent = icons
		end
	end
	icons.Parent = ReplicatedStorage
	local n = 0
	for _ in protos do
		n += 1
	end
	print(`[PropMesh] loaded {n}/{#NAMES} props`)
end

function PropMesh.get(name: string): MeshPart?
	local p = protos[name]
	return p and p:Clone() or nil
end

-- Uniformly resizes a prop (and its child parts) about its pivot.
function PropMesh.scale(part: BasePart, k: number)
	local pivot = part:GetPivot()
	local rels = {}
	for _, d in part:GetDescendants() do
		if d:IsA("BasePart") then
			rels[d] = pivot:ToObjectSpace(d:GetPivot())
		end
	end
	for _, p in { part, unpack(part:GetDescendants()) } do
		if p:IsA("BasePart") then
			p.Size *= k
			p.PivotOffset = CFrame.new(p.PivotOffset.Position * k) * p.PivotOffset.Rotation
		end
	end
	part:PivotTo(pivot)
	for d, rel in rels do
		d:PivotTo(pivot * CFrame.new(rel.Position * k) * rel.Rotation)
	end
end

return PropMesh
