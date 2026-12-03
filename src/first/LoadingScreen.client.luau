-- Loading screen (ReplicatedFirst): hides the gray box world until every Blender asset is in.
-- Kept bare on purpose: the title, the studio name and the bar (no status lines or tips).
--   1. Covers the screen at once (Roblox's default loading screen is removed).
--   2. Waits for the game to load and for the server to finish loading the meshes
--      (ReplicatedStorage attribute AssetsReady, set by server TrainMesh after Tree/Prop/Train).
--   3. Preloads the mesh and texture content of everything dressed in the world, with progress.
--   4. Fades out and reports how long it took (funnel step "Loaded", server Analytics).
-- Never blocks for more than MAX_WAIT seconds, so a slow asset can't trap a player here.
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local Players = game:GetService("Players")
local ContentProvider = game:GetService("ContentProvider")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")

local MAX_WAIT = 45
local started = os.clock()

ReplicatedFirst:RemoveDefaultLoadingScreen()
local player = Players.LocalPlayer

local gui = Instance.new("ScreenGui")
gui.Name = "LoadingScreen"
gui.IgnoreGuiInset = true
gui.DisplayOrder = 1000
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

local bg = Instance.new("Frame")
bg.Size = UDim2.fromScale(1, 1)
bg.BackgroundColor3 = Color3.new(1, 1, 1)
bg.BorderSizePixel = 0
bg.Parent = gui
local grad = Instance.new("UIGradient")
grad.Rotation = 90
grad.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(18, 32, 58)),
	ColorSequenceKeypoint.new(0.65, Color3.fromRGB(24, 58, 44)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(230, 236, 240)),
})
grad.Parent = bg

-- snowfall
local flakes = {}
local rng = Random.new()
for i = 1, 70 do
	local f = Instance.new("Frame")
	local s = rng:NextInteger(3, 9)
	f.Size = UDim2.fromOffset(s, s)
	f.BackgroundColor3 = Color3.new(1, 1, 1)
	f.BackgroundTransparency = rng:NextNumber(0.1, 0.5)
	f.BorderSizePixel = 0
	f.Position = UDim2.fromScale(rng:NextNumber(), rng:NextNumber())
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = f
	f.Parent = bg
	flakes[i] = { frame = f, speed = rng:NextNumber(0.04, 0.12), drift = rng:NextNumber(-0.02, 0.02), phase = rng:NextNumber(0, 6) }
end

local function text(props)
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = Color3.fromRGB(255, 243, 214)
	l.TextStrokeColor3 = Color3.fromRGB(58, 34, 18)
	l.TextStrokeTransparency = 0
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	for k, v in props do
		l[k] = v
	end
	l.Parent = bg
	return l
end

local titleText = text({ Text = "ELVES vs BEAVERS", Size = UDim2.fromScale(0.8, 0.16), Position = UDim2.fromScale(0.5, 0.36) })

-- the lettered logo (art/ui/build_ui.py) replaces the plain title as soon as it has loaded
task.spawn(function()
	local shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared", 15)
	local lib = shared and shared:WaitForChild("AssetLibrary", 15)
	local mod = lib and lib:WaitForChild("ui", 15)
	local ok, ids = pcall(require, mod)
	local id = ok and type(ids) == "table" and ids["Logo.png"]
	if not id then
		return
	end
	local logo = Instance.new("ImageLabel")
	logo.Name = "Logo"
	logo.BackgroundTransparency = 1
	logo.Image = id
	logo.ScaleType = Enum.ScaleType.Fit
	logo.AnchorPoint = Vector2.new(0.5, 0.5)
	logo.Size = UDim2.fromScale(0.62, 0.3)
	logo.Position = UDim2.fromScale(0.5, 0.36)
	logo.ImageTransparency = 1
	logo.Parent = bg
	local scale = Instance.new("UIScale")
	scale.Scale = 0.8
	scale.Parent = logo
	pcall(function()
		ContentProvider:PreloadAsync({ logo })
	end)
	if not logo.Parent then
		return
	end
	titleText.Visible = false
	TweenService:Create(logo, TweenInfo.new(0.25), { ImageTransparency = 0 }):Play()
	TweenService:Create(scale, TweenInfo.new(0.45, Enum.EasingStyle.Back), { Scale = 1 }):Play()
end)

-- candy-stripe progress bar in a wooden frame
local frame = Instance.new("Frame")
frame.AnchorPoint = Vector2.new(0.5, 0.5)
frame.Size = UDim2.fromScale(0.5, 0.045)
frame.Position = UDim2.fromScale(0.5, 0.6)
frame.BackgroundColor3 = Color3.fromRGB(122, 74, 42)
frame.Parent = bg
local fc = Instance.new("UICorner")
fc.CornerRadius = UDim.new(1, 0)
fc.Parent = frame
local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(58, 34, 21)
stroke.Thickness = 4
stroke.Parent = frame
local fill = Instance.new("Frame")
fill.Size = UDim2.fromScale(0, 1)
fill.BackgroundColor3 = Color3.new(1, 1, 1)
fill.BorderSizePixel = 0
fill.ClipsDescendants = true
fill.Parent = frame
local fillc = Instance.new("UICorner")
fillc.CornerRadius = UDim.new(1, 0)
fillc.Parent = fill
local stripes = Instance.new("UIGradient")
local keys = {}
for k = 0, 12 do
	local t = k / 12
	local red = k % 2 == 0
	table.insert(keys, ColorSequenceKeypoint.new(t, red and Color3.fromRGB(200, 53, 43) or Color3.fromRGB(244, 239, 230)))
end
stripes.Color = ColorSequence.new(keys)
stripes.Parent = fill

