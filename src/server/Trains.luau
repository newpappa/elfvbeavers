-- A little train sits parked at the back of every plot ring (the side away from the
-- middle) until its owner shovels in Coal (core loop #5): walk up to it with coal and
-- press E, or use the coal tool. Then it runs for a while and turns into a defence: it
-- knocks out every beaver it hits (NPC or player) and flings any elf on the tracks,
-- its owner included.
--
-- The train is drawn on each client (src/client/TrainRenderer.luau) from Shared.TrainPath and
-- server time, so the server only does the hit test. Each plot's ring holds its phase in the
-- attribute TrainPhase. TrainMesh puts the Blender track on every ring and hands the train
-- models to clients (ReplicatedStorage.TrainAssets).
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local TrainPath = require(ReplicatedStorage.Shared:WaitForChild("TrainPath"))
local Ragdoll = require(script.Parent.Ragdoll)
local Plots = require(script.Parent.Plots)
local TrainMesh = require(script.Parent.TrainMesh)
local Beavers = require(script.Parent.Beavers)
local Remotes = require(script.Parent.Remotes)
local PlayerBeavers = require(script.Parent.PlayerBeavers)
local Weapons = require(script.Parent.Weapons)

local Trains = {}

local function characters(): { Model }
	local list = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(list, player.Character)
		end
	end
	local npcs = workspace:FindFirstChild("NPCs")
	if npcs then
		for _, m in npcs:GetChildren() do
			if m:IsA("Model") then
				table.insert(list, m)
			end
		end
	end
	return list
end

local syncs: { [Model]: () -> () } = {}

local function burning(plot: Model): boolean
	return plot:GetAttribute("HasTree") == true and (plot:GetAttribute("CoalUntil") or 0) > workspace:GetServerTimeNow()
end

-- Coal tool: feed the train on your own plot. Returns true if it took the coal.
function Trains.feed(player: Player): boolean
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return false
	end
	local def
	for _, d in Config.Clubs do
		if d.kind == "coal" then
			def = d
		end
	end
	for _, plot in Plots.all() do
		if plot:GetAttribute("Owner") == player.Name and plot:GetAttribute("HasTree") then
			local here = Vector3.new(root.Position.X, 0, root.Position.Z)
			if (here - Plots.center(plot)).Magnitude > Config.TrainRadius + 12 then
				return false
			end
			local now = workspace:GetServerTimeNow()
			local untilT = math.max(now, plot:GetAttribute("CoalUntil") or 0) + def.burn
			plot:SetAttribute("CoalUntil", untilT)
			syncs[plot]()
			task.delay(untilT - now + 0.05, function()
				if syncs[plot] then
					syncs[plot]()
				end
			end)
			return true
		end
	end
	return false
end

-- Engine distance that parks the whole train centred on the back of the ring.
local function rearPhase(plot: Model): number
	local c = Plots.center(plot)
	local theta = math.atan2(c.Z, c.X) -- pointing away from the middle of the map
	local last = TrainPath.VEHICLES[#TrainPath.VEHICLES]
	local length = -TrainPath.OFFSETS[#TrainPath.VEHICLES] + (last.pivots[2] - last.pivots[1])
	return theta + (length / 2) / TrainPath.RADIUS -- (the cars trail behind the engine)
end

-- The "Shovel in coal" prompt rides on the engine.
local coalPoints: { [Model]: Attachment } = {}

local function coalPrompt(plot: Model)
	local pad = plot:FindFirstChild("Pad") :: BasePart
	local old = pad:FindFirstChild("CoalPoint")
	if old then
		old:Destroy()
	end
	local att = Instance.new("Attachment")
	att.Name = "CoalPoint"
	att.Parent = pad
	local p = Instance.new("ProximityPrompt")
	p.Name = "FeedCoal"
	p:SetAttribute("Action", "FeedCoal")
	p.ActionText = "Shovel in coal"
	p.ObjectText = "Your train"
	p.KeyboardKeyCode = Enum.KeyCode.E
	p.HoldDuration = 0
	p.MaxActivationDistance = 12
	p.RequiresLineOfSight = false
	p.Parent = att
	p.Triggered:Connect(function(player)
		if plot:GetAttribute("Owner") == player.Name and Weapons.has(player, "coal") and Trains.feed(player) then
			Weapons.useOne(player, "coal")
			Remotes.Toast:FireClient(player, "Full steam! Your train hunts beavers")
		end
	end)
	coalPoints[plot] = att
end

local function moveCoalPoint(plot: Model, t: number)
	local att = coalPoints[plot]
	if att then
		local body = TrainPath.place(Plots.center(plot), 1, TrainPath.distance(plot, t))
		att.WorldPosition = body.Position + Vector3.new(0, 3, 0)
	end
end

function Trains.start()
	for _, plot in Plots.slots() do
		local old = plot:FindFirstChild("Train")
		if old then
			old:Destroy() -- the old server-side gray box train
		end
		plot:SetAttribute("TrainPhase", rearPhase(plot))
		coalPrompt(plot)
		plot:SetAttribute("TrainParkedAt", nil)
		plot:SetAttribute("TrainRunSince", nil)
		plot:SetAttribute("CoalUntil", nil)
		-- the train waits, parked, until its owner feeds it coal (and stops when it burns out
		-- or the tree is gone)
		local function sync()
			local t = workspace:GetServerTimeNow()
			local running = TrainPath.running(plot)
			local want = burning(plot)
			if want ~= running then
				plot:SetAttribute("TrainParkedAt", TrainPath.distance(plot, t))
				plot:SetAttribute("TrainRunSince", if want then t else nil)
			end
			moveCoalPoint(plot, t)
		end
		plot:GetAttributeChangedSignal("HasTree"):Connect(function()
			if not plot:GetAttribute("HasTree") then
				plot:SetAttribute("CoalUntil", nil) -- a new tree starts with a cold engine
			end
			sync()
		end)
		syncs[plot] = sync
		sync()
		moveCoalPoint(plot, workspace:GetServerTimeNow())
	end
	task.spawn(TrainMesh.load, Plots.slots())

	RunService.Heartbeat:Connect(function()
		local roots = {}
		for _, character in characters() do
			local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
			-- (beaver players are knocked out through PlayerBeavers.blast below)
			if root and not character:GetAttribute("IsBeaver") and not character:GetAttribute("Ragdolled") and (character:GetAttribute("HitCooldown") or 0) < os.clock() then
				table.insert(roots, root)
			end
		end

		local t = workspace:GetServerTimeNow()
		for _, plot in Plots.slots() do
			if not Plots.isActive(plot) or not TrainPath.running(plot) then
				continue -- slot not open yet, or the train is parked (no tree planted)
			end
			moveCoalPoint(plot, t)
			local center = Plots.center(plot)
			local s = TrainPath.distance(plot, t)
			local owner = Players:FindFirstChild(plot:GetAttribute("Owner") or "")
			local hitter = if owner and owner:IsA("Player") then owner else nil
			for i, v in TrainPath.VEHICLES do
				local body = TrainPath.place(center, i, s)
				local pos = body * Vector3.new(0, 2, v.center)
				local dir = body.LookVector
				-- beavers on the tracks are knocked out (the owner collects the bounty)
				Beavers.blast(hitter, pos, Config.TrainHitRadius)
				PlayerBeavers.blast(hitter, pos, Config.TrainHitRadius)
				for _, root in roots do
					local d = root.Position - pos
					if Vector3.new(d.X, 0, d.Z).Magnitude < Config.TrainHitRadius and math.abs(d.Y) < 4.5 then
						local character = root.Parent :: Model
						if not character:GetAttribute("Ragdolled") then
							character:SetAttribute("HitCooldown", os.clock() + Config.TrainHitCooldown)
							local outward = Vector3.new(pos.X - center.X, 0, pos.Z - center.Z).Unit
							Ragdoll.apply(character, dir * 35 + outward * 30 + Vector3.new(0, 65, 0), Config.RagdollTime)
						end
					end
				end
			end
		end
	end)
end

return Trains
