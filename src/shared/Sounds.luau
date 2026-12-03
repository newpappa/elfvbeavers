--!strict
-- Game sounds by name, and two ways to play them:
--   Sounds.at(name, where, opts)  -- server or client: a 3D sound at a spot / on a part, heard by
--                                    everyone near it (server) or just you (client); SFX bus
--   Sounds.play(name, bus, opts)  -- client: a flat 2D sound, just for you
-- Most of these are borrowed from Puff Puff. They were already uploaded to the same Roblox
-- account (its AssetLibrary/sfx.luau + music.luau), so their ids are copied in here; the ones
-- Puff Puff never uploaded live in art/audio/export -> asphalt input "audio".
local SoundService = game:GetService("SoundService")
local RunService = game:GetService("RunService")

local SoundGroups = require(script.Parent:WaitForChild("SoundGroups"))
local uploaded = require(script.Parent:WaitForChild("AssetLibrary"):WaitForChild("audio")) :: { [string]: string }

local Sounds = {}

Sounds.ids = {
	-- Puff Puff sfx (already on this account)
	Booster = "rbxassetid://116560988850626",
	ButtonPress = "rbxassetid://77754725647335",
	CountdownHigh = "rbxassetid://118680904293376",
	CountdownLow = "rbxassetid://135933571592228",
	EatenByShark = "rbxassetid://124838545224241",
	EatenByShark_NotDeadYet = "rbxassetid://112885479327292",
	GetALife = "rbxassetid://77229223856259",
	GrabbedFood = "rbxassetid://115675413781870",
	KilledAShark = "rbxassetid://84328436626924",
	LowEnergyWarning_Loop = "rbxassetid://107543447775911",
	SuperSeaUrchin_Loop = "rbxassetid://78104148073479",
	SuperSeaUrchin_Start = "rbxassetid://77806908532955",
	-- Puff Puff music (already on this account)
	Music_Heat = "rbxassetid://120386876203635",
	Music_RoundOver = "rbxassetid://74750316646796",
	Music_Lobby = "rbxassetid://86890412112947",
	-- uploaded from this repo (art/audio/export)
	Music_Gameplay = uploaded["Music_Gameplay.wav"],
	Music_Beaver1 = uploaded["Music_Beaver1.wav"], -- Puff Puff's Oil Spill soundtrack, phases 1-3
	Music_Beaver2 = uploaded["Music_Beaver2.wav"],
	Music_Beaver3 = uploaded["Music_Beaver3.wav"],
	Explosion1 = uploaded["Sfx_Explosion1.mp3"],
	Explosion2 = uploaded["Sfx_Explosion2.mp3"],
	Explosion3 = uploaded["Sfx_Explosion3.mp3"],
	Explosion4 = uploaded["Sfx_Explosion4.mp3"],
} :: { [string]: string? }

-- per-sound base volume (the mix buses scale on top of this; tune with the admin mixer, L)
Sounds.volume = {
	Booster = 0.6,
	EatenByShark = 0.8,
	KilledAShark = 0.55,
	SuperSeaUrchin_Start = 0.6,
	SuperSeaUrchin_Loop = 0.45,
	LowEnergyWarning_Loop = 0.35,
	Explosion = 0.9,
} :: { [string]: number }

-- a name with variants ("Explosion" -> Explosion1..4) picks one at random
local function resolve(name: string): (string?, string)
	local id = Sounds.ids[name]
	if id then
		return id, name
	end
	local n = 0
	while Sounds.ids[name .. (n + 1)] do
		n += 1
	end
	if n > 0 then
		local pick = name .. math.random(1, n)
		return Sounds.ids[pick], pick
	end
	return nil, name
end

function Sounds.id(name: string): string?
	return (resolve(name))
end

export type Opts = {
	volume: number?,
	speed: number?,
	loop: boolean?, -- keeps playing until you :Destroy() the returned Sound
	range: number?, -- 3D only: heard out to this many studs (default 120)
}

local function make(name: string, o: Opts): Sound?
	local id, pick = resolve(name)
	if not id then
		warn("[Sounds] no id for " .. name)
		return nil
	end
	local s = Instance.new("Sound")
	s.Name = pick
	s.SoundId = id
	s.Volume = o.volume or Sounds.volume[name] or Sounds.volume[pick] or 0.6
	s.PlaybackSpeed = o.speed or 1
	s.Looped = o.loop == true
	return s
end

local function cleanup(s: Sound, holder: Instance?)
	if s.Looped then
		return
	end
	local function gone()
		(holder or s):Destroy()
	end
	s.Ended:Once(gone)
	task.delay(12, function() -- in case it never loaded (Ended never fires)
		if s.Parent then
			gone()
		end
	end)
end

-- 3D: on a part / attachment (follows it), or at a fixed spot. Server sounds reach the client's
-- mix through the "SoundBus" attribute (SoundGroups.startRouter).
function Sounds.at(name: string, where: Vector3 | Instance, opts: Opts?): Sound?
	local o = opts or {}
	local s = make(name, o)
	if not s then
		return nil
	end
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 12
	s.RollOffMaxDistance = o.range or 120
	s:SetAttribute("SoundBus", "SFX")
	if RunService:IsClient() then
		SoundGroups.assign(s, "SFX")
	end
	local holder: Instance? = nil
	if typeof(where) == "Vector3" then
		local a = Instance.new("Attachment")
		a.Name = "Sound_" .. name
		a.WorldPosition = where
		a.Parent = workspace.Terrain
		holder = a
		s.Parent = a
	else
		s.Parent = where
	end
	s:Play()
	cleanup(s, holder)
	return s
end

-- 2D, client only
function Sounds.play(name: string, bus: string?, opts: Opts?): Sound?
	local s = make(name, opts or {})
	if not s then
		return nil
	end
	SoundGroups.assign(s, bus or "SFX")
	s.Parent = SoundService
	s:Play()
	SoundGroups.log(name, s)
	cleanup(s, nil)
	return s
end

return Sounds
