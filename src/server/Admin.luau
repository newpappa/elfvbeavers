-- Admin chat commands for testing. Admins: the game's owner (or the owning group's owner),
-- Config.AdminUserIds, and everyone in a Studio playtest. Type them in chat:
--   /ftureset        start over as a brand-new player: plot, tree, decorations, bag, coins
--                    (back to Config.StartingCoins), bought tools, and the tutorial (also
--                    forgets "tutorial done" in the DataStore)
--   /ftuskip         mark the tutorial done
--   /coins <n>       add n coins (negative takes them away)
--   /skip            end the current round or break now
--   /admin           list the commands
-- Admins also get keys (client side, gated by the player's "Admin" attribute set below):
--   L                the audio mixer: a volume slider and loudness meter per sound bus
-- Every command also takes a player name at the end to act on someone else
-- ("/ftureset newpappax"); without one it acts on you.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local ServerStorage = game:GetService("ServerStorage")
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local Remotes = require(script.Parent.Remotes)
local Coins = require(script.Parent.Coins)
local Plots = require(script.Parent.Plots)
local Rounds = require(script.Parent.Rounds)
local Tutorial = require(script.Parent.Tutorial)
local PlayerBeavers = require(script.Parent.PlayerBeavers)

local Admin = {}

local HELP = "/ftureset · /ftuskip · /coins <n> · /skip  (add a player name to target someone else) · L: audio mixer"

function Admin.isAdmin(player: Player): boolean
	if RunService:IsStudio() then
		return true
	end
	if table.find(Config.AdminUserIds, player.UserId) then
		return true
	end
	if game.CreatorType == Enum.CreatorType.User then
		return player.UserId == game.CreatorId
	end
	local ok, rank = pcall(function()
		return player:GetRankInGroup(game.CreatorId)
	end)
	return ok and rank == 255
end

local function findPlayer(name: string?): Player?
	if not name or name == "" then
		return nil
	end
	local lower = string.lower(name)
	for _, p in Players:GetPlayers() do
		if string.lower(p.Name) == lower or string.lower(p.DisplayName) == lower then
			return p
		end
	end
	for _, p in Players:GetPlayers() do
		if string.sub(string.lower(p.Name), 1, #lower) == lower then
			return p
		end
	end
	return nil
end

-- Brand-new player again, without rejoining.
local function freshStart(target: Player)
	if target:GetAttribute("Role") == "Beaver" then
		PlayerBeavers.becomeElf(target)
	end
	for _, attr in { "AwaitingChoice", "Chasing", "Chopping" } do
		target:SetAttribute(attr, nil)
	end
	Plots.forget(target)
	Plots.refreshSlots()
	Coins.set(target, Config.StartingCoins)
	local backpack = target:FindFirstChildOfClass("Backpack")
	if backpack then
		backpack:ClearAllChildren() -- bought clubs, wands, bombs (the Stick comes back on spawn)
	end
	Tutorial.reset(target)
	target:LoadCharacter() -- spawns by the burrow holding a new tree
end

-- Runs one command line; returns the reply shown to the admin.
function Admin.run(player: Player, text: string): string
	if not Admin.isAdmin(player) then
		return "Not an admin"
	end
	local words = string.split(text, " ")
	local cmd = string.lower(words[1] or "")
	local arg = words[2]
	if cmd == "/admin" then
		return HELP
	elseif cmd == "/ftureset" or cmd == "/ftuskip" or cmd == "/skip" then
		local target = findPlayer(arg) or player
		if arg and not findPlayer(arg) then
			return `No player "{arg}"`
		end
		if cmd == "/ftureset" then
			freshStart(target)
			return `{target.Name}: fresh start, tutorial from step 1`
		elseif cmd == "/ftuskip" then
			Tutorial.skip(target)
			return `{target.Name}: tutorial marked done`
		else
			Rounds.skip()
			return "Skipped to the next phase"
		end
	elseif cmd == "/coins" then
		local n = tonumber(arg)
		if not n then
			return "Usage: /coins <n> [player]"
		end
		local target = findPlayer(words[3]) or player
		Coins.add(target, math.floor(n))
		return `{target.Name}: {n >= 0 and "+" or ""}{math.floor(n)} coins ({Coins.get(target)})`
	end
	return `Unknown command. {HELP}`
end

local COMMANDS = { "/admin", "/ftureset", "/ftuskip", "/coins", "/skip" }

function Admin.start()
	-- tell each client whether it's an admin (the audio mixer key checks this)
	local function flag(player: Player)
		player:SetAttribute("Admin", Admin.isAdmin(player))
	end
	Players.PlayerAdded:Connect(flag)
	for _, p in Players:GetPlayers() do
		flag(p)
	end

	local folder = Instance.new("Folder")
	folder.Name = "AdminCommands"
	folder.Parent = TextChatService
	for _, alias in COMMANDS do
		local c = Instance.new("TextChatCommand")
		c.Name = "Admin" .. string.sub(alias, 2)
		c.PrimaryAlias = alias
		c.Parent = folder
		c.Triggered:Connect(function(source: TextSource, message: string)
			local player = Players:GetPlayerByUserId(source.UserId)
			if player then
				Remotes.Toast:FireClient(player, Admin.run(player, message))
			end
		end)
	end
	-- Studio only: a hook for running commands from the command bar / test harness
	if RunService:IsStudio() then
		local f = Instance.new("BindableFunction")
		f.Name = "AdminRun"
		f.OnInvoke = function(player: Player, text: string)
			return Admin.run(player, text)
		end
		f.Parent = ServerStorage
	end
end

return Admin
