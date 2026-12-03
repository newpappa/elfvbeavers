-- Client: prompt filtering, carry and club poses, ragdoll, and the HUD
-- (round timer, banners, "beaver got your tree" popup, end of round reward).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local StarterGui = game:GetService("StarterGui")

local player = Players.LocalPlayer
require(script:WaitForChild("BeaverAnimator")).start()
require(script:WaitForChild("TrainRenderer")).start()
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local function isBeaver(): boolean
	return player:GetAttribute("Role") == "Beaver"
end

------------------------------------------------------------------------
-- Prompts: only show what makes sense for this player right now
------------------------------------------------------------------------

local function promptPlot(prompt: ProximityPrompt): Instance?
	local att = prompt.Parent -- Prompt -> Attachment -> Pad -> Plot
	local pad = att and att.Parent
	return pad and pad.Parent
end

-- A shop tool of this kind ("coal", "bomb"...) in your hotbar or hands.
local function hasKind(kind: string): boolean
	for _, holder in { player:FindFirstChildOfClass("Backpack"), player.Character } do
		if holder then
			for _, t in holder:GetChildren() do
				if t:IsA("Tool") and t:GetAttribute("Kind") == kind then
					return true
				end
			end
		end
	end
	return false
end

local function shouldShow(prompt: ProximityPrompt): boolean
	if isBeaver() then
		return false
	end
	if player.Character and player.Character:GetAttribute("Ragdolled") then
		return false -- no prompts while flying through the air
	end
	local action = prompt:GetAttribute("Action")
	local holding = player:GetAttribute("Holding") or ""
	if action == "OpenDecorations" or action == "OpenClubs" then
		return true
	end
	if action == "SellLog" then
		return holding == "Log" -- carrying your chopped tree to the King Beaver
	end
	if action == "PickUpTree" then
		-- your stolen tree, dropped by its thief (a held decoration goes back in your bag)
		return prompt:GetAttribute("Owner") == player.Name and (holding == "" or holding == "Decoration")
	end
	if action == "FeedCoal" then
		local plot = promptPlot(prompt)
		return plot ~= nil and plot:GetAttribute("Owner") == player.Name and plot:GetAttribute("HasTree") == true and hasKind("coal")
	end
	local plot = promptPlot(prompt)
	if not plot then
		return true
	end
	local owner = plot:GetAttribute("Owner") or ""
	local hasTree = plot:GetAttribute("HasTree") == true
	if action == "Plant" then
		local heldFor = plot:GetAttribute("ReservedFor")
		return holding == "Tree" and owner == "" and (heldFor == nil or heldFor == player.Name)
	elseif action == "Decorate" then
		return holding == "Decoration" and owner == player.Name and hasTree
	end
	return true
end

local prompts: { ProximityPrompt } = {}
local function track(inst: Instance)
	if inst:IsA("ProximityPrompt") and inst:GetAttribute("Action") then
		table.insert(prompts, inst)
	end
end
for _, d in workspace:GetDescendants() do
	track(d)
end
workspace.DescendantAdded:Connect(track)

local acc = 0
RunService.Heartbeat:Connect(function(dt)
	acc += dt
	if acc < 0.1 then
		return
	end
	acc = 0
	for i = #prompts, 1, -1 do
		local p = prompts[i]
		if not p.Parent then
			table.remove(prompts, i)
		else
			p.Enabled = shouldShow(p)
		end
	end
end)

------------------------------------------------------------------------
-- Poses: carry with arm straight out, and a club chop
------------------------------------------------------------------------

local ARM_OUT = CFrame.Angles(math.rad(90), 0, 0)
local swingStart = 0
local SWING_TIME = 0.28

local function joint(character: Model, partName: string, jointName: string): any
	local p = character:FindFirstChild(partName)
	local j = p and p:FindFirstChild(jointName)
	if j and (j:IsA("AnimationConstraint") or j:IsA("Motor6D")) then
		return j
	end
	return nil
end

local function hookTool(tool: Instance)
	if tool:IsA("Tool") and (tool:GetAttribute("IsClub") or tool:GetAttribute("Kind") == "axe") and not tool:GetAttribute("Hooked") then
		tool:SetAttribute("Hooked", true)
		tool.Activated:Connect(function()
			swingStart = os.clock()
		end)
	end
end

local function hookCharacter(character: Model)
	for _, c in character:GetChildren() do
		hookTool(c)
	end
	character.ChildAdded:Connect(hookTool)
end
if player.Character then
	hookCharacter(player.Character)
end
player.CharacterAdded:Connect(function(character)
	hookCharacter(character)
	-- The server swaps in a custom beaver body; point the camera at it.
	local humanoid = character:WaitForChild("Humanoid", 5)
	if humanoid then
		workspace.CurrentCamera.CameraSubject = humanoid
	end
end)

RunService.PreSimulation:Connect(function()
	local character = player.Character
	if not character or character:GetAttribute("Ragdolled") then
		return
	end
	local shoulder = joint(character, "RightUpperArm", "RightShoulder")
	if not shoulder then
		return
	end
	local t = (os.clock() - swingStart) / SWING_TIME
	if t < 1 then
		-- wind up over the head, then chop down in front
		local angle = math.rad(170 - 190 * math.sin(t * math.pi / 2))
		shoulder.Transform = CFrame.Angles(angle, 0, 0)
	elseif (player:GetAttribute("Holding") or "") ~= "" then
		shoulder.Transform = ARM_OUT
		local elbow = joint(character, "RightLowerArm", "RightElbow")
		if elbow then
			elbow.Transform = CFrame.identity
		end
		local wrist = joint(character, "RightHand", "RightWrist")
		if wrist then
			wrist.Transform = CFrame.identity
		end
	end
end)

------------------------------------------------------------------------
-- Ragdoll: the server flings a ragdoll copy; the camera follows it
------------------------------------------------------------------------

Remotes.Ragdoll.OnClientEvent:Connect(function(mode: any, arg: any)
	local camera = workspace.CurrentCamera
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if mode == "fling" then
		-- beaver body: launch it ourselves (we own its physics)
		if humanoid and root then
			humanoid:ChangeState(Enum.HumanoidStateType.Physics)
			root.AssemblyLinearVelocity = arg
			local flat = Vector3.new(arg.X, 0, arg.Z)
			root.AssemblyAngularVelocity = flat.Magnitude > 0.1 and flat.Unit:Cross(Vector3.yAxis) * -6 or Vector3.zero
		end
	elseif mode == "recover" then
		if humanoid and root then
			local look = root.CFrame.LookVector
			local flat = Vector3.new(look.X, 0, look.Z)
			if flat.Magnitude < 0.1 then
				flat = Vector3.new(0, 0, -1)
			end
			local at = root.Position + Vector3.new(0, 1.5, 0)
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			root.CFrame = CFrame.lookAt(at, at + flat)
			humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
	elseif mode == true then
		-- elf: the server flings a ragdoll copy; follow it. If the copy hadn't
		-- streamed in when the message arrived, wait a moment for it.
		local target = arg
		if not target then
			local copy = workspace:WaitForChild(player.Name .. "_Ragdoll", 1)
			target = copy and (copy:WaitForChild("UpperTorso", 1) or copy:FindFirstChild("Torso") or copy.PrimaryPart)
		end
		if target then
			camera.CameraSubject = target
		end
	elseif humanoid then
		camera.CameraSubject = humanoid
	end
end)

-- Beaver players chew by clicking or tapping.
local UserInputService = game:GetService("UserInputService")
local aimingLaunch = false -- set by the Launch baby beaver ability (below)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed or not isBeaver() or aimingLaunch then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		Remotes.Chew:FireServer()
	end
end)

------------------------------------------------------------------------
-- HUD
------------------------------------------------------------------------

local gui = Instance.new("ScreenGui")
gui.Name = "ElfHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = player:WaitForChild("PlayerGui")

