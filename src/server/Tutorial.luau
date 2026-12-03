-- First-time tutorial: five steps, each with chevrons on the ground pointing
-- where to go. Plant Tree -> Get Decoration -> Decorate Tree -> Equip Club ->
-- Protect Tree. (Equip Club: every elf already has the free Stick, so taking it out counts,
-- as does buying a better club. It used to need a purchase, which stranded players who had
-- spent everything on decorations, with a tree regular beavers leave alone.) On the last step one beaver comes for the new player's tree and,
-- once they're close enough to watch, starts chewing like any other beaver. Beat it
-- and the tutorial ends with a cheer; if it fells the tree and it ends in the chase.
--
-- State lives in player attributes the client reads:
--   TutorialStep (0 = off, 1..5), TutorialText, TutorialTarget (Vector3)
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local DataStoreService = game:GetService("DataStoreService")
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Shared"):WaitForChild("Config"))
local Plots = require(script.Parent.Plots)
local Shops = require(script.Parent.Shops)
local Beavers = require(script.Parent.Beavers)
local Events = require(script.Parent.Events)
local Remotes = require(script.Parent.Remotes)

local Tutorial = {}

local STEPS = {
	{ key = "Planted", text = "Plant Tree" },
	{ key = "GotDecoration", text = "Get Decoration" },
	{ key = "Decorated", text = "Decorate Tree" },
	{ key = "GotClub", text = "Equip Club (press 1)" },
	{ key = "TreeStolen", text = "Protect Tree" }, -- ends when the beaver gets it: then the chase
}

local scriptedBeaver: { [Player]: Model } = {}

local store
pcall(function()
	store = DataStoreService:GetDataStore("TutorialDone_v1")
end)

local function myPlot(player: Player): Model?
	for _, plot in Plots.all() do
		if plot:GetAttribute("Owner") == player.Name then
			return plot
		end
	end
	return nil
end

local function nearestOpenPlot(player: Player): Model?
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local best, bestDist = nil, math.huge
	for _, plot in Plots.all() do
		if plot:GetAttribute("Owner") == "" then
			local d = root and (Plots.center(plot) - Vector3.new(root.Position.X, 0, root.Position.Z)).Magnitude or 0
			if d < bestDist then
				best, bestDist = plot, d
			end
		end
	end
	return best
end

local function target(player: Player, step: number): Vector3?
	if step == 1 then
		local plot = Plots.reservedFor(player) or nearestOpenPlot(player)
		return plot and Plots.center(plot)
	elseif step == 2 then
		-- the cart nearest your tree, both times (each cart sells everything)
		local plot = myPlot(player) or Plots.reservedFor(player)
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local from = if plot then Plots.center(plot) elseif root then root.Position else Vector3.zero
		return Shops.frontOf(Shops.nearestCart(from))
	elseif step == 3 or step == 4 then
		local plot = myPlot(player)
		return plot and Plots.center(plot)
	elseif step == 5 then
		local beaver = scriptedBeaver[player]
		if beaver and beaver.Parent then
			return beaver:GetPivot().Position
		end
		local plot = myPlot(player)
		return plot and Plots.center(plot)
	end
	return nil
end

local function finish(player: Player)
	player:SetAttribute("TutorialStep", 0)
	player:SetAttribute("TutorialText", nil)
	player:SetAttribute("TutorialTarget", nil)
	scriptedBeaver[player] = nil
	for _, plot in Plots.all() do
		if plot:GetAttribute("Owner") == player.Name then
			plot:SetAttribute("Tutorial", nil)
		end
	end
	if store then
		task.spawn(pcall, function()
			store:SetAsync(tostring(player.UserId), true)
		end)
	end
end

local function setStep(player: Player, step: number)
	if step > #STEPS then
		finish(player)
		return
	end
	player:SetAttribute("TutorialStep", step)
	player:SetAttribute("TutorialText", `{step}/{#STEPS}  {STEPS[step].text}`)
	if step == 5 then
		local plot = myPlot(player)
		if plot then
			scriptedBeaver[player] = Beavers.sendTo(plot, player)
		else
			-- no tree to protect any more (picked it up?): skip to the end
			finish(player)
		end
	end
end

-- A club (any Tool with ClubId: the Stick counts) in the character's hands.
local function holdingClub(player: Player): boolean
	local character = player.Character
	local tool = character and character:FindFirstChildOfClass("Tool")
	return tool ~= nil and tool:GetAttribute("ClubId") ~= nil
end

local function needsTutorial(player: Player): boolean
	if RunService:IsStudio() and Config.TutorialInStudio then
		return true
	end
	if not store then
		return true
	end
	local ok, done = pcall(function()
		return store:GetAsync(tostring(player.UserId))
	end)
	if not ok then
		-- can't tell. Live: show it (better a repeat than a lost new player). Studio without
		-- API access: skip it, so testers aren't dragged through it every playtest (/ftureset)
		return not RunService:IsStudio()
	end
	return not done
end

function Tutorial.startFor(player: Player)
	task.spawn(function()
		if needsTutorial(player) and player.Parent then
			setStep(player, 1)
		end
	end)
end

-- Admin (/ftureset): forget that this player finished, and start them again from step 1.
-- The caller clears their plot, coins and character first (src/server/Admin.luau).
function Tutorial.reset(player: Player)
	if store then
		pcall(function()
			store:RemoveAsync(tostring(player.UserId))
		end)
	end
	scriptedBeaver[player] = nil
	setStep(player, 1)
end

-- Admin (/ftuskip): mark it done now.
function Tutorial.skip(player: Player)
	finish(player)
end

function Tutorial.start()
	Events.on(function(player, key)
		local step = player:GetAttribute("TutorialStep") or 0
		if step > 0 and STEPS[step].key == key then
			setStep(player, step + 1)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		scriptedBeaver[player] = nil
	end)

	-- keep the chevrons pointing at the right place (plots fill up, beavers move)
	local acc = 0
	RunService.Heartbeat:Connect(function(dt)
		acc += dt
		if acc < 0.15 then
			return
		end
		acc = 0
		for _, player in Players:GetPlayers() do
			local step = player:GetAttribute("TutorialStep") or 0
			if step == 5 and not player:GetAttribute("Chasing") then
				-- the lesson beaver is gone (chopped tree, shattered...) or the tree is: don't strand them
				local beaver = scriptedBeaver[player]
				if not myPlot(player) or (beaver ~= nil and beaver.Parent == nil) then
					if myPlot(player) then
						Remotes.Banner:FireClient(player, "You saved your tree!", "Beavers keep coming: keep your club handy")
					end
					finish(player)
					continue
				end
			end
			if step == 4 and holdingClub(player) then
				setStep(player, 5)
				continue
			end
			if step > 0 then
				player:SetAttribute("TutorialTarget", target(player, step))
			end
		end
	end)
end

return Tutorial
