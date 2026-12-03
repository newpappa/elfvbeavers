-- Dresses the gray box map with the Blender props (PropMesh) at server start:
--   * the beaver lodge over the Burrow dome (the gray dome and holes go invisible; the dome
--     still collides, so beavers and players move exactly as before),
--   * a Christmas-market cart on each shop box (boxes go invisible but keep their prompts,
--     labels and collision),
--   * snow: our snowy checkered ground and packed-snow pads (Snow.luau; the drifts come later,
--     from Crowd). Without the snow MaterialVariants the plain checker stays.
-- Nothing is saved into the place file; without the assets the gray box stays.
local PropMesh = require(script.Parent.PropMesh)
local Snow = require(script.Parent.Snow)

local Scenery = {}

local CHECKER_STUDS = 16 -- one gray + one black square per 16 studs

local function hide(part: Instance)
	if part:IsA("BasePart") then
		part.Transparency = 1
	end
end

local function dressBurrow(gray: Folder)
	local dome = gray:FindFirstChild("Burrow") :: BasePart?
	local mesh = PropMesh.get("Burrow")
	if not dome or not mesh then
		return
	end
	mesh.Name = "BurrowMesh"
	mesh:PivotTo(CFrame.new(dome.Position.X, 0, dome.Position.Z))
	mesh.Parent = gray
	hide(dome)
	for _, name in { "HoleEast", "HoleWest" } do
		local h = gray:FindFirstChild(name)
		if h then
			hide(h)
		end
	end
end

local function dressShop(shop: BasePart?, cart: string)
	local mesh = PropMesh.get(cart)
	if not shop or not mesh then
		return
	end
	mesh.Name = cart
	-- the cart's front (-Z) is the shop's front, its wheels on the ground under the box
	mesh:PivotTo(shop.CFrame * CFrame.new(0, -shop.Size.Y / 2, 0))
	mesh.Parent = shop.Parent
	hide(shop)
	local label = shop:FindFirstChild("Label")
	if label and label:IsA("BillboardGui") then
		label.StudsOffset = Vector3.new(0, 9.5, 0) -- above the cart roof
	end
end

local function checkerGround()
	local base = workspace:FindFirstChild("Baseplate") :: BasePart?
	local tex = PropMesh.textureId("GroundChecker.png")
	if not base or not tex then
		return
	end
	for _, c in base:GetChildren() do
		if c:IsA("Texture") then
			c:Destroy()
		end
	end
	local t = Instance.new("Texture")
	t.Name = "Checker"
	t.Face = Enum.NormalId.Top
	t.Texture = tex
	t.StudsPerTileU = CHECKER_STUDS
	t.StudsPerTileV = CHECKER_STUDS
	t.Parent = base
end

function Scenery.start()
	local gray = workspace:WaitForChild("GrayBox")
	dressBurrow(gray:WaitForChild("BeaverBurrow"))
	local market = gray:WaitForChild("Market")
	dressShop(market:FindFirstChild("DecorationsShop") :: BasePart?, "DecorationsCart")
	dressShop(market:FindFirstChild("WeaponsShop") :: BasePart?, "WeaponsCart")
	local ok, snowy = pcall(Snow.start, gray)
	if not ok then
		warn("[Scenery] snow failed: " .. tostring(snowy))
	end
	if not (ok and snowy) then
		checkerGround()
	end
end

return Scenery
