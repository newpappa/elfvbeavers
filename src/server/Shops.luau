-- Combo shops (core loop #7). Both carts, one at the centre of each crescent, sell
-- everything: one window, Weapons and Decorations tabs. Every purchase needs you
-- standing at a cart, so restocking means leaving your tree (core loop #5).
-- Decorations are big and carried by hand back to your tree.
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local Carry = require(script.Parent.Carry)
local Coins = require(script.Parent.Coins)
local Plots = require(script.Parent.Plots)
local Weapons = require(script.Parent.Weapons)
local Remotes = require(script.Parent.Remotes)
local Events = require(script.Parent.Events)
local Snow = require(script.Parent.Snow)

local Shops = {}

local function shopPrompt(shop: BasePart, action: string, text: string): ProximityPrompt
	for _, old in shop:GetChildren() do
		if old:IsA("Attachment") then
			old:Destroy()
		end
	end
	local att = Instance.new("Attachment")
	att.Name = action .. "Point"
	att.Position = Vector3.new(0, 0, -shop.Size.Z / 2 - 1) -- in front of the cart
	att.Parent = shop
	local p = Instance.new("ProximityPrompt")
	p.Name = action
	p:SetAttribute("Action", action)
	p:SetAttribute("CardLift", 3) -- the point is at cart-wheel height: float its prompt card up to eye level
	p.ActionText = text
	p.ObjectText = "Press E"
	p.KeyboardKeyCode = Enum.KeyCode.E
	p.HoldDuration = 0
	p.MaxActivationDistance = 14
	p.RequiresLineOfSight = false
	p.Parent = att
	return p
end

-- Where to stand to shop.
function Shops.frontOf(name: string): Vector3
	local shop = workspace.GrayBox.Market:FindFirstChild(name) :: BasePart
	return (shop.CFrame * CFrame.new(0, 0, -shop.Size.Z / 2 - 4)).Position
end

local CARTS = { "DecorationsShop", "WeaponsShop" }
-- the Blender cart and the pad under each shop box (Scenery / the place file)
local DRESSING = {
	DecorationsShop = { cart = "DecorationsCart", pad = "DecorationsPad" },
	WeaponsShop = { cart = "WeaponsCart", pad = "WeaponsPad" },
}
local closed: { [string]: boolean } = {}
local parked: { [string]: Instance } = {} -- a closed cart's mesh, out of the world

local function isOpen(name: string): boolean
	return not closed[name]
end
Shops.isOpen = isOpen

-- Opens or closes a cart: a closed one vanishes (mesh, pad, label, prompt, collision) and is
-- skipped by nearShop / nearestCart. The client reads the shop part's "Closed" attribute.
function Shops.setOpen(name: string, open: boolean)
	local market = workspace.GrayBox.Market
	local shop = market:FindFirstChild(name) :: BasePart?
	if not shop then
		return
	end
	closed[name] = not open or nil
	shop:SetAttribute("Closed", not open)
	shop.CanCollide = open
	for _, d in shop:GetDescendants() do
		if d:IsA("ProximityPrompt") or d:IsA("BillboardGui") then
			d.Enabled = open
		end
	end
	local dressing = DRESSING[name]
	local cart = market:FindFirstChild(dressing.cart) or parked[dressing.cart]
	if cart then
		parked[dressing.cart] = if open then nil else cart
		cart.Parent = if open then market else nil
	end
	local pad = market:FindFirstChild(dressing.pad) :: BasePart?
	if pad then
		pad.Transparency = if open then 0 else 1
		pad.CanCollide = open
	end
	Snow.setShop(name, open)
end

-- Standing at an open cart.
function Shops.nearShop(player: Player): boolean
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return false
	end
	for _, name in CARTS do
		local p = Shops.frontOf(name)
		if isOpen(name) and (Vector3.new(root.Position.X, 0, root.Position.Z) - Vector3.new(p.X, 0, p.Z)).Magnitude <= Config.DecorationShopRange then
			return true
		end
	end
	return false
end
Shops.nearDecorations = Shops.nearShop -- (old name)

-- The open cart closest to a spot (where to send someone to shop).
function Shops.nearestCart(pos: Vector3): string
	local best, bestDist = CARTS[1], math.huge
	for _, name in CARTS do
		local p = Shops.frontOf(name)
		local d = (Vector3.new(pos.X, 0, pos.Z) - Vector3.new(p.X, 0, p.Z)).Magnitude
		if isOpen(name) and d < bestDist then
			best, bestDist = name, d
		end
	end
	return best
end

-- Which tab a cart opens on: the tutorial's current lesson, else the cart's own.
local function tabFor(player: Player, default: string): string
	local step = player:GetAttribute("TutorialStep") or 0
	if step == 2 then
		return "Decorations"
	elseif step == 4 then
		return "Clubs"
	end
	return default
end

local function toast(player: Player, text: string)
	Remotes.Toast:FireClient(player, text)
end

local function buy(player: Player, kind: any, id: any)
	if typeof(kind) ~= "string" or typeof(id) ~= "string" then
		return
	end
	if player:GetAttribute("Role") == "Beaver" then
		return
	end
	if player.Character and player.Character:GetAttribute("Ragdolled") then
		return
	end
	if not Shops.nearShop(player) then
		toast(player, "Go to a shop cart to buy that")
		return
	end
	if kind == "Clubs" then
		local def = Events.find(Config.Clubs, id)
		if not def or def.free or def.kind == "axe" then -- (the Axe is sold by the King Beaver)
			return
		end
		if not Coins.spend(player, def.price) then
			toast(player, "Not enough coins")
			return
		end
		Weapons.giveClub(player, def.id)
	elseif kind == "Decorations" then
		local def = Events.find(Config.Decorations, id)
		if not def then
			return
		end
		if Carry.kind(player) ~= "" then
			toast(player, "Your hands are full")
			return
		end
		if not Coins.spend(player, def.price) then
			toast(player, "Not enough coins")
			return
		end
		local item = Plots.makeDecoration(def.id)
		if Carry.hold(player, item, "Decoration", Vector3.new(0, 0.4, -1.6)) then
			Events.fire(player, "GotDecoration", def.id)
		else
			item:Destroy()
			Coins.add(player, def.price)
		end
	end
end

function Shops.start()
	local market = workspace:WaitForChild("GrayBox"):WaitForChild("Market")
	local deco = market:WaitForChild("DecorationsShop") :: BasePart
	local weapons = market:WaitForChild("WeaponsShop") :: BasePart
	-- both carts sell everything, so both float the same sign
	for _, cart in { deco, weapons } do
		local label = cart:FindFirstChild("Label")
		local text = label and label:FindFirstChildOfClass("TextLabel")
		if text then
			text.Text = "Shop"
		end
	end

	shopPrompt(deco, "OpenDecorations", "Shop").Triggered:Connect(function(player)
		Remotes.OpenShop:FireClient(player, tabFor(player, "Decorations"))
	end)
	shopPrompt(weapons, "OpenClubs", "Shop").Triggered:Connect(function(player)
		Remotes.OpenShop:FireClient(player, tabFor(player, "Clubs"))
	end)
	Remotes.Buy.OnServerEvent:Connect(buy)
end

return Shops
