-- A little wooden name sign stuck in the snow outside every plot's train ring (art/props PlotSign),
-- facing the middle of the map where elves spawn. It shows the same text as the plot's floating
-- label ("newpappax's tree · 26 ft" / "Plot 3 · OPEN"). The client turns your own sign gold
-- and floats a marker above your tree from afar (src/client/init.client.luau, "My tree").
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local PropMesh = require(script.Parent.PropMesh)
local Plots = require(script.Parent.Plots)

local PlotSigns = {}

-- studs from the plot centre: just outside the train ring (rails at Config.TrainRadius, ties ~1.6
-- wider), on the side facing the middle, so it stands in front of the track
local EDGE = Config.TrainRadius + 3.6
local BOARD = Vector3.new(4.4, 1.5, 0.05) -- the sign's two planks (front face), studs
local BOARD_Y = 2.35 -- board centre above the ground
local BOARD_Z = -0.14 -- just in front of the planks (sign faces -Z)

local function labelText(plot: Model): TextLabel?
	local pad = plot:FindFirstChild("Pad")
	local bb = pad and pad:FindFirstChild("Label")
	return bb and bb:FindFirstChild("TextLabel") :: TextLabel?
end

local function build(plot: Model)
	local center = Plots.center(plot)
	local toMiddle = Vector3.new(-center.X, 0, -center.Z)
	toMiddle = if toMiddle.Magnitude > 0.1 then toMiddle.Unit else Vector3.zAxis
	local at = center + toMiddle * EDGE
	local cf = CFrame.lookAt(at, at + toMiddle) -- -Z (the sign's front) faces the middle

	local old = plot:FindFirstChild("PlotSign")
	if old then
		old:Destroy()
	end
	local sign = Instance.new("Model")
	sign.Name = "PlotSign"
	local mesh = PropMesh.get("PlotSign")
	if mesh then
		mesh:PivotTo(cf)
		mesh.Parent = sign
	end

	local face = Instance.new("Part")
	face.Name = "Face"
	face.Size = BOARD
	face.Transparency = 1
	face.Anchored = true
	face.CanCollide = false
	face.CanQuery = false
	face.CanTouch = false
	face.CFrame = cf * CFrame.new(0, BOARD_Y, BOARD_Z)
	if not mesh then -- gray box fallback: a visible board
		face.Transparency = 0
		face.Size = Vector3.new(4.4, 1.5, 0.3)
		face.Color = Color3.fromRGB(140, 95, 60)
	end
	face.Parent = sign

	local gui = Instance.new("SurfaceGui")
	gui.Name = "SignGui"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.LightInfluence = 0.3
	gui.Parent = face
	local text = Instance.new("TextLabel")
	text.Name = "Text"
	text.BackgroundTransparency = 1
	text.Size = UDim2.fromScale(0.94, 0.9)
	text.Position = UDim2.fromScale(0.03, 0.05)
	text.Font = Enum.Font.FredokaOne
	text.TextScaled = true
	text.TextColor3 = Color3.fromRGB(255, 243, 214)
	text.TextStrokeColor3 = Color3.fromRGB(58, 34, 18)
	text.TextStrokeTransparency = 0.1
	text.Parent = gui
	sign.Parent = plot

	local source = labelText(plot)
	local function sync()
		local t = source and source.Text or ""
		-- "Jason's tree · 26 ft" reads better on two lines on a small sign
		text.Text = string.gsub(t, " · ", "\n")
	end
	if source then
		source:GetPropertyChangedSignal("Text"):Connect(sync)
	end
	sync()
end

function PlotSigns.start()
	for _, plot in Plots.slots() do
		build(plot)
	end
end

return PlotSigns
