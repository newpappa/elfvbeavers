-- Frost & Timber parts: every screen is built from these, so the look stays in one place.
--   box      wood plank / snow card / night pill, with a bark outline and a hard shadow
--   button   a face that presses down onto its lip, with hover, press, disabled and sound
--   ribbon   a nine-slice title ribbon (Red, Green, Gold)
--   panel    a wooden frame around a snow card, a tilted title ribbon and a close button
--   itemCard rarity band, item render, name, line of detail, price
-- Rules (docs/ui-style): outlines and shadows are bark brown, never black; text strokes use
-- the dark shade of their own colour; one depth trick per element; nothing moves linearly.
local TweenService = game:GetService("TweenService")
local SoundService = game:GetService("SoundService")
local UserInputService = game:GetService("UserInputService")

local Theme = require(script.Parent.Theme)
local SoundGroups = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("SoundGroups"))
local Sounds = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Sounds"))

local Parts = {}
Parts.Theme = Theme

------------------------------------------------------------------------
-- small helpers
------------------------------------------------------------------------

function Parts.new(class: string, props: { [string]: any }?, parent: Instance?): any
	local inst = Instance.new(class)
	if props then
		for k, v in props do
			(inst :: any)[k] = v
		end
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end
local new = Parts.new

function Parts.tween(inst: Instance, t: number, props: { [string]: any }, style: Enum.EasingStyle?, dir: Enum.EasingDirection?): Tween
	local tw = TweenService:Create(inst, TweenInfo.new(t, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), props)
	tw:Play()
	return tw
end

function Parts.corner(inst: Instance, r: UDim | number): UICorner
	return new("UICorner", { CornerRadius = if typeof(r) == "UDim" then r else UDim.new(0, r) }, inst)
end

function Parts.stroke(inst: Instance, color: Color3?, thickness: number?, transparency: number?): UIStroke
	return new("UIStroke", {
		Color = color or Theme.Bark,
		Thickness = thickness or 3,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		LineJoinMode = Enum.LineJoinMode.Round,
	}, inst)
end

