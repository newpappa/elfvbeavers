-- The King Beaver runs a trading desk on the south side of the burrow (core loop #10), the
-- side with no door, facing the Decorations cart. Chop your own tree with an Axe, carry it
-- here, and he buys it for far more than it pays per round (Config.CashInCoinsPerFoot). Its
-- decorations go to your bag when you sell. He stands up on his hind legs behind his desk,
-- front paws on top (art/beaver/build_king.py), in a Santa hat (art/props SantaHat), with a
-- "WILL BUY TREES" sign on the desk front (art/props KingDesk).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local InsertService = game:GetService("InsertService")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Plots = require(script.Parent.Plots)
local Beavers = require(script.Parent.Beavers)
local PropMesh = require(script.Parent.PropMesh)
local Remotes = require(script.Parent.Remotes)
local Weapons = require(script.Parent.Weapons)
local Coins = require(script.Parent.Coins)
local Players = game:GetService("Players")

local KingBeaver = {}

local FACING = Vector3.new(0, 0, -1) -- out of the doorless south side, toward the Decorations cart
local DESK_FROM_CENTER = 24.7 -- desk centre, studs out from the burrow centre
local DESK = Vector3.new(8, 3, 3) -- the Blender desk: width, height, depth
local SPAWN_BESIDE_DESK = 11 -- the elf spawn sits this far to the King's side of the desk
local KING_BEHIND_DESK = 2.0 -- his feet are this far behind the desk's back edge (art/beaver/build_king.py DESK_BACK)
-- Santa hat on his head, from the posed head in build_king.py (studs: up, forward)
local HAT_SCALE = 2.2
local HAT_UP = 9.05
local HAT_FORWARD = 0.9
local HAT_TILT = math.rad(-12) -- tipped back a little
-- The mesh is exported at beaver scale 1.35 (build_king.py SCALE); in game he's shrunk to
-- beaver scale 1.0, just a bit bigger than Dad (0.9). He shrinks about the point where his
-- paws rest on the desk, so they stay on it (his feet lift a little, hidden behind the desk).
local KING_SIZE = 1.0 / 1.35

-- The standing King (art/beaver/build_king.py): a static mesh in studs, feet on the ground at
-- its origin, painted with the beaver's own palette texture.
local function standingKing(): MeshPart?
	local lib = ReplicatedStorage.Shared:FindFirstChild("AssetLibrary")
	local mod = lib and lib:FindFirstChild("beaver")
	local ok, ids = pcall(require, mod)
	if not ok or not ids then
		return nil
	end
	local function id(file: string): number?
		local v = ids[file]
		return v and tonumber(string.match(tostring(v), "%d+"))
	end
	local meshId = id("KingBeaver.fbx")
	if not meshId then
		return nil
	end
	local ok2, res = pcall(InsertService.LoadAsset, InsertService, meshId)
	local found = ok2 and res and res:FindFirstChildWhichIsA("MeshPart", true)
	if not found then
		warn("[KingBeaver] couldn't load the standing King: " .. tostring(res))
		return nil
	end
	local mesh = found:Clone()
	res:Destroy()
	mesh.Anchored = true
	mesh.CanCollide = false
	mesh.CanTouch = false
	mesh.CanQuery = false
	-- the FBX importer folds a 90 deg turn into the pivot; keep the point, drop the turn
	mesh.PivotOffset = CFrame.new(mesh.PivotOffset.Position)
	local tex = id("BeaverPaint.png")
	if tex then
		mesh.TextureID = "rbxassetid://" .. tex
	end
	return mesh
end

local function deskSign(desk: BasePart, cf: CFrame)
	local face = Instance.new("Part")
	face.Name = "Sign"
	face.Size = Vector3.new(7.4, 2.3, 0.05)
	face.Transparency = 1
	face.Anchored = true
	face.CanCollide = false
	face.CanQuery = false
	face.CanTouch = false
	-- just in front of the desk's front panel (desk front faces -Z)
	face.CFrame = cf * CFrame.new(0, 1.35, -DESK.Z / 2 - 0.02)
	face.Parent = desk

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.LightInfluence = 0.25
	gui.Parent = face
	local function line(text: string, y: number, h: number, color: Color3)
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1
		t.Size = UDim2.fromScale(0.94, h)
		t.Position = UDim2.fromScale(0.03, y)
		t.Font = Enum.Font.FredokaOne
		t.TextScaled = true
		t.Text = text
		t.TextColor3 = color
		t.TextStrokeColor3 = Color3.fromRGB(58, 34, 18)
		t.TextStrokeTransparency = 0
		t.Parent = gui
	end
	line("WILL BUY TREES", 0.06, 0.42, Color3.fromRGB(255, 243, 214))
	line("FOR $$$", 0.5, 0.3, Color3.fromRGB(255, 205, 60))
	line(`{Config.CashInCoinsPerFoot} coins a foot - chop yours with an Axe`, 0.8, 0.15, Color3.fromRGB(255, 243, 214))
end

function KingBeaver.start()
	local folder = workspace:WaitForChild("GrayBox"):WaitForChild("BeaverBurrow")
	for _, name in { "KingBeaver", "KingDesk" } do
		local old = folder:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
	local burrowCenter = (folder:WaitForChild("Burrow") :: BasePart).Position * Vector3.new(1, 0, 1)
	local deskAt = burrowCenter + FACING * DESK_FROM_CENTER
	-- the elf spawn pad goes invisible, beside the King's desk (elves are placed by
	-- Plots.spawnCFrame anyway; this is only where Roblox first drops them)
	local spawn = workspace.GrayBox:FindFirstChild("ElfSpawn") :: SpawnLocation?
	if spawn then
		local at = deskAt + FACING:Cross(Vector3.yAxis) * SPAWN_BESIDE_DESK
		spawn.Position = Vector3.new(at.X, spawn.Position.Y, at.Z)
		spawn.Transparency = 1
		spawn.CanCollide = false
		spawn.CanQuery = false
		for _, d in spawn:GetChildren() do
			if d:IsA("Decal") then
				d.Transparency = 1
			end
		end
	end

	local feet = deskAt - FACING * (DESK.Z / 2 + KING_BEHIND_DESK)
	local king = Instance.new("Model")
	king.Name = "KingBeaver"
	local body = standingKing()
	if body then
		body.Name = "Body"
		body.Parent = king
		king.PrimaryPart = body
		-- the mesh's origin is between his feet; stand him there, facing the desk
		body:PivotTo(CFrame.lookAt(feet, feet + FACING))
	else
		-- no standing mesh: the regular (four-legged) beaver, sitting behind the desk
		local fallback = Beavers.buildModel(1.6)
		fallback:SetAttribute("Gait", "FastWalk")
		local at = burrowCenter + FACING * 14.5 + Vector3.new(0, 2.4, 0)
		fallback:PivotTo(CFrame.lookAt(at, at + FACING))
		fallback.Parent = king
	end
	local hat = PropMesh.get("SantaHat")
	if hat and body then
		PropMesh.scale(hat, HAT_SCALE)
		local at = feet + Vector3.new(0, HAT_UP, 0) + FACING * HAT_FORWARD
		hat.Name = "SantaHat"
		hat:PivotTo(CFrame.lookAt(at, at + FACING) * CFrame.Angles(HAT_TILT, 0, 0))
		hat.Parent = king
	elseif hat then
		hat:Destroy()
	end
	if body then
		local paws = feet + FACING * KING_BEHIND_DESK + Vector3.new(0, DESK.Y, 0)
		king.WorldPivot = CFrame.lookAt(paws, paws + FACING)
		king:ScaleTo(KING_SIZE)
	end
	king.Parent = folder

	-- his desk, paws resting on top
	local deskCf = CFrame.lookAt(deskAt, deskAt + FACING)
	local desk = PropMesh.get("KingDesk")
	if not desk then -- gray box fallback
		local p = Instance.new("Part")
		p.Size = DESK
		p.Color = Color3.fromRGB(140, 95, 60)
		p.Anchored = true
		p.PivotOffset = CFrame.new(0, -DESK.Y / 2, 0)
		desk = p :: any
	end
	local deskPart = desk :: BasePart
	deskPart.Name = "KingDesk"
	deskPart:PivotTo(deskCf)
	deskPart.CanCollide = true
	deskPart.CanQuery = true
	deskPart.Parent = folder
	deskSign(deskPart, deskCf)

	local att = Instance.new("Attachment")
	att.Name = "SellPoint"
	att.Parent = deskPart
	att.WorldPosition = deskAt + FACING * (DESK.Z / 2 + 1.5) + Vector3.new(0, 2.5, 0)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "SellLog"
	prompt:SetAttribute("Action", "SellLog")
	prompt.ActionText = "Sell your tree"
	prompt.ObjectText = "King Beaver"
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = Config.KingBeaverRange
	prompt.RequiresLineOfSight = false
	prompt.Parent = att
	prompt.Triggered:Connect(function(player)
		local coins = Plots.sellLog(player)
		if coins > 0 then
			Remotes.Banner:FireClient(player, "Sold!", `+{coins} coins`)
		end
	end)

	-- The Axe is only sold here. The client shows the King's offer when this prompt is
	-- triggered (only to elves with a planted tree and no axe) and answers with BuyAxe.
	local axePrompt = Instance.new("ProximityPrompt")
	axePrompt.Name = "BuyAxe"
	axePrompt:SetAttribute("Action", "BuyAxe")
	axePrompt.ActionText = "Buy an axe"
	axePrompt.ObjectText = "King Beaver"
	axePrompt.KeyboardKeyCode = Enum.KeyCode.E
	axePrompt.HoldDuration = 0
	axePrompt.MaxActivationDistance = Config.KingBeaverRange
	axePrompt.RequiresLineOfSight = false
	axePrompt.Parent = att

	local sellPoint = att.WorldPosition
	Remotes.BuyAxe.OnServerEvent:Connect(function(player)
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if not root or player:GetAttribute("Role") == "Beaver" or player.Character:GetAttribute("Ragdolled") then
			return
		end
		local d = Vector3.new(root.Position.X - sellPoint.X, 0, root.Position.Z - sellPoint.Z)
		if d.Magnitude > Config.KingBeaverRange + 6 or Weapons.has(player, "axe") then
			return
		end
		local plot = KingBeaver.plotOf(player)
		if not plot then
			return
		end
		local def = Weapons.def("Axe")
		if not Coins.spend(player, def.price) then
			return
		end
		Weapons.giveClub(player, "Axe")
		-- chevrons on the ground lead to your tree (then, once it's chopped, back here)
		player:SetAttribute("GuideTarget", Plots.center(plot))
	end)

	-- The guide follows the log: carrying your chopped tree points you back to the desk,
	-- and it's done once the log leaves your hands (sold, or dropped by a ragdoll).
	local function watch(player: Player)
		local last = player:GetAttribute("Holding") or ""
		player:GetAttributeChangedSignal("Holding"):Connect(function()
			local now = player:GetAttribute("Holding") or ""
			if now == "Log" then
				player:SetAttribute("GuideTarget", sellPoint)
			elseif last == "Log" then
				player:SetAttribute("GuideTarget", nil)
			end
			last = now
		end)
		player:GetAttributeChangedSignal("Role"):Connect(function()
			if player:GetAttribute("Role") == "Beaver" then
				player:SetAttribute("GuideTarget", nil)
			end
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
end

-- The plot with this player's planted tree, if any.
function KingBeaver.plotOf(player: Player): Model?
	for _, plot in Plots.all() do
		if plot:GetAttribute("Owner") == player.Name and Plots.treeOn(plot) then
			return plot
		end
	end
	return nil
end

return KingBeaver
