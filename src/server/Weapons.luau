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
local Sounds = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Sounds"))

local Weapons = {}

-- Effects are wired up from init (they live in modules that would make require cycles here):
--   hit(hitter, origin, look, def) -> number hit     freeze(hitter, at, def) -> bool (the target at `at`)
--   blast(hitter, pos, radius) -> number             coal(player) -> bool    chop(player) -> bool
--   targets(hitter) -> { Vector3 }  everything the Ice Wand can freeze right now (its body centre)
local handlers: { [string]: { (...any) -> any } } = { hit = {}, freeze = {}, blast = {}, coal = {}, chop = {}, targets = {} }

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

-- Ice Wand aim (forgiving): of everything freezable within reach of the player, the one
-- closest to the clicked / tapped ray, allowing a miss of WAND_SLACK studs plus WAND_SPREAD
-- per stud of distance from the camera. Clicking the ground beside a beaver counts too.
local WAND_SLACK = 4
local WAND_SPREAD = 0.12
local WAND_REACH = 1.35 -- share of def.range: a bit more than the listed range
local function wandTarget(player: Player, from: Vector3, rayOrigin: Vector3, rayDir: Vector3, def: any): Vector3?
	local reach = def.range * WAND_REACH
	local best, bestScore = nil, math.huge
	for _, h in handlers.targets do
		local ok, list = pcall(h, player)
		if ok and typeof(list) == "table" then
			for _, pos in list do
				local flatDist = Vector3.new(pos.X - from.X, 0, pos.Z - from.Z).Magnitude
				local along = (pos - rayOrigin):Dot(rayDir)
				if flatDist <= reach and along > 0 then
					local miss = (pos - (rayOrigin + rayDir * along)).Magnitude
					local slack = WAND_SLACK + WAND_SPREAD * along
					if miss <= slack and miss / slack < bestScore then
						best, bestScore = pos, miss / slack
					end
				end
			end
		end
	end
	return best
end

-- Fired from the client when an equipped Ice Wand is clicked / tapped.
local lastWand: { [Player]: number } = {}
local function fireWand(player: Player, rayOrigin: any, rayDir: any)
	if typeof(rayOrigin) ~= "Vector3" or typeof(rayDir) ~= "Vector3" or rayDir.Magnitude < 0.01 then
		return
	end
	rayDir = rayDir.Unit
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	local root = rootOf(player)
	if not tool or tool:GetAttribute("Kind") ~= "wand" or not root or character:GetAttribute("Ragdolled") then
		return
	end
	local def = Weapons.def(tool:GetAttribute("ClubId"))
	if os.clock() - (lastWand[player] or 0) < (def.cooldown or 0.5) then
		return
	end
	lastWand[player] = os.clock()
	-- the camera can be anywhere near the player, never far away
	if (rayOrigin - root.Position).Magnitude > 80 then
		rayOrigin = root.Position + Vector3.new(0, 4, 0)
	end
	Weapons.swingAnim(tool)
	local from = root.Position + Vector3.new(0, 1, 0)
	local at = wandTarget(player, root.Position, rayOrigin, rayDir, def)
	if at then
		-- face the shot
		local flatTo = Vector3.new(at.X, root.Position.Y, at.Z)
		if (flatTo - root.Position).Magnitude > 0.5 then
			root.CFrame = CFrame.lookAt(root.Position, flatTo)
		end
		iceBolt(from, at)
		call("freeze", player, at, def)
	else
		-- a miss: the bolt flies off toward where you clicked
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = { character :: Instance }
		local hit = workspace:Raycast(rayOrigin, rayDir * 300, params)
		local to = hit and hit.Position or rayOrigin + rayDir * 300
		local dir = to - from
		iceBolt(from, from + (if dir.Magnitude > 0.1 then dir.Unit else root.CFrame.LookVector) * math.min(dir.Magnitude, def.range))
	end
	useUp(player, tool, def) -- every shot costs a charge
end
Remotes.WandFire.OnServerEvent:Connect(fireWand)
Players.PlayerRemoving:Connect(function(player)
	lastWand[player] = nil
end)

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
	Sounds.at("SuperSeaUrchin_Loop", bomb, { loop = true }) -- the fuse (goes with the bomb)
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
		Sounds.at("Explosion", pos, { range = 200 })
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
		return -- aimed with the mouse / a tap: the client sends WandFire (fireWand above)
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
			useUp(player, tool, def) -- (chevrons lead the log to the King: KingBeaver)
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
	tool.ToolTip = ""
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
