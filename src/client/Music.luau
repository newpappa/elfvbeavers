--!strict
-- Background music that follows the round (ReplicatedStorage "RoundState" / "RoundEndsAt"):
--   no round yet  -> Lobby
--   Playing       -> Gameplay loop, then Heat for the last HEAT_AT seconds
--   Ended / Intermission -> RoundOver loop through the break
-- Tracks crossfade on the Music bus (turn it down with the admin mixer, L).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Sounds = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Sounds"))
local SoundGroups = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("SoundGroups"))

local Music = {}

local HEAT_AT = 20 -- seconds left in a round when the music turns urgent
local FADE = 1.2
local VOLUME = { Music_Lobby = 0.5, Music_Gameplay = 0.5, Music_Heat = 0.5, Music_RoundOver = 0.5 } :: { [string]: number }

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

local function want(): string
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
