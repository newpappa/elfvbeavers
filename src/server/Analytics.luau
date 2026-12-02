-- Funnel analytics through Roblox AnalyticsService (Creator Dashboard > Analytics > Funnels).
--
-- Two funnels with the same core loop, so first-time players can be compared with everyone:
--   * Onboarding (LogOnboardingFunnelStepEvent): a player's first session. Roblox keeps only
--     the first time each player reaches each step.
--   * "CoreLoop" (LogFunnelStepEvent): every session, keyed by a per-session id.
-- V1 analytics (core loop #11). Roblox already tracks session length and retention, so
-- this logs only the custom funnels and economy events.
-- Onboarding steps, in order (a step is logged once per session; later steps can be reached
-- without earlier ones, e.g. a player who goes beaver straight away):
--   1 Joined  2 Loaded  3 Plant  4 Decorate  5 Arm (bought a weapon)  6 Defend (bonked a beaver)
--   7 Tree survived a round  8 Tree survived 3 rounds
-- Custom events:
--   Tree theft:    TreeStolen, ThiefCaught (tree recovered), TreeLost (reached the lodge)
--   After a loss:  LossChoice_Elf, LossChoice_Beaver, LossChoice_Left (left while choosing)
--   Cashing in:    CashIn (value = tree height)
--   Beaver side:   BecameBeaver, TreeFelled, TreeDelivered, LaunchedBaby
-- Plus economy events for every coin spent in the shop.
--
-- Gameplay modules don't call this directly: they Events.fire() and this listens. The client
-- reports "Loaded" through the AnalyticsLoaded remote (sent once by the loading screen).
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local AnalyticsService = game:GetService("AnalyticsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Events = require(script.Parent.Events)
local Remotes = require(script.Parent.Remotes)

local Analytics = {}

local STEPS = {
	"Joined", "Loaded", "Plant", "Decorate", "Arm", "Defend", "Tree Survived Round", "Tree Survived 3 Rounds",
}
local STEP_OF = {} :: { [string]: number }
for i, name in STEPS do
	STEP_OF[name] = i
end

type Session = { id: string, logged: { [number]: boolean }, survived: number }
local sessions: { [Player]: Session } = {}

local function safe(fn: () -> ())
	local ok, err = pcall(fn)
	if not ok then
		warn("[Analytics]", err)
	end
end

local function step(player: Player, name: string)
	local s = sessions[player]
	local n = STEP_OF[name]
	if not s or not n or s.logged[n] then
		return
	end
	s.logged[n] = true
	safe(function()
		AnalyticsService:LogOnboardingFunnelStepEvent(player, n, name)
	end)
	safe(function()
		AnalyticsService:LogFunnelStepEvent(player, "CoreLoop", s.id, n, name)
	end)
end

local function spend(player: Player, list: { any }, id: string, itemType: Enum.AnalyticsEconomyTransactionType)
	local def
	for _, d in list do
		if d.id == id then
			def = d
		end
	end
	if not def then
		return
	end
	local stats = player:FindFirstChild("leaderstats")
	local coins = stats and stats:FindFirstChildWhichIsA("IntValue")
	safe(function()
		AnalyticsService:LogEconomyEvent(player, Enum.AnalyticsEconomyFlowType.Sink, "Coins", def.price,
			coins and coins.Value or 0, itemType.Name, id)
	end)
end

function Analytics.start()
	local function join(player: Player)
		sessions[player] = { id = HttpService:GenerateGUID(false), logged = {}, survived = 0 }
		step(player, "Joined")
	end
	for _, p in Players:GetPlayers() do
		join(p)
	end
	Players.PlayerAdded:Connect(join)
	Players.PlayerRemoving:Connect(function(player)
		if player:GetAttribute("AwaitingChoice") then
			safe(function()
				AnalyticsService:LogCustomEvent(player, "LossChoice_Left")
			end)
		end
		sessions[player] = nil
	end)

	local function custom(player: Player, name: string, value: number?)
		safe(function()
			if value then
				AnalyticsService:LogCustomEvent(player, name, value)
			else
				AnalyticsService:LogCustomEvent(player, name)
			end
		end)
	end

	Remotes.AnalyticsLoaded.OnServerEvent:Connect(function(player, seconds)
		step(player, "Loaded")
		if typeof(seconds) == "number" then
			safe(function()
				AnalyticsService:LogCustomEvent(player, "LoadingScreenSeconds", math.clamp(seconds, 0, 600))
			end)
		end
	end)

	Events.on(function(player, key, data)
		if key == "Planted" then
			step(player, "Plant")
		elseif key == "GotDecoration" then
			spend(player, Config.Decorations, data, Enum.AnalyticsEconomyTransactionType.Shop)
		elseif key == "Decorated" then
			step(player, "Decorate")
		elseif key == "GotClub" then
			step(player, "Arm")
			spend(player, Config.Clubs, data, Enum.AnalyticsEconomyTransactionType.Shop)
		elseif key == "BonkedBeaver" then
			step(player, "Defend")
		elseif key == "RoundSurvived" then
			local s = sessions[player]
			if s then
				s.survived += 1
				step(player, "Tree Survived Round")
				if s.survived >= 3 then
					step(player, "Tree Survived 3 Rounds")
				end
			end
		elseif key == "TreeStolen" then
			custom(player, "TreeStolen", data)
		elseif key == "TreeRecovered" then
			custom(player, "ThiefCaught")
		elseif key == "TreeLost" then
			custom(player, "TreeLost")
		elseif key == "LossChoice" then
			custom(player, "LossChoice_" .. tostring(data))
		elseif key == "CashIn" then
			custom(player, "CashIn", data)
		elseif key == "BecameBeaver" then
			custom(player, "BecameBeaver")
		elseif key == "TreeFelled" then
			custom(player, "TreeFelled", data)
		elseif key == "TreeDelivered" then
			custom(player, "TreeDelivered")
		elseif key == "LaunchedBaby" then
			custom(player, "LaunchedBaby")
		end
	end)
end

return Analytics
