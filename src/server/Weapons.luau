-- Weapons live in the normal Roblox hotbar (Config.Clubs). Core loop #5: everything
-- bought at the shop is consumable, so the shop trip (leaving your tree) is a choice you
-- keep making. Every elf always has the Stick, which never breaks.
--   club  - bonk; `durability` hits that land, then it breaks
--   wand  - Ice Wand: `charges` shots that freeze a beaver (bonk a frozen one to shatter it)
--   bomb  - Time Bomb: drop it, it goes off after `fuse` seconds (single use, spares trees)
--   coal  - feed your own train: it runs and knocks out beavers for `burn` seconds
--   axe   - chop down your own tree to sell it to the King Beaver (single use)
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local Carry = require(script.Parent.Carry)
local Events = require(script.Parent.Events)
local PropMesh = require(script.Parent.PropMesh)
local Remotes = require(script.Parent.Remotes)
local Fx = require(script.Parent.Fx)

local Weapons = {}

-- Effects are wired up from init (they live in modules that would make require cycles here):
--   hit(hitter, origin, look, def) -> number hit     freeze(hitter, origin, look, def) -> bool
--   blast(hitter, pos, radius) -> number             coal(player) -> bool    chop(player) -> bool
local handlers: { [string]: { (...any) -> any } } = { hit = {}, freeze = {}, blast = {}, coal = {}, chop = {} }

function Weapons.on(kind: string, handler: (...any) -> any)
	table.insert(handlers[kind], handler)
end

-- (old name, kept for the club handlers)
function Weapons.onHit(handler: (any, Vector3, Vector3, any) -> number)
	Weapons.on("hit", handler)
end

local function call(kind: string, ...): (number, boolean)
	local total, any = 0, false
	for _, h in handlers[kind] do
		local ok, res = pcall(h, ...)
		if not ok then
			warn("[Weapons]", kind, res)
		elseif typeof(res) == "number" then
			total += res
			any = any or res > 0
		elseif res == true then
			total += 1
			any = true
		end
	end
	return total, any
end

function Weapons.def(id: string): any
	return Events.find(Config.Clubs, id) or Config.Clubs[2]
end

-- One club swing: knock anything in front of origin. Returns how many it hit.
function Weapons.swing(hitter: any, origin: Vector3, look: Vector3, def: any): number
	return (call("hit", hitter, origin, look, def))
end

local function grips(def: any): (CFrame, CFrame)
	local rest = CFrame.new(0, -def.length / 2 + 0.6, 0)
	return rest, rest * CFrame.Angles(math.rad(-90), 0, 0)
end

function Weapons.swingAnim(tool: Tool)
	local def = Weapons.def(tool:GetAttribute("ClubId") or "Club")
	local rest, swing = grips(def)
	tool.Grip = swing
	task.delay(0.2, function()
		tool.Grip = rest
	end)
end

local function toast(player: Player, text: string)
	Remotes.Toast:FireClient(player, text)
end

local function usesLeft(tool: Tool): number?
	return tool:GetAttribute("Uses")
end

local function label(tool: Tool, def: any)
	local n = usesLeft(tool)
	tool.Name = if n then `{def.name} ({n})` else def.name
end

-- Spend one use; the tool breaks when it runs out (and the Stick comes back out).
local function useUp(player: Player, tool: Tool, def: any)
	local n = usesLeft(tool)
	if not n then
		return
	end
	n -= 1
	tool:SetAttribute("Uses", n)
	label(tool, def)
	if n <= 0 then
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local wasHeld = character ~= nil and tool.Parent == character
		tool:Destroy()
		if def.kind == "club" or def.kind == "wand" then
			toast(player, `Your {def.name} {def.kind == "club" and "broke" or "is out of charges"}!`)
		end
		-- back to the Stick, so you're never empty-handed
		local backpack = player:FindFirstChildOfClass("Backpack")
		local stick = backpack and backpack:FindFirstChild("Stick")
		if wasHeld and humanoid and stick and Carry.kind(player) == "" then
			humanoid:EquipTool(stick)
		end
	end
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

-- A little ice bolt flying from the player toward where the wand points.
local function iceBolt(from: Vector3, to: Vector3)
	local p = Instance.new("Part")
	p.Shape = Enum.PartType.Ball
	p.Size = Vector3.new(1.2, 1.2, 1.2)
	p.Material = Enum.Material.Neon
	p.Color = Color3.fromRGB(140, 210, 255)
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.Position = from
	p.Parent = workspace
	local tween = TweenService:Create(p, TweenInfo.new(0.18), { Position = to })
	tween:Play()
	tween.Completed:Once(function()
		p:Destroy()
	end)
end

local function dropBomb(player: Player, def: any, at: Vector3)
	local bomb = PropMesh.get("TimeBomb") or Instance.new("Part")
	if bomb:IsA("Part") then
		bomb.Shape = Enum.PartType.Ball
		bomb.Size = Vector3.new(2, 2, 2)
		bomb.Color = def.color
	end
	bomb.Name = "TimeBomb"
	bomb.Anchored = true
	bomb.CanCollide = false
	bomb.Position = at + Vector3.new(0, 1, 0)
	bomb.Parent = workspace
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 60, 40)
	light.Range = 8
	light.Parent = bomb
	task.spawn(function()
		local t0 = os.clock()
		while os.clock() - t0 < def.fuse do
			light.Enabled = not light.Enabled
			Fx.pop(bomb, tostring(math.ceil(def.fuse - (os.clock() - t0))), Color3.fromRGB(255, 90, 60))
			task.wait(math.max(0.12, 0.5 * (1 - (os.clock() - t0) / def.fuse)))
		end
		local pos = bomb.Position
		bomb:Destroy()
		local e = Instance.new("Explosion")
		e.Position = pos
		e.BlastRadius = 0 -- visual only: the bomb never hurts elves or trees
		e.BlastPressure = 0
		e.DestroyJointRadiusPercent = 0
		e.Parent = workspace
		local n = call("blast", player, pos, def.radius)
		if player.Parent and n > 0 then
			toast(player, `BOOM! {n} beaver{n == 1 and "" or "s"} knocked out`)
		end
	end)
