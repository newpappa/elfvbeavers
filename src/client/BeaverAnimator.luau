-- Animates every beaver mesh (tag "AnimatedBeaver", added by server BeaverMesh) by
-- setting Bone.Transform each frame from the clips baked in Shared.BeaverAnim.
--
-- Locomotion: the model attribute Gait names the clip (Walk = waddle, FastWalk = Dad's
-- lumber, Trot = Mom, Run = Baby). The loop advances with distance travelled (Travel model
-- units of ground per loop), so the feet never slide at any speed.
-- Chomp: plays while the beaver model has attribute Chewing = true (NPCs) or
-- ChompUntil > server time (player bites).
--
-- Clip data is in Blender axes; the Blender -> Roblox axis mapping is worked out once
-- from the bones' rest positions, so importer axis settings can't break it.
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Anim = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("BeaverAnim"))

local BeaverAnimator = {}

local TAG = "AnimatedBeaver"
local MAX_DIST = 250 -- don't bother animating beavers further away than this

type Clip = { frames: number, travel: number?, bones: { [string]: { CFrame } } }
type State = {
	mesh: MeshPart,
	model: Instance,
	bones: { Bone },
	rest: { [Bone]: CFrame },
	k: number,
	phase: number,
	chompT: number,
	walkW: number,
	chompW: number,
	speed: number,
	lastPos: Vector3,
}

local states: { [MeshPart]: State } = {}
local clips: { [string]: Clip }? = nil

-- every axis-aligned rotation (24 of them), as (Blender vector -> Roblox vector) matrices
local function axisCandidates(): { CFrame }
	local axes = { Vector3.xAxis, -Vector3.xAxis, Vector3.yAxis, -Vector3.yAxis, Vector3.zAxis, -Vector3.zAxis }
	local out = {}
	for _, x in axes do
		for _, y in axes do
			if math.abs(x:Dot(y)) < 0.5 then
				table.insert(out, CFrame.fromMatrix(Vector3.zero, x, y, x:Cross(y)))
			end
		end
	end
	return out
end

local function v3(t): Vector3
	return Vector3.new(t[1], t[2], t[3])
end

-- Bake the clips into Roblox-axis CFrames (positions still in model units).
local function buildClips(C: CFrame)
	clips = {}
	local Ci = C:Inverse()
	for name, clip in Anim.Clips do
		local out: Clip = { frames = clip.Frames, travel = clip.Travel, bones = {} }
		for bone, vals in clip.Bones do
			local seq = table.create(clip.Frames)
			for f = 0, clip.Frames - 1 do
				local i = f * 7
				local d = C:VectorToWorldSpace(Vector3.new(vals[i + 1], vals[i + 2], vals[i + 3]))
				local q = CFrame.new(0, 0, 0, vals[i + 4], vals[i + 5], vals[i + 6], vals[i + 7])
				seq[f + 1] = CFrame.new(d) * (C * q * Ci)
			end
			out.bones[bone] = seq
		end
		clips[name] = out
	end
end

local function sample(clip: Clip, bone: string, t: number): CFrame?
	local seq = clip.bones[bone]
	if not seq then
		return nil
	end
	local x = (t % 1) * clip.frames
	local i0 = math.floor(x)
	local a = x - i0
	return seq[i0 + 1]:Lerp(seq[(i0 + 1) % clip.frames + 1], a)
end

