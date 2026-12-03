-- An NPC elf that claims a free plot, plants a tree, keeps hanging bulbs on it,
-- and runs over with a club when a beaver (NPC or player) gets near its tree.
local Players = game:GetService("Players")
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local Plots = require(script.Parent.Plots)
local Shops = require(script.Parent.Shops)
local Weapons = require(script.Parent.Weapons)
local Beavers = require(script.Parent.Beavers)
local PlayerBeavers = require(script.Parent.PlayerBeavers)
local Burrow = require(script.Parent.Burrow)

local NpcElf = {}

local GUARD_RADIUS = Config.NpcGuardRadius
local SWING_RANGE = 6

-- Hair (catalog HairAccessory ids), one per elf in turn.
local HAIRS = { 62234425, 376524487, 4735347390, 6026462825 }

-- Roblox's default R15 animations, used if the rig's Animate script lacks one.
local DEFAULT_ANIMS = {
	idle = "rbxassetid://507766388",
	walk = "rbxassetid://913402848",
	run = "rbxassetid://913376220",
	jump = "rbxassetid://507765000",
	fall = "rbxassetid://507767968",
	climb = "rbxassetid://507765644",
	toolnone = "rbxassetid://507768375",
}
local WALK_ANIM_SPEED = 6.4 -- studs/s the walk cycle is authored at
local RUN_ANIM_SPEED = 16 -- studs/s the run cycle is authored at

-- The rig's Animate is a LocalScript, which never runs inside a server NPC,
-- so the elves used to glide. Play the same animations from the server instead
-- (tracks on a server Animator replicate to every client).
local function animate(npc: Model, humanoid: Humanoid)
	local ids = table.clone(DEFAULT_ANIMS)
	local animateScript = npc:FindFirstChild("Animate")
	if animateScript then
		for name in ids do
			local folder = animateScript:FindFirstChild(name)
			local anim = folder and folder:FindFirstChildOfClass("Animation")
			if anim and anim.AnimationId ~= "" then
				ids[name] = anim.AnimationId
			end
		end
		animateScript:Destroy()
	end

	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	local tracks: { [string]: AnimationTrack } = {}
	for name, id in ids do
		local anim = Instance.new("Animation")
		anim.AnimationId = id
		local ok, track = pcall(animator.LoadAnimation, animator, anim)
		if ok and track then
			track.Priority = if name == "toolnone" then Enum.AnimationPriority.Idle else Enum.AnimationPriority.Core
			track.Looped = name ~= "jump"
			tracks[name] = track
		end
	end

	local current: string? = nil
	local function play(name: string, fade: number?)
		if current == name then
			return
		end
		if current and tracks[current] then
			tracks[current]:Stop(fade or 0.2)
		end
		current = name
		if tracks[name] then
			tracks[name]:Play(fade or 0.2)
		end
	end

	-- Poll rather than trust Running/StateChanged ordering: pick the clip from
	-- the humanoid's state and how fast the root is actually moving.
	local root = npc:WaitForChild("HumanoidRootPart") :: BasePart
	task.spawn(function()
		while npc.Parent and humanoid.Health > 0 do
			local state = humanoid:GetState()
			if state == Enum.HumanoidStateType.Jumping then
				play("jump", 0.1)
			elseif state == Enum.HumanoidStateType.Freefall then
				play("fall", 0.2)
			elseif state == Enum.HumanoidStateType.Climbing then
				play("climb", 0.1)
			else
				local v = root.AssemblyLinearVelocity
				local speed = Vector3.new(v.X, 0, v.Z).Magnitude
				if speed < 1 then
					play("idle")
				elseif speed < 10 then
					play("walk")
					if tracks.walk then
						tracks.walk:AdjustSpeed(speed / WALK_ANIM_SPEED)
					end
				else
					play("run")
					if tracks.run then
						tracks.run:AdjustSpeed(speed / RUN_ANIM_SPEED)
					end
				end
			end
			task.wait(0.1)
		end
	end)

	-- Holding a tool: the arm-out pose layered over the legs, like players.
	local function syncTool()
		local holding = npc:FindFirstChildOfClass("Tool") ~= nil
		local t = tracks.toolnone
		if t then
			if holding and not t.IsPlaying then
				t:Play(0.1)
			elseif not holding and t.IsPlaying then
				t:Stop(0.1)
			end
		end
	end
	npc.ChildAdded:Connect(syncTool)
	npc.ChildRemoved:Connect(syncTool)
	play("idle", 0)
	syncTool()
end

local elfCount = 0