function Parts.gradient(inst: Instance, colors: { Color3 }, rotation: number?): UIGradient
	local keys = {}
	for i, c in colors do
		table.insert(keys, ColorSequenceKeypoint.new((i - 1) / math.max(1, #colors - 1), c))
	end
	return new("UIGradient", { Rotation = rotation or 90, Color = ColorSequence.new(keys) }, inst)
end

------------------------------------------------------------------------
-- sound
------------------------------------------------------------------------

-- interface sounds that use a Puff Puff sound instead of the synthesised one (art/ui/build_sounds.py)
local BORROWED = { Click = "ButtonPress", Buy = "GrabbedFood", Reward = "GetALife" }

local soundProto: { [string]: Sound } = {}
-- `name`: a UI sound (Sfx_<name> in the ui library), or any name in shared/Sounds
function Parts.play(name: string, speed: number?, volume: number?)
	local id = Sounds.id(BORROWED[name] or name) or Theme.sound(name)
	if not id then
		return
	end
	local proto = soundProto[name]
	if not proto then
		proto = new("Sound", { SoundId = id, Volume = 0.5 })
		SoundGroups.assign(proto, "UI") -- every Parts.play sound is interface sound
		soundProto[name] = proto
	end
	local s = proto:Clone()
	s.PlaybackSpeed = speed or 1
	s.Volume = volume or 0.5
	s.Parent = SoundService
	s.Ended:Once(function()
		s:Destroy()
	end)
	s:Play()
	SoundGroups.log("UI " .. name, s)
end

------------------------------------------------------------------------
-- text: Fredoka with a stroke in the dark shade of its colour, scaled to the text height
------------------------------------------------------------------------

export type TextOpts = {
	stroke: Color3?, -- default bark
	noStroke: boolean?,
	gradient: ({ Color3 } | string)?, -- "gold" or a list of colours, top to bottom
	ratio: number?, -- stroke thickness as a share of the text height
	max: number?, -- most px of stroke
	maxSize: number?, -- most px of text
}

local GOLD_TEXT = { Color3.fromRGB(255, 246, 194), Color3.fromRGB(255, 210, 63), Color3.fromRGB(243, 154, 18) }
local MIN_TAP = 40 -- smallest tap area, in screen points (Apple asks for 44; Roblox phone HUDs sit near 40)

function Parts.text(parent: Instance, props: { [string]: any }, opts: TextOpts?): TextLabel
	local o: TextOpts = opts or {}
	local l = new("TextLabel", {
		BackgroundTransparency = 1,
		FontFace = Theme.Font,
		TextColor3 = Theme.White,
		TextScaled = true,
		TextWrapped = true,
		Text = "",
	})
	for k, v in props do
		(l :: any)[k] = v
	end
	-- setting TextWrapped = false quietly turns TextScaled off (8px text), so put it back
	if props.TextScaled == nil then
		l.TextScaled = true
	end
	if o.maxSize then
		new("UITextSizeConstraint", { MaxTextSize = o.maxSize }, l)
	end
	if o.gradient then
		Parts.gradient(l, if o.gradient == "gold" then GOLD_TEXT else o.gradient :: { Color3 })
	end
	if not o.noStroke then
		local st = new("UIStroke", {
			Color = o.stroke or Theme.Bark,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
			LineJoinMode = Enum.LineJoinMode.Round,
			Thickness = 2,
		}, l)
		local ratio, most = o.ratio or 0.1, o.max or 6
		local function fit()
			local lines = math.max(1, #string.split(l.ContentText, "\n"))
			local h = l.TextBounds.Y / lines
			st.Thickness = math.clamp(h * ratio, 1.5, most)
		end
		l:GetPropertyChangedSignal("TextBounds"):Connect(fit)
		fit()
	end
	l.Parent = parent
	return l
end

------------------------------------------------------------------------
-- box: holder (positioned, transparent) > shadow + body
------------------------------------------------------------------------

export type BoxOpts = {
	kind: string?, -- "wood" | "snow" | "white" | "night" | "plain"
	color: Color3?, -- for "plain"
	radius: number?,
	shadow: number?, -- px of hard shadow below (0 = none)
	stroke: number?, -- px of bark outline (0 = none)
}

function Parts.box(parent: Instance?, props: { [string]: any }, opts: BoxOpts?): (Frame, Frame)
	local o: BoxOpts = opts or {}
	local kind = o.kind or "wood"
	local radius = o.radius or 14
	local holder = new("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0 })
	for k, v in props do
		(holder :: any)[k] = v
	end
	local shadowPx = o.shadow or (if kind == "night" then 0 else 6)
	if shadowPx > 0 then
		local sh = new("Frame", {
			Name = "Shadow",
			Size = UDim2.fromScale(1, 1),
			Position = UDim2.fromOffset(0, shadowPx),
			BackgroundColor3 = Theme.Bark,
			BackgroundTransparency = 0.5,
			BorderSizePixel = 0,
		}, holder)
		Parts.corner(sh, radius)
	end
	local body = new("Frame", { Name = "Body", Size = UDim2.fromScale(1, 1), BorderSizePixel = 0 }, holder)
	Parts.corner(body, radius)
	local strokePx = o.stroke or (if kind == "night" then 0 else 3)
	if strokePx > 0 then
		Parts.stroke(body, Theme.Bark, strokePx)
	end
	if kind == "wood" then
		body.BackgroundColor3 = Color3.new(1, 1, 1)
		Parts.gradient(body, { Theme.PlankLight, Theme.Plank, Theme.PlankDark })
		local grain = new("ImageLabel", {
			Name = "Grain",
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			Image = Theme.image("Grain"),
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(256, 64),
		}, body)
		Parts.corner(grain, radius)
		local hi = new("Frame", {
			Name = "Highlight",
			Size = UDim2.new(1, -radius * 2, 0, 3),
			Position = UDim2.fromOffset(radius, 4),
			BackgroundColor3 = Theme.White,
			BackgroundTransparency = 0.6,
			BorderSizePixel = 0,
		}, body)
		Parts.corner(hi, 2)
	elseif kind == "snow" then
		body.BackgroundColor3 = Color3.new(1, 1, 1)
		Parts.gradient(body, { Color3.new(1, 1, 1), Theme.Snow, Color3.fromRGB(236, 243, 250) })
		local flakes = new("ImageLabel", {
			Name = "Flakes",
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			Image = Theme.image("Flakes"),
			ImageTransparency = 0.25,
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(150, 150),
		}, body)
		Parts.corner(flakes, radius)
	elseif kind == "white" then
		body.BackgroundColor3 = Color3.new(1, 1, 1)
	elseif kind == "night" then
		body.BackgroundColor3 = Theme.Night
		body.BackgroundTransparency = 0.28
	else
		body.BackgroundColor3 = o.color or Theme.Snow
	end
	if parent then
		holder.Parent = parent
	end
	return holder, body
end

------------------------------------------------------------------------
-- button
------------------------------------------------------------------------

export type ButtonOpts = {
	text: string?,
	tone: string?, -- Theme.Tones key
	icon: string?, -- image id: overhangs the left end (or fills the face with iconOnly)
	iconOnly: boolean?,
	lip: number?,
	radius: number?,
	sound: string?,
	textScale: number?, -- share of the face height the text may use
}

export type Button = {
	holder: Frame,
	hit: TextButton,
	face: Frame,
	label: TextLabel,
	icon: ImageLabel?,
	enabled: boolean,
	setText: (Button, string) -> (),
	setTone: (Button, string) -> (),
	setEnabled: (Button, boolean) -> (),
	onClick: (Button, () -> ()) -> RBXScriptConnection,
}

local function hoverable(): boolean
	return UserInputService.MouseEnabled
end

function Parts.button(parent: Instance?, props: { [string]: any }, opts: ButtonOpts?): Button
	local o: ButtonOpts = opts or {}
	local lip = o.lip or 6
	local radius = o.radius or 14
	local toneName = o.tone or "green"
	local holder = new("Frame", { BackgroundTransparency = 1, BorderSizePixel = 0 })
	for k, v in props do
		(holder :: any)[k] = v
	end
	local scale = new("UIScale", {}, holder)
	local shadow = new("Frame", {
		Name = "Shadow",
		Size = UDim2.fromScale(1, 1),
		Position = UDim2.fromOffset(0, 4),
		BackgroundColor3 = Theme.Bark,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
	}, holder)
	Parts.corner(shadow, radius)
	local lipF = new("Frame", { Name = "Lip", Size = UDim2.fromScale(1, 1), BorderSizePixel = 0 }, holder)
	Parts.corner(lipF, radius)
	Parts.stroke(lipF, Theme.Bark, 3)
	local face = new("Frame", { Name = "Face", Size = UDim2.new(1, 0, 1, -lip), BorderSizePixel = 0, BackgroundColor3 = Color3.new(1, 1, 1) }, holder)
	Parts.corner(face, radius)
	local grad = Parts.gradient(face, { Color3.new(1, 1, 1), Color3.new(1, 1, 1) })
	local shine = new("Frame", {
		Name = "Shine",
		Size = UDim2.new(1, -radius * 2, 0, 4),
		Position = UDim2.fromOffset(radius, 4),
		BackgroundColor3 = Theme.White,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
	}, face)
	Parts.corner(shine, 2)
	local textScale = o.textScale or 0.62
	local label = Parts.text(face, {
		Name = "Label",
		Size = UDim2.new(1, -20, textScale, 0),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Text = o.text or "",
		TextWrapped = false,
	}, { ratio = 0.13 })
	local labelStroke = label:FindFirstChildOfClass("UIStroke") :: UIStroke

	local icon: ImageLabel? = nil
	if o.icon then
		if o.iconOnly then
			icon = new("ImageLabel", {
				Name = "Icon",
				BackgroundTransparency = 1,
				Image = o.icon,
				Size = UDim2.fromScale(0.62, 0.62),
				SizeConstraint = Enum.SizeConstraint.RelativeYY,
				Position = UDim2.fromScale(0.5, 0.5),
				AnchorPoint = Vector2.new(0.5, 0.5),
			}, face)
		else
			-- the picture overhangs the left end: breaks the box, like the top games do
			icon = new("ImageLabel", {
				Name = "Icon",
				BackgroundTransparency = 1,
				Image = o.icon,
				Size = UDim2.fromScale(1.35, 1.35),
				SizeConstraint = Enum.SizeConstraint.RelativeYY,
				Position = UDim2.new(0, 0, 0.5, -2),
				AnchorPoint = Vector2.new(0.28, 0.5),
				Rotation = -6,
				ZIndex = 3,
			}, holder)
			local function pad()
				-- as a fraction of the width, so a UIScale above doesn't apply twice
				local r = holder.AbsoluteSize.Y / math.max(holder.AbsoluteSize.X, 1)
				label.Position = UDim2.new(0.5 + r * 0.42, 0, 0.5, 0)
				label.Size = UDim2.new(1 - r * 0.84, -16, textScale, 0)
			end
			holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(pad)
			pad()
		end
	end

	local hit = new("TextButton", {
		Name = "Hit",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Text = "",
		AutoButtonColor = false,
		ZIndex = 5,
	}, holder)
	-- phones shrink the UI a lot: keep an invisible tap area of at least MIN_TAP points
	-- around the button, however small it's drawn (as fractions, so UIScale doesn't fight it)
	local function growHit()
		local a = holder.AbsoluteSize
		if a.X >= 1 and a.Y >= 1 then
			hit.Size = UDim2.fromScale(math.max(1, MIN_TAP / a.X), math.max(1, MIN_TAP / a.Y))
		end
	end
	holder:GetPropertyChangedSignal("AbsoluteSize"):Connect(growHit)
	growHit()

	local btn: any = { holder = holder, hit = hit, face = face, label = label, icon = icon, enabled = true }
	local currentTone = toneName

	local function paint()
		local tone = Theme.Tones[if btn.enabled then currentTone else "grey"] or Theme.Tones.green
		lipF.BackgroundColor3 = tone.dark
		grad.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, tone.light),
			ColorSequenceKeypoint.new(0.6, tone.base),
			ColorSequenceKeypoint.new(1, tone.base),
		})
		label.TextColor3 = tone.text
		labelStroke.Color = tone.dark
		if icon and not o.iconOnly then
			icon.ImageColor3 = if btn.enabled then Color3.new(1, 1, 1) else Color3.fromRGB(190, 185, 180)
		end
	end
	paint()

	function btn.setText(_self, t: string)
		label.Text = t
	end
	function btn.setTone(_self, t: string)
		currentTone = t
		paint()
	end
	function btn.setEnabled(_self, on: boolean)
		if btn.enabled ~= on then
			btn.enabled = on
			paint()
		end
	end

	local down = false
	local function release()
		if down then
			down = false
			Parts.tween(face, 0.2, { Position = UDim2.fromOffset(0, 0) }, Enum.EasingStyle.Back)
			Parts.tween(shadow, 0.2, { Position = UDim2.fromOffset(0, 4) }, Enum.EasingStyle.Back)
		end
	end
	hit.InputBegan:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			down = true
			Parts.tween(face, 0.05, { Position = UDim2.fromOffset(0, lip - 2) })
			Parts.tween(shadow, 0.05, { Position = UDim2.fromOffset(0, 1) })
		end
	end)
	hit.InputEnded:Connect(function(input)
		local t = input.UserInputType
		if t == Enum.UserInputType.MouseButton1 or t == Enum.UserInputType.Touch then
			release()
		end
	end)
	hit.MouseEnter:Connect(function()
		if hoverable() then
			Parts.tween(scale, 0.12, { Scale = 1.05 }, Enum.EasingStyle.Back)
			Parts.play("Hover", 1 + math.random() * 0.1, 0.25)
		end
	end)
	hit.MouseLeave:Connect(function()
		Parts.tween(scale, 0.12, { Scale = 1 })
		release()
	end)

	function btn.onClick(_self, fn: () -> ()): RBXScriptConnection
		return hit.Activated:Connect(function()
			if btn.enabled then
				Parts.play(o.sound or "Click", 0.95 + math.random() * 0.1)
				fn()
			else
				Parts.play("Error")
				Parts.shake(holder)
			end
		end)
	end

	if parent then
		holder.Parent = parent
	end
	return btn :: Button
