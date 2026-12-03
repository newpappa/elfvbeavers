-- Rounds (Config.RoundLength, 55 s) with a short break in between. State lives in ReplicatedStorage
-- attributes so the client can show the timer.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"))
local Remotes = require(script.Parent.Remotes)

local Rounds = {}

local skip = false

-- Admin: end the current phase (round or intermission) now.
function Rounds.skip()
	skip = true
end

-- task.wait that an admin skip cuts short
local function wait(seconds: number)
	skip = false
	local untilT = os.clock() + seconds
	while os.clock() < untilT and not skip do
		task.wait(0.1)
	end
	skip = false
end

local startCallbacks = {}
local endCallbacks = {}

function Rounds.onStart(cb: () -> ())
	table.insert(startCallbacks, cb)
end

function Rounds.onEnd(cb: () -> ())
	table.insert(endCallbacks, cb)
end

function Rounds.isPlaying(): boolean
	return ReplicatedStorage:GetAttribute("RoundState") == "Playing"
end

local function setState(state: string, length: number)
	ReplicatedStorage:SetAttribute("RoundState", state)
	ReplicatedStorage:SetAttribute("RoundEndsAt", workspace:GetServerTimeNow() + length)
end

function Rounds.start()
	task.spawn(function()
		local round = 0
		while true do
			setState("Intermission", Config.IntermissionLength)
			wait(Config.IntermissionLength)

			round += 1
			ReplicatedStorage:SetAttribute("RoundNumber", round)
			setState("Playing", Config.RoundLength)
			-- (the beaver wave announces itself)
			for _, cb in startCallbacks do
				task.spawn(cb)
			end
			wait(Config.RoundLength)

			setState("Ended", 0)
			for _, cb in endCallbacks do
				local ok, err = pcall(cb)
				if not ok then
					warn("round end:", err)
				end
			end
		end
	end)
end

return Rounds
