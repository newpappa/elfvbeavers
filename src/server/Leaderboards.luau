-- The two leaderboards by the Decorations market (Workspace.GrayBox.Leaderboards), each
-- flipping between two pages every PAGE_TIME seconds (core loop #4):
--   Top Elves   - coins held (saved across servers) / tallest tree grown, all time
--   Top Beavers - trees felled, all time / tallest tree felled, all time
-- Scores live in OrderedDataStores (written in batches, read every REFRESH seconds) and are
-- merged with this server's live scores, so a new record shows up straight away even when
-- DataStores are slow or unavailable (Studio without API access).
--
-- Each board is the Blender "Leaderboard" prop (art/props: nailed planks, snowy posts, arched
-- header); the gray part stays as the invisible host of the SurfaceGui, one row per plank.
local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local Events = require(script.Parent.Events)
local PropMesh = require(script.Parent.PropMesh)

local Leaderboards = {}

local REFRESH = 60 -- seconds between DataStore reads
local FLUSH = 30 -- seconds between DataStore writes
local ROWS = 8 -- one per plank
local PAGE_TIME = 8 -- seconds each page shows before the board flips

-- Plank layout from art/props/build_props.py (studs from the board centre, +Y up). The board
-- part is 2 x 20 x 28; the text goes on its Left face.
local BOARD_H, BOARD_W = 20, 28
local PLANK_TOP, PLANK_H, GAP = 6.9, 1.5, 0.18
local HEAD_LO, HEAD_HI = 7.35, 9.6
local PLANK_W, HEAD_W = 25.2, 18.4

type Board = {
	part: string,
	title: string,
	subtitle: string,
	unit: string,
	mode: "max" | "add" | "set", -- set: the latest value wins (coins held)
	storeName: string?,
	gui: SurfaceGui?,
	store: OrderedDataStore?,
	live: { [number]: { name: string, value: number } }, -- this server's scores, by user id
	pending: { [number]: number }, -- unsaved: new best (max) or increment (add)
	top: { { id: number, name: string, value: number } }, -- last DataStore read
	rows: { { name: TextLabel, value: TextLabel } },
}

local boards: { [string]: Board } = {
	ElfCoins = {
		part = "TopElves", title = "Top Elves", subtitle = "coins held", unit = "", mode = "set",
		storeName = "TopElves_CoinsHeld_v1", live = {}, pending = {}, top = {}, rows = {},
	},
	Elves = {
		part = "TopElves", title = "Top Elves", subtitle = "tallest tree ever", unit = " ft", mode = "max",
		storeName = "TopElves_TallestTree_v1", live = {}, pending = {}, top = {}, rows = {},
	},
	Beavers = {
		part = "TopBeavers", title = "Top Beavers", subtitle = "trees felled", unit = "", mode = "add",
		storeName = "TopBeavers_TreesFelled_v1", live = {}, pending = {}, top = {}, rows = {},
	},
	BeaverTallest = {
		part = "TopBeavers", title = "Top Beavers", subtitle = "tallest tree felled", unit = " ft", mode = "max",
		storeName = "TopBeavers_TallestFelled_v1", live = {}, pending = {}, top = {}, rows = {},
	},
}
-- which pages share a board, in the order they show
local PAGES = { TopElves = { "ElfCoins", "Elves" }, TopBeavers = { "Beavers", "BeaverTallest" } }

local nameCache: { [number]: string } = {}
local function nameOf(id: number): string
	if nameCache[id] then
		return nameCache[id]
	end
	local ok, name = pcall(Players.GetNameFromUserIdAsync, Players, id)
	nameCache[id] = ok and name or ("Player " .. id)
	return nameCache[id]
end

local CREAM = Color3.fromRGB(255, 243, 214)
local INK = Color3.fromRGB(58, 34, 18)
local MEDALS = { Color3.fromRGB(255, 208, 64), Color3.fromRGB(222, 228, 236), Color3.fromRGB(230, 150, 90) }

local function text(parent: Instance, props: { [string]: any }): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.FredokaOne
	l.TextScaled = true
	l.TextColor3 = CREAM
	l.TextStrokeColor3 = INK
	l.TextStrokeTransparency = 0.2
	for k, v in props do
		(l :: any)[k] = v
	end
	l.Parent = parent
	return l
end

-- y (studs from the centre, +up) -> fraction from the top of the face
local function fromTop(y: number): number
	return (BOARD_H / 2 - y) / BOARD_H
end

local function buildGui(board: Board, part: BasePart)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "Board"
	board.gui = gui
	gui.Face = Enum.NormalId.Left
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 25
	gui.LightInfluence = 0.4
	gui.Brightness = 1.2
	gui.Parent = part

	local headW = HEAD_W / BOARD_W
	local title = text(gui, {
		Name = "Title",
		Text = board.title,
		TextColor3 = Color3.fromRGB(178, 36, 30),
		TextStrokeColor3 = CREAM,
		Size = UDim2.fromScale(headW, (HEAD_HI - HEAD_LO) * 0.62 / BOARD_H),
		Position = UDim2.fromScale((1 - headW) / 2, fromTop(HEAD_HI + 0.05)),
	})
	text(gui, {
		Name = "Subtitle",
		Text = board.subtitle,
		TextColor3 = INK,
		TextStrokeTransparency = 1,
		Size = UDim2.fromScale(headW * 0.7, (HEAD_HI - HEAD_LO) * 0.3 / BOARD_H),
		Position = UDim2.fromScale((1 - headW * 0.7) / 2, fromTop(HEAD_HI + 0.05) + title.Size.Y.Scale),
	})
	local w = PLANK_W / BOARD_W
	for k = 1, ROWS do
		local top = PLANK_TOP - (k - 1) * (PLANK_H + GAP)
		local y = fromTop(top - PLANK_H * 0.14)
		local h = PLANK_H * 0.72 / BOARD_H
		local rank = text(gui, {
			Name = "Rank" .. k,
			Text = tostring(k) .. ".",
			TextColor3 = MEDALS[k] or CREAM,
			Size = UDim2.fromScale(w * 0.09, h),
			Position = UDim2.fromScale((1 - w) / 2 + w * 0.03, y),
			TextXAlignment = Enum.TextXAlignment.Right,
		})
		local name = text(gui, {
			Name = "Name" .. k,
			Text = "---",
			Size = UDim2.fromScale(w * 0.62, h),
			Position = UDim2.fromScale(rank.Position.X.Scale + w * 0.11, y),
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		local value = text(gui, {
			Name = "Value" .. k,
			Text = "",
			Size = UDim2.fromScale(w * 0.2, h),
			Position = UDim2.fromScale((1 + w) / 2 - w * 0.23, y),
			TextXAlignment = Enum.TextXAlignment.Right,
		})
		board.rows[k] = { name = name, value = value }
	end
end

local function render(board: Board)
	-- merge the stored top list with live scores, best per player
	local best: { [number]: { name: string, value: number } } = {}
	for _, e in board.top do
		best[e.id] = { name = e.name, value = e.value }
	end
	for id, e in board.live do
		local b = best[id]
		if board.mode == "add" then
			-- stored total + whatever this server hasn't written yet (never below this session's own count)
			local base = b and b.value or 0
			best[id] = { name = e.name, value = math.max(base + (board.pending[id] or 0), e.value) }
		elseif board.mode == "set" or not b or e.value > b.value then
			best[id] = { name = e.name, value = e.value }
		end
	end
	local list = {}
	for id, e in best do
		if e.value > 0 then
			table.insert(list, { id = id, name = e.name, value = e.value })
		end
	end
	table.sort(list, function(a, b)
		return a.value > b.value
	end)
	for k, row in board.rows do
		local e = list[k]
		row.name.Text = e and e.name or "---"
		row.value.Text = e and (tostring(e.value) .. board.unit) or ""
	end
end

local function flush(board: Board)
	if not board.store then
		return
	end
	for id, v in board.pending do
		board.pending[id] = nil
		local key = tostring(id)
		local ok, err = pcall(function()
			if board.mode == "add" then
				board.store:IncrementAsync(key, v)
			elseif board.mode == "set" then
				board.store:SetAsync(key, v)
			else
				board.store:UpdateAsync(key, function(old)
					return math.max(old or 0, v)
				end)
			end
		end)
		if not ok then
			warn("[Leaderboards] save failed:", err)
			if board.mode == "add" then
				board.pending[id] = (board.pending[id] or 0) + v -- try again next flush
			end
		end
	end
end

local function fetch(board: Board)
	if not board.store then
		return
	end
	local ok, pages = pcall(function()
		return board.store:GetSortedAsync(false, ROWS)
	end)
	if not ok then
		warn("[Leaderboards] read failed:", pages)
		if string.find(tostring(pages), "Studio access") then
			board.store = nil -- Studio without API access: live scores only, stop retrying
		end
		return
	end
	local top = {}
	for _, e in pages:GetCurrentPage() do
		local id = tonumber(e.key)
		if id then
			table.insert(top, { id = id, name = nameOf(id), value = e.value })
		end
	end
	board.top = top
end

local function record(boardKey: string, player: Player, amount: number)
	local board = boards[boardKey]
	local id = player.UserId
	local e = board.live[id] or { name = player.DisplayName, value = 0 }
	if board.mode == "add" then
		e.value += amount
		board.pending[id] = (board.pending[id] or 0) + amount
	elseif board.mode == "set" then
		e.value = amount
		board.pending[id] = amount
	elseif amount > e.value then
		e.value = amount
		board.pending[id] = amount
	end
	board.live[id] = e
	render(board)
end

function Leaderboards.start()
	local folder = workspace:WaitForChild("GrayBox"):WaitForChild("Leaderboards")
	for partName, keys in PAGES do
		local part = folder:FindFirstChild(partName) :: BasePart?
		if not part then
			continue
		end
		for _, old in part:GetChildren() do
			if old:IsA("SurfaceGui") then
				old:Destroy()
			end
		end
		local oldSign = folder:FindFirstChild(partName .. "Sign")
		if oldSign then
			oldSign:Destroy()
		end
		local mesh = PropMesh.get("Leaderboard")
		if mesh then
			mesh.Name = partName .. "Sign"
			mesh:PivotTo(part.CFrame)
			mesh.Parent = folder
			part.Transparency = 1
		end
		for _, key in keys do
			local board = boards[key]
			buildGui(board, part)
			if board.storeName then
				pcall(function()
					board.store = DataStoreService:GetOrderedDataStore(board.storeName)
				end)
			end
		end
	end

	Events.on(function(player, key, data)
		if key == "TreeGrew" then
			record("Elves", player, data :: number)
		elseif key == "CoinsChanged" then
			record("ElfCoins", player, data :: number)
		elseif key == "TreeFelled" then
			record("Beavers", player, 1)
			record("BeaverTallest", player, data :: number)
		end
	end)

	-- flip each board between its pages; coin counts refresh as they change
	task.spawn(function()
		local page = 1
		while true do
			for _, keys in PAGES do
				for i, key in keys do
					local gui = boards[key].gui
					if gui then
						gui.Enabled = (i == (page - 1) % #keys + 1)
					end
				end
			end
			task.wait(PAGE_TIME)
			page += 1
		end
	end)

	task.spawn(function()
		local sinceFlush = FLUSH
		while true do
			for _, board in boards do
				if sinceFlush >= FLUSH then
					flush(board)
				end
				fetch(board)
				render(board)
			end
			if sinceFlush >= FLUSH then
				sinceFlush = 0
			end
			task.wait(REFRESH / 2)
			sinceFlush += REFRESH / 2
		end
	end)
	game:BindToClose(function()
		for _, board in boards do
			flush(board)
		end
	end)
end

return Leaderboards
