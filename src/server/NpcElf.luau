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

local function makeNpc(name: string): Model?
	local desc = Instance.new("HumanoidDescription")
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
