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
	if action == "BuyAxe" then
		-- the King sells axes to elves with a tree to chop (and no axe yet)
		if holding ~= "" or hasKind("axe") then
			return false
		end
		local plots = workspace:FindFirstChild("GrayBox") and workspace.GrayBox:FindFirstChild("Plots")
		for _, plot in plots and plots:GetChildren() or {} do
			if plot:GetAttribute("Owner") == player.Name and plot:GetAttribute("HasTree") == true then
				return true
			end
		end
		return false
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
-- HUD. Frost & Timber look: parts in src/client/UI, art in art/ui, rules in docs/ui-style.
-- Normal play stays small and at the edges; menus dim the world and take over.
------------------------------------------------------------------------

local Parts = require(script:WaitForChild("UI"):WaitForChild("Parts"))
local Theme = Parts.Theme

-- mix buses for every sound, and the admin audio mixer (L) once the server says we're an admin
local SoundGroups = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SoundGroups"))
SoundGroups.startRouter()
local Sounds = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Sounds"))
require(script:WaitForChild("Music")).start()
do
	local AudioMixer = require(script:WaitForChild("AudioMixer"))
	local function maybeMixer()
		if player:GetAttribute("Admin") == true then
			AudioMixer.start()
		end
	end
	player:GetAttributeChangedSignal("Admin"):Connect(maybeMixer)
	maybeMixer()
end
local TextService = game:GetService("TextService")

local gui = Instance.new("ScreenGui")
gui.Name = "ElfHud"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = player:WaitForChild("PlayerGui")

local function label(parent: Instance, props: { [string]: any }, opts: any?): TextLabel
	return Parts.text(parent, props, opts)
end

-- a little coin-and-price tag that hangs off a button's corner
local function priceChip(parent: Instance, price: number): Frame
	local chip, body = Parts.box(parent, {
		Name = "Price",
		Size = UDim2.fromOffset(84, 30),
		Position = UDim2.new(1, 10, 0, -14),
		AnchorPoint = Vector2.new(1, 0),
		Rotation = 4,
		ZIndex = 7,
	}, { kind = "white", radius = 15, shadow = 3, stroke = 2.5 })
	Parts.new("ImageLabel", { BackgroundTransparency = 1, Image = Theme.image("Coin"), Size = UDim2.fromOffset(30, 30), Position = UDim2.fromOffset(-6, -1) }, body)
	label(body, { Name = "Amount", Size = UDim2.new(1, -32, 1, -6), Position = UDim2.fromOffset(28, 3), Text = tostring(price) }, { gradient = "gold", max = 3 })
	return chip
end

-- Round timer: a wooden sign hanging from the top, snow on its roof
local timerSign, timerBody = Parts.box(gui, {
	Name = "RoundSign",
	Size = UDim2.fromOffset(176, 74),
	Position = UDim2.new(0.5, 0, 0, 24),
	AnchorPoint = Vector2.new(0.5, 0),
	ZIndex = 2,
}, { kind = "wood", radius = 14, shadow = 6, stroke = 3 })
local timerScale = Parts.new("UIScale", {}, timerSign)
Parts.bindScale(timerScale)
for _, x in { 34, 138 } do
	Parts.new("Frame", { Name = "Rope", Size = UDim2.fromOffset(4, 40), Position = UDim2.fromOffset(x, -38), BackgroundColor3 = Color3.fromRGB(107, 74, 46), BorderSizePixel = 0 }, timerSign)
end
Parts.new("ImageLabel", {
	Name = "SnowCap",
	BackgroundTransparency = 1,
	Image = Theme.image("SnowCap"),
	ScaleType = Enum.ScaleType.Slice,
	SliceCenter = Theme.Slice.SnowCap,
	SliceScale = 0.28,
	Size = UDim2.new(1, 16, 0, 28),
	Position = UDim2.fromOffset(-8, -15),
	ZIndex = 3,
}, timerSign)
local timer = label(timerBody, { Name = "Time", Size = UDim2.new(1, -16, 0, 40), Position = UDim2.fromOffset(8, 12), Text = "" }, { ratio = 0.12 })
local timerSub = label(timerBody, { Name = "Sub", Size = UDim2.new(1, -16, 0, 16), Position = UDim2.fromOffset(8, 52), Text = "", TextColor3 = Color3.fromRGB(255, 240, 214) }, { stroke = Color3.fromRGB(122, 74, 42), ratio = 0.14 })
local timerStroke = timer:FindFirstChildOfClass("UIStroke") :: UIStroke