text({
	Text = "N3ON Games",
	TextColor3 = Color3.fromRGB(58, 34, 18),
	TextStrokeTransparency = 1,
	Size = UDim2.fromScale(0.4, 0.04),
	Position = UDim2.fromScale(0.5, 0.92),
})

gui.Parent = player:WaitForChild("PlayerGui")

local snowConn = RunService.RenderStepped:Connect(function(dt)
	for _, f in flakes do
		local p = f.frame.Position
		local y = p.Y.Scale + f.speed * dt
		local x = p.X.Scale + f.drift * dt + math.sin(os.clock() + f.phase) * 0.0006
		if y > 1.02 then
			y = -0.02
			x = rng:NextNumber()
		end
		f.frame.Position = UDim2.fromScale(x, y)
	end
end)

local progress = 0
local function setProgress(p: number, _msg: string?)
	progress = math.max(progress, math.clamp(p, 0, 1))
	TweenService:Create(fill, TweenInfo.new(0.2), { Size = UDim2.fromScale(progress, 1) }):Play()
end

local function timedOut(): boolean
	return os.clock() - started > MAX_WAIT
end

-- 1. the place itself
if not game:IsLoaded() then
	game.Loaded:Wait()
end
setProgress(0.15, "Shoveling snow...")

-- 2. the server's Blender assets (trees, props, train)
local ReplicatedStorage = game:GetService("ReplicatedStorage")
while not ReplicatedStorage:GetAttribute("AssetsReady") and not timedOut() do
	setProgress(progress + 0.004, "Planting trees and laying tracks...")
	task.wait(0.1)
end
setProgress(0.35, "Hanging the decorations...")

-- 3. preload the content behind every mesh and texture now in the world
local list: { Instance } = {}
local seen: { [string]: boolean } = {}
local function collect(root: Instance)
	for _, d in root:GetDescendants() do
		local id = if d:IsA("MeshPart") then d.MeshId .. d.TextureID elseif d:IsA("Texture") or d:IsA("Decal") then d.Texture else nil
		if id and id ~= "" and not seen[id] then
			seen[id] = true
			table.insert(list, d)
		end
	end
end
collect(workspace)
-- the snow ground's MaterialVariant maps (without these the ground pops in blurry). Game
-- scripts can't read a MaterialVariant's map ids and PreloadAsync skips them, so preload the
-- textures by id from the asphalt asset library instead (each held by a throwaway Decal).
local lib = ReplicatedStorage:FindFirstChild("Shared") and ReplicatedStorage.Shared:FindFirstChild("AssetLibrary")
local snowLib = lib and lib:FindFirstChild("snow")
local okSnow, snowIds = pcall(require, snowLib)
if okSnow and type(snowIds) == "table" then
	for file, id in snowIds do
		if string.match(file, "%.png$") and not seen[id] then
			seen[id] = true
			local holder = Instance.new("Decal") -- (a bare id string fails to preload)
			holder.Texture = id
			table.insert(list, holder)
		end
	end
end
-- and the UI art (coin, ribbons, item renders...), so menus never open with blank pictures
local uiLib = lib and lib:FindFirstChild("ui")
local okUi, uiIds = pcall(require, uiLib)
if okUi and type(uiIds) == "table" then
	for file, id in uiIds do
		if (string.match(file, "%.png$") or string.match(file, "%.wav$")) and not seen[id] then
			seen[id] = true
			local holder = if string.match(file, "%.wav$") then Instance.new("Sound") else Instance.new("Decal")
			if holder:IsA("Sound") then
				holder.SoundId = id
			else
				(holder :: Decal).Texture = id
			end
			table.insert(list, holder)
		end
	end
end
-- and the game's sound effects (shared/Sounds), so the first bonk or click isn't silent
-- (not the music: the Heat track is 100 s long, and music fades in anyway)
local soundsMod = ReplicatedStorage:FindFirstChild("Shared") and ReplicatedStorage.Shared:FindFirstChild("Sounds")
local okSounds, Sounds = pcall(require, soundsMod)
if okSounds and type(Sounds) == "table" and type(Sounds.ids) == "table" then
	for name, id in Sounds.ids do
		if not string.match(name, "^Music_") and not seen[id] then
			seen[id] = true
			local holder = Instance.new("Sound")
			holder.SoundId = id
			table.insert(list, holder)
		end
	end
end
local done = 0
local total = math.max(1, #list)
local finished = false
task.spawn(function()
	pcall(function()
		ContentProvider:PreloadAsync(list, function()
			done += 1
			setProgress(0.35 + 0.6 * done / total, `Waking the beavers... {done}/{total}`)
		end)
	end)
	finished = true
end)
while not finished and not timedOut() do
	task.wait(0.1)
end

-- 4. out
setProgress(1, "Let's go!")
task.wait(0.35)
local ok, remotes = pcall(function()
	return ReplicatedStorage:WaitForChild("Remotes", 5)
end)
local loaded = ok and remotes and remotes:FindFirstChild("AnalyticsLoaded")
if loaded then
	(loaded :: RemoteEvent):FireServer(os.clock() - started)
end
local fade = TweenInfo.new(0.6)
TweenService:Create(bg, fade, { BackgroundTransparency = 1 }):Play()
for _, d in bg:GetDescendants() do
	if d:IsA("TextLabel") then
		TweenService:Create(d, fade, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	elseif d:IsA("Frame") then
		TweenService:Create(d, fade, { BackgroundTransparency = 1 }):Play()
	elseif d:IsA("ImageLabel") then
		TweenService:Create(d, fade, { ImageTransparency = 1 }):Play()
	elseif d:IsA("UIStroke") then
		TweenService:Create(d, fade, { Transparency = 1 }):Play()
	end
end
task.wait(0.65)
snowConn:Disconnect()
gui:Destroy()
