-- Fling ragdoll.
--
-- Ragdolling the live character fights the Humanoid (it keeps trying to stand,
-- limbs collide with each other, the client and server disagree), which is
-- what made players drop and spasm. Instead we:
--   1. build a ragdoll copy of the character: same parts and clothes, joints
--      swapped for limited ball sockets, no limb-on-limb collisions, and a
--      Humanoid whose state machine is switched off so it never pushes back
--   2. hide and freeze the real character, point the camera at the copy
--   3. launch the copy as one clean fling and let it tumble and land
--   4. after a moment, put the real character back where the copy landed
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Remotes = require(script.Parent.Remotes)

local Ragdoll = {}

local KEEP_CHILD = {
	SpecialMesh = true,
	Decal = true,
	Texture = true,
	SurfaceAppearance = true,
	Attachment = true,
	BlockMesh = true,
	CylinderMesh = true,
}

local JOINT_NAMES_ROOT = { Root = true, RootJoint = true }

local function cleanClone(part: BasePart): BasePart
	local c = part:Clone()
	for _, child in c:GetChildren() do
		if not KEEP_CHILD[child.ClassName] then
			child:Destroy()
		end
	end
	c.Anchored = false
	c.Massless = false
	c.CanTouch = false
	c.CanQuery = false
	return c
end

local function socket(a0: Attachment, a1: Attachment, parent: Instance)
	local s = Instance.new("BallSocketConstraint")
	s.Attachment0 = a0
	s.Attachment1 = a1
	s.LimitsEnabled = true
	s.UpperAngle = 60
	s.TwistLimitsEnabled = true
	s.TwistLowerAngle = -45
	s.TwistUpperAngle = 45
	s.Parent = parent
end

local function weld(p0: BasePart, p1: BasePart, parent: Instance)
	local w = Instance.new("WeldConstraint")
	w.Part0 = p0
	w.Part1 = p1
	w.Parent = parent
end

-- Builds the ragdoll copy. Returns the model and its torso (camera target).
local function buildCopy(character: Model): (Model, BasePart)
	local copy = Instance.new("Model")
	copy.Name = character.Name .. "_Ragdoll"
	-- Stream the whole ragdoll to every client at once. With streaming on, a
	-- big copy (a player carrying a tree is ~40 extra parts) could arrive late,
	-- so the camera had nothing to follow and the player just vanished.
	copy.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	local map: { [BasePart]: BasePart } = {}
	local parts = {}
	local carried = {} -- held tree / decoration parts: welded together, no need to un-collide among themselves

	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") and d.Transparency < 1 or (d:IsA("BasePart") and d.Name == "HumanoidRootPart") then
			local c = cleanClone(d :: BasePart)
			if d.Name == "HumanoidRootPart" then
				c.Transparency = 1
				c.CanCollide = false
				c.Massless = true
			else
				c.CanCollide = true
			end
			c.Parent = copy
			map[d :: BasePart] = c
			table.insert(parts, c)
			if d.Parent ~= character and not d:FindFirstAncestorOfClass("Accessory") then
				carried[c] = true
			end
		end
	end

	-- Clothes and body colors still render because the copy has a Humanoid.
	for _, d in character:GetChildren() do
		if d:IsA("Clothing") or d:IsA("ShirtGraphic") or d:IsA("BodyColors") then
			d:Clone().Parent = copy
		end
	end
	local hum = Instance.new("Humanoid")
	hum.EvaluateStateMachine = false -- never tries to stand or walk
	hum.RequiresNeck = false
	hum.BreakJointsOnDeath = false
	hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	hum.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	hum.Parent = copy

	-- Recreate how the parts were connected.
	for _, d in character:GetDescendants() do
		if d:IsA("AnimationConstraint") then
			local a0, a1 = d.Attachment0, d.Attachment1
			local p0 = a0 and map[a0.Parent :: BasePart]
			local p1 = a1 and map[a1.Parent :: BasePart]
			if p0 and p1 then
				if JOINT_NAMES_ROOT[d.Name] then
					weld(p0, p1, p1)
				else
					local c0 = p0:FindFirstChild(a0.Name) :: Attachment
					local c1 = p1:FindFirstChild(a1.Name) :: Attachment
					if c0 and c1 then
						socket(c0, c1, p1)
					else
						weld(p0, p1, p1)
					end
				end
			end
		elseif d:IsA("Motor6D") then
			local p0 = d.Part0 and map[d.Part0]
			local p1 = d.Part1 and map[d.Part1]
			if p0 and p1 then
				if JOINT_NAMES_ROOT[d.Name] then
					weld(p0, p1, p1)
				else
					local a0 = Instance.new("Attachment")
					a0.CFrame = d.C0
					a0.Parent = p0
					local a1 = Instance.new("Attachment")
					a1.CFrame = d.C1
					a1.Parent = p1
					socket(a0, a1, p1)
				end
			end
		elseif d:IsA("RigidConstraint") then
			-- newer avatars attach accessories with rigid constraints
			local a0, a1 = d.Attachment0, d.Attachment1
			local p0 = a0 and map[a0.Parent :: BasePart]
			local p1 = a1 and map[a1.Parent :: BasePart]
			if p0 and p1 then
				weld(p0, p1, p1)
			end
		elseif d:IsA("WeldConstraint") or d:IsA("JointInstance") then
			-- accessories, held items, beaver bodies: stay rigidly attached
			local p0 = (d :: any).Part0 and map[(d :: any).Part0]
			local p1 = (d :: any).Part1 and map[(d :: any).Part1]
			if p0 and p1 then
				weld(p0, p1, p1)
			end
		end
	end

	-- Limbs hit the world but never each other: that is what causes the twitching.
	local nc = Instance.new("Folder")
	nc.Name = "NoCollide"
	for i = 1, #parts do
		for j = i + 1, #parts do
			if carried[parts[i]] and carried[parts[j]] then
				continue
			end
			local c = Instance.new("NoCollisionConstraint")
			c.Part0 = parts[i]
			c.Part1 = parts[j]
			c.Parent = nc
		end
	end
	nc.Parent = copy

	local torso = (copy:FindFirstChild("UpperTorso") or copy:FindFirstChild("Torso") or copy:FindFirstChild("Body") or parts[1]) :: BasePart
	copy.PrimaryPart = torso
	return copy, torso