local function register(mesh: MeshPart)
	if states[mesh] or not mesh:IsDescendantOf(workspace) then
		return
	end
	-- bones parents-first, with mesh-space rest frames
	local bones, rest, byName = {}, {}, {}
	local function walk(parent: Instance, cf: CFrame)
		for _, b in parent:GetChildren() do
			if b:IsA("Bone") then
				local c = cf * b.CFrame
				table.insert(bones, b)
				rest[b] = c
				byName[b.Name] = c.Position
				walk(b, c)
			end
		end
	end
	walk(mesh, CFrame.identity)
	local p, h = byName.pelvis, byName.head
	if not (p and h and byName.root) then
		warn("[BeaverAnimator] beaver mesh is missing pelvis/head/root bones")
		return
	end
	local k = (p - h).Magnitude / (v3(Anim.Rest.pelvis) - v3(Anim.Rest.head)).Magnitude

	if not clips then
		-- pick the axis mapping that best explains where the bones ended up
		local best, bestErr = CFrame.identity, math.huge
		local root0 = v3(Anim.Rest.root)
		for _, C in axisCandidates() do
			local err = 0
			for name, pos in byName do
				local r = Anim.Rest[name]
				if r then
					local guess = byName.root + C:VectorToWorldSpace((v3(r) - root0) * k)
					err += (guess - pos).Magnitude
				end
			end
			if err < bestErr then
				best, bestErr = C, err
			end
		end
		buildClips(best)
	end

	states[mesh] = {
		mesh = mesh,
		model = mesh.Parent :: Instance,
		bones = bones,
		rest = rest,
		k = k,
		phase = 0,
		chompT = 0,
		walkW = 0,
		chompW = 0,
		speed = 0,
		lastPos = mesh.Position,
	}
end

local function approach(x: number, target: number, rate: number): number
	if x < target then
		return math.min(target, x + rate)
	end
	return math.max(target, x - rate)
end

local function step(dt: number)
	if not clips or dt <= 0 then
		return
	end
	local all = clips :: { [string]: Clip }
	local chomp = all.Chomp
	local cam = workspace.CurrentCamera
	local now = workspace:GetServerTimeNow()
	for mesh, st in states do
		if not mesh.Parent then
			states[mesh] = nil
			continue
		end
		local pos = mesh.Position
		local moved = Vector3.new(pos.X - st.lastPos.X, 0, pos.Z - st.lastPos.Z).Magnitude
		st.lastPos = pos
		if moved > 20 then
			moved = 0 -- teleported
		end
		st.speed += (moved / dt - st.speed) * math.min(1, dt * 10)
		if cam and (cam.CFrame.Position - pos).Magnitude > MAX_DIST then
			continue
		end

		local model = st.model
		local walk = all[model:GetAttribute("Gait") or "Walk"] or all.Walk
		local chewing = model:GetAttribute("Chewing") == true or (model:GetAttribute("ChompUntil") or 0) > now
		st.phase = (st.phase + moved / ((walk.travel or 1) * st.k)) % 1
		st.walkW = approach(st.walkW, if st.speed > 0.6 then 1 else 0, dt * 6)
		st.chompW = approach(st.chompW, if chewing then 1 else 0, dt * 8)
		if st.chompW > 0 then
			st.chompT = (st.chompT + dt * Anim.Clips.Chomp.Fps / chomp.frames) % 1
		else
			st.chompT = 0
		end

		local desired: { [Instance]: CFrame } = {}
		for _, bone in st.bones do
			local d = CFrame.identity
			if st.walkW > 0 then
				local w = sample(walk, bone.Name, st.phase)
				if w then
					d = d:Lerp(w, st.walkW)
				end
			end
			if st.chompW > 0 then
				local c = sample(chomp, bone.Name, st.chompT)
				if c then
					d = d:Lerp(c, st.chompW)
				end
			end
			local r = st.rest[bone]
			local want = CFrame.new(r.Position + d.Position * st.k) * d.Rotation * r.Rotation
			desired[bone] = want
			local parentCf = desired[bone.Parent :: Instance] or CFrame.identity
			bone.Transform = (parentCf * bone.CFrame):Inverse() * want
		end
	end
end

function BeaverAnimator.start()
	for _, m in CollectionService:GetTagged(TAG) do
		register(m :: MeshPart)
	end
	CollectionService:GetInstanceAddedSignal(TAG):Connect(function(m)
		-- tags can arrive before the bones do
		task.defer(function()
			if (m :: MeshPart):FindFirstChildWhichIsA("Bone") or (task.wait(1) and m:FindFirstChild("root", true)) then
				register(m :: MeshPart)
			end
		end)
	end)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(m)
		states[m :: MeshPart] = nil
	end)
	RunService.PreRender:Connect(step)
end

return BeaverAnimator
