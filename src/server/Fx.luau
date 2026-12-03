-- Small gray box effects: floating text and poofs.
local TweenService = game:GetService("TweenService")

local Fx = {}

function Fx.pop(adornee: Instance, text: string, color: Color3?)
	local bb = Instance.new("BillboardGui")
	bb.Size = UDim2.fromScale(6, 2)
	bb.StudsOffset = Vector3.new(0, 2, 0)
	bb.AlwaysOnTop = true
	bb.LightInfluence = 0
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.Text = text
	t.TextScaled = true
	t.Font = Enum.Font.FredokaOne
	t.TextColor3 = color or Color3.fromRGB(255, 230, 80)
	t.TextStrokeTransparency = 0
	t.Parent = bb
	bb.Parent = adornee
	TweenService:Create(bb, TweenInfo.new(0.7), { StudsOffset = Vector3.new(0, 6, 0) }):Play()
	TweenService:Create(t, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	task.delay(0.75, function()
		bb:Destroy()
	end)
end

function Fx.poof(position: Vector3, color: Color3?)
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.Transparency = 1
	p.Size = Vector3.one
	p.Position = position
	local e = Instance.new("ParticleEmitter")
	e.Color = ColorSequence.new(color or Color3.fromRGB(235, 235, 235))
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 2), NumberSequenceKeypoint.new(1, 0) })
	e.Lifetime = NumberRange.new(0.5, 0.9)
	e.Speed = NumberRange.new(10, 18)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Rate = 0
	e.Parent = p
	p.Parent = workspace
	e:Emit(40)
	task.delay(1.5, function()
		p:Destroy()
	end)
end

-- A frozen beaver bursts into ice chunks: the model goes invisible at once and a spray of
-- icy blocks flies out, bounces on the ground, then melts away. Returns a function that
-- makes the model visible again (player beavers come back; NPC beavers are just removed).
local ICE = Color3.fromRGB(140, 210, 255)
local CHUNKS = 14
local rng = Random.new()
function Fx.shatter(model: Model): () -> ()
	local cf, size = model:GetBoundingBox()
	local hidden: { [Instance]: number } = {}
	local guis: { BillboardGui } = {}
	for _, d in model:GetDescendants() do
		if (d:IsA("BasePart") or d:IsA("Decal")) and d.Transparency < 1 then
			hidden[d] = d.Transparency
			d.Transparency = 1
		elseif d:IsA("BillboardGui") and d.Enabled then
			d.Enabled = false
			table.insert(guis, d)
		end
	end
	local bulk = math.clamp((size.X + size.Y + size.Z) / 3, 1, 6)
	for _ = 1, CHUNKS do
		local c = Instance.new("Part")
		c.Name = "IceChunk"
		local s = bulk * rng:NextNumber(0.18, 0.42)
		c.Size = Vector3.new(s, s * rng:NextNumber(0.6, 1.3), s * rng:NextNumber(0.6, 1.3))
		c.Material = Enum.Material.Ice
		c.Color = ICE:Lerp(Color3.new(1, 1, 1), rng:NextNumber(0, 0.5))
		c.Transparency = 0.15
		c.CanQuery = false
		c.CanTouch = false
		c.Massless = true
		c.CastShadow = false
		local offset = Vector3.new(rng:NextNumber(-0.5, 0.5) * size.X, rng:NextNumber(-0.3, 0.5) * size.Y, rng:NextNumber(-0.5, 0.5) * size.Z)
		c.CFrame = (cf * CFrame.new(offset)) * CFrame.Angles(rng:NextNumber(0, 6.3), rng:NextNumber(0, 6.3), rng:NextNumber(0, 6.3))
		c.Parent = workspace
		local out = Vector3.new(offset.X, 0, offset.Z)
		out = if out.Magnitude > 0.05 then out.Unit else Vector3.new(rng:NextNumber(-1, 1), 0, rng:NextNumber(-1, 1)).Unit
		c.AssemblyLinearVelocity = out * rng:NextNumber(12, 26) + Vector3.new(0, rng:NextNumber(18, 34), 0)
		c.AssemblyAngularVelocity = Vector3.new(rng:NextNumber(-12, 12), rng:NextNumber(-12, 12), rng:NextNumber(-12, 12))
		pcall(function()
			c:SetNetworkOwner(nil) -- the server throws them, so everyone sees the same spray
		end)
		local life = rng:NextNumber(1.4, 2.0)
		task.delay(life, function()
			if c.Parent then
				TweenService:Create(c, TweenInfo.new(0.5), { Transparency = 1, Size = c.Size * 0.3 }):Play()
			end
		end)
		task.delay(life + 0.55, function()
			c:Destroy()
		end)
	end
	Fx.poof(cf.Position, ICE)
	return function()
		for d, t in hidden do
			if d.Parent then
				(d :: any).Transparency = t
			end
		end
		for _, g in guis do
			g.Enabled = true
		end
	end
end

return Fx