local function label(parent: Instance, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextColor3 = Color3.new(1, 1, 1)
	l.TextStrokeTransparency = 0.2
	l.TextScaled = true
	for k, v in props do
		(l :: any)[k] = v
	end
	l.Parent = parent
	return l
end

local function button(parent: Instance, text: string, color: Color3, pos: UDim2): TextButton
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromScale(0.42, 0.28)
	b.Position = pos
	b.AnchorPoint = Vector2.new(0.5, 0)
	b.BackgroundColor3 = color
	b.Font = Enum.Font.FredokaOne
	b.TextScaled = true
	b.TextColor3 = Color3.new(1, 1, 1)
	b.Text = text
	b.AutoButtonColor = true
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0.2, 0)
	c.Parent = b
	b.Parent = parent
	return b
end

-- Round timer
local timer = label(gui, {
	Size = UDim2.fromScale(0.3, 0.05),
	Position = UDim2.fromScale(0.5, 0.02),
	AnchorPoint = Vector2.new(0.5, 0),
	Text = "",
})

RunService.RenderStepped:Connect(function()
	local state = ReplicatedStorage:GetAttribute("RoundState")
	local endsAt = ReplicatedStorage:GetAttribute("RoundEndsAt") or 0
	local left = math.max(0, math.ceil(endsAt - workspace:GetServerTimeNow()))
	if state == "Playing" then
		timer.Text = `{left}s`
		timer.TextColor3 = left <= 5 and Color3.fromRGB(255, 90, 90) or Color3.new(1, 1, 1)
	elseif state == "Intermission" then
		timer.Text = `Next round in {left}`
		timer.TextColor3 = Color3.new(1, 1, 1)
	else
		timer.Text = "Round over!"
	end
end)

-- Big banner
local bannerFrame = Instance.new("Frame")
bannerFrame.Size = UDim2.fromScale(0.8, 0.2)
bannerFrame.Position = UDim2.fromScale(0.5, 0.3)
bannerFrame.AnchorPoint = Vector2.new(0.5, 0.5)
bannerFrame.BackgroundTransparency = 1
bannerFrame.Visible = false
bannerFrame.Parent = gui
local bannerScale = Instance.new("UIScale")
bannerScale.Parent = bannerFrame
local bannerTitle = label(bannerFrame, { Size = UDim2.fromScale(1, 0.6), Text = "" })
local bannerSub = label(bannerFrame, { Size = UDim2.fromScale(1, 0.35), Position = UDim2.fromScale(0, 0.62), Text = "", TextColor3 = Color3.fromRGB(255, 220, 90) })
local bannerToken = 0

local function showBanner(title: string, sub: string?, duration: number?)
	bannerToken += 1
	local token = bannerToken
	bannerTitle.Text = title
	bannerSub.Text = sub or ""
	bannerFrame.Visible = true
	bannerScale.Scale = 0.3
	TweenService:Create(bannerScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	task.delay(duration or 2.5, function()
		if token == bannerToken then
			bannerFrame.Visible = false
		end
	end)
end
Remotes.Banner.OnClientEvent:Connect(function(title, sub)
	showBanner(title, sub)
end)

-- Toast
local toast = label(gui, {
	Size = UDim2.fromScale(0.5, 0.05),
	Position = UDim2.fromScale(0.5, 0.12),
	AnchorPoint = Vector2.new(0.5, 0),
	Text = "",
	Visible = false,
})
local toastToken = 0
Remotes.Toast.OnClientEvent:Connect(function(text)
	toastToken += 1
	local token = toastToken
	toast.Text = text
	toast.Visible = true
	task.delay(2.5, function()
		if token == toastToken then
			toast.Visible = false
		end
	end)
end)

-- "A beaver got your tree!" popup
local popup = Instance.new("Frame")
popup.Name = "EatenPopup"
popup.Size = UDim2.fromScale(0.5, 0.2)
-- low on the screen, just above the hotbar, so you can watch the beavers haul your tree off
popup.Position = UDim2.new(0.5, 0, 1, -84)
popup.AnchorPoint = Vector2.new(0.5, 1)
popup.BackgroundColor3 = Color3.fromRGB(35, 35, 45)
popup.BackgroundTransparency = 0.1
popup.Visible = false
popup.Parent = gui
local pc = Instance.new("UICorner")
pc.CornerRadius = UDim.new(0.08, 0)
pc.Parent = popup
local ratio = Instance.new("UIAspectRatioConstraint")
ratio.AspectRatio = 3.8
ratio.Parent = popup
local popupTitle = label(popup, { Size = UDim2.fromScale(0.9, 0.36), Position = UDim2.fromScale(0.05, 0.08), Text = "A beaver got your tree!" })
local newTreeBtn = button(popup, "Play as elf", Color3.fromRGB(60, 160, 80), UDim2.fromScale(0.27, 0.52))
newTreeBtn.Name = "NewTree"
newTreeBtn.Size = UDim2.fromScale(0.42, 0.38)
local beaverBtn = button(popup, "Play as beaver", Color3.fromRGB(150, 100, 60), UDim2.fromScale(0.73, 0.52))
beaverBtn.Name = "PlayBeaver"
beaverBtn.Size = UDim2.fromScale(0.42, 0.38)
-- both buttons share one text size: the biggest that fits "Play as beaver"
local function fitButtonText()
	local h, w = beaverBtn.AbsoluteSize.Y, beaverBtn.AbsoluteSize.X
	local size = math.floor(h * 0.62)
	while size > 8 and game:GetService("TextService"):GetTextSize(beaverBtn.Text, size, beaverBtn.Font, Vector2.new(1e4, 1e4)).X > w * 0.88 do
		size -= 1
	end
	for _, b in { newTreeBtn, beaverBtn } do
		b.TextScaled = false
		b.TextSize = size
	end
end
beaverBtn:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitButtonText)
fitButtonText()