end

function Parts.closeButton(parent: Instance, size: number?): Button
	local s = size or 52
	local b = Parts.button(parent, {
		Name = "Close",
		Size = UDim2.fromOffset(s, s),
		Position = UDim2.new(1, s * 0.3, 0, -s * 0.35),
		AnchorPoint = Vector2.new(1, 0),
		ZIndex = 6,
	}, { tone = "red", icon = Theme.image("CloseX"), iconOnly = true, lip = 5, radius = 12, sound = "Close" })
	return b
end

------------------------------------------------------------------------
-- ribbon (nine-slice) with a title on it
------------------------------------------------------------------------

function Parts.ribbon(parent: Instance?, props: { [string]: any }, color: string?, text: string?): (ImageLabel, TextLabel)
	local img = new("ImageLabel", {
		Name = "Ribbon",
		BackgroundTransparency = 1,
		Image = Theme.image("Ribbon_" .. (color or "Red")),
		ScaleType = Enum.ScaleType.Slice,
		SliceCenter = Theme.Slice.Ribbon,
	})
	for k, v in props do
		(img :: any)[k] = v
	end
	local dark = if color == "Green" then Theme.GreenDark elseif color == "Gold" then Theme.GoldDark else Theme.RedDark
	local label = Parts.text(img, { Name = "Title", Text = text or "", TextWrapped = false }, { stroke = dark, ratio = 0.14 })
	local function fit()
		local h, w = img.AbsoluteSize.Y, math.max(img.AbsoluteSize.X, 1)
		local s = h / 200
		img.SliceScale = math.max(s, 0.05)
		-- fractions, not pixels: AbsoluteSize already includes any UIScale above us, and pixel
		-- offsets would be scaled a second time (tiny titles on phones)
		local inset = 118 * s / w
		label.Position = UDim2.fromScale(inset, 30 / 200)
		label.Size = UDim2.fromScale(math.max(1 - 2 * inset, 0.1), 116 / 200)
	end
	img:GetPropertyChangedSignal("AbsoluteSize"):Connect(fit)
	fit()
	if parent then
		img.Parent = parent
	end
	return img, label
