--!strict
-- Frost & Timber: the one place UI colours, fonts, images and sounds come from.
-- Art lives in art/ui (build_icons.py, build_ui.py, build_sounds.py) and is uploaded by
-- asphalt (input "ui") into ReplicatedStorage.Shared.AssetLibrary.ui.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ok, lib = pcall(function()
	return require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("AssetLibrary"):WaitForChild("ui")) :: any
end)
local ids: { [string]: string } = if ok and type(lib) == "table" then lib else {}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

export type Tone = { light: Color3, base: Color3, dark: Color3, text: Color3 }

local Theme = {}

Theme.Font = Font.fromEnum(Enum.Font.FredokaOne)

-- outlines and hard shadows are bark brown, never black
Theme.Bark = rgb(58, 34, 21)
Theme.Plank = rgb(185, 120, 63)
Theme.PlankLight = rgb(217, 153, 90)
Theme.PlankDark = rgb(142, 86, 41)
Theme.Snow = rgb(255, 251, 244)
Theme.Frost = rgb(221, 239, 251)
Theme.Ice = rgb(156, 198, 230)
Theme.Night = rgb(20, 34, 53)
Theme.Ink = rgb(42, 25, 15)
Theme.Soft = rgb(107, 85, 70)
Theme.White = Color3.new(1, 1, 1)
Theme.Gold = rgb(255, 201, 60)
Theme.GoldDark = rgb(201, 138, 11)
Theme.Red = rgb(226, 64, 58)
Theme.RedDark = rgb(158, 36, 32)
Theme.Green = rgb(46, 158, 91)
Theme.GreenDark = rgb(28, 107, 59)

-- button / ribbon tones: light (top of the face), base, dark (lip, text stroke)
Theme.Tones = {
	green = { light = rgb(99, 214, 141), base = rgb(46, 158, 91), dark = rgb(28, 107, 59), text = Color3.new(1, 1, 1) },
	red = { light = rgb(255, 122, 110), base = rgb(226, 64, 58), dark = rgb(158, 36, 32), text = Color3.new(1, 1, 1) },
	gold = { light = rgb(255, 226, 122), base = rgb(255, 201, 60), dark = rgb(201, 138, 11), text = Color3.new(1, 1, 1) },
	wood = { light = rgb(217, 153, 90), base = rgb(185, 120, 63), dark = rgb(122, 74, 42), text = Color3.new(1, 1, 1) },
	grey = { light = rgb(216, 210, 204), base = rgb(185, 176, 168), dark = rgb(133, 122, 112), text = rgb(244, 241, 238) },
	snow = { light = rgb(255, 255, 255), base = rgb(255, 251, 244), dark = rgb(196, 216, 232), text = rgb(42, 25, 15) },
} :: { [string]: Tone }

-- item rarity colours: only ever on item cards and drops
Theme.Rarity = {
	Common = rgb(143, 163, 181),
	Rare = rgb(59, 143, 224),
	Epic = rgb(162, 79, 214),
	Legendary = rgb(242, 162, 19),
} :: { [string]: Color3 }

-- nine-slice centres (from art/ui/build_ui.py SLICES)
Theme.Slice = {
	Ribbon = Rect.new(190, 40, 610, 150),
	SnowCap = Rect.new(160, 0, 440, 96),
}

-- "Coin" -> the uploaded Coin.png ("" until asphalt has run)
function Theme.image(name: string): string
	return ids[name .. ".png"] or ""
end

-- an item's render (art/ui/build_icons.py): Item_<id>.png
function Theme.item(id: string): string
	return ids["Item_" .. id .. ".png"] or ""
end

function Theme.sound(name: string): string?
	return ids["Sfx_" .. name .. ".wav"]
end

-- every image id, for the loading screen's preload
function Theme.allImages(): { string }
	local out = {}
	for file, id in ids do
		if string.match(file, "%.png$") then
			table.insert(out, id)
		end
	end
	return out
end

return Theme