Remotes.TreeEaten.OnClientEvent:Connect(function(saved)
	popupTitle.Text = if typeof(saved) == "number" and saved > 0
		then `Your tree reached the lodge! ({saved} decoration{saved == 1 and "" or "s"} saved)`
		else "Your tree reached the lodge!"
	popup.Visible = true
	local s = popup:FindFirstChildOfClass("UIScale") or Instance.new("UIScale")
	s.Parent = popup
	s.Scale = 0.5
	TweenService:Create(s, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end)
newTreeBtn.Activated:Connect(function()
	popup.Visible = false
	Remotes.EatenChoice:FireServer("tree")
end)
beaverBtn.Activated:Connect(function()
	popup.Visible = false
	Remotes.EatenChoice:FireServer("beaver")
end)

-- Beaver bar
local beaverBar = Instance.new("Frame")
beaverBar.Name = "BeaverBar"
beaverBar.Size = UDim2.fromScale(0.36, 0.1)
beaverBar.Position = UDim2.fromScale(0.5, 0.97)
beaverBar.AnchorPoint = Vector2.new(0.5, 1)
beaverBar.BackgroundTransparency = 1
beaverBar.Visible = false
beaverBar.Parent = gui
local beaverHint = label(beaverBar, { Size = UDim2.fromScale(1, 0.4), Text = "Click or tap next to a tree to chew it" })
local elfBtn = button(beaverBar, "Become an elf", Color3.fromRGB(60, 160, 80), UDim2.fromScale(0.27, 0.48))
elfBtn.Size = UDim2.fromScale(0.46, 0.5)
elfBtn.Name = "BecomeElf"
elfBtn.Activated:Connect(function()
	Remotes.BecomeElf:FireServer()
end)

-- Abilities: "Launch baby beaver". Press it, aim with the crosshair, click or tap to throw.
local launchBtn = button(beaverBar, "", Color3.fromRGB(150, 100, 60), UDim2.fromScale(0.75, 0.48))
launchBtn.Name = "LaunchBaby"
launchBtn.Size = UDim2.fromScale(0.46, 0.5)
local crosshair = Instance.new("Frame")
crosshair.Name = "Crosshair"
crosshair.Size = UDim2.fromOffset(44, 44)
crosshair.AnchorPoint = Vector2.new(0.5, 0.5)
crosshair.BackgroundTransparency = 1
crosshair.Visible = false
crosshair.ZIndex = 20
crosshair.Parent = gui
for _, r in { { 44, 4 }, { 4, 44 } } do
	local bar = Instance.new("Frame")
	bar.Size = UDim2.fromOffset(r[1], r[2])
	bar.Position = UDim2.fromScale(0.5, 0.5)
	bar.AnchorPoint = Vector2.new(0.5, 0.5)
	bar.BackgroundColor3 = Color3.fromRGB(255, 220, 90)
	bar.BorderSizePixel = 0
	bar.ZIndex = 20
	bar.Parent = crosshair
end
local ringStroke = Instance.new("UIStroke")
ringStroke.Thickness = 3
ringStroke.Color = Color3.fromRGB(255, 220, 90)
ringStroke.Parent = crosshair
local ringCorner = Instance.new("UICorner")
ringCorner.CornerRadius = UDim.new(1, 0)
ringCorner.Parent = crosshair

local function setAiming(on: boolean)
	aimingLaunch = on
	crosshair.Visible = on
	beaverHint.Text = if on then "Click or tap where to throw the baby beaver" else "Click or tap next to a tree to chew it"
	launchBtn.Text = if on then "Cancel" else `Launch baby ${Config.BabyLaunchPrice}`
end
launchBtn.Activated:Connect(function()
	setAiming(not aimingLaunch)
end)
local function aimPoint(screen: Vector2): Vector3?
	local camera = workspace.CurrentCamera
	local ray = camera:ScreenPointToRay(screen.X, screen.Y) -- input.Position excludes the top bar inset
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { player.Character :: Instance }
	local hit = workspace:Raycast(ray.Origin, ray.Direction * 500, params)
	return hit and hit.Position or nil
end
UserInputService.InputBegan:Connect(function(input, processed)
	if not aimingLaunch or processed then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		local at = aimPoint(Vector2.new(input.Position.X, input.Position.Y))
		if at then
			Remotes.LaunchBaby:FireServer(at)
		end
		setAiming(false)
	elseif input.KeyCode == Enum.KeyCode.Escape then
		setAiming(false)
	end
end)
RunService.RenderStepped:Connect(function()
	if aimingLaunch then
		local m = UserInputService:GetMouseLocation()
		crosshair.Position = UDim2.fromOffset(m.X, m.Y)
	end
end)

local function onRole()
	local beaver = isBeaver()
	if not beaver then
		setAiming(false)
	end
	beaverBar.Visible = beaver
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, not beaver)
	end)
	if beaver then
		popup.Visible = false
	end
end
player:GetAttributeChangedSignal("Role"):Connect(onRole)
onRole()

-- End of round: a burst (the coins themselves fly into the counter, see below)
local function burst()
	local ring = Instance.new("Frame")
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.45)
	ring.Size = UDim2.fromOffset(40, 40)
	ring.BackgroundColor3 = Color3.fromRGB(255, 220, 80)
	ring.BackgroundTransparency = 0.2
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(1, 0)
	c.Parent = ring
	ring.Parent = gui
	TweenService:Create(ring, TweenInfo.new(0.6, Enum.EasingStyle.Quad), { Size = UDim2.fromOffset(900, 900), BackgroundTransparency = 1 }):Play()
	for i = 1, 14 do
		local ray = Instance.new("Frame")
		ray.AnchorPoint = Vector2.new(0.5, 0.5)
		ray.Position = UDim2.fromScale(0.5, 0.45)
		ray.Size = UDim2.fromOffset(16, 40)
		ray.Rotation = i * (360 / 14)
		ray.BackgroundColor3 = Color3.fromRGB(255, 240, 150)
		ray.BorderSizePixel = 0
		ray.Parent = gui
		local a = math.rad(ray.Rotation - 90)
		TweenService:Create(ray, TweenInfo.new(0.7, Enum.EasingStyle.Quad), {
			Position = UDim2.new(0.5, math.cos(a) * 420, 0.45, math.sin(a) * 420),
			Size = UDim2.fromOffset(6, 120),
			BackgroundTransparency = 1,
		}):Play()
		task.delay(0.75, function()
			ray:Destroy()
		end)
	end
	task.delay(0.65, function()
		ring:Destroy()
	end)
end

Remotes.RoundResult.OnClientEvent:Connect(function(data)
	if data.survived then
		burst()
		showBanner("You survived!", `+{data.coins} coins`, 2.2)
		if data.grew then
			task.delay(2.4, function()
				showBanner(`Your tree grew {data.grewBy} ft!`, `Now {data.feet} ft tall`, 2)
			end)
		end
	elseif data.beaver then
		showBanner("Round over!", "Chew more trees next round!", 2)
	else
		showBanner("Round over!", "Plant a tree to earn coins", 2)
	end
end)

------------------------------------------------------------------------
-- Left side: Shop button and coin counter. Earned coins fly into the counter.
------------------------------------------------------------------------

local side = Instance.new("Frame")
side.Name = "SideBar"
side.BackgroundTransparency = 1
side.Size = UDim2.fromOffset(170, 130)
side.Position = UDim2.new(0, 16, 0.42, 0)
side.Parent = gui

local shopBtn = Instance.new("TextButton")
shopBtn.Name = "ShopButton"
shopBtn.Size = UDim2.fromOffset(170, 60)
shopBtn.BackgroundColor3 = Color3.fromRGB(140, 140, 140)
shopBtn.Font = Enum.Font.FredokaOne
shopBtn.TextScaled = true
shopBtn.TextColor3 = Color3.new(1, 1, 1)
shopBtn.Text = "Shop"
local sc = Instance.new("UICorner")
sc.CornerRadius = UDim.new(0, 10)
sc.Parent = shopBtn
local ss = Instance.new("UIStroke")
ss.Thickness = 3
ss.Color = Color3.fromRGB(60, 60, 60)
ss.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
ss.Parent = shopBtn
shopBtn.Parent = side
shopBtn.Visible = false -- removed for now: shops open from the carts

local coinBox = Instance.new("Frame")
coinBox.Name = "Coins"
coinBox.Size = UDim2.fromOffset(170, 50)
coinBox.Position = UDim2.fromOffset(0, 0)
coinBox.BackgroundTransparency = 1
coinBox.Parent = side
local coinIcon = Instance.new("TextLabel")
coinIcon.Size = UDim2.fromOffset(44, 44)
coinIcon.Position = UDim2.fromOffset(0, 3)
coinIcon.BackgroundColor3 = Color3.fromRGB(255, 200, 40)
coinIcon.Text = "$"
coinIcon.Font = Enum.Font.FredokaOne
coinIcon.TextScaled = true
coinIcon.TextColor3 = Color3.fromRGB(150, 100, 0)
local ci = Instance.new("UICorner")
ci.CornerRadius = UDim.new(1, 0)
ci.Parent = coinIcon
coinIcon.Parent = coinBox
local coinIconScale = Instance.new("UIScale")
coinIconScale.Parent = coinIcon
local coinText = label(coinBox, {
	Size = UDim2.fromOffset(120, 44),
	Position = UDim2.fromOffset(52, 3),
	TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = Color3.fromRGB(120, 255, 120),
	Text = "0",
})

local shown = 0 -- what the counter displays (catches up as coins land)
local function setShown(v: number)
	shown = v
	coinText.Text = tostring(math.floor(v))
end

local function coinsValue(): IntValue?
	local stats = player:FindFirstChild("leaderstats")
	return stats and stats:FindFirstChild("Coins") :: IntValue?
end

