-- NPC beavers. Every planted tree is attacked on its own clock by its own waves
-- (core loop #1): nothing another player does changes when, or how hard, your tree
-- is hit. A wave walks out of the burrow door nearest its tree, chews it, tips it
-- over and drags it home to the lodge. That starts a chase (core loop #6): bonk the
-- thief and it drops the tree; a free beaver nearby grabs it and runs (the relay).
-- If nobody takes over, the tree is caught and goes back where it stood.
--
-- Clubs knock beavers flying; enough hits knock them out for good. The Ice Wand
-- freezes them (bonk a frozen one and it shatters), Time Bombs and coal-fed trains
-- knock them out on the spot.
local RunService = game:GetService("RunService")
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local Plots = require(script.Parent.Plots)
local Coins = require(script.Parent.Coins)
local Rounds = require(script.Parent.Rounds)
local Fx = require(script.Parent.Fx)
local Sounds = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Sounds"))
local BeaverMesh = require(script.Parent.BeaverMesh)
local Burrow = require(script.Parent.Burrow)
local Events = require(script.Parent.Events)
local Remotes = require(script.Parent.Remotes)
local Snow = require(script.Parent.Snow)

local Beavers = {}

type Beaver = {
	model: Model,
	pos: Vector3, -- on the ground
	facing: Vector3,
	hp: number,
	-- "toTree" | "falling" | "dragging" | "grab" (relay: running to a dropped tree)
	-- | "flying" (a launched baby) | "retreat" | "dead"
	state: string,
	stunnedUntil: number,
	frozenUntil: number,
	vel: Vector3, -- knockback slide
	y: number, -- knockback / flight height
	vy: number,
	dragging: Model?,
	grabTree: Model?,
	target: Model?, -- the plot this beaver is after
	scripted: { plot: Model, player: Player }?, -- the tutorial beaver
	lane: number, -- -1..1: which side of the straight line to the tree this beaver walks
	scale: number, -- family member size (Config.BeaverFamily)
	speed: number, -- studs/s, matched to its gait clip
	gait: string, -- its everyday clip; it switches to Run while grabbing or dragging a tree
	runSpeed: number, -- natural Run-clip speed (sprinting to a dropped tree)
	dragSpeed: number, -- galloping with a tree in its teeth
	zig: number, -- zigzag phase while dragging a tree home
	flight: { from: Vector3, to: Vector3, t0: number, dur: number }?,
	thrower: Player?, -- the beaver player who launched this baby
	lookBackAt: number?, -- walked off because its tree vanished: glance back at the plot then
}

-- Spreading the horde out (otherwise every beaver walks the same line, nose to tail)
local SPAWN_SPREAD = Vector2.new(8, 5) -- half width / depth of the area outside a burrow door
local LANE_WIDTH = 14 -- studs either side of the straight line at full spread
local LANE_FADE = 45 -- lanes merge back onto the tree over the last this many studs
local PERSONAL_SPACE = 2.5 -- studs between beaver centres per unit of (scale + scale): two Moms keep 3 apart
local BURROW_CLEAR = 13 -- beavers walk around the burrow mound, not through it
local ICE = Color3.fromRGB(140, 210, 255)

local beavers: { Beaver } = {}

-- Each planted tree's own waves, by plot. Reset when a new tree is planted there.
type TreeWave = { tree: Model, number: number, wait: number, toSpawn: number, spawnTimer: number }
local treeWaves: { [Model]: TreeWave } = {}

-- Stolen trees lying on the ground after their thief was bonked, waiting for a relay beaver.
local dropped: { [Model]: { at: number, grabber: Beaver? } } = {}

local folder: Folder
local burrow: Vector3

-- body center above the ground, and tooth tip in front of the body center
local function height(b: Beaver): number
	return 1.5 * b.scale
end
local function headReach(b: Beaver): number
	return 5.2 * b.scale
end
local GRAVITY = 90

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function part(model: Model, name: string, size: Vector3, offset: CFrame, color: Color3): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.Anchored = true
	p.CanCollide = false
	p.CFrame = offset
	p.Parent = model
	return p
end

-- Gray box beaver body, centered on the body at the origin, facing -Z.
-- groundHeight: how far the body centre sits above the ground (for placing the beaver mesh)
function Beavers.buildModel(scale: number, labelText: string?, groundHeight: number?): Model
	local s = scale
	local m = Instance.new("Model")
	m.Name = "Beaver"
	local body = part(m, "Body", Vector3.new(4, 3, 6) * s, CFrame.new(0, 0, 0), Color3.fromRGB(110, 110, 110))
	part(m, "Head", Vector3.new(3, 2.5, 2.5) * s, CFrame.new(0, 0.5 * s, -3.8 * s), Color3.fromRGB(95, 95, 95))
	part(m, "ToothL", Vector3.new(0.5, 1, 0.3) * s, CFrame.new(-0.3 * s, -0.9 * s, -5.1 * s), Color3.new(1, 1, 1))
	part(m, "ToothR", Vector3.new(0.5, 1, 0.3) * s, CFrame.new(0.3 * s, -0.9 * s, -5.1 * s), Color3.new(1, 1, 1))
	part(m, "Tail", Vector3.new(3, 0.5, 3.2) * s, CFrame.new(0, -1 * s, 4.4 * s), Color3.fromRGB(70, 70, 70))
	m.PrimaryPart = body
	m.WorldPivot = body.CFrame

	if labelText then
		local bb = Instance.new("BillboardGui")
		bb.Name = "NameTag"
		bb.Size = UDim2.fromScale(5, 1.2)
		bb.StudsOffset = Vector3.new(0, 4.1 * s + 1, 0) -- just above the mesh's back
		bb.LightInfluence = 0
		local t = Instance.new("TextLabel")
		t.Size = UDim2.fromScale(1, 1)
		t.BackgroundTransparency = 1
		t.Text = labelText
		t.TextScaled = true
		t.Font = Enum.Font.GothamBold
		t.TextColor3 = Color3.new(1, 1, 1)
		t.TextStrokeTransparency = 0.3
		t.Parent = bb
		bb.Parent = body
	end
	BeaverMesh.dress(m, s, groundHeight or 1.5 * s)
	return m
end

-- A family member by name (falls back to the first).
function Beavers.member(name: string)
	for _, m in Config.BeaverFamily do
		if m.Name == name then
			return m
		end
	end
	return Config.BeaverFamily[1]
end

-- A random member of the beaver family, by Config.BeaverFamily weights.
function Beavers.pickMember()
	local total = 0
	for _, m in Config.BeaverFamily do
		total += m.Weight
	end
	local r = math.random() * total
	for _, m in Config.BeaverFamily do
		r -= m.Weight
		if r <= 0 then
			return m
		end
	end
	return Config.BeaverFamily[1]
end

local function canEat(plot: Model): boolean
	return plot:GetAttribute("HasTree") == true
		and Plots.treeOn(plot) ~= nil
		and not plot:GetAttribute("Tutorial")
		and Plots.isActive(plot)
end

local function newBeaver(fam: any, at: Vector3, facing: Vector3): Beaver
	local model = Beavers.buildModel(fam.Scale) -- no name tag: only player beavers are named
	model:SetAttribute("Gait", fam.Gait)
	local b: Beaver = {
		model = model,
		lane = math.random() * 2 - 1,
		pos = at,
		facing = facing,
		hp = Config.BeaverHits,
		state = "toTree",
		stunnedUntil = 0,
		frozenUntil = 0,
		vel = Vector3.zero,
		y = 0,
		vy = 0,
		scale = fam.Scale,
		speed = fam.Speed,
		gait = fam.Gait,
		runSpeed = fam.RunSpeed,
		dragSpeed = fam.DragSpeed,
		zig = math.random() * math.pi * 2,
	}
	model:PivotTo(CFrame.lookAt(at + Vector3.new(0, height(b), 0), at + Vector3.new(0, height(b), 0) + facing))
	model.Parent = folder
	table.insert(beavers, b)
	return b
end

-- One beaver out of the door nearest its tree, so it doesn't walk through the burrow.
local function spawnFor(plot: Model, scripted: { plot: Model, player: Player }?): Beaver
	local fam = Beavers.pickMember()
	local door = Burrow.nearestDoor(Plots.center(plot))
	local out = Burrow.outward(door)
	local side = Vector3.new(-out.Z, 0, out.X)
	local at = if scripted
		then door
		else door + side * ((math.random() * 2 - 1) * SPAWN_SPREAD.X) + out * (math.random() * SPAWN_SPREAD.Y)
	local b = newBeaver(fam, at, out)
	b.target = plot
	if scripted then
		b.scripted = scripted
		b.lane = 0 -- (an ordinary beaver otherwise: it can be bonked, frozen and blown up)
	end
	Fx.poof(at + Vector3.new(0, 1, 0), Color3.fromRGB(140, 110, 80))
	return b
end

local function remove(b: Beaver)
	local i = table.find(beavers, b)
	if i then
		table.remove(beavers, i)
	end
	b.model:Destroy()
end

local function isFree(b: Beaver, now: number): boolean
	return (b.state == "toTree" or b.state == "retreat")
		and not b.scripted
		and b.dragging == nil
		and now >= b.stunnedUntil
		and now >= b.frozenUntil
end

-- Theft ----------------------------------------------------------------

-- A thief was bonked (or frozen, or knocked out) and let go of a stolen tree. It lies
-- where it fell for its owner to pick up (Plots.dropTree), but the nearest free beaver
-- may race them for it. Player beavers' drops come through here too.
function Beavers.dropStolen(tree: Model, except: any?)
	if not tree.Parent or not Plots.isStolen(tree) then
		return
	end
	tree:SetAttribute("LodgeEta", nil)
	local now = os.clock()
	local at = flat(tree:GetPivot().Position)
	local best, bestDist = nil, Config.RelayRadius
	for _, o in beavers do
		if o ~= except and isFree(o, now) then
			local d = (o.pos - at).Magnitude
			if d < bestDist then
				best, bestDist = o, d
			end
		end
	end
	Plots.dropTree(tree, best ~= nil)
	if best then
		best.state = "grab"
		best.grabTree = tree
		best.target = nil
		best.lookBackAt = nil
		dropped[tree] = { at = now, grabber = best }
		Fx.pop(best.model.PrimaryPart :: BasePart, "MINE!", Color3.fromRGB(255, 200, 120))
	else
		dropped[tree] = nil
	end
end

local function letGo(b: Beaver)
	local tree = b.dragging
	b.dragging = nil
	if tree then
		Beavers.dropStolen(tree, b)
	end
end

local setIce: (Beaver, boolean) -> ()

local function knockOut(b: Beaver, hitter: any, shattered: boolean?)
	b.state = "dead"
	b.frozenUntil = 0
	setIce(b, false)
	letGo(b)
	b.grabTree = nil
	if typeof(hitter) == "Instance" and hitter:IsA("Player") then
		Coins.add(hitter, Config.BeaverBonkReward) -- bonk bounty (#9): any tree, anyone's
		Events.fire(hitter, "BonkedBeaver")
	end
	if shattered then
		remove(b) -- (Fx.shatter left the ice chunks behind)
		return
	end
	task.delay(1.2, function()
		Fx.poof(b.pos + Vector3.new(0, 1, 0))
		remove(b)
	end)
end

function setIce(b: Beaver, on: boolean)
	local ice = b.model:FindFirstChild("Ice")
	if on and not ice then
		local h = Instance.new("Highlight")
		h.Name = "Ice"
	h.DepthMode = Enum.HighlightDepthMode.Occluded -- (not drawn through the world or over other things)
		h.FillColor = ICE
		h.FillTransparency = 0.35
		h.OutlineColor = Color3.new(1, 1, 1)
		h.Parent = b.model
	elseif not on and ice then
		ice:Destroy()
	end
end

-- Weapons ----------------------------------------------------------------

-- Club swing from origin facing look. Hits every beaver in front within range.
-- Returns how many beavers it hit.
function Beavers.hit(hitter: any, origin: Vector3, look: Vector3, club: any): number
	local range = club.range
	local flatLook = flat(look)
	flatLook = flatLook.Magnitude > 0.01 and flatLook.Unit or Vector3.new(0, 0, -1)
	local now = os.clock()
	local count = 0
	for _, b in table.clone(beavers) do
		if b.state ~= "dead" and b.state ~= "flying" then
			local d = b.pos - flat(origin)
			local dist = d.Magnitude
			if dist < range and (dist < 3 or d.Unit:Dot(flatLook) > 0) then
				count += 1
				if now < b.frozenUntil then
					-- frozen solid: one bonk bursts it into ice chunks and it's gone
					Fx.shatter(b.model)
					Sounds.at("KilledAShark", b.pos, { speed = 1.15 })
					knockOut(b, hitter, true)
					continue
				end
				-- knock the beaver off the tree it's chewing, else straight away from the swing
				local push = dist > 0.1 and d.Unit or flatLook
				for _, plot in Plots.all() do
					local away = b.pos - Plots.center(plot)
					if plot:GetAttribute("HasTree") and away.Magnitude < 12 and away.Magnitude > 0.1 then
						push = (away.Unit + push * 0.5).Unit
						break
					end
				end
				b.hp -= 1
				b.vel = push * club.knockback * 2.5
				b.vy = 28
				b.stunnedUntil = now + Config.ClubStun
				Fx.pop(b.model.PrimaryPart :: BasePart, if b.hp <= 0 then "KO!" else "BONK!")
				Sounds.at("KilledAShark", b.pos)
				if b.hp <= 0 then
					knockOut(b, hitter)
				elseif b.dragging then
					-- the thief drops your tree; maybe a friend grabs it
					letGo(b)
					b.state = "retreat"
				elseif b.state == "falling" then
					b.state = "retreat" -- bonked before it could grab the falling tree (fell() drops it)
				end
			end
		end
	end
	return count
end

-- Where each freezable beaver is, for the Ice Wand's aim (Weapons.wandTarget).
local function freezable(b: Beaver, now: number): boolean
	return b.state ~= "dead" and b.state ~= "flying" and now >= b.frozenUntil and b.model.PrimaryPart ~= nil
end
function Beavers.wandTargets(): { Vector3 }
	local now = os.clock()
	local list = {}
	for _, b in beavers do
		if freezable(b, now) then
			table.insert(list, (b.model.PrimaryPart :: BasePart).Position)
		end
	end
	return list
end

-- Ice Wand: freezes the beaver the wand picked (the one at `at`). Returns true if it hit one.
function Beavers.freeze(hitter: any, at: Vector3, wand: any): boolean
	local now = os.clock()
	local best = nil
	for _, b in beavers do
		if freezable(b, now) and ((b.model.PrimaryPart :: BasePart).Position - at).Magnitude < 0.5 then
			best = b
			break
		end
	end
	if not best then
		return false
	end
	best.frozenUntil = now + wand.freeze
	best.vel = Vector3.zero
	setIce(best, true)
	Fx.pop(best.model.PrimaryPart :: BasePart, "FROZEN!", ICE)
	Sounds.at("SuperSeaUrchin_Start", best.pos)
	if best.dragging then
		letGo(best)
		best.state = "retreat"
	elseif best.state == "falling" then
		best.state = "retreat"
	end
	return true
end

-- Knock out every beaver within radius of pos (Time Bomb, a coal-fed train).
-- Returns how many.
function Beavers.blast(hitter: any, pos: Vector3, radius: number): number
	local count = 0
	for _, b in table.clone(beavers) do
		if b.state ~= "dead" and b.state ~= "flying" then
			local d = b.pos - flat(pos)
			if d.Magnitude < radius then
				count += 1
				b.vel = (d.Magnitude > 0.1 and d.Unit or Vector3.xAxis) * 40
				b.vy = 45
				Fx.pop(b.model.PrimaryPart :: BasePart, "KO!")
				knockOut(b, hitter)
			end
		end
	end
	return count
end

-- Beaver players' ability (#8): throw a baby beaver at a spot. It lands, then
-- walks over to the nearest tree and chews.
function Beavers.launch(thrower: Player, from: Vector3, to: Vector3)
	local fam = Beavers.member("Baby")
	local dir = flat(to - from)
	local b = newBeaver(fam, flat(from), dir.Magnitude > 0.1 and dir.Unit or Vector3.zAxis)
	b.state = "flying"
	b.thrower = thrower
	b.flight = { from = flat(from), to = flat(to), t0 = os.clock(), dur = Config.BabyLaunchFlightTime }
end

-- Tutorial: send one beaver straight at this player's tree.
function Beavers.sendTo(plot: Model, player: Player): Model
	return spawnFor(plot, { plot = plot, player = player }).model
end

-- Positions of active beavers, for NPC elves to chase.
function Beavers.positions(): { Vector3 }
	local list = {}
	for _, b in beavers do
		if b.state ~= "dead" and b.state ~= "retreat" and b.state ~= "flying" then
			table.insert(list, b.pos)
		end
	end
	return list
end

-- Waves ------------------------------------------------------------------

local function between(range: { number }): number
	return range[1] + math.random() * (range[2] - range[1])
end

local function breakFor(tree: Model): number
	local feet = Plots.treeFeet(tree)
	local row = Config.TreeWaveBreaks[1]
	for _, r in Config.TreeWaveBreaks do
		if feet >= r.feet then
			row = r
		end
	end
	return between({ row.min, row.max })
end

-- Size grows only with this tree's own progress: rounds survived and decorations hung.
local function waveSize(tree: Model, number: number): (number, boolean)
	local size = Config.WaveBase
		+ Config.WavePerGrowth * (tree:GetAttribute("Growths") or 0)
		+ Config.WavePerDecoration * Plots.bulbCount(tree)
	size *= 1 - Config.WaveRandomness + math.random() * 2 * Config.WaveRandomness
	local big = number % Config.BigWaveEvery == 0
	if big then
		size *= Config.BigWaveMultiplier
	end
	return math.clamp(math.round(size), 1, Config.TreeWaveMax), big
end

local function stepWaves(dt: number)
	-- forget trees that are gone
	for plot, w in treeWaves do
		if not plot.Parent or Plots.treeOn(plot) ~= w.tree then
			treeWaves[plot] = nil
		end
	end
	if not Rounds.isPlaying() then
		return
	end
	for _, plot in Plots.all() do
		if not canEat(plot) then
			continue
		end
		local tree = Plots.treeOn(plot) :: Model
		local w = treeWaves[plot]
		if not w then
			w = { tree = tree, number = 0, wait = between(Config.TreeFirstWave), toSpawn = 0, spawnTimer = 0 }
			treeWaves[plot] = w
		end
		if w.toSpawn > 0 then
			w.spawnTimer -= dt
			if w.spawnTimer <= 0 and #beavers < Config.MaxBeavers then
				w.spawnTimer = Config.WaveSpawnInterval
				w.toSpawn -= 1
				spawnFor(plot)
				if w.toSpawn == 0 then
					w.wait = breakFor(tree) -- the breather starts once the whole wave is out
				end
			end
		else
			w.wait -= dt
			if w.wait <= 0 then
				w.number += 1
				local size = waveSize(tree, w.number)
				w.toSpawn = size
				w.spawnTimer = 0
			end
		end
	end
end

-- Round end: no new beavers come out during the break, but the ones already out keep
-- going for their tree (they used to all turn round and walk home, which looked broken).
-- The next wave for each tree starts a calm while into the next round.
function Beavers.roundEnd()
	for _, w in treeWaves do
		w.toSpawn = 0
		w.wait = between(Config.TreeFirstWave)
	end
end

-- Per-frame movement -------------------------------------------------------

local function steer(b: Beaver, goal: Vector3, speed: number, dt: number, stopAt: number): number
	local d = flat(goal) - b.pos
	if d.Magnitude > 0.01 then
		b.facing = d.Unit
	end
	local far = d.Magnitude - stopAt
	if far > 0.25 then
		b.pos += b.facing * math.min(speed * dt, far)
	end
	return far
end

local function fell(b: Beaver, plot: Model)
	local eaten = Plots.eatTree(plot)
	if not eaten then
		return
	end
	b.state = "falling"
	task.spawn(function()
		Plots.fallTree(eaten, b.pos)
		if b.state == "falling" then
			b.dragging = eaten
			b.state = "dragging"
		elseif eaten.Parent then
			Beavers.dropStolen(eaten, b) -- bonked while it was tipping over
		end
	end)
end

local function step(b: Beaver, dt: number, now: number)
	-- knockback flight
	if b.state ~= "flying" and (b.y > 0 or b.vy ~= 0 or b.vel.Magnitude > 0.5) then
		b.pos += b.vel * dt
		b.vel *= math.max(0, 1 - 3 * dt)
		b.vy -= GRAVITY * dt
		b.y += b.vy * dt
		if b.y <= 0 then
			b.y = 0
			b.vy = 0
		end
	end
	if b.frozenUntil > 0 and now >= b.frozenUntil then
		b.frozenUntil = 0
		setIce(b, false)
	end

	local bob = 0
	local roll = 0
	local chewing = false
	if b.state == "dead" then
		roll = math.pi -- belly up
	elseif b.state == "flying" then
		local f = b.flight :: any
		local t = math.min((now - f.t0) / f.dur, 1)
		b.pos = f.from:Lerp(f.to, t)
		b.y = 4 * 14 * t * (1 - t) -- an arc 14 studs high at the top
		roll = t * math.pi * 4 -- tumbling
		if t >= 1 then
			b.y = 0
			b.state = "toTree"
			b.flight = nil
			Fx.poof(b.pos + Vector3.new(0, 1, 0), Color3.fromRGB(140, 110, 80))
			-- go for the tree nearest the landing spot
			local best, bestDist = nil, math.huge
			for _, plot in Plots.all() do
				if canEat(plot) then
					local d = (Plots.center(plot) - b.pos).Magnitude
					if d < bestDist then
						best, bestDist = plot, d
					end
				end
			end
			b.target = best
		end
	elseif now < b.stunnedUntil or now < b.frozenUntil then
		if now < b.stunnedUntil then
			bob = math.sin(now * 30) * 0.2
		end
	elseif b.state == "falling" then
		-- wait for the tree to finish tipping over
	elseif b.state == "dragging" then
		local tree = b.dragging
		-- head for the door pad (so the path goes round the mound), then right into the hole:
		-- the tree only counts once the thief is actually at the lodge's opening
		local hole = Burrow.nearestHole(b.pos)
		local door = Burrow.nearestDoor(b.pos)
		local toHole = (hole - b.pos).Magnitude
		local home = if toHole <= (door - hole).Magnitude + 1 then hole else door
		local d = home - b.pos
		if not tree or not tree.Parent then
			b.dragging = nil
			b.state = "retreat"
		elseif toHole < 2 then
			-- home: the tree is gone for good
			Plots.treeDelivered(tree)
			b.dragging = nil
			Fx.poof(b.pos + Vector3.new(0, 1, 0), Color3.fromRGB(140, 110, 80))
			remove(b)
			return
		else
			-- weave side to side so the chase isn't a straight line
			local dir = d.Unit
			local side = Vector3.new(-dir.Z, 0, dir.X)
			local weave = math.sin(b.zig + now * 2.6) * Config.ThiefZigzag * math.clamp(d.Magnitude / 15, 0, 1)
			b.facing = (dir + side * weave).Unit
			b.pos += b.facing * math.min(b.dragSpeed * dt, d.Magnitude)
			local eta = math.ceil((d.Magnitude + (if home == hole then 0 else (door - hole).Magnitude)) / b.dragSpeed)
			if tree:GetAttribute("LodgeEta") ~= eta then
				tree:SetAttribute("LodgeEta", eta)
			end
		end
	elseif b.state == "grab" then
		local tree = b.grabTree
		if not tree or tree.Parent ~= workspace or not dropped[tree] or not Plots.isStolen(tree) then
			-- (the owner picked it up first)
			b.grabTree = nil
			b.state = "retreat"
		else
			local far = steer(b, tree:GetPivot().Position, b.runSpeed, dt, headReach(b) + 1)
			if far <= 0.25 then
				dropped[tree] = nil
				b.grabTree = nil
				b.dragging = tree
				b.state = "dragging"
				Plots.regrab(tree)
				Fx.pop(b.model.PrimaryPart :: BasePart, "GOT IT!", Color3.fromRGB(255, 200, 120))
			end
		end
	elseif b.state == "retreat" then
		local plot = b.target
		if b.lookBackAt and now >= b.lookBackAt then
			b.lookBackAt = nil
			-- its tree vanished, but somebody quickly replanted: it notices and comes back
			if plot and canEat(plot) then
				b.state = "toTree"
				Fx.pop(b.model.PrimaryPart :: BasePart, "!", Color3.fromRGB(255, 200, 120))
				return
			end
		end
		local home = Burrow.nearestDoor(b.pos)
		if steer(b, home, b.speed, dt, 0) <= 0.25 then
			Fx.poof(b.pos + Vector3.new(0, 1, 0), Color3.fromRGB(140, 110, 80))
			remove(b)
			return
		end
	else -- "toTree"
		if b.scripted and not b.scripted.plot:GetAttribute("HasTree") then
			b.scripted = nil -- tree gone: become a normal beaver
			b.hp = Config.BeaverHits
		end
		local plot = b.target
		if not plot or not plot:GetAttribute("HasTree") or (plot:GetAttribute("Tutorial") and not b.scripted) then
			b.state = "retreat" -- our tree is gone: this wave is over
			if plot and not b.scripted then
				-- ...unless it's back by the time this beaver looks over its shoulder
				b.lookBackAt = now + Config.BeaverLookBackMin + math.random() * (Config.BeaverLookBackMax - Config.BeaverLookBackMin)
			end
		else
			local tree = Plots.treeOn(plot) :: Model
			local goal = Plots.center(plot)
			local toward = goal - b.pos
			local stopAt = Plots.trunkRadius(tree) + headReach(b)
			if toward.Magnitude > 0.01 then
				b.facing = toward.Unit
			end
			-- (small margin: stepping exactly up to stopAt can leave it a hair short
			-- forever because of float rounding, and then it never starts chewing)
			local far = toward.Magnitude - stopAt
			if far > 0.25 then
				-- walk in its own lane, bending back onto the tree near the end
				local side = Vector3.new(-b.facing.Z, 0, b.facing.X)
				local aim = toward + side * (b.lane * LANE_WIDTH * math.clamp(far / LANE_FADE, 0, 1))
				b.facing = aim.Unit
				b.pos += b.facing * math.min(b.speed * dt, far)
			else
				local rate = Config.BeaverChewPerSecond
				if b.scripted then
					-- the tutorial beaver waits for its audience, then chews like any other
					local root = b.scripted.player.Character and b.scripted.player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
					local watching = root and (flat(root.Position) - goal).Magnitude < Config.TutorialWatchDistance
					rate = if watching then rate * Config.TutorialBeaverChewFactor else 0
				end
				local hp = (tree:GetAttribute("Health") or 0) - rate * dt
				tree:SetAttribute("Health", hp)
				chewing = true -- the client plays the chomp animation
				if hp <= 0 then
					if b.thrower and b.thrower.Parent then
						-- a launched baby felled it: its thrower gets the beaver payout
						local feet = Plots.treeFeet(tree)
						local coins = Config.FellBaseCoins + feet * Config.FellCoinsPerFoot
						Coins.add(b.thrower, coins)
						Remotes.Toast:FireClient(b.thrower, `Your baby beaver felled a tree! +{coins} coins`)
						Events.fire(b.thrower, "TreeFelled", feet)
						b.thrower = nil -- (counted once)
					end
					fell(b, plot)
				end
			end
		end
	end

	-- slide around the burrow mound instead of walking through it (but not when arriving home)
	if b.state ~= "dead" and b.state ~= "flying" and b.state ~= "dragging" and b.state ~= "retreat" then
		local fromBurrow = b.pos - burrow
		if fromBurrow.Magnitude < BURROW_CLEAR and fromBurrow.Magnitude > 0.01 then
			b.pos = burrow + fromBurrow.Unit * BURROW_CLEAR
		end
	end

	if b.model:GetAttribute("Chewing") ~= chewing then
		b.model:SetAttribute("Chewing", chewing)
	end
	-- gallop (the Run clip) while grabbing or hauling a tree, so the legs match the speed
	local gait = if b.state == "dragging" or b.state == "grab" then "Run" else b.gait
	if b.model:GetAttribute("Gait") ~= gait then
		b.model:SetAttribute("Gait", gait)
	end
	local snow = Snow.groundAt(b.pos) -- walk up and over drifts
	local at = b.pos + Vector3.new(0, snow + height(b) + b.y + bob, 0)
	local cf = CFrame.lookAt(at, at + b.facing) * CFrame.Angles(0, 0, roll)
	b.model:PivotTo(cf)
	if b.dragging and b.state == "dragging" then
		-- trunk in its teeth, tree trailing behind
		local mouth = b.pos + b.facing * (headReach(b) - 0.3 * b.scale) + Vector3.new(0, snow + b.y + 0.6 * b.scale, 0)
		Plots.dragTree(b.dragging, mouth, b.facing, dt)
	end
end

-- Dropped trees nobody came for (or whose relay beaver got stopped) are caught.
local function stepDropped(now: number)
	for tree, d in dropped do
		if not tree.Parent then
			dropped[tree] = nil
			continue
		end
		local g = d.grabber
		local lost = g == nil or g.state ~= "grab" or g.grabTree ~= tree
		if lost or now - d.at > Config.RelayWait then
			dropped[tree] = nil
			if g and g.state == "grab" then
				g.state = "retreat"
				g.grabTree = nil
			end
			Plots.dropTree(tree, false) -- stays down for its owner (an NPC's goes back)
		end
	end
end

function Beavers.start()
	BeaverMesh.load()
	local old = workspace:FindFirstChild("Beavers")
	if old then
		old:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = "Beavers"
	folder.Parent = workspace
	burrow = Burrow.center()

	Rounds.onEnd(Beavers.roundEnd)

	RunService.Heartbeat:Connect(function(dt)
		stepWaves(dt)

		local now = os.clock()
		for _, b in table.clone(beavers) do
			if b.model.Parent then
				step(b, dt, now)
			end
		end
		stepDropped(now)

		-- personal space: walking beavers sidestep each other (and the ones chewing or
		-- frozen solid), so they spread around a trunk instead of stacking on one spot
		local push = math.min(1, dt * 8)
		for _, a in beavers do
			local walking = (a.state == "toTree" or a.state == "retreat" or a.state == "grab") and not a.model:GetAttribute("Chewing")
			if walking and now >= a.stunnedUntil and now >= a.frozenUntil then
				for _, o in beavers do
					if o ~= a and o.state ~= "dead" and o.state ~= "flying" then
						local d = Vector3.new(a.pos.X - o.pos.X, 0, a.pos.Z - o.pos.Z)
						local m = d.Magnitude
						local space = PERSONAL_SPACE * (a.scale + o.scale)
						if m < space then
							local away = if m > 0.01 then d / m else Vector3.new(a.lane, 0, 1).Unit
							a.pos += away * (space - m) * push * 0.5
						end
					end
				end
			end
		end
	end)
end

return Beavers