end

local hidden: { [Model]: { [Instance]: { any } } } = {}

-- The real character stays where it was, invisible and non-solid, so the copy
-- doesn't bump into it on launch.
local function hide(character: Model)
	local saved = {}
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") then
			saved[d] = { d.Transparency, d.CanCollide, d.CanQuery, d.CanTouch }
			d.Transparency = 1
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		elseif d:IsA("Decal") then
			saved[d] = { d.Transparency }
			d.Transparency = 1
		end
	end
	hidden[character] = saved
end

local function unhide(character: Model)
	local saved = hidden[character]
	hidden[character] = nil
	if saved then
		for inst, v in saved do
			if inst.Parent then
				(inst :: any).Transparency = v[1]
				if inst:IsA("BasePart") then
					inst.CanCollide = v[2]
					inst.CanQuery = v[3]
					inst.CanTouch = v[4]
				end
			end
		end
	end
end

function Ragdoll.apply(character: Model, velocity: Vector3, duration: number)
	if character:GetAttribute("Ragdolled") then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not humanoid or not root or humanoid.Health <= 0 then
		return
	end
	character:SetAttribute("Ragdolled", true)
	local player = Players:GetPlayerFromCharacter(character)

	-- A beaver body is one rigid piece with no limbs to spasm, so the player's
	-- own beaver gets flung directly (by their client, which owns its physics)
	-- and the camera naturally goes along for the ride.
	if character:GetAttribute("IsBeaver") and player then
		Remotes.Ragdoll:FireClient(player, "fling", velocity)
		task.delay(duration, function()
			character:SetAttribute("Ragdolled", false)
			if player.Character == character then
				Remotes.Ragdoll:FireClient(player, "recover", nil)
			end
		end)
		return
	end

	local copy, torso = buildCopy(character)
	hide(character)
	root.Anchored = true
	copy.Parent = workspace

	local flat = Vector3.new(velocity.X, 0, velocity.Z)
	local function launch()
		for _, p in copy:GetChildren() do
			if p:IsA("BasePart") then
				p.AssemblyLinearVelocity = velocity
			end
		end
		-- one head-over-heels tumble in the direction of travel
		if flat.Magnitude > 0.1 then
			torso.AssemblyAngularVelocity = flat.Unit:Cross(Vector3.yAxis) * -6
		end
	end
	for _, p in copy:GetChildren() do
		if p:IsA("BasePart") then
			pcall(function()
				p:SetNetworkOwner(nil)
			end)
		end
	end
	launch()
	-- and again once physics has picked the copy up
	task.spawn(function()
		RunService.Heartbeat:Wait()
		if copy.Parent then
			launch()
		end
	end)
	if player then
		Remotes.Ragdoll:FireClient(player, true, torso)
	end

	task.delay(duration, function()
		local landing = torso.Position
		copy:Destroy()
		if not character.Parent then
			return
		end
		if landing.Y < -20 then
			landing = Vector3.new(0, 0, 0) -- flew off the map: back to the middle
		end
		local look = root.CFrame.LookVector
		local face = Vector3.new(look.X, 0, look.Z)
		if face.Magnitude < 0.1 then
			face = Vector3.new(0, 0, -1)
		end
		local at = Vector3.new(landing.X, math.max(landing.Y, 0) + 3, landing.Z)
		root.CFrame = CFrame.lookAt(at, at + face)
		root.AssemblyLinearVelocity = Vector3.zero
		root.Anchored = false
		if player then
			pcall(function()
				root:SetNetworkOwner(player)
			end)
		end
		unhide(character)
		character:SetAttribute("Ragdolled", false)
		if player and player.Character == character then
			Remotes.Ragdoll:FireClient(player, false, nil)
		end
	end)
end

return Ragdoll
