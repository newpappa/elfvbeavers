-- The map grows with the server, so a quiet one doesn't feel empty: it starts with the rings
-- clustered round the Decorations cart (Plots opens slots outward from it, one per elf). The
-- Weapons cart on the far side only opens once a ring opens on its half of the circle, so
-- there's always a cart near the newest players, and it closes again if those rings all close.
-- Snow drifts are always down round whatever rings and carts are open (Snow.enableDrifts).
local Plots = require(script.Parent.Plots)
local Shops = require(script.Parent.Shops)
local Snow = require(script.Parent.Snow)

local Crowd = {}

local FAR_SHOP = "WeaponsShop"
local NEAR_SHOP = "DecorationsShop"

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- True when an open ring is closer to the far cart than to the near one (ties stay near).
local function farRingOpen(): boolean
	local market = workspace.GrayBox.Market
	local far = market:FindFirstChild(FAR_SHOP) :: BasePart?
	local near = market:FindFirstChild(NEAR_SHOP) :: BasePart?
	if not (far and near) then
		return true
	end
	for _, plot in Plots.all() do
		local pad = plot:FindFirstChild("Pad") :: BasePart?
		local at = flat(if pad then pad.Position else plot:GetPivot().Position)
		if (at - flat(far.Position)).Magnitude < (at - flat(near.Position)).Magnitude - 1 then
			return true
		end
	end
	return false
end

local function check()
	local want = farRingOpen()
	if want ~= Shops.isOpen(FAR_SHOP) then
		Shops.setOpen(FAR_SHOP, want)
	end
end

function Crowd.start()
	local gray = workspace:WaitForChild("GrayBox")
	Shops.setOpen(NEAR_SHOP, true)
	Shops.setOpen(FAR_SHOP, false)
	check()
	Snow.enableDrifts(gray)
	local plots = gray:WaitForChild("Plots")
	plots.ChildAdded:Connect(check)
	plots.ChildRemoved:Connect(check)
end

return Crowd