end

------------------------------------------------------------------------
-- panel: wooden frame > snow card, a tilted ribbon title (with an item picture), a close button
------------------------------------------------------------------------

export type Panel = {
	holder: Frame,
	body: Frame,
	inner: Frame,
	title: TextLabel,
	ribbon: ImageLabel,
	icon: ImageLabel?,
	close: Button?,
	scale: UIScale,
}

function Parts.panel(parent: Instance, props: { [string]: any }, opts: { title: string, icon: string?, ribbon: string?, closable: boolean?, top: number?, ribbonWidth: number? }): Panel
	local holder, body = Parts.box(nil, props, { kind = "wood", radius = 22, shadow = 9, stroke = 4 })
	local scale = new("UIScale", {}, holder)
	local top = opts.top or 44
	local inner = select(2, Parts.box(body, {
		Name = "Inner",
		Size = UDim2.new(1, -28, 1, -top - 14),
		Position = UDim2.fromOffset(14, top),
	}, { kind = "snow", radius = 14, shadow = 0, stroke = 3 }))
	local rw = opts.ribbonWidth or 340
	local ribbon, title = Parts.ribbon(holder, {
		Size = UDim2.fromOffset(rw, rw * 0.25),
		Position = UDim2.fromOffset(if opts.icon then 34 else 6, -rw * 0.14),
		Rotation = -3,
		ZIndex = 4,
	}, opts.ribbon or "Red", opts.title)
	local icon: ImageLabel? = nil
	if opts.icon then
		icon = new("ImageLabel", {
			Name = "TitleIcon",
			BackgroundTransparency = 1,
			Image = opts.icon,
			Size = UDim2.fromOffset(rw * 0.3, rw * 0.3),
			Position = UDim2.fromOffset(-rw * 0.06, -rw * 0.2),
			Rotation = -10,
			ZIndex = 5,
		}, holder)
	end
	local close = if opts.closable == false then nil else Parts.closeButton(holder)
	holder.Parent = parent
	return { holder = holder, body = body, inner = inner, title = title, ribbon = ribbon, icon = icon, close = close, scale = scale }
