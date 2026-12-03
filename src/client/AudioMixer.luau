--!strict
-- Admin audio mixer, toggled with L (ported from landofgiants2's AudioMixerPanel): a volume
-- slider and a live loudness meter per mix bus (SoundGroups: Master / Music / SFX / UI /
-- Ambient), a switch that prints every sound to Output as it plays, and a button that prints
-- the current mix as a SoundGroups.Defaults table to paste back into src/shared/SoundGroups.
-- Local only: moving a slider changes your mix, nobody else's.
-- Admins only: the server sets the player's "Admin" attribute (Admin.luau). Admin tools skip
-- the Frost & Timber look on purpose: plain and dense.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local SoundService = game:GetService("SoundService")
local RunService = game:GetService("RunService")

local SoundGroups = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SoundGroups"))
local Parts = require(script.Parent:WaitForChild("UI"):WaitForChild("Parts"))

local AudioMixer = {}

local TOGGLE_KEY = Enum.KeyCode.L
local VOL_MAX = 2 -- slider ceiling (a SoundGroup can go above 1 to boost)
local METER_MAX = 1000 -- PlaybackLoudness tops out around 1000
local METER_EVERY = 0.05

local COL_BG = Color3.fromRGB(24, 26, 32)
local COL_ROW = Color3.fromRGB(38, 41, 50)
local COL_TRACK = Color3.fromRGB(60, 64, 76)
local COL_HANDLE = Color3.fromRGB(235, 238, 245)
local COL_FILL = Color3.fromRGB(90, 150, 230)
local COL_METER = Color3.fromRGB(90, 210, 120)
local COL_TEXT = Color3.fromRGB(235, 238, 245)
local COL_SOFT = Color3.fromRGB(150, 156, 168)

local function make(class: string, props: { [string]: any }, parent: Instance?): any
	local i = Instance.new(class)
	for k, v in props do
		(i :: any)[k] = v
	end
	if parent then
		i.Parent = parent
	end
	return i
end

local function corner(parent: Instance, r: number)
	make("UICorner", { CornerRadius = UDim.new(0, r) }, parent)
end

local started = false

function AudioMixer.start()
	if started then
		return
	end
	started = true
	local player = Players.LocalPlayer
	SoundGroups.ensure()

	local rows = SoundGroups.Order
	local gui = make("ScreenGui", {
		Name = "AudioMixer",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 10000,
		Enabled = false,
	})
	local panel = make("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 80),
		Size = UDim2.fromOffset(360, 52 + #rows * 54 + 74),
		BackgroundColor3 = COL_BG,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
	}, gui)
	corner(panel, 10)
	make("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(16, 12),
		Size = UDim2.new(1, -32, 0, 24),
		Font = Enum.Font.GothamBold,
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = COL_TEXT,
		Text = "Audio Mixer",
	}, panel)
	make("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.new(1, -170, 0, 14),
		Size = UDim2.fromOffset(154, 20),
		Font = Enum.Font.Gotham,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = COL_SOFT,
		Text = "[L] close · dbl-click resets",
	}, panel)

	type Row = { group: SoundGroup?, meter: Frame, show: (number) -> () }
	local rowState: { [string]: Row } = {}
	local dragging: { track: Frame, apply: (number) -> () }? = nil

	for i, name in rows do
		local group = SoundGroups.get(name)
		local row = make("Frame", {
			Name = name,
			Position = UDim2.fromOffset(12, 48 + (i - 1) * 54),
			Size = UDim2.new(1, -24, 0, 48),
			BackgroundColor3 = COL_ROW,
			BackgroundTransparency = 0.2,
			BorderSizePixel = 0,
		}, panel)
		corner(row, 8)
		make("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(10, 4),
			Size = UDim2.fromOffset(80, 20),
			Font = Enum.Font.GothamMedium,
			TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = COL_TEXT,
			Text = name,
		}, row)
		local value = make("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.new(1, -54, 0, 4),
			Size = UDim2.fromOffset(48, 20),
			Font = Enum.Font.GothamMedium,
			TextSize = 13,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = COL_TEXT,
		}, row)
		local track = make("Frame", {
			Position = UDim2.fromOffset(10, 30),
			Size = UDim2.new(1, -20, 0, 8),
			BackgroundColor3 = COL_TRACK,
			BorderSizePixel = 0,
		}, row)
		make("UICorner", { CornerRadius = UDim.new(1, 0) }, track)
		local fill = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = COL_FILL, BorderSizePixel = 0 }, track)
		make("UICorner", { CornerRadius = UDim.new(1, 0) }, fill)
		local meterBack = make("Frame", {
			Position = UDim2.fromOffset(10, 42),
			Size = UDim2.new(1, -20, 0, 3),
			BackgroundColor3 = Color3.fromRGB(20, 22, 27),
			BorderSizePixel = 0,
		}, row)
		local meter = make("Frame", { Size = UDim2.fromScale(0, 1), BackgroundColor3 = COL_METER, BorderSizePixel = 0 }, meterBack)
		local handle = make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(14, 18),
			Position = UDim2.fromScale(0, 0.5),
			BackgroundColor3 = COL_HANDLE,
			BorderSizePixel = 0,
			ZIndex = 3,
		}, track)
		corner(handle, 4)

		local function show(vol: number)
			local f = math.clamp(vol / VOL_MAX, 0, 1)
			fill.Size = UDim2.fromScale(f, 1)
			handle.Position = UDim2.fromScale(f, 0.5)
			value.Text = string.format("%.2f", vol)
		end
		local function apply(f: number)
			local vol = math.clamp(f, 0, 1) * VOL_MAX
			if group then
				group.Volume = vol
			end
			show(vol)
		end
		local function beginDrag(input: InputObject)
			if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
				dragging = { track = track, apply = apply }
				apply((input.Position.X - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X))
			end
		end
		track.InputBegan:Connect(beginDrag)
		handle.InputBegan:Connect(beginDrag)

		-- double-click the name strip: back to the default
		local reset = make("TextButton", {
			BackgroundTransparency = 1,
			Text = "",
			Size = UDim2.new(1, 0, 0, 28),
			ZIndex = 2,
		}, row)
		local last = 0
		reset.MouseButton1Click:Connect(function()
			local now = os.clock()
			if now - last < 0.35 then
				local def = SoundGroups.Defaults[name] or 1
				if group then
					group.Volume = def
				end
				show(def)
			end
			last = now
		end)

		rowState[name] = { group = group, meter = meter, show = show }
		show(if group then group.Volume else 0)
	end

	local function button(y: number, text: string): TextButton
		local b = make("TextButton", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, y),
			Size = UDim2.fromOffset(300, 28),
			BackgroundColor3 = COL_ROW,
			BorderSizePixel = 0,
			Font = Enum.Font.GothamMedium,
			TextSize = 13,
			TextColor3 = COL_TEXT,
			Text = text,
		}, panel)
		corner(b, 6)
		return b
	end
	local base = 48 + #rows * 54 + 6
	local logBtn = button(base, "")
	local function refreshLog()
		logBtn.Text = "Log plays to Output: " .. (if SoundGroups.logPlays then "ON" else "OFF")
	end
	refreshLog()
	logBtn.MouseButton1Click:Connect(function()
		SoundGroups.logPlays = not SoundGroups.logPlays
		refreshLog()
	end)
	local printBtn = button(base + 34, "Print mix (paste into SoundGroups.Defaults)")
	printBtn.MouseButton1Click:Connect(function()
		local lines = { "SoundGroups.Defaults = {" }
		for _, name in rows do
			local g = rowState[name].group
			table.insert(lines, string.format("\t%s = %.2f,", name, if g then g.Volume else 1))
		end
		table.insert(lines, "}")
		print(table.concat(lines, "\n"))
	end)

	UserInputService.InputChanged:Connect(function(input)
		local d = dragging
		if d and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			d.apply((input.Position.X - d.track.AbsolutePosition.X) / math.max(1, d.track.AbsoluteSize.X))
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = nil
		end
	end)

	-- meters: summed PlaybackLoudness per bus (and everything into Master)
	local acc = 0
	RunService.RenderStepped:Connect(function(dt)
		if not gui.Enabled then
			return
		end
		acc += dt
		if acc < METER_EVERY then
			return
		end
		acc = 0
		local sums: { [string]: number } = {}
		for _, name in rows do
			sums[name] = 0
		end
		local function sweep(root: Instance)
			for _, inst in root:GetDescendants() do
				if inst:IsA("Sound") and inst.IsPlaying and inst.PlaybackLoudness > 0 then
					sums.Master += inst.PlaybackLoudness
					local g = inst.SoundGroup
					if g and sums[g.Name] ~= nil and g.Name ~= "Master" then
						sums[g.Name] += inst.PlaybackLoudness
					end
				end
			end
		end
		sweep(SoundService)
		sweep(workspace)
		for name, st in rowState do
			st.meter.Size = UDim2.fromScale(math.clamp(sums[name] / METER_MAX, 0, 1), 1)
		end
	end)

	local function toggle()
		gui.Enabled = not gui.Enabled
		Parts.setModal("mixer", gui.Enabled) -- frees the mouse in first person / shift lock
		if gui.Enabled then
			for _, st in rowState do
				st.show(if st.group then st.group.Volume else 0)
			end
		end
	end
	UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and input.KeyCode == TOGGLE_KEY and player:GetAttribute("Admin") == true then
			toggle()
		end
	end)
	gui.Parent = player:WaitForChild("PlayerGui")
end

return AudioMixer