-- Coins pop out around the middle of the screen and fly into the counter.
local function flyCoins(amount: number)
	local count = math.clamp(math.floor(amount / 3), 3, 24)
	local target = coinIcon.AbsolutePosition + coinIcon.AbsoluteSize / 2
	local per = amount / count
	for i = 1, count do
		task.delay(i * 0.04, function()
			local coin = Instance.new("TextLabel")
			coin.AnchorPoint = Vector2.new(0.5, 0.5)
			coin.Size = UDim2.fromOffset(34, 34)
			coin.Position = UDim2.new(0.5, math.random(-220, 220), 0.5, math.random(-120, 120))
			coin.BackgroundColor3 = Color3.fromRGB(255, 200, 40)
			coin.Text = "$"
			coin.Font = Enum.Font.FredokaOne
			coin.TextScaled = true
			coin.TextColor3 = Color3.fromRGB(150, 100, 0)
			coin.ZIndex = 20
			local c = Instance.new("UICorner")
			c.CornerRadius = UDim.new(1, 0)
			c.Parent = coin
			local st = Instance.new("UIStroke")
			st.Color = Color3.fromRGB(200, 140, 0)
			st.Thickness = 3
			st.Parent = coin
			coin.Parent = gui
			local tw = TweenService:Create(coin, TweenInfo.new(0.55 + math.random() * 0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Position = UDim2.fromOffset(target.X, target.Y),
				Size = UDim2.fromOffset(20, 20),
			})
			tw:Play()
			tw.Completed:Connect(function()
				coin:Destroy()
				setShown(shown + per)
				coinIconScale.Scale = 1.25
				TweenService:Create(coinIconScale, TweenInfo.new(0.15), { Scale = 1 }):Play()
				local v = coinsValue()
				if v and math.abs(shown - v.Value) < 0.5 then
					setShown(v.Value)
				end
			end)
		end)
	end
	-- make sure it settles on the exact value
	task.delay(count * 0.04 + 1.1, function()
		local v = coinsValue()
		if v then
			setShown(v.Value)
		end
	end)
end

task.spawn(function()
	local stats = player:WaitForChild("leaderstats")
	local v = stats:WaitForChild("Coins") :: IntValue
	local last = v.Value
	setShown(last)
	v.Changed:Connect(function(new)
		local delta = new - last
		last = new
		if delta > 0 then
			flyCoins(delta)
		else
			setShown(new)
		end
	end)
end)

------------------------------------------------------------------------
-- Shop window: Clubs and Decorations tabs, one card per item in Config
------------------------------------------------------------------------

local shop = Instance.new("Frame")
shop.Name = "ShopWindow"
shop.Size = UDim2.fromOffset(1000, 690) -- SHOP_W x SHOP_H; scaled to fit by fitShop()
shop.Position = UDim2.fromScale(0.5, 0.5)
shop.AnchorPoint = Vector2.new(0.5, 0.5)
shop.BackgroundColor3 = Color3.fromRGB(45, 45, 50)
shop.Visible = false
shop.ZIndex = 10
shop.Parent = gui
local shc = Instance.new("UICorner")
shc.CornerRadius = UDim.new(0, 16)
shc.Parent = shop
local shopScale = Instance.new("UIScale")
shopScale.Parent = shop
local SHOP_W, SHOP_H = 1000, 690
local CARD_W, CARD_H, CARD_GAP, PER_ROW = 300, 282, 18, 3

-- Largest scale (<= 1) at which the shop fits on screen below Roblox's top bar, clear of a
-- phone's notch / rounded corners, and centred in the space that's left.
local function fitShop(): number
	local screen = gui.AbsoluteSize
	if screen.X < 1 then
		return 1
	end
	local GuiService = game:GetService("GuiService")
	local top = math.max(GuiService.TopbarInset.Max.Y, 36) + 6
	local side = if screen.X < 1000 then 56 else 24 -- notch / rounded corners on phones
	local bottom = if screen.Y < 500 then 8 else 24
	local scale = math.min(1, (screen.X - side * 2) / SHOP_W, (screen.Y - top - bottom) / SHOP_H)
	shop.Position = UDim2.new(0.5, 0, 0, top + (screen.Y - top - bottom) / 2)
	return math.max(scale, 0.3)
end
local sizeLimit = Instance.new("UISizeConstraint")
sizeLimit.MaxSize = Vector2.new(SHOP_W, SHOP_H)
sizeLimit.Parent = shop

local shopTitle = label(shop, { Size = UDim2.fromOffset(150, 54), Position = UDim2.fromOffset(24, 14), Text = "Shop", TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 11 })
local closeBtn = Instance.new("TextButton")
closeBtn.Name = "Close"
closeBtn.Size = UDim2.fromOffset(54, 54)
closeBtn.Position = UDim2.new(1, -68, 0, 14)
closeBtn.BackgroundColor3 = Color3.fromRGB(200, 60, 60)
closeBtn.Text = "X"
closeBtn.Font = Enum.Font.FredokaOne
closeBtn.TextScaled = true
closeBtn.TextColor3 = Color3.new(1, 1, 1)
closeBtn.ZIndex = 11
local cc = Instance.new("UICorner")
cc.CornerRadius = UDim.new(0, 10)
cc.Parent = closeBtn
closeBtn.Parent = shop

local tabs: { [string]: TextButton } = {}
local currentTab = "Decorations"
local cards = Instance.new("Frame")
cards.BackgroundTransparency = 1
cards.Size = UDim2.new(1, -40, 1, -104)
cards.Position = UDim2.fromOffset(20, 88)
cards.ZIndex = 11
cards.Parent = shop
local layout = Instance.new("UIGridLayout")
layout.CellSize = UDim2.fromOffset(CARD_W, CARD_H)
layout.CellPadding = UDim2.fromOffset(CARD_GAP, CARD_GAP)
layout.FillDirectionMaxCells = PER_ROW
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.VerticalAlignment = Enum.VerticalAlignment.Top
layout.SortOrder = Enum.SortOrder.LayoutOrder -- cheapest first
layout.Parent = cards

local function makeTab(name: string, x: number)
	local b = Instance.new("TextButton")
	b.Name = name .. "Tab"
	b.Size = UDim2.fromOffset(220, 54)
	b.Position = UDim2.fromOffset(x, 14)
	b.Font = Enum.Font.FredokaOne
	b.TextScaled = true
	b.Text = name
	b.TextColor3 = Color3.new(1, 1, 1)
	b.ZIndex = 11
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 10)
	c.Parent = b
	b.Parent = shop
	tabs[name] = b
	return b
end

-- Standing at either cart (both sell everything).
local function decoNear(): boolean
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local market = workspace:FindFirstChild("GrayBox") and workspace.GrayBox:FindFirstChild("Market")
	if not root or not market then
		return false
	end
	for _, name in { "DecorationsShop", "WeaponsShop" } do
		local shopPart = market:FindFirstChild(name) :: BasePart?
		if shopPart and not shopPart:GetAttribute("Closed") then
			local front = (shopPart.CFrame * CFrame.new(0, 0, -shopPart.Size.Z / 2 - 4)).Position
			if (Vector3.new(root.Position.X, 0, root.Position.Z) - Vector3.new(front.X, 0, front.Z)).Magnitude <= Config.DecorationShopRange then
				return true
			end
		end
	end
	return false
end

local cardButtons: { { button: TextButton, def: any, kind: string } } = {}

-- The real Blender prop in a little turntable view, when the server has published it.
local function meshIcon(def: any, parent: Instance): boolean
	local assets = ReplicatedStorage:FindFirstChild("PropAssets")
	local proto = assets and assets:FindFirstChild(def.id) :: BasePart?
	if not proto then
		return false
	end
	local vp = Instance.new("ViewportFrame")
	vp.Size = UDim2.fromOffset(124, 124)
	vp.Position = UDim2.new(0.5, -62, 0, 6)
	vp.BackgroundTransparency = 1
	vp.LightDirection = Vector3.new(-1, -1.5, -0.6)
	vp.Ambient = Color3.fromRGB(170, 165, 160)
	vp.ZIndex = 12
	local model = Instance.new("Model")
	local copy = proto:Clone()
	copy.Parent = model
	if def.id == "Bulb" then
		copy.Color = Color3.fromRGB(230, 40, 40)
	end
	model.Parent = vp
	local cf, size = model:GetBoundingBox()
	local cam = Instance.new("Camera")
	local d = size.Magnitude * 1.05
	local tilt = if def.id == "Garland" then 0.75 else 0.15
	cam.FieldOfView = 40
	cam.CFrame = CFrame.lookAt(cf.Position + Vector3.new(0.35, tilt, -1).Unit * d, cf.Position)
	cam.Parent = vp
	vp.CurrentCamera = cam
	vp.Parent = parent
	return true