end

------------------------------------------------------------------------
-- item card
------------------------------------------------------------------------

export type Card = {
	holder: Frame,
	body: Frame,
	art: ImageLabel,
	name: TextLabel,
	sub: TextLabel,
	price: TextLabel,
	priceRow: Frame,
	coin: ImageLabel,
	stamp: TextLabel,
	scale: UIScale,
}

function Parts.itemCard(parent: Instance?, props: { [string]: any }, def: { id: string, name: string, rarity: string?, sub: string?, price: number?, compact: boolean? }): Card
	local compact = def.compact == true
	local bandH = if compact then 24 else 30
	local rowH = if compact then 34 else 44
	local rarity = def.rarity or "Common"
	local rc = Theme.Rarity[rarity] or Theme.Rarity.Common
	local rdark = rc:Lerp(Color3.new(0, 0, 0), 0.45)
	local holder, body = Parts.box(nil, props, { kind = "white", radius = 14, shadow = 5, stroke = 3 })
	local scale = new("UIScale", {}, holder)
	-- rarity band (square bottom edge under the rounded top)
	local band = new("Frame", { Name = "Band", Size = UDim2.new(1, 0, 0, bandH), BackgroundColor3 = rc, BorderSizePixel = 0 }, body)
	Parts.corner(band, 14)
	new("Frame", { Size = UDim2.new(1, 0, 0, 14), Position = UDim2.fromOffset(0, bandH - 14), BackgroundColor3 = rc, BorderSizePixel = 0 }, band)
	Parts.text(band, { Size = UDim2.new(1, -16, 0, bandH - 8), Position = UDim2.fromOffset(8, 4), Text = rarity, ZIndex = 2 }, { stroke = rdark, ratio = 0.16 })
	-- glow and the item render
	local glow = new("Frame", {
		Name = "Glow",
		Size = UDim2.fromScale(if compact then 0.62 else 0.5, if compact then 0.62 else 0.5),
		SizeConstraint = Enum.SizeConstraint.RelativeXX,
		Position = UDim2.new(0.5, 0, 0, bandH + 6),
		AnchorPoint = Vector2.new(0.5, 0),
		BackgroundColor3 = rc,
		BackgroundTransparency = 0.78,
		BorderSizePixel = 0,
	}, body)
	Parts.corner(glow, UDim.new(1, 0))
	local art = new("ImageLabel", {
		Name = "Art",
		BackgroundTransparency = 1,
		Image = Theme.item(def.id),
		Size = UDim2.fromScale(if compact then 0.68 else 0.56, if compact then 0.68 else 0.56),
		SizeConstraint = Enum.SizeConstraint.RelativeXX,
		Position = UDim2.new(0.5, 0, 0, bandH + 2),
		AnchorPoint = Vector2.new(0.5, 0),
		ZIndex = 2,
	}, body)
	local name = Parts.text(body, {
		Name = "ItemName",
		Size = UDim2.new(1, -16, 0, if compact then 20 else 26),
		Position = UDim2.new(0, 8, 1, if compact then -rowH - 24 else -rowH - 52),
		Text = def.name,
		TextColor3 = Theme.Ink,
		ZIndex = 2,
	}, { noStroke = true })
	local sub = Parts.text(body, {
		Name = "Sub",
		Size = UDim2.new(1, -16, 0, 18),
		Position = UDim2.new(0, 8, 1, -rowH - 24),
		Visible = not compact,
		Text = def.sub or "",
		TextColor3 = Theme.Soft,
		ZIndex = 2,
	}, { noStroke = true })
	local priceRow = new("Frame", {
		Name = "PriceRow",
		Size = UDim2.new(1, 0, 0, rowH),
		Position = UDim2.new(0, 0, 1, -rowH),
		BackgroundColor3 = Color3.fromRGB(244, 235, 224),
		BorderSizePixel = 0,
	}, body)
	Parts.corner(priceRow, 14)
	new("Frame", { Size = UDim2.new(1, 0, 0, 16), BackgroundColor3 = Color3.fromRGB(244, 235, 224), BorderSizePixel = 0 }, priceRow)
	new("Frame", { Size = UDim2.new(1, 0, 0, 2), BackgroundColor3 = Color3.fromRGB(226, 211, 193), BorderSizePixel = 0 }, priceRow)
	local row = new("Frame", { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 2 }, priceRow)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, row)
	local coin = new("ImageLabel", { BackgroundTransparency = 1, Image = Theme.image("Coin"), Size = UDim2.fromOffset(rowH - 14, rowH - 14), LayoutOrder = 1 }, row)
	local price = Parts.text(row, {
		Name = "Price",
		Size = UDim2.fromOffset(110, 30),
		AutomaticSize = Enum.AutomaticSize.X,
		TextScaled = false,
		TextSize = rowH - 14,
		Text = if def.price then tostring(def.price) else "",
		LayoutOrder = 2,
	}, { gradient = "gold", max = 3.5 })
	price.Size = UDim2.fromOffset(0, rowH - 12)
	local stamp = Parts.text(body, {
		Name = "Stamp",
		Size = UDim2.fromOffset(130, 40),
		Position = UDim2.fromScale(0.5, 0.36),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Rotation = -14,
		Text = "",
		TextColor3 = Theme.GreenDark,
		BackgroundTransparency = 0.15,
		BackgroundColor3 = Color3.new(1, 1, 1),
		Visible = false,
		ZIndex = 4,
	}, { noStroke = true })
	Parts.corner(stamp, 8)
	Parts.stroke(stamp, Theme.GreenDark, 3)
	if rarity == "Legendary" then
		Parts.shine(body)
	end
	if parent then
		holder.Parent = parent
	end
	return { holder = holder, body = body, art = art, name = name, sub = sub, price = price, priceRow = priceRow, coin = coin, stamp = stamp, scale = scale }