local function makeNpc(name: string): Model?
	elfCount += 1
	local desc = Instance.new("HumanoidDescription")
	desc.HairAccessory = tostring(HAIRS[(elfCount - 1) % #HAIRS + 1])
	desc.HeadColor = Color3.fromRGB(255, 205, 160)
	desc.LeftArmColor = Color3.fromRGB(255, 205, 160)
	desc.RightArmColor = Color3.fromRGB(255, 205, 160)
	desc.TorsoColor = Color3.fromRGB(40, 150, 70)
	desc.LeftLegColor = Color3.fromRGB(200, 40, 40)
	desc.RightLegColor = Color3.fromRGB(200, 40, 40)
	local ok, npc = pcall(function()
		return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	end)
	if not ok or not npc then
		warn("NPC elf could not be created:", npc)
		return nil
	end
	npc.Name = name
	local humanoid = npc:FindFirstChildOfClass("Humanoid") :: Humanoid
	humanoid.DisplayName = name
	humanoid.WalkSpeed = Config.NpcElfSpeed
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	return npc
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function run(name: string, spawnAt: Vector3)
	local folder = workspace:FindFirstChild("NPCs") or Instance.new("Folder")
	folder.Name = "NPCs"
	folder.Parent = workspace

	local npc = makeNpc(name)
	if not npc then
		return
	end
	npc:PivotTo(CFrame.new(spawnAt + Vector3.new(0, 4, 0)))
	npc.Parent = folder
	local humanoid = npc:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = npc:WaitForChild("HumanoidRootPart") :: BasePart
	root:SetNetworkOwner(nil)
	animate(npc, humanoid)

	local clubDef = Weapons.def("Club")
	local club = Weapons.makeClub(clubDef)
	club.Parent = npc
	humanoid:EquipTool(club)

	local lastSwing = 0
	local nextDecorate = os.clock() + 4

	local function myPlot(): Model?
		for _, plot in Plots.all() do
			if plot:GetAttribute("Owner") == name then
				return plot
			end
		end
		return nil
	end

	local function nearestThreat(around: Vector3): Vector3?
		local best, bestDist = nil, GUARD_RADIUS
		for _, list in { Beavers.positions(), PlayerBeavers.positions() } do
			for _, p in list do
				local d = (flat(p) - flat(around)).Magnitude
				if d < bestDist then
					best, bestDist = p, d
				end
			end
		end
		return best
	end

	-- Walk somewhere, giving up early if a beaver shows up near the tree.
	local function walkTo(target: Vector3, guard: Vector3?): boolean
		local t0 = os.clock()
		local lastOrder = 0
		while os.clock() - t0 < 10 do
			if npc:GetAttribute("Ragdolled") then
				task.wait(0.2)
				lastOrder = 0
			else
				if os.clock() - lastOrder > 1 then
					humanoid:MoveTo(target)
					lastOrder = os.clock()
				end
				if (flat(root.Position) - flat(target)).Magnitude < 3 then
					return true
				end
				if guard and nearestThreat(guard) then
					return false
				end
				task.wait(0.15)
			end
		end
		return false
	end

	while npc.Parent and humanoid.Health > 0 do
		if npc:GetAttribute("Ragdolled") then
			task.wait(0.2)
			continue
		end
		local plot = myPlot()
		if not plot then
			-- my tree was stolen: wait for the chase to end, then replant on my own plot
			local held
			for _, p in Plots.all() do
				if p:GetAttribute("ReservedFor") == name then
					held = p
				end
			end
			if held then
				if not held:GetAttribute("Stolen") and walkTo(Plots.center(held)) then
					Plots.npcPlant(name, held)
				end
				task.wait(0.5)
				continue
			end
			local open = Plots.openPlot()
			if open and walkTo(Plots.center(open)) then
				Plots.npcPlant(name, open)
			else
				task.wait(1)
			end
			continue
		end

		local center = Plots.center(plot)
		local threat = nearestThreat(center)
		if threat then
			if club.Parent ~= npc then
				humanoid:EquipTool(club)
			end
			humanoid:MoveTo(threat)
			local d = (flat(threat) - flat(root.Position)).Magnitude
			if d < SWING_RANGE and os.clock() - lastSwing > Config.NpcSwingCooldown then
				lastSwing = os.clock()
				local look = flat(threat - root.Position)
				look = look.Magnitude > 0.01 and look.Unit or root.CFrame.LookVector
				root.CFrame = CFrame.lookAt(root.Position, root.Position + look)
				Weapons.swingAnim(club)
				Weapons.swing(npc, root.Position, look, clubDef)
			end
			task.wait(0.1)
		else
			local tree = Plots.treeOn(plot)
			if tree and os.clock() > nextDecorate and Plots.bulbCount(tree) < Config.NpcMaxBulbs then
				-- go "buy" a bulb and hang it
				if walkTo(Shops.frontOf("DecorationsShop"), center) then
					task.wait(0.4)
					if walkTo(center, center) and Plots.treeOn(plot) then
						Plots.npcDecorate(plot)
						nextDecorate = os.clock() + 3
					end
				end
			else
				-- stand guard between the tree and the burrow, inside the train ring
				local burrow = Burrow.nearestDoor(center)
				local toward = flat(burrow) - center
				local guard = center + (toward.Magnitude > 0.1 and toward.Unit or Vector3.new(0, 0, 1)) * 9
				humanoid:MoveTo(guard)
				task.wait(0.3)
			end
		end
	end
end

function NpcElf.start()
	for i = 1, Config.NpcElves do
		task.spawn(run, i == 1 and "Elf Bot" or `Elf Bot {i}`, Vector3.new(4 * i, 0, -50)) -- by the Decorations shop, clear of the burrow
	end
end

return NpcElf