end

local function iconFor(kind: string, def: any, parent: Instance)
	if meshIcon(def, parent) then
		return
	end
	-- gray box swatches until the real meshes exist
	local f = Instance.new("Frame")
	f.Size = UDim2.fromOffset(70, 70)
	f.Position = UDim2.new(0.5, -35, 0, 12)
	f.ZIndex = 12
	f.BorderSizePixel = 0
	if kind == "Clubs" then
		f.BackgroundColor3 = def.color
		f.Size = UDim2.fromOffset(16 + def.length * 3, 70)
		f.Position = UDim2.new(0.5, -(16 + def.length * 3) / 2, 0, 12)
	else
		f.BackgroundColor3 = def.id == "Bulb" and Color3.fromRGB(230, 40, 40) or def.id == "CandyCane" and Color3.fromRGB(220, 30, 40) or def.id == "Garland" and Color3.fromRGB(210, 215, 225) or Color3.fromRGB(255, 210, 40)
		local c = Instance.new("UICorner")
		c.CornerRadius = def.id == "Bulb" and UDim.new(1, 0) or UDim.new(0, 6)
		c.Parent = f
		if def.id == "CandyCane" then
			f.Size = UDim2.fromOffset(18, 70)
			f.Position = UDim2.new(0.5, -9, 0, 12)
		elseif def.id == "Star" then
			f.Rotation = 45
			f.Size = UDim2.fromOffset(56, 56)
			f.Position = UDim2.new(0.5, -28, 0, 19)
		end
	end
	f.Parent = parent
end

local function buildCards(kind: string)
	for _, c in cards:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	table.clear(cardButtons)
	local list = {}
	for _, def in (kind == "Clubs" and Config.Clubs or Config.Decorations) do
		if not def.free then -- (everyone already has the Stick)
			table.insert(list, def)
		end
	end
	for i, def in list do
		local card = Instance.new("Frame")
		card.Name = def.id
		card.LayoutOrder = i
		card.Size = UDim2.fromOffset(CARD_W, CARD_H)
		card.BackgroundColor3 = Color3.fromRGB(70, 70, 78)
		card.ZIndex = 11
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 12)
		c.Parent = card
		card.Parent = cards
		iconFor(kind, def, card)
		label(card, { Size = UDim2.new(1, -20, 0, 36), Position = UDim2.fromOffset(10, 130), Text = def.name, ZIndex = 12 })
		local stats = kind == "Clubs" and (def.blurb or "") or `+{def.roundBonus} coins each round your tree stands`
		local blurb = label(card, {
			Size = UDim2.new(1, -24, 0, 44),
			Position = UDim2.fromOffset(12, 166),
			Text = stats,
			TextColor3 = Color3.fromRGB(225, 225, 230),
			TextWrapped = true,
			ZIndex = 12,
		})
		local cap = Instance.new("UITextSizeConstraint")
		cap.MaxTextSize = 22
		cap.MinTextSize = 14
		cap.Parent = blurb
		local b = Instance.new("TextButton")
		b.Name = "Buy"
		b.Size = UDim2.new(1, -28, 0, 46)
		b.Position = UDim2.new(0, 14, 1, -58)
		b.Font = Enum.Font.FredokaOne
		b.TextScaled = true
		b.TextColor3 = Color3.new(1, 1, 1)
		b.ZIndex = 12
		local bc = Instance.new("UICorner")
		bc.CornerRadius = UDim.new(0, 10)
		bc.Parent = b
		b.Parent = card
		b.Activated:Connect(function()
			Remotes.Buy:FireServer(kind, def.id)
			if kind == "Decorations" then
				shop.Visible = false -- go carry it to your tree
			end
		end)
		table.insert(cardButtons, { button = b, def = def, kind = kind })
	end
end

local function refreshCards()
	local v = coinsValue()
	local coins = v and v.Value or 0
	local holding = player:GetAttribute("Holding") or ""
	for _, entry in cardButtons do
		local ok, text = true, `Buy  ${entry.def.price}`
		if coins < entry.def.price then
			ok, text = false, `Need ${entry.def.price}`
		elseif not decoNear() then
			ok, text = false, "Go to a cart"
		elseif entry.kind == "Decorations" and holding ~= "" then
			ok, text = false, "Hands full"
		end
		entry.button.Text = text
		entry.button.AutoButtonColor = ok
		entry.button.Active = ok
		entry.button.BackgroundColor3 = ok and Color3.fromRGB(60, 170, 80) or Color3.fromRGB(110, 110, 115)
	end
	for name, b in tabs do
		b.BackgroundColor3 = name == currentTab and Color3.fromRGB(90, 130, 220) or Color3.fromRGB(80, 80, 88)
	end
end

local function openShop(tab: string?)
	if isBeaver() then
		return
	end
	-- each cart only sells its own items
	currentTab = tab or currentTab
	shopTitle.Text = "Shop"
	buildCards(currentTab)
	refreshCards()
	shop.Visible = true
	local fit = fitShop()
	shopScale.Scale = 0.6 * fit
	TweenService:Create(shopScale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = fit }):Play()
end

closeBtn.Activated:Connect(function()
	shop.Visible = false
end)
-- one window, two tabs (both carts sell both)
makeTab("Clubs", 200).Text = "Weapons"
makeTab("Decorations", 436)
for name, b in tabs do
	b.Activated:Connect(function()
		currentTab = name
		buildCards(name)
		refreshCards()
	end)
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
	if shop.Visible then
		shopScale.Scale = fitShop() -- rotation / window resize
	end
end)
shopBtn.Activated:Connect(function()
	if shop.Visible then
		shop.Visible = false
	else
		openShop(nil)
	end
end)
Remotes.OpenShop.OnClientEvent:Connect(function(tab)
	openShop(tab)
end)
task.spawn(function()
	while true do
		task.wait(0.25)
		if shop.Visible then
			refreshCards()
		end
		side.Visible = not isBeaver()
		if isBeaver() then
			shop.Visible = false
		end
	end
end)

------------------------------------------------------------------------
-- Tree falls: slow-mo look while it tips, camera shake when it lands
------------------------------------------------------------------------

local Lighting = game:GetService("Lighting")
local grade = Instance.new("ColorCorrectionEffect")
grade.Name = "TimberGrade"
grade.Parent = Lighting
local shakeUntil, shakeStrength = 0, 0

RunService:BindToRenderStep("TimberShake", Enum.RenderPriority.Camera.Value + 1, function()
	local now = os.clock()
	if now < shakeUntil then
		local k = (shakeUntil - now) / 0.5
		local m = shakeStrength * k
		local cam = workspace.CurrentCamera
		cam.CFrame = cam.CFrame * CFrame.Angles(math.rad((math.random() - 0.5) * m), math.rad((math.random() - 0.5) * m), 0)
	end
end)

Remotes.TreeFall.OnClientEvent:Connect(function(position: Vector3, duration: number)
	local cam = workspace.CurrentCamera
	local dist = (cam.CFrame.Position - position).Magnitude
	if dist > 140 then
		return
	end
	local closeness = 1 - math.clamp(dist / 140, 0, 1)
	-- "slow-mo": colors drain and the view pushes in while the tree creeps over
	local fov = cam.FieldOfView
	TweenService:Create(grade, TweenInfo.new(0.2), { Saturation = -0.7 * closeness, Contrast = 0.15 * closeness }):Play()
	TweenService:Create(cam, TweenInfo.new(duration, Enum.EasingStyle.Sine), { FieldOfView = fov - 14 * closeness }):Play()
	task.delay(duration, function()
		-- crash
		shakeStrength = 6 * closeness + 1
		shakeUntil = os.clock() + 0.5
		TweenService:Create(grade, TweenInfo.new(0.5), { Saturation = 0, Contrast = 0 }):Play()
		TweenService:Create(cam, TweenInfo.new(0.35, Enum.EasingStyle.Back), { FieldOfView = fov }):Play()
	end)
end)

