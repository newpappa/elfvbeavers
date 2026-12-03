--!strict
-- Background music. Your own situation comes first, then the round:
--   beaver           -> Beaver1 heading for a tree, Beaver2 felling / dragging one, Beaver3 for a
--                       loop after getting one into the lodge (server "BeaverPhase" attribute)
--   elf with no tree -> Lobby (the intro), from losing it to the lodge or selling it to the King
--                       until you replant; also before your first tree
--   elf with a tree  -> Gameplay loop, Heat for the last HEAT_AT seconds of a round, RoundOver
--                       through the break (ReplicatedStorage "RoundState" / "RoundEndsAt")
-- Tracks crossfade on the Music bus (turn it down with the admin mixer, L).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Sounds = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Sounds"))
local SoundGroups = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SoundGroups"))

local Music = {}

local HEAT_AT = 20 -- seconds left in a round when the music turns urgent
local FADE = 1.2
local VOLUME = {} :: { [string]: number } -- per-track trims (default 0.5)
local BEAVER = { Hunt = "Music_Beaver1", Drag = "Music_Beaver2", Home = "Music_Beaver3" }

local tracks: { [string]: Sound } = {}
local current: string? = nil

local function track(name: string): Sound?
	local s = tracks[name]
	if s then
		return s
	end
	local id = Sounds.id(name)
	if not id then
		return nil
	end
	local n = Instance.new("Sound")
	n.Name = name
	n.SoundId = id
	n.Looped = true
	n.Volume = 0
	SoundGroups.assign(n, "Music")
	n.Parent = SoundService
	tracks[name] = n
	return n
end

local function switch(name: string)
	if current == name then
		return
	end
	local old = current and tracks[current]
	current = name
	if old then
		local s = old
		local tw = TweenService:Create(s, TweenInfo.new(FADE), { Volume = 0 })
		tw:Play()
		tw.Completed:Once(function()
			if current ~= s.Name then
				s:Stop()
			end
		end)
	end
	local new = track(name)
	if new then
		new.TimePosition = 0
		new:Play()
		SoundGroups.log("Music " .. name, new)
		TweenService:Create(new, TweenInfo.new(FADE), { Volume = VOLUME[name] or 0.5 }):Play()
	end
end

-- an elf "has a tree" while it's planted, while carrying it (chopped log, or got back from a
-- thief: "Recovering") and while chasing the beaver that took it; it's gone once it reaches the
-- lodge. A new sapling in your hands doesn't count: the music changes when it's in the ground.
local function hasTree(player: Player): boolean
	local holding = player:GetAttribute("Holding")
	if holding == "Log"
		or (holding == "Tree" and player:GetAttribute("Recovering") == true)
		or player:GetAttribute("Chasing") == true
	then
		return true
	end
	local plots = workspace:FindFirstChild("GrayBox") and workspace.GrayBox:FindFirstChild("Plots")
	for _, plot in plots and plots:GetChildren() or {} do
		if plot:GetAttribute("Owner") == player.Name and plot:GetAttribute("HasTree") == true then
			return true
		end
	end
	return false
end

local function want(): string
	local player = Players.LocalPlayer
	if player:GetAttribute("Role") == "Beaver" then
		return BEAVER[player:GetAttribute("BeaverPhase") or "Hunt"] or BEAVER.Hunt
	end
	if not hasTree(player) then
		return "Music_Lobby"
	end
	local state = ReplicatedStorage:GetAttribute("RoundState")
	if state == "Playing" then
		local endsAt = ReplicatedStorage:GetAttribute("RoundEndsAt") or 0
		local left = endsAt - workspace:GetServerTimeNow()
		return if left <= HEAT_AT then "Music_Heat" else "Music_Gameplay"
	elseif state == "Ended" or state == "Intermission" then
		return "Music_RoundOver"
	end
	return "Music_Lobby"
end

local started = false
function Music.start()
	if started then
		return
	end
	started = true
	SoundGroups.ensure()
	task.spawn(function()
		while true do
			switch(want())
			task.wait(0.25)
		end
	end)
end

return Music
