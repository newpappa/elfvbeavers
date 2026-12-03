-- Playing as a beaver: the elf shrinks away in a poof and comes back as a
-- gray box beaver in the burrow. Beavers chew any planted tree they stand next
-- to, tip it over (coins, scaled by the tree's height) and drag it home to the
-- lodge while its owner chases them. Clubs send them flying and make them drop it.
-- The "Launch baby beaver" ability throws an NPC baby at any tree.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local Plots = require(script.Parent.Plots)
local Coins = require(script.Parent.Coins)
local Rounds = require(script.Parent.Rounds)
local Remotes = require(script.Parent.Remotes)
local Ragdoll = require(script.Parent.Ragdoll)
local Beavers = require(script.Parent.Beavers)
local Fx = require(script.Parent.Fx)
local Sounds = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Sounds"))
local Burrow = require(script.Parent.Burrow)

-- studs from a lodge hole (flat) that counts as dragging a stolen tree inside
local LODGE_REACH = 4.5
local Events = require(script.Parent.Events)

local PlayerBeavers = {}

-- member: Config.BeaverFamily entry; bonked: hit while its tree was still tipping over (it lets go)
type State = { hp: number, dragging: Model?, falling: boolean, bonked: boolean?, member: any, deliveredAt: number? }
local states: { [Player]: State } = {}


local stash = ServerStorage:FindFirstChild("ToolStash") or Instance.new("Folder")
stash.Name = "ToolStash"
stash.Parent = ServerStorage

-- Out of either burrow door, facing away from the burrow.
local function burrowSpawn(): CFrame
	local door = Burrow.randomDoor()
	local out = Burrow.outward(door)
	local at = door + out * 2 + Vector3.new(0, 3, 0)
	return CFrame.lookAt(at, at + out)
end

local function buildCharacter(player: Player, fam): Model
	local S = fam.Scale
	local m = Beavers.buildModel(S, nil, 0.4 + 1.5 * S) -- HipHeight + half the root part
	m:SetAttribute("Gait", fam.Gait)
	m.Name = player.Name
	m:SetAttribute("IsBeaver", true)

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(4, 3, 6) * S
	root.Transparency = 1
	root.CanCollide = true
	root.CFrame = CFrame.new()
	root.Parent = m
	for _, p in m:GetChildren() do
		if p:IsA("BasePart") and p ~= root then
			p.Anchored = false
			p.CanCollide = false
			p.Massless = true
			local w = Instance.new("WeldConstraint")
			w.Part0 = root
			w.Part1 = p
			w.Parent = p
		end
	end
	root.Anchored = false
	m.PrimaryPart = root

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15 -- so HipHeight is used
	humanoid.HipHeight = 0.4
	humanoid.RequiresNeck = false
	humanoid.WalkSpeed = fam.Speed
	humanoid.JumpPower = 40
	humanoid.DisplayName = `{player.DisplayName} Beaver`
	humanoid.Parent = m

	m:PivotTo(burrowSpawn())
	return m
end

local function stashTools(player: Player)
	local box = stash:FindFirstChild(tostring(player.UserId)) or Instance.new("Folder")
	box.Name = tostring(player.UserId)
	box.Parent = stash
	local backpack = player:FindFirstChildOfClass("Backpack")
	for _, holder in { backpack, player.Character } do
		if holder then
			for _, t in holder:GetChildren() do
				if t:IsA("Tool") then
					t.Parent = box
				end
			end
		end
	end
end

function PlayerBeavers.restoreTools(player: Player)
	local box = stash:FindFirstChild(tostring(player.UserId))
	local backpack = player:FindFirstChildOfClass("Backpack")
	if box and backpack then
		for _, t in box:GetChildren() do
			t.Parent = backpack
		end
	end
end

local function spawnBeaver(player: Player)
	local fam = Beavers.member(Config.PlayerBeaverMember) -- NPC waves still roll the whole family
	local m = buildCharacter(player, fam)
	m.Parent = workspace
	local old = player.Character
	player.Character = m
	if old and old ~= m then
		old:Destroy()
	end
	local root = m:FindFirstChild("HumanoidRootPart") :: BasePart
	root:SetNetworkOwner(player)
	-- died or reset while dragging a stolen tree: let it go so the chase can end
	local prev = states[player]
	if prev and prev.dragging then
		local tree = prev.dragging
		prev.dragging = nil
		Beavers.dropStolen(tree)
	end
	states[player] = { hp = Config.BeaverHits, dragging = nil, falling = false, member = fam }
	Remotes.Toast:FireClient(player, `You're a {fam.Name} beaver!`)
	Fx.poof(root.Position, Color3.fromRGB(140, 110, 80))
	local humanoid = m:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.Died:Connect(function()
		task.delay(2, function()
			if player.Parent and player:GetAttribute("Role") == "Beaver" and player.Character == m then
				spawnBeaver(player)
			end
		end)
	end)
end

-- Called when a beaver player's character got replaced some other way
-- (for example Roblox respawned them as their normal avatar).
function PlayerBeavers.respawn(player: Player)
	if player:GetAttribute("Role") == "Beaver" then
		spawnBeaver(player)
	end
end

function PlayerBeavers.transform(player: Player)
	if player:GetAttribute("Role") == "Beaver" then
		return
	end
	player:SetAttribute("AwaitingChoice", false)
	player:SetAttribute("Role", "Beaver")
	Events.fire(player, "BecameBeaver")
	stashTools(player)

	-- Shrink the elf away before their eyes.
	local old = player.Character
	local root = old and old:FindFirstChild("HumanoidRootPart") :: BasePart?
	if old and root then
		root.Anchored = true
		for i = 1, 12 do
			pcall(function()
				old:ScaleTo(math.max(0.05, 1 - i / 12))
			end)
			task.wait(0.04)
		end
		Fx.poof(root.Position, Color3.fromRGB(140, 110, 80))
		task.wait(0.15)
	end
	spawnBeaver(player)
	Remotes.Banner:FireClient(player, "You're a beaver!", "Chew elf trees and drag them home")
end

function PlayerBeavers.becomeElf(player: Player)
	if player:GetAttribute("Role") ~= "Beaver" then
		return
	end
	local st = states[player]
	if st and st.dragging then
		local tree = st.dragging
		st.dragging = nil
		Beavers.dropStolen(tree)
	end
	states[player] = nil
	player:SetAttribute("Role", "Elf")
	local character = player.Character
	if character then
		local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			Fx.poof(root.Position)
		end
	end
	player:LoadCharacter()
end

-- Positions of beaver players, for NPC elves to chase.
function PlayerBeavers.positions(): { Vector3 }
	local list = {}
	for player in states do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			table.insert(list, root.Position)
		end
	end
	return list
end

local function sendHome(player: Player, character: Model, root: BasePart)
	task.delay(1.6, function()
		if player.Character == character then
			Fx.poof(root.Position)
			root.CFrame = burrowSpawn()
			root.AssemblyLinearVelocity = Vector3.zero
			Remotes.Toast:FireClient(player, "Bonked! Back to the burrow")
		end
	end)
end

local function letGo(player: Player, st: State)
	if st.falling then
		st.bonked = true -- the tree is still tipping over: it won't pick it up
	end
	if st.dragging then
		local tree = st.dragging
		st.dragging = nil
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.WalkSpeed = st.member.Speed
		end
		Beavers.dropStolen(tree) -- a nearby NPC beaver may grab it and run
	end
end

local function unfreeze(character: Model)
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		root.Anchored = false
	end
	local ice = character:FindFirstChild("Ice")
	if ice then
		ice:Destroy()
	end
	character:SetAttribute("FrozenUntil", nil)
end

local function knockOut(player: Player, st: State, character: Model, root: BasePart, hitter: any)
	st.hp = Config.BeaverHits
	if typeof(hitter) == "Instance" and hitter:IsA("Player") then
		Coins.add(hitter, Config.BeaverBonkReward)
		Events.fire(hitter, "BonkedBeaver")
	end
	sendHome(player, character, root)
end

-- Club swing: launch beaver players in front of the swing. Returns how many it hit.
function PlayerBeavers.hit(hitter: any, origin: Vector3, look: Vector3, club: any): number
	local count = 0
	local range = club.range
	local power = club.knockback / 14
	local flatLook = Vector3.new(look.X, 0, look.Z)
	flatLook = flatLook.Magnitude > 0.01 and flatLook.Unit or Vector3.new(0, 0, -1)
	for player, st in states do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		-- a short grace period after each bonk so a beaver can't be juggled forever
		if root and not character:GetAttribute("Ragdolled") and (character:GetAttribute("BonkGraceUntil") or 0) < os.clock() then
			local d = Vector3.new(root.Position.X - origin.X, 0, root.Position.Z - origin.Z)
			local dist = d.Magnitude
			if dist < range and (dist < 3 or d.Unit:Dot(flatLook) > 0) then
				count += 1
				local push = dist > 0.1 and d.Unit or flatLook
				if (character:GetAttribute("FrozenUntil") or 0) > os.clock() then
					-- frozen solid: one bonk bursts them into ice chunks; they reappear at the burrow
					unfreeze(character)
					local show = Fx.shatter(character :: Model)
					Sounds.at("KilledAShark", root.Position, { speed = 1.15 })
					root.Anchored = true
					character:SetAttribute("BonkGraceUntil", os.clock() + 1.6 + Config.BeaverBonkGrace)
					letGo(player, st)
					knockOut(player, st, character :: Model, root, hitter)
					task.delay(1.7, function() -- just after sendHome moved them
						root.Anchored = false
						show()
					end)
					continue
				end
				st.hp -= 1
				Fx.pop(root, st.hp <= 0 and "KO!" or "BONK!")
				Sounds.at("KilledAShark", root.Position)
				character:SetAttribute("BonkGraceUntil", os.clock() + 1.4 + Config.BeaverBonkGrace)
				Ragdoll.apply(character :: Model, (push * 50 + Vector3.new(0, 40, 0)) * power, 1.4)
				letGo(player, st)
				if st.hp <= 0 then
					knockOut(player, st, character :: Model, root, hitter)
				end
			end
		end
	end
	return count
end

-- Beaver players the Ice Wand can freeze right now (Weapons.wandTarget).
local function freezableRoot(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root and (character:GetAttribute("FrozenUntil") or 0) < os.clock() and not character:GetAttribute("Ragdolled") then
		return root
	end
	return nil
end
function PlayerBeavers.wandTargets(): { Vector3 }
	local list = {}
	for player in states do
		local root = freezableRoot(player)
		if root then
			table.insert(list, root.Position)
		end
	end
	return list
end

-- Ice Wand on a beaver player (the one at `at`): stuck in place for a few seconds; a bonk shatters them.
function PlayerBeavers.freeze(hitter: any, at: Vector3, wand: any): boolean
	local best, bestSt = nil, nil
	for player, st in states do
		local root = freezableRoot(player)
		if root and (root.Position - at).Magnitude < 0.5 then
			best, bestSt = player, st
			break
		end
	end
	if not best then
		return false
	end
	local character = best.Character :: Model
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart
	letGo(best, bestSt)
	local untilT = os.clock() + wand.freeze
	character:SetAttribute("FrozenUntil", untilT)
	root.Anchored = true
	local h = Instance.new("Highlight")
	h.Name = "Ice"
	h.DepthMode = Enum.HighlightDepthMode.Occluded -- (not drawn through the world or over other things)
	h.FillColor = Color3.fromRGB(140, 210, 255)
	h.FillTransparency = 0.35
	h.Parent = character
	Fx.pop(root, "FROZEN!", Color3.fromRGB(140, 210, 255))
	Sounds.at("SuperSeaUrchin_Start", root)
	task.delay(wand.freeze, function()
		if character:GetAttribute("FrozenUntil") == untilT then
			unfreeze(character)
		end
	end)
	return true
end

-- Time Bomb or a coal-fed train: every beaver player in range is knocked out.
function PlayerBeavers.blast(hitter: any, pos: Vector3, radius: number): number
	local count = 0
	for player, st in states do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		-- (skip the dead and the just-bonked, or a train would pay out every frame)
		if root and humanoid and humanoid.Health > 0 and not character:GetAttribute("Ragdolled")
			and (character:GetAttribute("BonkGraceUntil") or 0) < os.clock() then
			local d = Vector3.new(root.Position.X - pos.X, 0, root.Position.Z - pos.Z)
			if d.Magnitude < radius then
				count += 1
				character:SetAttribute("BonkGraceUntil", os.clock() + 1.6 + Config.BeaverBonkGrace)
				unfreeze(character :: Model)
				letGo(player, st)
				Fx.pop(root, "KO!")
				Ragdoll.apply(character :: Model, (d.Magnitude > 0.1 and d.Unit or Vector3.xAxis) * 45 + Vector3.new(0, 60, 0), 1.4)
				knockOut(player, st, character :: Model, root, hitter)
			end
		end
	end
	return count
end

-- A beaver player clicked or tapped: take one bite out of a tree in reach.
local lastBite: { [Player]: number } = {}
local function bite(player: Player)
	local st = states[player]
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not st or not root or not humanoid or st.dragging or st.falling or character:GetAttribute("Ragdolled") then
		return
	end
	if os.clock() - (lastBite[player] or 0) < Config.PlayerBeaverBiteCooldown then
		return
	end
	lastBite[player] = os.clock()
	for _, plot in Plots.all() do
		local tree = Plots.treeOn(plot)
		if tree and not plot:GetAttribute("Tutorial") then -- new players' trees are off limits
			local c = Plots.center(plot)
			local dist = (Vector3.new(root.Position.X, 0, root.Position.Z) - c).Magnitude
			if dist < Plots.trunkRadius(tree) + 5.5 * st.member.Scale then
				local hp = (tree:GetAttribute("Health") or 0) - Config.PlayerBeaverBite
				tree:SetAttribute("Health", hp)
				Fx.pop(root, "CHOMP!", Color3.fromRGB(255, 255, 255))
				character:SetAttribute("ChompUntil", workspace:GetServerTimeNow() + 0.45)
				if hp <= 0 then
					local feet = Plots.treeFeet(tree)
					local eaten = Plots.eatTree(plot)
					if eaten then
						local coins = Config.FellBaseCoins + feet * Config.FellCoinsPerFoot
						Coins.add(player, coins)
						Remotes.Toast:FireClient(player, `Timber! +{coins} coins. Drag it to the lodge!`)
						Events.fire(player, "TreeFelled", feet)
						st.falling = true
						st.bonked = false
						task.spawn(function()
							Plots.fallTree(eaten, root.Position)
							st.falling = false
							if states[player] == st and eaten.Parent and not st.bonked then
								st.dragging = eaten
								humanoid.WalkSpeed = st.member.DragSpeed -- a laboured gallop, same as NPC thieves
							elseif eaten.Parent then
								Beavers.dropStolen(eaten)
							end
						end)
					end
				end
				return
			end
		end
	end
end

-- "Launch baby beaver": pay, then an NPC baby flies to the aimed spot and goes for the nearest tree.
local lastLaunch: { [Player]: number } = {}
local function launch(player: Player, target: any)
	local st = states[player]
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not st or not root or typeof(target) ~= "Vector3" or character:GetAttribute("Ragdolled") then
		return
	end
	if target.X ~= target.X or target.Z ~= target.Z then
		return -- NaN
	end
	if os.clock() - (lastLaunch[player] or 0) < Config.BabyLaunchCooldown then
		return
	end
	local flatTarget = Vector3.new(target.X, 0, target.Z)
	local from = Vector3.new(root.Position.X, 0, root.Position.Z)
	if (flatTarget - from).Magnitude > Config.BabyLaunchRange then
		flatTarget = from + (flatTarget - from).Unit * Config.BabyLaunchRange
	end
	if not Coins.spend(player, Config.BabyLaunchPrice) then
		Remotes.Toast:FireClient(player, `Need {Config.BabyLaunchPrice} coins`)
		return
	end
	lastLaunch[player] = os.clock()
	Beavers.launch(player, from, flatTarget)
	Sounds.at("Booster", root.Position)
	Events.fire(player, "LaunchedBaby")
end

function PlayerBeavers.start()
	Remotes.Chew.OnServerEvent:Connect(bite)
	Remotes.LaunchBaby.OnServerEvent:Connect(launch)
	Players.PlayerRemoving:Connect(function(player)
		local st = states[player]
		if st and st.dragging then
			local tree = st.dragging
			st.dragging = nil
			Beavers.dropStolen(tree)
		end
		states[player] = nil
		local box = stash:FindFirstChild(tostring(player.UserId))
		if box then
			box:Destroy()
		end
	end)

	RunService.Heartbeat:Connect(function(dt)
		for player, st in states do
			-- what the beaver is up to, for its music: Hunt (heading for a tree), Drag (felling
			-- or dragging one), Home (just got one into the lodge)
			local phase = if st.dragging or st.falling
				then "Drag"
				elseif os.clock() - (st.deliveredAt or -math.huge) < Config.BeaverHomeMusic then "Home"
				else "Hunt"
			if player:GetAttribute("BeaverPhase") ~= phase then
				player:SetAttribute("BeaverPhase", phase)
			end
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if not root or not humanoid then
				continue
			end
			if st.dragging then
				local tree = st.dragging
				local look = root.CFrame.LookVector
				local flat = Vector3.new(look.X, 0, look.Z)
				flat = flat.Magnitude > 0.01 and flat.Unit or Vector3.new(0, 0, -1)
				local ground = Vector3.new(root.Position.X, 0, root.Position.Z)
				-- trunk in its teeth, tree trailing behind
				local S = st.member.Scale
				local mouth = root.Position + flat * 4.9 * S - Vector3.new(0, 0.9 * S, 0)
				Plots.dragTree(tree, mouth, flat, dt)
				-- delivered only at the lodge's opening (the dome stops the body a few studs short)
				local toLodge = (Burrow.nearestHole(ground) - ground).Magnitude
				local eta = math.ceil(math.max(0, toLodge - LODGE_REACH) / math.max(1, humanoid.WalkSpeed))
				if tree:GetAttribute("LodgeEta") ~= eta then
					tree:SetAttribute("LodgeEta", eta)
				end
				if toLodge < LODGE_REACH then
					st.dragging = nil
					Fx.poof(tree:GetPivot().Position, Color3.fromRGB(120, 160, 120))
					Plots.treeDelivered(tree)
					st.deliveredAt = os.clock()
					humanoid.WalkSpeed = st.member.Speed
					Coins.add(player, Config.TreeDeliveredCoins)
					Events.fire(player, "TreeDelivered")
					Remotes.Toast:FireClient(player, `Tree delivered! +{Config.TreeDeliveredCoins} coins`)
				end
			end
		end
	end)
end

return PlayerBeavers