------------------------------------------------------------------------
-- First-time tutorial: step text and chevrons on the ground
------------------------------------------------------------------------

local stepLabel = label(gui, {
	Name = "TutorialStep",
	Size = UDim2.fromScale(0.5, 0.06),
	Position = UDim2.fromScale(0.5, 0.075),
	AnchorPoint = Vector2.new(0.5, 0),
	TextColor3 = Color3.fromRGB(255, 225, 60),
	Text = "",
	Visible = false,
})

local chevronFolder = Instance.new("Folder")
chevronFolder.Name = "TutorialChevrons"
chevronFolder.Parent = workspace
local chevrons: { { BasePart } } = {}
local SPACING = 5
local MAX_CHEVRONS = 40

local function chevron(i: number): { BasePart }
	local c = chevrons[i]
	if c then
		return c
	end
	c = {}
	for _ = 1, 2 do
		local arm = Instance.new("Part")
		arm.Anchored = true
		arm.CanCollide = false
		arm.CanQuery = false
		arm.CanTouch = false
		arm.CastShadow = false
		arm.Material = Enum.Material.Neon
		arm.Color = Color3.fromRGB(255, 220, 50)
		arm.Size = Vector3.new(0.5, 0.2, 2.4)
		arm.Parent = chevronFolder
		table.insert(c, arm)
	end
	chevrons[i] = c
	return c
end

RunService.RenderStepped:Connect(function()
	local step = player:GetAttribute("TutorialStep") or 0
	local targetPos = player:GetAttribute("TutorialTarget")
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	stepLabel.Visible = step > 0
	stepLabel.Text = player:GetAttribute("TutorialText") or ""
	local used = 0
	if step > 0 and typeof(targetPos) == "Vector3" and root then
		local from = Vector3.new(root.Position.X, 0.3, root.Position.Z)
		local to = Vector3.new(targetPos.X, 0.3, targetPos.Z)
		local path = to - from
		local len = path.Magnitude
		if len > 4 then
			local dir = path.Unit
			local scroll = (os.clock() * 10) % SPACING
			local d = 3 + scroll
			while d < len - 2 and used < MAX_CHEVRONS do
				used += 1
				local apex = from + dir * d
				local base = CFrame.lookAt(apex, apex + dir)
				local arms = chevron(used)
				arms[1].CFrame = base * CFrame.Angles(0, math.rad(40), 0) * CFrame.new(0, 0, 1.2)
				arms[2].CFrame = base * CFrame.Angles(0, math.rad(-40), 0) * CFrame.new(0, 0, 1.2)
				arms[1].Transparency = 0.1
				arms[2].Transparency = 0.1
				d += SPACING
			end
		end
	end
	for i = used + 1, #chevrons do
		chevrons[i][1].Transparency = 1
		chevrons[i][2].Transparency = 1
	end
end)

------------------------------------------------------------------------
-- My tree: your plot's sign and label turn gold (they already read "<username>'s tree"),
-- and a gold marker floats high above your tree's top so you can spot it across the map.
-- It hides when you're close, so it never sits over your own character.
------------------------------------------------------------------------