end

------------------------------------------------------------------------
-- little things
------------------------------------------------------------------------

-- red count bubble on a corner
function Parts.badge(parent: Instance, props: { [string]: any }?): TextLabel
	local b = Parts.text(parent, {
		Name = "Badge",
		Size = UDim2.fromOffset(30, 30),
		Position = UDim2.new(1, 6, 0, -8),
		AnchorPoint = Vector2.new(1, 0),
		BackgroundColor3 = Theme.Red,
		BackgroundTransparency = 0,
		Text = "0",
		ZIndex = 6,
	}, { stroke = Theme.RedDark, ratio = 0.16 })
	new("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4), PaddingLeft = UDim.new(0, 5), PaddingRight = UDim.new(0, 5) }, b)
	Parts.corner(b, UDim.new(1, 0))
	local st = Parts.stroke(b, Theme.Bark, 2.5)
	st.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	if props then
		for k, v in props do
			(b :: any)[k] = v
		end
	end
	return b
end

-- a keyboard hint ("B"), hidden on touch-only devices
-- Is the player on touch right now? Uses PreferredInput, which follows what they're actually
-- using (an iPad with a keyboard attached counts as keyboard; detach it and it flips back).
function Parts.usingTouch(): boolean
	local ok, pref = pcall(function()
		return (UserInputService :: any).PreferredInput
	end)
	if ok and pref then
		return pref == (Enum :: any).PreferredInput.Touch
	end
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

-- Call fn now and whenever the player's input method changes.
function Parts.onInputChanged(fn: () -> ())
	local ok = pcall(function()
		UserInputService:GetPropertyChangedSignal("PreferredInput" :: any):Connect(fn)
	end)
	if not ok then
		UserInputService.LastInputTypeChanged:Connect(fn)
	end
	fn()
end

function Parts.keyHint(parent: Instance, key: string, props: { [string]: any }?): Frame
	local holder, body = Parts.box(parent, {
		Name = "Key",
		Size = UDim2.fromOffset(26, 26),
		Position = UDim2.new(1, 2, 0, 2),
		AnchorPoint = Vector2.new(1, 0),
		ZIndex = 6,
	}, { kind = "white", radius = 7, shadow = 3, stroke = 2 })
	Parts.text(body, { Size = UDim2.fromScale(0.8, 0.8), Position = UDim2.fromScale(0.1, 0.08), Text = key, TextColor3 = Theme.Bark }, { noStroke = true })
	if props then
		for k, v in props do
			(holder :: any)[k] = v
		end
	end
	Parts.onInputChanged(function()
		holder.Visible = not Parts.usingTouch() and UserInputService.KeyboardEnabled
	end)
	return holder
end

-- a white gloss that sweeps across `frame` every few seconds
function Parts.shine(frame: GuiObject, period: number?)
	local clip = new("Frame", { Name = "ShineClip", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ClipsDescendants = true, ZIndex = 3 }, frame)
	local streak = new("Frame", {
		Size = UDim2.new(0.35, 0, 2, 0),
		Position = UDim2.fromScale(-0.5, -0.5),
		Rotation = 20,
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0,
		BorderSizePixel = 0,
	}, clip)
	new("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, streak)
	task.spawn(function()
		while clip.Parent do
			streak.Position = UDim2.fromScale(-0.5, -0.5)
			Parts.tween(streak, 0.9, { Position = UDim2.fromScale(1.2, -0.5) }, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
			task.wait(period or 3.2)
		end
	end)
end

-- no: a quick wobble
function Parts.shake(g: GuiObject)
	local base = g:GetAttribute("BaseRotation")
	if base == nil then
		base = g.Rotation
		g:SetAttribute("BaseRotation", base)
	end
	task.spawn(function()
		for _, r in { 5, -5, 4, -3, 0 } do
			Parts.tween(g, 0.045, { Rotation = base + r })
			task.wait(0.045)
		end
	end)
end

-- open a panel: scale up from 0.85 with a little overshoot
function Parts.popIn(scale: UIScale, target: number?, sound: string?)
	local t = target or 1
	scale.Scale = t * 0.82
	Parts.tween(scale, 0.32, { Scale = t }, Enum.EasingStyle.Back)
	if sound ~= "" then
		Parts.play(sound or "Open")
	end
end

-- children arrive one after another (each needs a UIScale)
function Parts.stagger(scales: { UIScale }, gap: number?)
	for i, s in scales do
		s.Scale = 0.6
		task.delay((i - 1) * (gap or 0.04) + 0.08, function()
			Parts.tween(s, 0.28, { Scale = 1 }, Enum.EasingStyle.Back)
		end)
	end
end

-- how big the HUD should be on this screen (1 at 1280 x 720; smaller on phones)
function Parts.deviceScale(): number
	local cam = workspace.CurrentCamera
	local v = if cam then cam.ViewportSize else Vector2.new(1280, 720)
	return math.clamp(math.min(v.X / 1280, v.Y / 720), 0.62, 1.15)
end

-- keep a UIScale at the device scale (times `mult`)
function Parts.bindScale(scale: UIScale, mult: number?)
	local function set()
		scale.Scale = Parts.deviceScale() * (mult or 1)
	end
	set()
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(set)
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(set)
	end
end

-- full-screen night tint behind menus
-- While a window is open (shop, bag, popups, the mixer):
--  * hide Roblox's thumbstick and jump button: on tablets they sit over the window's corners
--    and would swallow taps on its buttons;
--  * free the mouse: in first person or shift lock it's locked to the screen centre and can't
--    click anything. A visible TextButton with Modal = true makes Roblox release it.
local openModals: { [string]: boolean } = {}
local modalUnlock: TextButton? = nil
function Parts.setModal(key: string, open: boolean)
	openModals[key] = if open then true else nil
	local any = next(openModals) ~= nil
	pcall(function()
		game:GetService("GuiService").TouchControlsEnabled = not any
	end)
	if not modalUnlock then
		local player = game:GetService("Players").LocalPlayer
		local sg = new("ScreenGui", { Name = "ModalUnlock", ResetOnSpawn = false, DisplayOrder = -1 })
		modalUnlock = new("TextButton", {
			Name = "Unlock",
			Modal = true,
			Text = "",
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(0, 0),
			Visible = false,
		}, sg) :: TextButton
		sg.Parent = player:WaitForChild("PlayerGui")
	end
	(modalUnlock :: TextButton).Visible = any
end

-- setModal whenever `frame` shows or hides
function Parts.trackModal(key: string, frame: GuiObject)
	frame:GetPropertyChangedSignal("Visible"):Connect(function()
		Parts.setModal(key, frame.Visible)
	end)
	if frame.Visible then
		Parts.setModal(key, true)
	end
end

function Parts.dim(parent: Instance, zindex: number): (boolean) -> ()
	local f = new("Frame", {
		Name = "Dim",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.Night,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = zindex,
	}, parent)
	local key = "dim" .. tostring(zindex)
	return function(on: boolean)
		Parts.setModal(key, on)
		if on then
			f.Visible = true
			Parts.tween(f, 0.2, { BackgroundTransparency = 0.55 })
		else
			local tw = Parts.tween(f, 0.15, { BackgroundTransparency = 1 })
			tw.Completed:Once(function()
				if f.BackgroundTransparency > 0.99 then
					f.Visible = false
				end
			end)
		end
	end
end

return Parts
