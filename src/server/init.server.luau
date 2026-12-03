-- Server entry point. The gray box map lives in the place file (Workspace.GrayBox),
-- not in Rojo, so syncing never touches it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))

local Remotes = require(script.Remotes)
local Coins = require(script.Coins)
local Carry = require(script.Carry)
local Plots = require(script.Plots)
local Weapons = require(script.Weapons)
local Shops = require(script.Shops)
local Trains = require(script.Trains)
local Rounds = require(script.Rounds)
local Beavers = require(script.Beavers)
local PlayerBeavers = require(script.PlayerBeavers)
local NpcElf = require(script.NpcElf)
local Tutorial = require(script.Tutorial)
local TreeMesh = require(script.TreeMesh)
local PropMesh = require(script.PropMesh)
local Scenery = require(script.Scenery)
local Leaderboards = require(script.Leaderboards)
local PlotSigns = require(script.PlotSigns)
local Analytics = require(script.Analytics)
local KingBeaver = require(script.KingBeaver)
local Crowd = require(script.Crowd)
local Snow = require(script.Snow)
local AssetLoad = require(script.AssetLoad)
local Events = require(script.Events)
local Admin = require(script.Admin)

Analytics.start() -- first, so every join is counted
-- coins first too: the client waits for leaderstats, and the asset loads below take a few seconds
Players.PlayerAdded:Connect(Coins.setup)
for _, player in Players:GetPlayers() do
	Coins.setup(player)
end
-- before any tree or prop is made, so they get the Blender meshes from the start
AssetLoad.together({ TreeMesh.load, PropMesh.load, Snow.load })
Scenery.start()
Plots.start()
PlotSigns.start()
Leaderboards.start()
Shops.start()
Crowd.start() -- snow drifts; the Weapons cart opens once a ring on its side does
Trains.start()
Beavers.start()
PlayerBeavers.start()
KingBeaver.start()
Weapons.on("hit", Beavers.hit)
Weapons.on("hit", PlayerBeavers.hit)
Weapons.on("freeze", Beavers.freeze)
Weapons.on("freeze", PlayerBeavers.freeze)
Weapons.on("targets", Beavers.wandTargets)
Weapons.on("targets", PlayerBeavers.wandTargets)
Weapons.on("blast", Beavers.blast)
Weapons.on("blast", PlayerBeavers.blast)
Weapons.on("coal", Trains.feed)
Weapons.on("chop", Plots.chop)

-- Round end is the check point: standing trees get paid (height + decorations) and
-- grow. Beaver waves run per tree on their own clocks (see Beavers).
Rounds.onEnd(function()
	Plots.endRound()
end)
Rounds.start()
NpcElf.start()
Tutorial.start()
Admin.start() -- chat commands: /ftureset, /ftuskip, /coins, /skip

Remotes.EatenChoice.OnServerEvent:Connect(function(player, choice)
	if not player:GetAttribute("AwaitingChoice") then
		return
	end
	if choice == "beaver" then
		Events.fire(player, "LossChoice", "Beaver")
		Plots.release(player) -- beavers don't hold a plot
		PlayerBeavers.transform(player)
	else
		Events.fire(player, "LossChoice", "Elf")
		Plots.chooseNewTree(player)
	end
end)

Remotes.DecorateAll.OnServerEvent:Connect(function(player)
	local n = Plots.decorateAll(player)
	if n > 0 then
		Remotes.Toast:FireClient(player, `Hung {n} decoration{n == 1 and "" or "s"}!`)
	elseif (player:GetAttribute("InvTotal") or 0) > 0 then
		Remotes.Toast:FireClient(player, "Plant your tree first, then hang them all")
	end
end)

Remotes.TakeDecoration.OnServerEvent:Connect(function(player, id)
	if typeof(id) == "string" and Plots.takeDecoration(player, id) then
		Remotes.Toast:FireClient(player, "Take it to your tree and press E to hang it")
	end
end)

Remotes.BecomeElf.OnServerEvent:Connect(function(player)
	PlayerBeavers.becomeElf(player)
end)

local function onCharacter(player: Player, character: Model)
	if character:GetAttribute("IsBeaver") then
		return
	end
	if player:GetAttribute("Role") == "Beaver" then
		-- Roblox respawned a beaver as their normal avatar; put them back.
		task.defer(PlayerBeavers.respawn, player)
		return
	end
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.WalkSpeed = Config.ElfWalkSpeed -- elves always run
	humanoid.RequiresNeck = false -- so ragdolling doesn't kill
	humanoid.BreakJointsOnDeath = false
	Carry.setupCharacter(player, character)
	PlayerBeavers.restoreTools(player)
	Weapons.giveStarter(player) -- the Stick: never breaks
	character:WaitForChild("HumanoidRootPart")
	task.wait(0.1) -- let the rig finish loading
	-- elves spawn by the burrow, facing their own plot (or the one held for them)
	local spawnAt = Plots.spawnCFrame(player)
	if spawnAt and character.Parent then
		character:PivotTo(spawnAt)
	end
	Plots.giveTree(player)
end

local function onPlayer(player: Player)
	player:SetAttribute("Role", "Elf")
	Tutorial.startFor(player)
	player.CharacterAdded:Connect(function(character)
		onCharacter(player, character)
	end)
	player.CharacterRemoving:Connect(function()
		Plots.onCharacterRemoving(player)
	end)
	if player.Character then
		task.spawn(onCharacter, player, player.Character)
	end
end

Players.PlayerAdded:Connect(onPlayer)
for _, player in Players:GetPlayers() do
	onPlayer(player)
end