do
	local GOLD = Color3.fromRGB(255, 208, 64)
	local NEAR = 45 -- studs: closer than this the marker hides (you're at your tree)
	local plotsFolder = workspace:WaitForChild("GrayBox"):WaitForChild("Plots")

	local marker = Instance.new("BillboardGui")
	marker.Name = "MyTreeMarker"
	marker.Size = UDim2.fromOffset(220, 74)
	marker.AlwaysOnTop = false -- above the treetop, so nothing hides it; never drawn over you
	marker.LightInfluence = 0
	marker.MaxDistance = 2000
	marker.ResetOnSpawn = false
	local mText = Instance.new("TextLabel")
	mText.BackgroundTransparency = 1
	mText.Size = UDim2.new(1, 0, 0, 40)
	mText.Font = Enum.Font.FredokaOne
	mText.TextScaled = true
	mText.TextColor3 = GOLD
	mText.TextStrokeColor3 = Color3.fromRGB(58, 34, 18)
	mText.TextStrokeTransparency = 0
	mText.Text = `{player.Name}'s tree`
	mText.Parent = marker
	local arrow = Instance.new("TextLabel")
	arrow.BackgroundTransparency = 1
	arrow.Position = UDim2.fromOffset(0, 38)
	arrow.Size = UDim2.new(1, 0, 0, 34)
	arrow.Font = Enum.Font.FredokaOne
	arrow.TextScaled = true
	arrow.TextColor3 = GOLD
	arrow.TextStrokeColor3 = Color3.fromRGB(58, 34, 18)
	arrow.TextStrokeTransparency = 0
	arrow.Text = "▼"
	arrow.Parent = marker
	marker.Parent = player:WaitForChild("PlayerGui")

	local function texts(plot: Instance): (TextLabel?, TextLabel?)
		local pad = plot:FindFirstChild("Pad")
		local bb = pad and pad:FindFirstChild("Label")
		local sign = plot:FindFirstChild("PlotSign")
		local face = sign and sign:FindFirstChild("Face")
		local sg = face and face:FindFirstChild("SignGui")
		return bb and bb:FindFirstChild("TextLabel") :: TextLabel?, sg and sg:FindFirstChild("Text") :: TextLabel?
	end

	local baseColor: { [TextLabel]: Color3 } = {}
	local function style(l: TextLabel?, mine: boolean)
		if not l then
			return
		end
		baseColor[l] = baseColor[l] or l.TextColor3
		l.TextColor3 = if mine then GOLD else baseColor[l]
	end

	local myPlot: Instance? = nil
	local function refresh()
		myPlot = nil
		for _, plot in plotsFolder:GetChildren() do
			local mine = plot:GetAttribute("Owner") == player.Name
			local label, sign = texts(plot)
			style(label, mine)
			style(sign, mine)
			if mine then
				myPlot = plot
			end
		end
	end

	-- keep the marker just above the tree's top (it grows) and hide it up close
	local labelOf: BillboardGui? = nil
	task.spawn(function()
		while true do
			local tree = myPlot and myPlot:FindFirstChild("Tree")
			local pad = myPlot and myPlot:FindFirstChild("Pad") :: BasePart?
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if tree and tree:IsA("Model") and pad then
				local cf, size = tree:GetBoundingBox()
				local top = cf.Position.Y + size.Y / 2
				marker.Adornee = pad
				-- high in the sky (never at your character's height), and above the treetop
				marker.StudsOffset = Vector3.new(0, math.max(top - pad.Position.Y + 8, 30), 0) -- (WorldSpace follows the pad's rotation)
				local far = true
				if root then
					local d = root.Position - pad.Position
					far = Vector3.new(d.X, 0, d.Z).Magnitude > NEAR
				end
				marker.Enabled = far
				-- from afar the marker replaces the plot's small floating label
				local bb = pad:FindFirstChild("Label") :: BillboardGui?
				if bb then
					bb.Enabled = not far
				end
				if labelOf ~= bb and labelOf then
					labelOf.Enabled = true
				end
				labelOf = bb
			else
				marker.Enabled = false
				if labelOf then
					labelOf.Enabled = true
					labelOf = nil
				end
			end
			task.wait(0.3)
		end
	end)

	local hooked: { [Instance]: boolean } = {}
	local function hook(plot: Instance)
		if hooked[plot] then
			return
		end
		hooked[plot] = true
		plot:GetAttributeChangedSignal("Owner"):Connect(refresh)
		plot.ChildAdded:Connect(function()
			task.defer(refresh)
		end)
		task.spawn(function()
			local label, sign
			for _ = 1, 40 do
				label, sign = texts(plot)
				if label and sign then
					break
				end
				task.wait(0.25)
			end
			for _, l in { label, sign } do
				if l then
					-- the server rewrites the text (feet, open/closed); restyle after each write
					l:GetPropertyChangedSignal("Text"):Connect(function()
						task.defer(refresh)
					end)
				end
			end
			refresh()
		end)
	end
	for _, plot in plotsFolder:GetChildren() do
		hook(plot)
	end
	plotsFolder.ChildAdded:Connect(hook)
end

------------------------------------------------------------------------
-- Bag (core loop #10): decorations from a lost or sold tree wait here. Pick one to hold
-- it (then hang it at your tree with E, like a bought one), or hang them all at once.
------------------------------------------------------------------------

do
	local bagBtn = Instance.new("TextButton")
	bagBtn.Name = "BagButton"
	bagBtn.Size = UDim2.fromOffset(64, 64)
	bagBtn.Position = UDim2.fromOffset(0, 60)
	bagBtn.BackgroundColor3 = Color3.fromRGB(150, 95, 55)
	bagBtn.Text = ""
	bagBtn.AutoButtonColor = true
	local bc = Instance.new("UICorner")
	bc.CornerRadius = UDim.new(0, 14)
	bc.Parent = bagBtn
	local bs = Instance.new("UIStroke")
	bs.Thickness = 3
	bs.Color = Color3.fromRGB(80, 48, 25)
	bs.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	bs.Parent = bagBtn
	label(bagBtn, { Size = UDim2.fromScale(0.8, 0.8), Position = UDim2.fromScale(0.1, 0.06), Text = "🎒", TextStrokeTransparency = 1 })
	bagBtn.Parent = side
	-- how many are in it
	local badge = label(bagBtn, {
		Size = UDim2.fromOffset(30, 30),
		Position = UDim2.new(1, -18, 0, -12),
		BackgroundTransparency = 0,
		BackgroundColor3 = Color3.fromRGB(220, 50, 50),
		Text = "0",
		ZIndex = 3,
	})
	local bdc = Instance.new("UICorner")
	bdc.CornerRadius = UDim.new(1, 0)
	bdc.Parent = badge

	local panel = Instance.new("Frame")
	panel.Name = "Bag"
	panel.Size = UDim2.fromOffset(470, 330)
	panel.Position = UDim2.new(0, 96, 0.42, -40)
	panel.BackgroundColor3 = Color3.fromRGB(45, 45, 50)
	panel.Visible = false
	panel.ZIndex = 8
	panel.Parent = gui
	local pc = Instance.new("UICorner")
	pc.CornerRadius = UDim.new(0, 16)
	pc.Parent = panel
	label(panel, { Size = UDim2.fromOffset(260, 44), Position = UDim2.fromOffset(18, 10), Text = "Your bag", TextXAlignment = Enum.TextXAlignment.Left, ZIndex = 9 })
	local close = Instance.new("TextButton")
	close.Size = UDim2.fromOffset(44, 44)
	close.Position = UDim2.new(1, -56, 0, 10)
	close.BackgroundColor3 = Color3.fromRGB(200, 60, 60)
	close.Text = "X"
	close.Font = Enum.Font.FredokaOne
	close.TextScaled = true
	close.TextColor3 = Color3.new(1, 1, 1)
	close.ZIndex = 9
	local cc2 = Instance.new("UICorner")
	cc2.CornerRadius = UDim.new(0, 10)
	cc2.Parent = close
	close.Parent = panel
	local hint = label(panel, {
		Size = UDim2.new(1, -36, 0, 24),
		Position = UDim2.fromOffset(18, 56),
		Text = "Pick one to hold it, then press E at your tree",
		TextColor3 = Color3.fromRGB(210, 210, 215),
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 9,
	})
	hint.TextScaled = true

	local grid = Instance.new("Frame")
	grid.BackgroundTransparency = 1
	grid.Size = UDim2.new(1, -36, 0, 160)
	grid.Position = UDim2.fromOffset(18, 88)
	grid.ZIndex = 9
	grid.Parent = panel
	local gl = Instance.new("UIListLayout")
	gl.FillDirection = Enum.FillDirection.Horizontal
	gl.Padding = UDim.new(0, 12)
	gl.SortOrder = Enum.SortOrder.LayoutOrder
	gl.Parent = grid

	local slots: { [string]: { frame: TextButton, count: TextLabel } } = {}
	local holders: { [string]: Frame } = {}
	-- 3D icons: the prop meshes reach ReplicatedStorage a few seconds after joining, so
	-- (re)draw them whenever the bag opens until they're the real thing
	local function drawIcon(def: any)
		local holder = holders[def.id]
		if holder:FindFirstChildOfClass("ViewportFrame") then
			return
		end
		holder:ClearAllChildren()
		iconFor("Decorations", def, holder)
		for _, d in holder:GetDescendants() do
			if d:IsA("GuiObject") then
				d.ZIndex = 10
			end
		end
		local vp = holder:FindFirstChildOfClass("ViewportFrame")
		if vp then
			vp.Size = UDim2.fromOffset(88, 88)
			vp.Position = UDim2.new(0.5, -44, 0, 4)
		end
	end
	for i, def in Config.Decorations do
		local cell = Instance.new("TextButton")
		cell.Name = def.id
		cell.LayoutOrder = i
		cell.Size = UDim2.fromOffset(98, 150)
		cell.BackgroundColor3 = Color3.fromRGB(70, 70, 78)
		cell.Text = ""
		cell.AutoButtonColor = true
		cell.ZIndex = 9
		local c = Instance.new("UICorner")
		c.CornerRadius = UDim.new(0, 12)
		c.Parent = cell
		cell.Parent = grid
		local holder = Instance.new("Frame")
		holder.BackgroundTransparency = 1
		holder.Size = UDim2.fromOffset(98, 96)
		holder.ZIndex = 10
		holder.Parent = cell
		holders[def.id] = holder
		drawIcon(def)
		label(cell, { Size = UDim2.new(1, -10, 0, 22), Position = UDim2.fromOffset(5, 94), Text = def.name, ZIndex = 10 })
		local count = label(cell, { Size = UDim2.new(1, -10, 0, 26), Position = UDim2.fromOffset(5, 118), Text = "x0", TextColor3 = Color3.fromRGB(255, 210, 80), ZIndex = 10 })
		cell.Activated:Connect(function()
			if (player:GetAttribute("Inv_" .. def.id) or 0) > 0 then
				Remotes.TakeDecoration:FireServer(def.id)
				panel.Visible = false -- off to the tree with it
			end
		end)
		slots[def.id] = { frame = cell, count = count }
	end

	local hangAll = Instance.new("TextButton")
	hangAll.Name = "HangAll"
	hangAll.Size = UDim2.new(1, -36, 0, 54)
	hangAll.Position = UDim2.new(0, 18, 1, -68)
	hangAll.BackgroundColor3 = Color3.fromRGB(60, 170, 80)
	hangAll.Font = Enum.Font.FredokaOne
	hangAll.TextScaled = true
	hangAll.TextColor3 = Color3.new(1, 1, 1)
	hangAll.Text = "Hang all on my tree"
	hangAll.ZIndex = 9
	local hc = Instance.new("UICorner")
	hc.CornerRadius = UDim.new(0, 12)
	hc.Parent = hangAll
	hangAll.Parent = panel
	hangAll.Activated:Connect(function()
		Remotes.DecorateAll:FireServer()
		panel.Visible = false
	end)

	local function toggleBag()
		if not bagBtn.Visible then
			return
		end
		panel.Visible = not panel.Visible
		if panel.Visible then
			for _, def in Config.Decorations do
				drawIcon(def)
			end
		end
	end
	bagBtn.Activated:Connect(toggleBag)
	-- B opens the bag too (not while typing in chat or a text box)
	game:GetService("UserInputService").InputBegan:Connect(function(input, processed)
		if not processed and input.KeyCode == Enum.KeyCode.B then
			toggleBag()
		end
	end)
	close.Activated:Connect(function()
		panel.Visible = false
	end)

	local plotsFolder = workspace:WaitForChild("GrayBox"):WaitForChild("Plots")
	task.spawn(function()
		while true do
			local total = player:GetAttribute("InvTotal") or 0
			badge.Text = tostring(total)
			badge.Visible = total > 0
			bagBtn.Visible = not isBeaver()
			if isBeaver() then
				panel.Visible = false
			end
			local planted = false
			for _, plot in plotsFolder:GetChildren() do
				if plot:GetAttribute("Owner") == player.Name and plot:GetAttribute("HasTree") then
					planted = true
				end
			end
			for id, slot in slots do
				local n = player:GetAttribute("Inv_" .. id) or 0
				slot.count.Text = `x{n}`
				slot.frame.BackgroundColor3 = if n > 0 then Color3.fromRGB(80, 80, 92) else Color3.fromRGB(58, 58, 64)
				slot.frame.AutoButtonColor = n > 0
			end
			local ok = total > 0 and planted
			hangAll.Text = if total == 0 then "Bag is empty" elseif planted then `Hang all {total} on my tree` else "Plant your tree to hang them"
			hangAll.BackgroundColor3 = if ok then Color3.fromRGB(60, 170, 80) else Color3.fromRGB(110, 110, 115)
			hangAll.AutoButtonColor = ok
			task.wait(0.25)
		end
	end)
end

------------------------------------------------------------------------
-- Tree theft chase (core loop #6): a big arrow to the thief, the countdown to the
-- lodge, and a red outline on your tree. Bonk the thief and it drops the tree: the arrow
-- points at it lying on the ground until you pick it up, then at your plot to replant it.
------------------------------------------------------------------------

do
	local RED = Color3.fromRGB(255, 70, 60)
	local chaseTree: Model? = nil
	local homePlot: Instance? = nil -- carrying a rescued tree back: the plot to replant it on

	local panel = Instance.new("Frame")
	panel.Name = "Chase"
	panel.Size = UDim2.fromScale(0.5, 0.2)
	panel.Position = UDim2.fromScale(0.5, 0.08)
	panel.AnchorPoint = Vector2.new(0.5, 0)
	panel.BackgroundTransparency = 1
	panel.Visible = false
	panel.Parent = gui
	local title = label(panel, { Size = UDim2.fromScale(1, 0.32), Text = "CATCH THE THIEF!", TextColor3 = RED })
	local eta = label(panel, { Size = UDim2.fromScale(1, 0.2), Position = UDim2.fromScale(0, 0.32), Text = "" })

	-- the arrow: a shaft and a head, built from frames, inside a holder we rotate
	local holder = Instance.new("Frame")
	holder.Size = UDim2.fromOffset(110, 110)
	holder.Position = UDim2.fromScale(0.5, 0.78)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.BackgroundTransparency = 1
	holder.Parent = panel
	local function bar(size: UDim2, pos: UDim2, rot: number)
		local f = Instance.new("Frame")
		f.Size = size
		f.Position = pos
		f.AnchorPoint = Vector2.new(0.5, 0.5)
		f.Rotation = rot
		f.BackgroundColor3 = RED
		f.BorderSizePixel = 0
		local st = Instance.new("UIStroke")
		st.Thickness = 3
		st.Color = Color3.new(1, 1, 1)
		st.Parent = f
		f.Parent = holder
	end
	-- points up (toward -Y) at Rotation 0: a shaft, and a ^ head whose two arms meet at the tip.
	-- (GUI Rotation is clockwise, so the left arm leans +45 and the right arm -45.)
	bar(UDim2.fromOffset(16, 72), UDim2.fromOffset(55, 66), 0)
	bar(UDim2.fromOffset(16, 52), UDim2.fromOffset(55 - 17, 12 + 17), 45)
	bar(UDim2.fromOffset(16, 52), UDim2.fromOffset(55 + 17, 12 + 17), -45)

	local outline = Instance.new("Highlight")
	outline.Name = "StolenTree"
	outline.FillColor = RED
	outline.FillTransparency = 0.6
	outline.OutlineColor = RED
	outline.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop

	local function stop()
		chaseTree = nil
		homePlot = nil
		panel.Visible = false
		outline.Parent = nil
	end

	Remotes.Chase.OnClientEvent:Connect(function(kind, tree)
		if kind == "start" and typeof(tree) == "Instance" then
			local again = chaseTree == tree -- a relay beaver grabbed it off the ground
			chaseTree = tree :: Model
			homePlot = nil
			outline.Adornee = tree
			outline.Parent = workspace
			panel.Visible = true
			if again then
				showBanner("Another beaver grabbed it!", "Get after it!", 1.8)
			else
				showBanner("Thief!", "Catch the beaver before it gets your tree to the lodge!", 2)
			end
		elseif kind == "dropped" and typeof(tree) == "Instance" then
			chaseTree = tree :: Model
			homePlot = nil
			outline.Adornee = tree
			outline.Parent = workspace
			panel.Visible = true
			showBanner("It dropped your tree!", "Run over and press E to pick it up", 2)
		elseif kind == "picked" and typeof(tree) == "Instance" then
			chaseTree = nil
			homePlot = tree
			outline.Parent = nil
			panel.Visible = true
			showBanner("You got your tree back!", "Carry it home and replant it", 2.2)
		elseif kind == "saved" then
			stop()
			showBanner("You got your tree back!", "Replanted, a little chewed", 2.5)
		else
			stop()
		end
	end)

	RunService.RenderStepped:Connect(function()
		local tree = chaseTree
		local home = homePlot
		if home then
			-- carrying it back: point at the plot until it's planted
			if player:GetAttribute("Holding") ~= "Tree" then
				stop()
				return
			end
			local pad = home:FindFirstChild("Pad") :: BasePart?
			if not pad then
				stop()
				return
			end
			local camera = workspace.CurrentCamera
			local p, onScreen = camera:WorldToViewportPoint(pad.Position)
			local size = camera.ViewportSize
			local dir = Vector2.new(p.X, p.Y) - Vector2.new(size.X / 2, size.Y / 2)
			if p.Z < 0 then
				dir = -dir
			end
			if onScreen and p.Z > 0 and dir.Magnitude < size.Y * 0.08 then
				dir = Vector2.new(0, 1)
			end
			holder.Rotation = math.deg(math.atan2(dir.X, -dir.Y))
			title.Text = "REPLANT YOUR TREE!"
			title.TextColor3 = Color3.fromRGB(120, 230, 120)
			eta.Text = "Press E on your plot"
			eta.TextColor3 = Color3.new(1, 1, 1)
			return
		end
		title.TextColor3 = RED
		if not tree then
			return
		end
		if not tree.Parent then
			stop()
			return
		end
		local camera = workspace.CurrentCamera
		local target = tree:GetPivot().Position
		local p, onScreen = camera:WorldToViewportPoint(target)
		local size = camera.ViewportSize
		local centre = Vector2.new(size.X / 2, size.Y / 2)
		local dir = Vector2.new(p.X, p.Y) - centre
		if p.Z < 0 then
			dir = -dir -- behind the camera: point the other way
		end
		if onScreen and p.Z > 0 and dir.Magnitude < size.Y * 0.08 then
			dir = Vector2.new(0, 1) -- straight ahead: point down at it
		end
		holder.Rotation = math.deg(math.atan2(dir.X, -dir.Y))
		local left = tree:GetAttribute("LodgeEta")
		if typeof(left) == "number" then
			title.Text = "CATCH THE THIEF!"
			eta.Text = `Lodge in {left}s`
			eta.TextColor3 = if left <= 3 then RED else Color3.new(1, 1, 1)
		else
			title.Text = "PICK UP YOUR TREE!"
			eta.Text = "Get to it before another beaver does"
			eta.TextColor3 = Color3.new(1, 1, 1)
		end
	end)
end