local lastLeft = -1
RunService.RenderStepped:Connect(function()
	local state = ReplicatedStorage:GetAttribute("RoundState")
	local endsAt = ReplicatedStorage:GetAttribute("RoundEndsAt") or 0
	local left = math.max(0, math.ceil(endsAt - workspace:GetServerTimeNow()))
	local clock = string.format("%d:%02d", left // 60, left % 60)
	local hurry = false
	if state == "Playing" then
		timer.Text = clock
		timerSub.Text = "Time left"
		hurry = left <= 10 and left > 0
	elseif state == "Intermission" then
		timer.Text = clock
		timerSub.Text = "Next round"
	else
		timer.Text = "Done!"
		timerSub.Text = "Round over"
	end
	timer.TextColor3 = if hurry then Color3.fromRGB(255, 214, 208) else Theme.White
	timerStroke.Color = if hurry then Theme.RedDark else Theme.Bark
	if hurry and left ~= lastLeft then
		-- last ten seconds: the sign swings and ticks
		Parts.play(if left == 1 then "CountdownHigh" else "CountdownLow", 1, 0.5)
		timerSign.Rotation = if left % 2 == 0 then 3 else -3
		Parts.tween(timerSign, 0.5, { Rotation = 0 }, Enum.EasingStyle.Elastic)
	end
	lastLeft = left
end)

-- Big banner: a ribbon with a line under it. Gold for rewards, red for trouble, green otherwise.
local bannerFrame = Instance.new("Frame")
bannerFrame.Name = "Banner"
bannerFrame.Size = UDim2.fromOffset(600, 190)
bannerFrame.Position = UDim2.fromScale(0.5, 0.3)
bannerFrame.AnchorPoint = Vector2.new(0.5, 0.5)
bannerFrame.BackgroundTransparency = 1
bannerFrame.Visible = false
bannerFrame.ZIndex = 30
bannerFrame.Parent = gui
local bannerScale = Instance.new("UIScale")
bannerScale.Parent = bannerFrame
local bannerRays = Parts.new("ImageLabel", {
	Name = "Rays",
	BackgroundTransparency = 1,
	Image = Theme.image("Rays"),
	ImageColor3 = Theme.Gold,
	ImageTransparency = 0.25,
	Size = UDim2.fromOffset(520, 520),
	Position = UDim2.fromScale(0.5, 0.4),
	AnchorPoint = Vector2.new(0.5, 0.5),
	ZIndex = 30,
}, bannerFrame)
local bannerRibbon, bannerTitle = Parts.ribbon(bannerFrame, {
	Size = UDim2.fromOffset(600, 150),
	Position = UDim2.fromScale(0.5, 0.4),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Rotation = -2,
	ZIndex = 31,
}, "Green", "")
local bannerSub = label(bannerFrame, { Size = UDim2.new(1, 0, 0, 34), Position = UDim2.new(0, 0, 1, -34), Text = "", ZIndex = 31 }, { ratio = 0.12 })
local bannerToken = 0
local RIBBON_DARK = { Red = Theme.RedDark, Green = Theme.GreenDark, Gold = Theme.GoldDark }
RunService.RenderStepped:Connect(function(dt)
	if bannerFrame.Visible and bannerRays.Visible then
		bannerRays.Rotation += dt * 25
	end
end)

-- hints are written for keyboards ("press E"); phones and tablets get "tap" instead
local function forDevice(text: string): string
	if Parts.usingTouch() then
		text = string.gsub(text, "press E at ", "tap ")
		text = string.gsub(text, "Press E on ", "Tap ")
		text = string.gsub(text, "press E", "tap")
		text = string.gsub(text, "Press E", "Tap")
	end
	return text
end

local function showBanner(title: string, sub: string?, duration: number?, color: string?)
	sub = if sub then forDevice(sub) else nil
	bannerToken += 1
	local token = bannerToken
	local c = color or (if sub and string.find(sub, "coins") then "Gold" else "Green")
	bannerRibbon.Image = Theme.image("Ribbon_" .. c)
	;(bannerTitle:FindFirstChildOfClass("UIStroke") :: UIStroke).Color = RIBBON_DARK[c] or Theme.GreenDark
	bannerRays.Visible = c == "Gold"
	bannerTitle.Text = title
	bannerSub.Text = sub or ""
	bannerFrame.Visible = true
	local target = Parts.deviceScale()
	bannerScale.Scale = 0.3 * target
	bannerFrame.Rotation = -4
	Parts.tween(bannerScale, 0.38, { Scale = target }, Enum.EasingStyle.Back)
	Parts.tween(bannerFrame, 0.5, { Rotation = 0 }, Enum.EasingStyle.Elastic)
	if c == "Red" then
		Parts.play("Alert")
	end
	task.delay(duration or 2.5, function()
		if token == bannerToken then
			local tw = Parts.tween(bannerScale, 0.16, { Scale = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			tw.Completed:Once(function()
				if token == bannerToken then
					bannerFrame.Visible = false
				end
			end)
		end
	end)
end
Remotes.Banner.OnClientEvent:Connect(function(title, sub)
	showBanner(title, sub)
end)

-- Toast: a small night pill just above the hotbar, sized to its text
local toast, toastBody = Parts.box(gui, {
	Name = "Toast",
	Size = UDim2.fromOffset(300, 42),
	Position = UDim2.new(0.5, 0, 1, -112),
	AnchorPoint = Vector2.new(0.5, 1),
	Visible = false,
	ZIndex = 25,
}, { kind = "night", radius = 21 })
local toastScale = Parts.new("UIScale", {}, toast)
Parts.new("ImageLabel", { BackgroundTransparency = 1, Image = Theme.image("Sparkle"), ImageColor3 = Theme.Gold, Size = UDim2.fromOffset(22, 22), Position = UDim2.fromOffset(12, 10) }, toastBody)
local toastText = label(toastBody, { Size = UDim2.new(1, -52, 0, 24), Position = UDim2.fromOffset(40, 9), TextScaled = false, TextSize = 22, Text = "" }, { stroke = Theme.Night, max = 3 })
local toastToken = 0
Remotes.Toast.OnClientEvent:Connect(function(text)
	toastToken += 1
	local token = toastToken
	text = forDevice(text)
	toastText.Text = text
	local w = TextService:GetTextSize(text, 22, Enum.Font.FredokaOne, Vector2.new(2000, 100)).X
	toast.Size = UDim2.fromOffset(math.min(w + 64, 900), 42)
	toast.Visible = true
	Parts.popIn(toastScale, Parts.deviceScale(), "")
	task.delay(2.5, function()
		if token == toastToken then
			toast.Visible = false
		end
	end)
end)

-- "A beaver got your tree!" popup: low on the screen, just above the hotbar, so you can watch
-- the beavers haul your tree off
local eaten = Parts.panel(gui, {
	Name = "EatenPopup",
	Size = UDim2.fromOffset(600, 214),
	Position = UDim2.new(0.5, 0, 1, -92),
	AnchorPoint = Vector2.new(0.5, 1),
	Visible = false,
	ZIndex = 20,
}, { title = "Oh no!", icon = Theme.item("Beaver"), ribbon = "Red", closable = false, top = 40, ribbonWidth = 260 })
local popup = eaten.holder
Parts.trackModal("eaten", popup)
local popupTitle = label(eaten.inner, {
	Size = UDim2.new(1, -24, 0, 34),
	Position = UDim2.fromOffset(12, 12),
	Text = "A beaver got your tree!",
	TextColor3 = Theme.Ink,
}, { noStroke = true })
local newTreeBtn = Parts.button(eaten.inner, {
	Name = "NewTree",
	Size = UDim2.new(0.5, -40, 0, 66),
	Position = UDim2.new(0, 22, 1, -84),
}, { tone = "green", text = "Play as elf", icon = Theme.item("Tree") })
local beaverBtn = Parts.button(eaten.inner, {
	Name = "PlayBeaver",
	Size = UDim2.new(0.5, -52, 0, 66),
	Position = UDim2.new(0.5, 30, 1, -84), -- clear of the beaver picture that hangs off its left end
}, { tone = "wood", text = "Play as beaver", icon = Theme.item("Beaver") })

-- The lodge got your tree: a sad sting, the consolation coins shower into the counter (the
-- server pays them a moment later), your decorations fly into the bag, and then the
-- elf-or-beaver choice pops up in a puff of snowflakes. (The intro music is on by now: you have
-- no tree, see Music.luau.)
local function flakeBurst(center: Vector2)
	for i = 1, 14 do
		local a = math.rad(i * (360 / 14) + math.random(-12, 12))
		local f = Parts.new("ImageLabel", {
			BackgroundTransparency = 1,
			Image = Theme.image("Sparkle"),
			ImageColor3 = if i % 2 == 0 then Theme.White else Theme.Ice,
			Size = UDim2.fromOffset(30, 30),
			Position = UDim2.fromOffset(center.X, center.Y),
			AnchorPoint = Vector2.new(0.5, 0.5),
			ZIndex = 19,
		}, gui)
		local d = math.random(220, 380)
		Parts.tween(f, 1.1, {
			Position = UDim2.fromOffset(center.X + math.cos(a) * d, center.Y + math.sin(a) * d * 0.6),
			Size = UDim2.fromOffset(10, 10),
			Rotation = 200,
			ImageTransparency = 1,
		}, Enum.EasingStyle.Quint)
		task.delay(1.15, function()
			f:Destroy()
		end)
	end
end

local eatenToken = 0
Remotes.TreeEaten.OnClientEvent:Connect(function(data)
	local saved: { string } = if typeof(data) == "table" and typeof(data.saved) == "table" then data.saved else {}
	local n = #saved
	popupTitle.Text = if n > 0
		then `Your tree reached the lodge! ({n} decoration{n == 1 and "" or "s"} saved)`
		else "Your tree reached the lodge!"
	eatenToken += 1
	local token = eatenToken
	Parts.play("EatenByShark")

	-- decorations: pop up mid-screen, then swoop into the bag one after another
	local bagBtn = gui:FindFirstChild("BagButton", true) :: GuiObject?
	local shown = math.min(n, 14)
	if bagBtn and shown > 0 then
		local target = bagBtn.AbsolutePosition + bagBtn.AbsoluteSize / 2
		local bagScale = bagBtn:FindFirstChildOfClass("UIScale")
		for i = 1, shown do
			task.delay(1.2 + i * 0.09, function()
				local icon = Parts.new("ImageLabel", {
					BackgroundTransparency = 1,
					Image = Theme.item(saved[i]),
					AnchorPoint = Vector2.new(0.5, 0.5),
					Size = UDim2.fromOffset(0, 0),
					Position = UDim2.new(0.5, math.random(-200, 200), 0.38, math.random(-70, 70)),
					Rotation = math.random(-40, 40),
					ZIndex = 36,
				}, gui)
				Parts.tween(icon, 0.22, { Size = UDim2.fromOffset(64, 64) }, Enum.EasingStyle.Back)
				task.delay(0.3, function()
					local tw = Parts.tween(icon, 0.5, {
						Position = UDim2.fromOffset(target.X, target.Y),
						Size = UDim2.fromOffset(30, 30),
						Rotation = 0,
					}, Enum.EasingStyle.Back, Enum.EasingDirection.In)
					tw.Completed:Connect(function()
						icon:Destroy()
						Parts.play("Hover", 1.1 + i * 0.04, 0.4)
						if bagScale then
							bagScale.Scale = 1.2
							Parts.tween(bagScale, 0.2, { Scale = 1 }, Enum.EasingStyle.Back)
						end
					end)
				end)
			end)
		end
	end

	task.delay(1.6 + shown * 0.09 + (if shown > 0 then 0.6 else 0), function()
		if token ~= eatenToken then
			return
		end
		popup.Visible = true
		Parts.popIn(eaten.scale, Parts.deviceScale(), "Open")
		task.defer(function()
			flakeBurst(popup.AbsolutePosition + popup.AbsoluteSize / 2)
		end)
	end)
end)
newTreeBtn:onClick(function()
	popup.Visible = false
	Remotes.EatenChoice:FireServer("tree")
end)
beaverBtn:onClick(function()
	popup.Visible = false
	Remotes.EatenChoice:FireServer("beaver")
end)

-- Beaver bar: a hint pill over two buttons
local beaverBar = Instance.new("Frame")
beaverBar.Name = "BeaverBar"
beaverBar.Size = UDim2.fromOffset(600, 128) -- room for the Launch icon that hangs off its button
beaverBar.Position = UDim2.new(0.5, 0, 1, -22)
beaverBar.AnchorPoint = Vector2.new(0.5, 1)
beaverBar.BackgroundTransparency = 1
beaverBar.Visible = false
beaverBar.Parent = gui
Parts.bindScale(Parts.new("UIScale", {}, beaverBar))
local _, hintBody = Parts.box(beaverBar, {
	Size = UDim2.fromOffset(440, 36),
	Position = UDim2.new(0.5, 0, 0, 0),
	AnchorPoint = Vector2.new(0.5, 0),
}, { kind = "night", radius = 18 })
local function beaverHintText(aiming: boolean): string
	local verb = if Parts.usingTouch() then "Tap" else "Click"
	return if aiming then `{verb} where to throw the baby beaver` else `{verb} next to a tree to chew it`
end
local beaverHint = label(hintBody, { Size = UDim2.new(1, -24, 0, 24), Position = UDim2.fromOffset(12, 6), Text = beaverHintText(false) }, { stroke = Theme.Night, max = 3 })
Parts.onInputChanged(function()
	beaverHint.Text = beaverHintText(aimingLaunch)
end)
local elfBtn = Parts.button(beaverBar, {
	Name = "BecomeElf",
	Size = UDim2.fromOffset(236, 64),
	Position = UDim2.new(0, 30, 1, -66),
}, { tone = "green", text = "Become an elf", icon = Theme.item("Tree") })
elfBtn:onClick(function()
	Remotes.BecomeElf:FireServer()
end)

-- Abilities: "Launch baby beaver". Press it, aim with the crosshair, click or tap to throw.
local launchBtn = Parts.button(beaverBar, {
	Name = "LaunchBaby",
	Size = UDim2.fromOffset(236, 64),
	Position = UDim2.new(1, -266, 1, -66),
}, { tone = "wood", text = "Launch baby", icon = Theme.item("Beaver") })
local launchPrice = priceChip(launchBtn.holder, Config.BabyLaunchPrice)
local crosshair = Parts.new("ImageLabel", {
	Name = "Crosshair",
	BackgroundTransparency = 1,
	Image = Theme.image("Crosshair"),
	Size = UDim2.fromOffset(64, 64),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Visible = false,
	ZIndex = 40,
}, gui)

local function setAiming(on: boolean)
	aimingLaunch = on
	crosshair.Visible = on and not Parts.usingTouch() -- no hover on touch: the tap itself is the aim
	beaverHint.Text = beaverHintText(on)
	launchBtn:setText(if on then "Cancel" else "Launch baby")
	launchBtn:setTone(if on then "red" else "wood")
	launchPrice.Visible = not on
end
launchBtn:onClick(function()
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
	if not aimingLaunch then
		return
	end
	if input.KeyCode == Enum.KeyCode.Escape then
		setAiming(false) -- Escape always arrives "processed" (Roblox menu), so check it first
	elseif processed then
		return
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
		local at = aimPoint(Vector2.new(input.Position.X, input.Position.Y))
		if at then
			Remotes.LaunchBaby:FireServer(at)
		end
		setAiming(false)
	end
end)
RunService.RenderStepped:Connect(function(dt)
	if aimingLaunch then
		local m = UserInputService:GetMouseLocation()
		crosshair.Position = UDim2.fromOffset(m.X, m.Y)
		crosshair.Rotation += dt * 90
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

-- End of round: spinning gold rays and sparkles (the coins themselves fly into the counter, below)
local function burst()
	local rays = Parts.new("ImageLabel", {
		BackgroundTransparency = 1,
		Image = Theme.image("Rays"),
		ImageColor3 = Theme.Gold,
		Size = UDim2.fromOffset(60, 60),
		Position = UDim2.fromScale(0.5, 0.45),
		AnchorPoint = Vector2.new(0.5, 0.5),
		ZIndex = 29,
	}, gui)
	Parts.tween(rays, 0.9, { Size = UDim2.fromOffset(900, 900), Rotation = 60, ImageTransparency = 1 })
	for i = 1, 12 do
		local a = math.rad(i * 30 + math.random(-10, 10))
		local s = Parts.new("ImageLabel", {
			BackgroundTransparency = 1,
			Image = Theme.image("Sparkle"),
			ImageColor3 = if i % 3 == 0 then Theme.White else Theme.Gold,
			Size = UDim2.fromOffset(28, 28),
			Position = UDim2.fromScale(0.5, 0.45),
			AnchorPoint = Vector2.new(0.5, 0.5),
			ZIndex = 29,
		}, gui)
		local d = math.random(180, 360)
		Parts.tween(s, 0.8, {
			Position = UDim2.new(0.5, math.cos(a) * d, 0.45, math.sin(a) * d),
			Size = UDim2.fromOffset(8, 8),
			Rotation = 180,
			ImageTransparency = 1,
		}, Enum.EasingStyle.Quint)
		task.delay(0.85, function()
			s:Destroy()
		end)
	end
	task.delay(0.95, function()
		rays:Destroy()
	end)
end

Remotes.RoundResult.OnClientEvent:Connect(function(data)
	if data.survived then
		burst()
		Parts.play("Reward")
		showBanner("You survived!", `+{data.coins} coins`, 2.2, "Gold")
		if data.grew then
			task.delay(2.4, function()
				showBanner(`Your tree grew {data.grewBy} ft!`, `Now {data.feet} ft tall`, 2, "Green")
			end)
		end
	elseif data.beaver then
		showBanner("Round over!", "Chew more trees next round!", 2, "Green")
	else
		showBanner("Round over!", "Plant a tree to earn coins", 2, "Green")
	end
end)

------------------------------------------------------------------------
-- Left side: coin counter and the bag. Earned coins fly into the counter.
------------------------------------------------------------------------

local side = Instance.new("Frame")
side.Name = "SideBar"
side.BackgroundTransparency = 1
side.Size = UDim2.fromOffset(180, 170)
side.Position = UDim2.new(0, 18, 0.4, 0)
side.Parent = gui
Parts.bindScale(Parts.new("UIScale", {}, side))

local coinBox = Instance.new("Frame")
coinBox.Name = "Coins"
coinBox.Size = UDim2.fromOffset(180, 56)
coinBox.BackgroundTransparency = 1
coinBox.Parent = side
local coinIcon = Parts.new("ImageLabel", {
	Name = "CoinIcon",
	BackgroundTransparency = 1,
	Image = Theme.image("Coin"),
	Size = UDim2.fromOffset(54, 54),
	Position = UDim2.fromOffset(0, 1),
}, coinBox)
local coinIconScale = Instance.new("UIScale")
coinIconScale.Parent = coinIcon
local coinText = label(coinBox, {
	Size = UDim2.fromOffset(124, 42),
	Position = UDim2.fromOffset(58, 7),
	TextXAlignment = Enum.TextXAlignment.Left,
	Text = "0",
}, { gradient = "gold", ratio = 0.12 })

local shown = 0 -- what the counter displays (catches up as coins land)
local function setShown(v: number)
	shown = v
	local n = math.floor(v)
	coinText.Text = if n >= 10000 then string.format("%.1fK", n / 1000) else tostring(n)
end

local function coinsValue(): IntValue?
	local stats = player:FindFirstChild("leaderstats")
	return stats and stats:FindFirstChild("Coins") :: IntValue?
end

-- Coins pop out around the middle of the screen and fly into the counter, clinking up in pitch.
local function flyCoins(amount: number)
	local count = math.clamp(math.floor(amount / 3), 3, 24)
	local target = coinIcon.AbsolutePosition + coinIcon.AbsoluteSize / 2
	local per = amount / count
	for i = 1, count do
		task.delay(i * 0.04, function()
			local coin = Parts.new("ImageLabel", {
				BackgroundTransparency = 1,
				Image = Theme.image("Coin"),
				AnchorPoint = Vector2.new(0.5, 0.5),
				Size = UDim2.fromOffset(42, 42),
				Position = UDim2.new(0.5, math.random(-220, 220), 0.5, math.random(-120, 120)),
				Rotation = math.random(-30, 30),
				ZIndex = 35,
			}, gui)
			local tw = Parts.tween(coin, 0.55 + math.random() * 0.35, {
				Position = UDim2.fromOffset(target.X, target.Y),
				Size = UDim2.fromOffset(26, 26),
				Rotation = 0,
			}, Enum.EasingStyle.Back, Enum.EasingDirection.In)
			tw.Completed:Connect(function()
				coin:Destroy()
				setShown(shown + per)
				Parts.play("Coin", 1 + math.min(i, 16) * 0.03, 0.3)
				coinIconScale.Scale = 1.25
				Parts.tween(coinIconScale, 0.18, { Scale = 1 }, Enum.EasingStyle.Back)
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
-- Shop window: Weapons and Decorations tabs, one card per item in Config
------------------------------------------------------------------------

local SHOP_W, SHOP_H = 1000, 640
local CARD_W, CARD_H, CARD_GAP, PER_ROW = 214, 250, 16, 4
local setDim = Parts.dim(gui, 9)
local shopPanel = Parts.panel(gui, {
	Name = "ShopWindow",
	Size = UDim2.fromOffset(SHOP_W, SHOP_H),
	Position = UDim2.fromScale(0.5, 0.5),
	AnchorPoint = Vector2.new(0.5, 0.5),
	Visible = false,
	ZIndex = 10,
}, { title = "Decorations", icon = Theme.item("Star"), ribbon = "Red", top = 74, ribbonWidth = 340 })
local shop = shopPanel.holder
local shopScale = shopPanel.scale
local shopTitle = shopPanel.title
local closeBtn = shopPanel.close :: any

-- Largest scale (<= 1) at which the shop fits on screen below Roblox's top bar, clear of a
-- phone's notch / rounded corners, and centred in the space that's left.
local layout: UIGridLayout = Instance.new("UIGridLayout") -- set up with the cards below

local function shopItemCount(): number
	local most = 0
	for _, list in { Config.Clubs, Config.Decorations } do
		local n = 0
		for _, def in list do
			if not def.free and def.kind ~= "axe" then -- same filter as buildCards
				n += 1
			end
		end
		most = math.max(most, n)
	end
	return most
end

local function fitShop(): number
	local screen = gui.AbsoluteSize
	if screen.X < 1 then
		return 1
	end
	local GuiService = game:GetService("GuiService")
	local top = math.max(GuiService.TopbarInset.Max.Y, 36) + 40 -- room for the title ribbon
	local sideRoom = if screen.X < 1000 then 56 else 24 -- notch / rounded corners on phones
	local bottom = if screen.Y < 500 then 12 else 28
	-- short landscape screens (phones): one wide row instead of two, so the cards and their
	-- buttons come out bigger
	local perRow = 5
	local rows = math.max(1, math.ceil(shopItemCount() / perRow))
	local w = perRow * CARD_W + (perRow - 1) * CARD_GAP + (SHOP_W - (PER_ROW * CARD_W + (PER_ROW - 1) * CARD_GAP))
	local h = rows * CARD_H + (rows - 1) * (CARD_GAP + 4) + (SHOP_H - (2 * CARD_H + CARD_GAP + 4))
	shop.Size = UDim2.fromOffset(w, h)
	layout.FillDirectionMaxCells = perRow
	local scale = math.min(1, (screen.X - sideRoom * 2) / w, (screen.Y - top - bottom) / h)
	shop.Position = UDim2.new(0.5, 0, 0, top + (screen.Y - top - bottom) / 2)
	return math.max(scale, 0.3)
end

local tabs: { [string]: any } = {}
local currentTab = "Decorations"
local cards = Instance.new("Frame")
cards.Name = "Cards"
cards.BackgroundTransparency = 1
cards.Size = UDim2.new(1, -24, 1, -24)
cards.Position = UDim2.fromOffset(12, 14)
cards.Parent = shopPanel.inner
layout.CellSize = UDim2.fromOffset(CARD_W, CARD_H)
layout.CellPadding = UDim2.fromOffset(CARD_GAP, CARD_GAP + 4)
layout.FillDirectionMaxCells = PER_ROW
layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
layout.VerticalAlignment = Enum.VerticalAlignment.Top
layout.SortOrder = Enum.SortOrder.LayoutOrder -- cheapest first
layout.Parent = cards

local function makeTab(name: string, text: string, x: number)
	local b = Parts.button(shop, {
		Name = name .. "Tab",
		Size = UDim2.fromOffset(190, 50),
		Position = UDim2.new(1, -x, 0, 12),
		ZIndex = 3,
	}, { tone = "wood", text = text, lip = 5, radius = 12 })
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

-- one line under the item's name: what it does
local function blurb(def: any): string
	if def.roundBonus then
		return `+{def.roundBonus} coins a round`
	elseif def.kind == "club" then
		return if def.durability then `Knocks beavers back, {def.durability} hits` else "Knocks beavers back"
	elseif def.kind == "wand" then
		return `Freezes beavers, {def.charges} shots`
	elseif def.kind == "bomb" then
		return "Blasts every beaver nearby"
	elseif def.kind == "coal" then
		return "Feeds your train"
	elseif def.kind == "axe" then
		return "Chop your tree for coins"
	end
	return ""
end

local cardButtons: { { button: any, def: any, kind: string } } = {}

local function buildCards(kind: string)
	for _, c in cards:GetChildren() do
		if c:IsA("Frame") then
			c:Destroy()
		end
	end
	table.clear(cardButtons)
	local list = {}
	for _, def in (kind == "Clubs" and Config.Clubs or Config.Decorations) do
		if not def.free and def.kind ~= "axe" then -- (everyone has the Stick; the King Beaver sells the Axe)
			table.insert(list, def)
		end
	end
	local scales = {}
	for i, def in list do
		local card = Parts.itemCard(cards, {
			Name = def.id,
			LayoutOrder = i,
			Size = UDim2.fromOffset(CARD_W, CARD_H),
		}, { id = def.id, name = def.name, rarity = def.rarity, sub = blurb(def), price = def.price })
		card.priceRow.Visible = false -- the buy button carries the price
		-- the buy button is taller than the price row it replaces: lift the name and blurb clear of it
		card.name.Position = UDim2.new(0, 8, 1, -104)
		card.sub.Position = UDim2.new(0, 8, 1, -76)
		local b = Parts.button(card.body, {
			Name = "Buy",
			Size = UDim2.new(1, -40, 0, 46),
			Position = UDim2.new(0, 28, 1, -54),
			ZIndex = 3,
		}, { tone = "green", text = tostring(def.price), icon = Theme.image("Coin"), lip = 5, radius = 12, sound = "Buy" })
		b:onClick(function()
			Remotes.Buy:FireServer(kind, def.id)
			if kind == "Decorations" then
				shop.Visible = false -- go carry it to your tree
				setDim(false)
			end
		end)
		table.insert(cardButtons, { button = b, def = def, kind = kind })
		table.insert(scales, card.scale)
	end
	Parts.stagger(scales)
end

local function refreshCards()
	local v = coinsValue()
	local coins = v and v.Value or 0
	local holding = player:GetAttribute("Holding") or ""
	for _, entry in cardButtons do
		local ok, text = true, tostring(entry.def.price)
		if coins < entry.def.price then
			ok, text = false, `Need {entry.def.price}`
		elseif not decoNear() then
			ok, text = false, "Go to a cart"
		elseif entry.kind == "Decorations" and holding ~= "" then
			ok, text = false, "Hands full"
		end
		entry.button:setText(text)
		entry.button:setEnabled(ok)
	end
	for name, b in tabs do
		b:setTone(if name == currentTab then "snow" else "wood")
	end
end

local function showTab(name: string)
	currentTab = name
	shopTitle.Text = if name == "Clubs" then "Weapons" else "Decorations"
	if shopPanel.icon then
		shopPanel.icon.Image = Theme.item(if name == "Clubs" then "BigClub" else "Star")
	end
	buildCards(name)
	refreshCards()
end

local function closeShop()
	if shop.Visible then
		shop.Visible = false
		setDim(false)
	end
end

local function openShop(tab: string?)
	if isBeaver() then
		return
	end
	showTab(tab or currentTab)
	shop.Visible = true
	setDim(true)
	Parts.popIn(shopScale, fitShop())
end

closeBtn:onClick(closeShop)
-- one window, two tabs (both carts sell both)
makeTab("Decorations", "Decorations", 520)
makeTab("Clubs", "Weapons", 318)
for name, b in tabs do
	b:onClick(function()
		if currentTab ~= name then
			showTab(name)
		end
	end)
end
gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
	if shop.Visible then
		shopScale.Scale = fitShop() -- rotation / window resize
	end
end)
-- Roblox keeps Escape for its own menu (the key arrives already "processed"), so close on
-- Escape either way, and whenever that menu opens
UserInputService.InputBegan:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.Escape then
		closeShop()
	end
end)
game:GetService("GuiService").MenuOpened:Connect(closeShop)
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
			closeShop()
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

-- the step: a snow card under the round sign, with the star hanging off its left end
local stepCard, stepBody = Parts.box(gui, {
	Name = "TutorialStep",
	Size = UDim2.fromOffset(560, 50),
	Position = UDim2.new(0.5, 0, 0, 116),
	AnchorPoint = Vector2.new(0.5, 0),
	Visible = false,
	ZIndex = 3,
}, { kind = "snow", radius = 16, shadow = 5 })
Parts.bindScale(Parts.new("UIScale", {}, stepCard))
Parts.new("ImageLabel", {
	BackgroundTransparency = 1,
	Image = Theme.item("Star"),
	Size = UDim2.fromOffset(62, 62),
	Position = UDim2.fromOffset(-26, -10),
	Rotation = -12,
	ZIndex = 4,
}, stepCard)
local stepLabel = label(stepBody, {
	Name = "Text",
	Size = UDim2.new(1, -60, 0, 30),
	Position = UDim2.fromOffset(44, 10),
	TextColor3 = Theme.Ink,
	Text = "",
}, { noStroke = true })
local lastStepText = ""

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
	if step == 0 then
		targetPos = player:GetAttribute("GuideTarget") -- bought an axe: to your tree, then the log back to the King
	end
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	stepCard.Visible = step > 0
	local stepText = player:GetAttribute("TutorialText") or ""
	if stepText ~= lastStepText then
		lastStepText = stepText
		stepLabel.Text = stepText
		if step > 0 then
			-- a new step: the card bounces and chimes
			stepCard.Rotation = -3
			Parts.tween(stepCard, 0.5, { Rotation = 0 }, Enum.EasingStyle.Elastic)
			Parts.play("Hover", 0.8, 0.5)
		end
	end
	local used = 0
	if typeof(targetPos) == "Vector3" and root and not isBeaver() then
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
	marker.Size = UDim2.fromOffset(250, 120)
	marker.AlwaysOnTop = false -- above the treetop, so nothing hides it; never drawn over you
	marker.LightInfluence = 0
	marker.MaxDistance = 2000
	marker.ResetOnSpawn = false
	-- a gold ribbon with your name, and the red pointer under it
	Parts.ribbon(marker, { Size = UDim2.fromOffset(250, 62) }, "Gold", `{player.Name}'s tree`)
	local arrow = Parts.new("ImageLabel", {
		BackgroundTransparency = 1,
		Image = Theme.image("Arrow"),
		Size = UDim2.fromOffset(48, 48),
		Position = UDim2.new(0.5, 0, 0, 62),
		AnchorPoint = Vector2.new(0.5, 0),
		Rotation = 180,
	}, marker)
	task.spawn(function()
		-- a slow bob, so it reads as a marker and not part of the world
		while marker.Parent do
			Parts.tween(arrow, 0.6, { Position = UDim2.new(0.5, 0, 0, 70) }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
			task.wait(0.6)
			Parts.tween(arrow, 0.6, { Position = UDim2.new(0.5, 0, 0, 60) }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
			task.wait(0.6)
		end
	end)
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
	-- the dock button: the sack itself, a wooden tag under it, the B key, and a count badge
	local bagBtn = Instance.new("Frame")
	bagBtn.Name = "BagButton"
	bagBtn.Size = UDim2.fromOffset(82, 92)
	bagBtn.Position = UDim2.fromOffset(0, 70)
	bagBtn.BackgroundTransparency = 1
	bagBtn.Parent = side
	local bagScale = Parts.new("UIScale", {}, bagBtn)
	local sack = Parts.new("ImageLabel", {
		Name = "Sack",
		BackgroundTransparency = 1,
		Image = Theme.image("Sack"),
		Size = UDim2.fromOffset(76, 76),
		Position = UDim2.fromOffset(3, 0),
	}, bagBtn)
	local _, tagBody = Parts.box(bagBtn, {
		Name = "Tag",
		Size = UDim2.fromOffset(62, 26),
		Position = UDim2.new(0.5, 0, 1, -24),
		AnchorPoint = Vector2.new(0.5, 0),
		Rotation = -3,
		ZIndex = 2,
	}, { kind = "wood", radius = 7, shadow = 3, stroke = 2.5 })
	label(tagBody, { Size = UDim2.new(1, -8, 1, -6), Position = UDim2.fromOffset(4, 3), Text = "Bag" }, { ratio = 0.16 })
	Parts.keyHint(bagBtn, "B", { Position = UDim2.new(1, 4, 0, 4) })
	-- how many are in it
	local badge = Parts.badge(bagBtn, { Position = UDim2.new(1, 8, 0, 34) })
	local hit = Parts.new("TextButton", { Name = "Hit", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Text = "", ZIndex = 8 }, bagBtn)
	hit.MouseEnter:Connect(function()
		Parts.tween(bagScale, 0.12, { Scale = 1.08 }, Enum.EasingStyle.Back)
		Parts.tween(sack, 0.25, { Rotation = -8 }, Enum.EasingStyle.Back)
	end)
	hit.MouseLeave:Connect(function()
		Parts.tween(bagScale, 0.12, { Scale = 1 })
		Parts.tween(sack, 0.25, { Rotation = 0 }, Enum.EasingStyle.Back)
	end)

	local bag = Parts.panel(gui, {
		Name = "Bag",
		Size = UDim2.fromOffset(580, 392),
		Position = UDim2.new(0, 130, 0.4, -40),
		Visible = false,
		ZIndex = 8,
	}, { title = "Your bag", icon = Theme.image("Sack"), ribbon = "Green", top = 56, ribbonWidth = 290 })
	local panel = bag.holder
	local bagHint = label(bag.inner, {
		Name = "Hint",
		Size = UDim2.new(1, -28, 0, 22),
		Position = UDim2.fromOffset(14, 10),
		Text = "",
		TextColor3 = Theme.Soft,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, { noStroke = true })
	Parts.onInputChanged(function()
		bagHint.Text = forDevice("Pick one to hold it, then press E at your tree")
	end)

	local grid = Instance.new("Frame")
	grid.BackgroundTransparency = 1
	grid.Size = UDim2.new(1, -28, 0, 176)
	grid.Position = UDim2.fromOffset(14, 42)
	grid.Parent = bag.inner
	local gl = Instance.new("UIListLayout")
	gl.FillDirection = Enum.FillDirection.Horizontal
	gl.HorizontalAlignment = Enum.HorizontalAlignment.Center
	gl.Padding = UDim.new(0, 12)
	gl.SortOrder = Enum.SortOrder.LayoutOrder
	gl.Parent = grid

	local slots: { [string]: { card: any, count: TextLabel } } = {}
	local cardScales = {}
	for i, def in Config.Decorations do
		local card = Parts.itemCard(grid, {
			Name = def.id,
			LayoutOrder = i,
			Size = UDim2.fromOffset(120, 168),
		}, { id = def.id, name = def.name, rarity = def.rarity, compact = true })
		card.coin.Visible = false
		local cell = Parts.new("TextButton", { Name = "Hit", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Text = "", ZIndex = 8 }, card.holder)
		cell.MouseEnter:Connect(function()
			Parts.tween(card.scale, 0.12, { Scale = 1.05 }, Enum.EasingStyle.Back)
		end)
		cell.MouseLeave:Connect(function()
			Parts.tween(card.scale, 0.12, { Scale = 1 })
		end)
		cell.Activated:Connect(function()
			if (player:GetAttribute("Inv_" .. def.id) or 0) > 0 then
				Parts.play("Click")
				Remotes.TakeDecoration:FireServer(def.id)
				panel.Visible = false -- off to the tree with it
			else
				Parts.play("Error")
				Parts.shake(card.holder)
			end
		end)
		slots[def.id] = { card = card, count = card.price }
		table.insert(cardScales, card.scale)
	end

	local hangAll = Parts.button(bag.inner, {
		Name = "HangAll",
		Size = UDim2.new(1, -90, 0, 60),
		Position = UDim2.new(0, 62, 1, -76),
	}, { tone = "green", text = "Hang all on my tree", icon = Theme.item("Star") })
	hangAll:onClick(function()
		Remotes.DecorateAll:FireServer()
		panel.Visible = false
	end)

	Parts.trackModal("bag", panel)

	local function toggleBag()
		if not bagBtn.Visible then
			return
		end
		panel.Visible = not panel.Visible
		if panel.Visible then
			-- just right of the coins / bag column, which grows with the HUD scale and coin count
			panel.Position = UDim2.new(0, side.AbsolutePosition.X + side.AbsoluteSize.X + 12, 0.4, -40)
			Parts.popIn(bag.scale, Parts.deviceScale())
			Parts.stagger(cardScales)
		else
			Parts.play("Close")
		end
	end
	hit.Activated:Connect(function()
		Parts.play("Click")
		toggleBag()
	end)
	-- B opens the bag too (not while typing in chat or a text box); Escape closes it
	game:GetService("UserInputService").InputBegan:Connect(function(input, processed)
		if input.KeyCode == Enum.KeyCode.Escape and panel.Visible then
			panel.Visible = false -- Escape arrives "processed" (Roblox menu), so check it first
		elseif not processed and input.KeyCode == Enum.KeyCode.B then
			toggleBag()
		end
	end)
	game:GetService("GuiService").MenuOpened:Connect(function()
		panel.Visible = false
	end)
	;(bag.close :: any):onClick(function()
		panel.Visible = false
	end)

	local plotsFolder = workspace:WaitForChild("GrayBox"):WaitForChild("Plots")
	local lastTotal = 0
	task.spawn(function()
		while true do
			local total = player:GetAttribute("InvTotal") or 0
			badge.Text = tostring(total)
			badge.Visible = total > 0
			if total > lastTotal then
				-- something went in: the sack bounces
				bagScale.Scale = 1.25
				Parts.tween(bagScale, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
			end
			lastTotal = total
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
				slot.card.art.ImageTransparency = if n > 0 then 0 else 0.55
			end
			local ok = total > 0 and planted
			hangAll:setText(if total == 0 then "Bag is empty" elseif planted then `Hang all {total} on my tree` else "Plant your tree first")
			hangAll:setEnabled(ok)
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
	panel.Size = UDim2.fromOffset(460, 230)
	panel.Position = UDim2.new(0.5, 0, 0, 112)
	panel.AnchorPoint = Vector2.new(0.5, 0)
	panel.BackgroundTransparency = 1
	panel.Visible = false
	panel.ZIndex = 4
	panel.Parent = gui
	Parts.bindScale(Parts.new("UIScale", {}, panel))
	-- a red ribbon (green when you're carrying it home), the countdown, and the pointer
	local ribbon, title = Parts.ribbon(panel, {
		Size = UDim2.fromOffset(460, 115),
		Rotation = -2,
	}, "Red", "Catch the thief!")
	local titleStroke = title:FindFirstChildOfClass("UIStroke") :: UIStroke
	local ribbonColor = "Red"
	local function setRibbon(c: string)
		if c ~= ribbonColor then
			ribbonColor = c
			ribbon.Image = Theme.image("Ribbon_" .. c)
			titleStroke.Color = if c == "Green" then Theme.GreenDark else Theme.RedDark
		end
	end
	local eta = label(panel, { Size = UDim2.new(1, -60, 0, 30), Position = UDim2.fromOffset(30, 112), Text = "" }, { ratio = 0.12 })
	local holder = Parts.new("ImageLabel", {
		Name = "Pointer",
		BackgroundTransparency = 1,
		Image = Theme.image("Arrow"),
		Size = UDim2.fromOffset(78, 78),
		Position = UDim2.new(0.5, 0, 0, 186),
		AnchorPoint = Vector2.new(0.5, 0.5),
	}, panel)

	local outline = Instance.new("Highlight")
	outline.Name = "StolenTree"
	outline.FillColor = RED
	outline.FillTransparency = 0.6
	outline.OutlineColor = RED
	outline.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop

	-- alarm while a beaver is dragging your tree away
	local alarm: Sound? = nil
	local function setAlarm(on: boolean)
		if on and not alarm then
			alarm = Sounds.play("LowEnergyWarning_Loop", "SFX", { loop = true })
		elseif not on and alarm then
			alarm:Destroy()
			alarm = nil
		end
	end

	local function stop()
		chaseTree = nil
		homePlot = nil
		panel.Visible = false
		outline.Parent = nil
		setAlarm(false)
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
				showBanner("Another beaver grabbed it!", "Get after it!", 1.8, "Red")
			else
				showBanner("Thief!", "Catch the beaver before it gets your tree to the lodge!", 2, "Red")
			end
			setAlarm(true)
		elseif kind == "dropped" and typeof(tree) == "Instance" then
			chaseTree = tree :: Model
			homePlot = nil
			outline.Adornee = tree
			outline.Parent = workspace
			panel.Visible = true
			showBanner("It dropped your tree!", "Run over and press E to pick it up", 2, "Gold")
			setAlarm(false)
			Sounds.play("EatenByShark_NotDeadYet")
		elseif kind == "picked" and typeof(tree) == "Instance" then
			chaseTree = nil
			homePlot = tree
			outline.Parent = nil
			panel.Visible = true
			showBanner("You got your tree back!", "Carry it home and replant it", 2.2)
		elseif kind == "saved" then
			stop()
			showBanner("You got your tree back!", "Replanted, a little chewed", 2.5)
			Parts.play("Reward")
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
			title.Text = "Replant your tree!"
			setRibbon("Green")
			eta.Text = forDevice("Press E on your plot")
			eta.TextColor3 = Color3.new(1, 1, 1)
			return
		end
		setRibbon("Red")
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
			title.Text = "Catch the thief!"
			eta.Text = `Lodge in {left}s`
			eta.TextColor3 = if left <= 3 then Color3.fromRGB(255, 190, 180) else Color3.new(1, 1, 1)
		else
			title.Text = "Pick up your tree!"
			eta.Text = "Get to it before another beaver does"
			eta.TextColor3 = Color3.new(1, 1, 1)
		end
	end)
end

------------------------------------------------------------------------
-- The King Beaver's axe: his E prompt opens a little yes / no offer. Buying equips the
-- axe and the ground chevrons (GuideTarget, set by the server) lead you to your tree.
------------------------------------------------------------------------

do
	local ProximityPromptService = game:GetService("ProximityPromptService")
	local axeDef
	for _, def in Config.Clubs do
		if def.kind == "axe" then
			axeDef = def
		end
	end
	local price = axeDef and axeDef.price or 0

	local axe = Parts.panel(gui, {
		Name = "AxeOffer",
		Size = UDim2.fromOffset(540, 214),
		Position = UDim2.new(0.5, 0, 1, -92),
		AnchorPoint = Vector2.new(0.5, 1),
		Visible = false,
		ZIndex = 20,
	}, { title = "King Beaver", icon = Theme.item("Axe"), ribbon = "Gold", closable = false, top = 40, ribbonWidth = 280 })
	local offer = axe.holder
	Parts.trackModal("axe", offer)
	label(axe.inner, {
		Size = UDim2.new(1, -24, 0, 34),
		Position = UDim2.fromOffset(12, 12),
		Text = "Buy an axe to go chop your tree down?",
		TextColor3 = Theme.Ink,
	}, { noStroke = true })
	local yes = Parts.button(axe.inner, {
		Size = UDim2.new(0.5, -30, 0, 66),
		Position = UDim2.new(0, 22, 1, -84),
	}, { tone = "green", text = `Buy {price}`, icon = Theme.image("Coin"), sound = "Buy" })
	local no = Parts.button(axe.inner, {
		Size = UDim2.new(0.5, -30, 0, 66),
		Position = UDim2.new(0.5, 18, 1, -84),
	}, { tone = "wood", text = "No thanks", sound = "Close" })

	local at: Vector3? = nil -- where the King's prompt is
	local function close()
		offer.Visible = false
		at = nil
	end
	local function refresh()
		local v = coinsValue()
		local ok = (v and v.Value or 0) >= price
		yes:setText(if ok then `Buy {price}` else `Need {price}`)
		yes:setEnabled(ok)
	end

	ProximityPromptService.PromptTriggered:Connect(function(prompt)
		if prompt:GetAttribute("Action") ~= "BuyAxe" then
			return
		end
		local att = prompt.Parent
		at = if att and att:IsA("Attachment") then att.WorldPosition else nil
		refresh()
		offer.Visible = true
		Parts.popIn(axe.scale, Parts.deviceScale())
	end)
	yes:onClick(function()
		Remotes.BuyAxe:FireServer()
		close()
	end)
	no:onClick(close)

	-- walked off (or picked something up): the offer goes away
	RunService.Heartbeat:Connect(function()
		if not offer.Visible then
			return
		end
		refresh()
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local far = not root or not at or Vector3.new(root.Position.X - at.X, 0, root.Position.Z - at.Z).Magnitude > Config.KingBeaverRange + 4
		if far or isBeaver() or (player:GetAttribute("Holding") or "") ~= "" then
			close()
		end
	end)
end

------------------------------------------------------------------------
-- Ice Wand: aimed where you click or tap, not where you face. The server picks the
-- freezable beaver nearest that ray, with plenty of slack (Weapons.wandTarget).
------------------------------------------------------------------------

do
	local UIS = game:GetService("UserInputService")
	local lastTouch: Vector2? = nil
	local lastTouchAt = 0
	UIS.TouchStarted:Connect(function(input, processed)
		if not processed then
			lastTouch = Vector2.new(input.Position.X, input.Position.Y)
			lastTouchAt = os.clock()
		end
	end)

	local function aimRay(): Ray
		local camera = workspace.CurrentCamera
		if lastTouch and os.clock() - lastTouchAt < 0.5 then
			return camera:ScreenPointToRay(lastTouch.X, lastTouch.Y) -- touch positions exclude the top bar inset
		end
		local m = UIS:GetMouseLocation()
		return camera:ViewportPointToRay(m.X, m.Y)
	end

	local function hookWand(tool: Instance)
		if tool:IsA("Tool") and tool:GetAttribute("Kind") == "wand" and not tool:GetAttribute("WandHooked") then
			tool:SetAttribute("WandHooked", true)
			tool.Activated:Connect(function()
				local ray = aimRay()
				Remotes.WandFire:FireServer(ray.Origin, ray.Direction)
			end)
		end
	end
	local function hookChar(character: Model)
		for _, c in character:GetChildren() do
			hookWand(c)
		end
		character.ChildAdded:Connect(hookWand)
	end
	if player.Character then
		hookChar(player.Character)
	end
	player.CharacterAdded:Connect(hookChar)
end

------------------------------------------------------------------------
-- Prompts in the Frost & Timber style: every ProximityPrompt is set to Custom and drawn here
-- (a snow card with a wooden key cap, the action, the object, and a hold bar).
------------------------------------------------------------------------

do
	local ProximityPromptService = game:GetService("ProximityPromptService")
	local function custom(d: Instance)
		if d:IsA("ProximityPrompt") then
			d.Style = Enum.ProximityPromptStyle.Custom
		end
	end
	for _, d in workspace:GetDescendants() do
		custom(d)
	end
	workspace.DescendantAdded:Connect(custom)

	local PAD_KEYS = { ButtonX = "X", ButtonY = "Y", ButtonA = "A", ButtonB = "B", ButtonL1 = "LB", ButtonR1 = "RB" }

	ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt, inputType: Enum.ProximityPromptInputType)
		if prompt.Style ~= Enum.ProximityPromptStyle.Custom then
			return
		end
		local action, object = prompt.ActionText, prompt.ObjectText
		-- the key cap already says which key; "Press E" would be wrong on touch and gamepad
		if string.match(object, "^Press ") then
			object = ""
		end
		local w = math.max(
			TextService:GetTextSize(action, 24, Enum.Font.FredokaOne, Vector2.new(1000, 50)).X,
			TextService:GetTextSize(object, 17, Enum.Font.FredokaOne, Vector2.new(1000, 50)).X
		) + 84
		local bb = Instance.new("BillboardGui")
		bb.Name = "Prompt"
		bb.AlwaysOnTop = true
		bb.LightInfluence = 0
		bb.ResetOnSpawn = false
		bb.Active = true
		bb.Adornee = prompt.Parent
		-- shrink with the screen like the HUD does, but stay a comfortable thumb target on phones
		local k = math.clamp(Parts.deviceScale() * 1.1, 0.72, 1)
		bb.Size = UDim2.fromOffset((w + 24) * k, 84 * k)
		bb.SizeOffset = Vector2.new(0, 0.2)
		-- a prompt whose point sits low (the shop carts) asks to float its card up where the
		-- camera sees it; others stay put (lifting the King Beaver's put the card over his face)
		local lift = prompt:GetAttribute("CardLift")
		bb.StudsOffsetWorldSpace = Vector3.new(0, if type(lift) == "number" then lift else 0, 0)
		local card, body = Parts.box(bb, {
			Size = UDim2.fromOffset(w, 60),
			Position = UDim2.fromOffset(14 * k, 8 * k),
		}, { kind = "snow", radius = 14, shadow = 4 })
		local scale = Parts.new("UIScale", {}, card)
		local key, keyBody = Parts.box(card, {
			Size = UDim2.fromOffset(50, 50),
			Position = UDim2.new(0, -12, 0.5, -2),
			AnchorPoint = Vector2.new(0, 0.5),
			Rotation = -5,
			ZIndex = 3,
		}, { kind = "wood", radius = 11, shadow = 3 })
		local keyText = if inputType == Enum.ProximityPromptInputType.Touch
			then "Tap"
			elseif inputType == Enum.ProximityPromptInputType.Gamepad then (PAD_KEYS[prompt.GamepadKeyCode.Name] or prompt.GamepadKeyCode.Name)
			else prompt.KeyboardKeyCode.Name
		label(keyBody, { Size = UDim2.new(1, -10, 1, -14), Position = UDim2.fromOffset(5, 6), Text = keyText }, { ratio = 0.14 })
		label(body, {
			Size = UDim2.new(1, -54, 0, 26),
			Position = UDim2.fromOffset(46, if object ~= "" then 6 else 16),
			Text = action,
			TextColor3 = Theme.Ink,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, { noStroke = true })
		if object ~= "" then
			label(body, {
				Size = UDim2.new(1, -54, 0, 18),
				Position = UDim2.fromOffset(46, 32),
				Text = object,
				TextColor3 = Theme.Soft,
				TextXAlignment = Enum.TextXAlignment.Left,
			}, { noStroke = true })
		end
		local fill: Frame? = nil
		if prompt.HoldDuration > 0 then
			local track = Parts.new("Frame", {
				Size = UDim2.new(1, -60, 0, 7),
				Position = UDim2.new(0, 46, 1, -10),
				BackgroundColor3 = Color3.fromRGB(226, 211, 193),
				BorderSizePixel = 0,
			}, body)
			Parts.corner(track, 4)
			fill = Parts.new("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = Theme.Gold, BorderSizePixel = 0 }, track)
			Parts.corner(fill :: Frame, 4)
		end
		if inputType == Enum.ProximityPromptInputType.Touch or prompt.ClickablePrompt then
			-- on touch the whole card is the button
			local hit = Parts.new("TextButton", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), Text = "", ZIndex = 9 }, bb)
			hit.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
					prompt:InputHoldBegin()
				end
			end)
			hit.InputEnded:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1 then
					prompt:InputHoldEnd()
				end
			end)
		end
		bb.Parent = player:WaitForChild("PlayerGui")
		Parts.popIn(scale, k, "")

		local conns: { RBXScriptConnection } = {}
		table.insert(conns, prompt.PromptButtonHoldBegan:Connect(function()
			if fill then
				Parts.tween(fill, prompt.HoldDuration, { Size = UDim2.fromScale(1, 1) }, Enum.EasingStyle.Linear)
			end
			Parts.tween(key, 0.08, { Rotation = 0 })
		end))
		table.insert(conns, prompt.PromptButtonHoldEnded:Connect(function()
			if fill then
				Parts.tween(fill, 0.15, { Size = UDim2.fromScale(0, 1) })
			end
			Parts.tween(key, 0.2, { Rotation = -5 }, Enum.EasingStyle.Back)
		end))
		table.insert(conns, prompt.Triggered:Connect(function()
			Parts.play("Click")
			scale.Scale = 0.9 * k
			Parts.tween(scale, 0.25, { Scale = k }, Enum.EasingStyle.Back)
		end))
		prompt.PromptHidden:Once(function()
			for _, c in conns do
				c:Disconnect()
			end
			local tw = Parts.tween(scale, 0.12, { Scale = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			tw.Completed:Once(function()
				bb:Destroy()
			end)
		end)
	end)
end