end

local function activate(player: Player, tool: Tool, def: any)
	local character = player.Character
	local root = rootOf(player)
	if not root or (character and character:GetAttribute("Ragdolled")) then
		return
	end
	local look = root.CFrame.LookVector
	if def.kind == "club" then
		Weapons.swingAnim(tool)
		local hits = Weapons.swing(player, root.Position, look, def)
		if hits > 0 then
			useUp(player, tool, def)
		end
	elseif def.kind == "wand" then
		Weapons.swingAnim(tool)
		iceBolt(root.Position + look * 2, root.Position + look * def.range * 0.5)
		call("freeze", player, root.Position, look, def)
		useUp(player, tool, def) -- every shot costs a charge
	elseif def.kind == "bomb" then
		dropBomb(player, def, Vector3.new(root.Position.X, 0, root.Position.Z) + look * 3)
		useUp(player, tool, def)
	elseif def.kind == "coal" then
		local _, ok = call("coal", player)
		if ok then
			useUp(player, tool, def)
		else
			toast(player, "Stand by your own train to shovel in the coal")
		end
	elseif def.kind == "axe" then
		Weapons.swingAnim(tool)
		tool.Parent = player:FindFirstChildOfClass("Backpack") -- put it away: you're about to carry a tree
		local _, ok = call("chop", player)
		if ok then
			useUp(player, tool, def)
			toast(player, "Carry it to the King Beaver on the burrow to sell it!")
		else
			toast(player, "Stand next to your own tree to chop it down")
		end
	end
end

function Weapons.makeClub(def: any): Tool
	local tool = Instance.new("Tool")
	tool:SetAttribute("ClubId", def.id)
	tool:SetAttribute("IsClub", def.kind == "club")
	tool:SetAttribute("Kind", def.kind)
	local uses = def.durability or def.charges or (if def.free then nil else 1)
	if uses then
		tool:SetAttribute("Uses", uses)
	end
	label(tool, def)
	tool.ToolTip = def.blurb or def.name
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool.Grip = (grips(def))

	local mesh = PropMesh.get(def.id) -- Blender prop (art/props): grip end at the bottom, def.length tall
	if mesh then
		mesh.Name = "Handle"
		mesh.Anchored = false
		mesh.CanCollide = false
		mesh.Massless = true
		mesh.Parent = tool
	end

	local thick = 0.5 + def.length * 0.08
	local handle = if mesh then nil else Instance.new("Part")
	if handle then
		handle.Name = "Handle"
		handle.Size = Vector3.new(thick, def.length, thick)
		handle.Color = def.color
		handle.Material = if def.kind == "wand" then Enum.Material.Neon else Enum.Material.SmoothPlastic
		handle.CanCollide = false
		handle.Massless = true
		handle.Parent = tool
		local head = Instance.new("Part")
		head.Name = "ClubHead"
		head.Size = if def.kind == "axe" then Vector3.new(0.4, 1.4, 1.8) else Vector3.new(thick * 1.7, def.length * 0.4, thick * 1.7)
		head.Color = if def.kind == "axe" then Color3.fromRGB(190, 195, 205) else def.color
		head.Material = Enum.Material.SmoothPlastic
		head.CanCollide = false
		head.Massless = true
		head.CFrame = handle.CFrame * CFrame.new(0, def.length / 2, if def.kind == "axe" then -0.7 else 0)
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = head
		weld.Parent = head
		head.Parent = tool
	end

	local last = 0
	tool.Activated:Connect(function()
		local character = tool.Parent
		local player = character and Players:GetPlayerFromCharacter(character)
		if not player or os.clock() - last < (def.cooldown or 0.5) then
			return
		end
		last = os.clock()
		activate(player, tool, def)
	end)
	return tool
end

-- Bought at the shop: into the hotbar, equipped straight away if your hands are free.
function Weapons.giveClub(player: Player, id: string)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack then
		return
	end
	local club = Weapons.makeClub(Weapons.def(id))
	club.Parent = backpack
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and Carry.kind(player) == "" then
		humanoid:EquipTool(club)
	end
	Events.fire(player, "GotClub", id)
end

-- A tool of this kind ("coal", "bomb"...) in the player's hands or hotbar.
local function findKind(player: Player, kind: string): Tool?
	for _, holder in { player.Character, player:FindFirstChildOfClass("Backpack") } do
		if holder then
			for _, t in holder:GetChildren() do
				if t:IsA("Tool") and t:GetAttribute("Kind") == kind then
					return t
				end
			end
		end
	end
	return nil
end

function Weapons.has(player: Player, kind: string): boolean
	return findKind(player, kind) ~= nil
end

-- Spend one use of a tool of this kind without swinging it (the train's coal prompt).
function Weapons.useOne(player: Player, kind: string)
	local tool = findKind(player, kind)
	if tool then
		useUp(player, tool, Weapons.def(tool:GetAttribute("ClubId")))
	end
end

-- Every elf has the Stick (never breaks). Called on spawn.
function Weapons.giveStarter(player: Player)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not backpack then
		return
	end
	for _, holder in { backpack, player.Character } do
		if holder then
			for _, t in holder:GetChildren() do
				if t:IsA("Tool") and t:GetAttribute("ClubId") == "Stick" then
					return
				end
			end
		end
	end
	Weapons.makeClub(Weapons.def("Stick")).Parent = backpack
end

return Weapons
