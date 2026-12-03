-- Coins, kept across servers in a DataStore (Coins_v1, keyed by user id). A new player
-- starts with Config.StartingCoins. Saved on leave, every AUTOSAVE seconds, and at shutdown.
-- If loading fails (DataStores down, or Studio without API access) we never save for that
-- player, so an outage can't overwrite a real balance with the starting amount.
local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local Events = require(script.Parent.Events)

local Coins = {}

local AUTOSAVE = 60

local store: DataStore? = nil
pcall(function()
	store = DataStoreService:GetDataStore("Coins_v1")
end)

local loaded: { [Player]: boolean } = {} -- true once the saved balance is in (safe to save)
local lastSaved: { [Player]: number } = {}

local function value(player: Player): IntValue?
	local stats = player:FindFirstChild("leaderstats")
	return stats and stats:FindFirstChild("Coins") :: IntValue?
end

local function save(player: Player)
	local v = value(player)
	if not store or not loaded[player] or not v or lastSaved[player] == v.Value then
		return
	end
	local amount = v.Value
	local ok, err = pcall(function()
		(store :: DataStore):SetAsync(tostring(player.UserId), amount)
	end)
	if ok then
		lastSaved[player] = amount
	else
		warn("[Coins] save failed:", err)
	end
end

function Coins.setup(player: Player)
	local stats = Instance.new("Folder")
	stats.Name = "leaderstats"
	local coins = Instance.new("IntValue")
	coins.Name = "Coins"
	coins.Value = Config.StartingCoins
	coins.Parent = stats
	stats.Parent = player
	coins.Changed:Connect(function(n)
		Events.fire(player, "CoinsChanged", n) -- leaderboard (coins held)
	end)

	task.spawn(function()
		if not store then
			return
		end
		local ok, saved = pcall(function()
			return (store :: DataStore):GetAsync(tostring(player.UserId))
		end)
		if not player.Parent then
			return
		end
		if not ok then
			warn("[Coins] load failed, not saving this session:", saved)
			return
		end
		-- coins earned or spent while loading carry over on top of the saved balance
		local delta = coins.Value - Config.StartingCoins
		if typeof(saved) == "number" then
			coins.Value = math.max(0, saved + delta)
			lastSaved[player] = saved
		end
		loaded[player] = true
	end)
end

function Coins.get(player: Player): number
	local v = value(player)
	return v and v.Value or 0
end

function Coins.add(player: Player, amount: number)
	local v = value(player)
	if v then
		v.Value += amount
	end
end

function Coins.set(player: Player, amount: number)
	local v = value(player)
	if v then
		v.Value = math.max(0, math.floor(amount))
	end
end

-- Returns true and charges the player if they can afford it.
function Coins.spend(player: Player, amount: number): boolean
	local v = value(player)
	if v and v.Value >= amount then
		v.Value -= amount
		return true
	end
	return false
end

Players.PlayerRemoving:Connect(function(player)
	save(player)
	loaded[player] = nil
	lastSaved[player] = nil
end)

task.spawn(function()
	while true do
		task.wait(AUTOSAVE)
		for _, player in Players:GetPlayers() do
			task.spawn(save, player)
		end
	end
end)

game:BindToClose(function()
	local pending = 0
	for _, player in Players:GetPlayers() do
		pending += 1
		task.spawn(function()
			save(player)
			pending -= 1
		end)
	end
	local t0 = os.clock()
	while pending > 0 and os.clock() - t0 < 20 do
		task.wait(0.1)
	end
end)

return Coins
