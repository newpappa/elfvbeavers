--!strict
-- The game's audio mix buses: Master, with Music / SFX / UI / Ambient under it, so a sound's
-- loudness is its own Volume x its bus x Master. Ported from landofgiants2.
--
-- The groups are CLIENT-owned (each player has their own mix). A sound picks its bus with
-- SoundGroups.assign(sound, "SFX"); a sound made on the server sets a "SoundBus" attribute
-- instead, and SoundGroups.startRouter() (client) puts it on that bus when it replicates.
-- Tune the mix live with the admin audio mixer (L), then bake the numbers into Defaults.
local SoundService = game:GetService("SoundService")
local RunService = game:GetService("RunService")

local SoundGroups = {}

SoundGroups.Order = { "Master", "Music", "SFX", "UI", "Ambient" }

-- baseline mix, 0..1 (sub-buses are relative to Master)
SoundGroups.Defaults = {
	Master = 1.0,
	Music = 0.5,
	SFX = 0.85,
	UI = 0.8,
	Ambient = 0.6,
} :: { [string]: number }

-- the mixer's "log plays" switch: print every sound as it starts
SoundGroups.logPlays = false

-- Create Master and its sub-buses at the default volumes (idempotent). Client only.
function SoundGroups.ensure(): SoundGroup?
	if not RunService:IsClient() then
		return nil
	end
	local master = SoundService:FindFirstChild("Master") :: SoundGroup?
	if not master then
		local g = Instance.new("SoundGroup")
		g.Name = "Master"
		g.Volume = SoundGroups.Defaults.Master
		g.Parent = SoundService
		master = g
	end
	for _, name in SoundGroups.Order do
		if name ~= "Master" and not (master :: SoundGroup):FindFirstChild(name) then
			local g = Instance.new("SoundGroup")
			g.Name = name
			g.Volume = SoundGroups.Defaults[name] or 1
			g.Parent = master
		end
	end
	return master
end

-- a bus by name (recursive: the sub-buses live under Master)
function SoundGroups.get(name: string): SoundGroup?
	SoundGroups.ensure()
	return SoundService:FindFirstChild(name, true) :: SoundGroup?
end

function SoundGroups.assign(sound: Sound, bus: string)
	local g = SoundGroups.get(bus)
	if g then
		sound.SoundGroup = g
	end
end

-- one Output line per sound as it plays, while the mixer's log switch is on
function SoundGroups.log(label: string, sound: Sound)
	if SoundGroups.logPlays then
		print(`[Audio] {label} — {sound.SoundId} — bus:{sound.SoundGroup and sound.SoundGroup.Name or "none"} — vol {sound.Volume}`)
	end
end

-- Client: route server-made sounds (with a "SoundBus" attribute) onto their bus.
function SoundGroups.startRouter()
	SoundGroups.ensure()
	local function route(inst: Instance)
		if inst:IsA("Sound") then
			local bus = inst:GetAttribute("SoundBus")
			if type(bus) == "string" then
				SoundGroups.assign(inst, bus)
			end
			inst.Played:Connect(function()
				SoundGroups.log(inst:GetFullName(), inst)
			end)
		end
	end
	for _, d in workspace:GetDescendants() do
		route(d)
	end
	workspace.DescendantAdded:Connect(route)
end

return SoundGroups
