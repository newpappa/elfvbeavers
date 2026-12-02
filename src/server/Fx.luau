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

return Fx
