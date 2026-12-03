-- Every tunable number lives here (see the gray box test plan). Synced by Rojo.
local Anim = require(script.Parent:WaitForChild("BeaverAnim"))

-- The beaver family (picked 2026-12-01): Dad lumbers (FastWalk), Mom trots, Baby runs.
-- Each gait clip covers Travel model units of ground per loop (art/beaver/build_beaver.py).
-- Bigger beavers step slower but cover more ground (dynamic similarity): the loop time
-- grows with sqrt(scale / 0.6), the size the clips were authored at. Beavers move at
-- exactly this speed so the feet never slide (the client plays clips by distance).
local AUTHORED_SCALE = 0.6
local function gaitSpeed(gait: string, scale: number): number
	local clip = Anim.Clips[gait]
	local loop = clip.Frames / 24 * math.sqrt(scale / AUTHORED_SCALE)
	return clip.Travel * Anim.Studs * scale / loop
end

-- Thieves (core loop #6) switch to the Run clip while dragging a tree, at this share of their
-- natural run speed: a slightly laboured gallop, so the legs always match the ground.
local THIEF_DRAG_PACE = 0.85

local function member(name: string, scale: number, gait: string, weight: number)
	return {
		Name = name, Scale = scale, Gait = gait, Speed = gaitSpeed(gait, scale), Weight = weight,
		RunSpeed = gaitSpeed("Run", scale), -- relay beavers sprint to a dropped tree at this
		DragSpeed = gaitSpeed("Run", scale) * THIEF_DRAG_PACE,
	}
end

-- Back heights: Baby 1.7 (knee), Mom 3.4 (chest), Dad 5.1 (just over an elf's head)
-- Dragging a tree (all galloping): Baby ~5.8, Mom ~8.2, Dad ~9.9 studs/s (elves run 28)
local BEAVER_FAMILY = {
	member("Baby", 0.3, "Run", 0.4), -- ~6.8 studs/s
	member("Mom", 0.6, "Trot", 0.35), -- ~4.5 studs/s
	member("Dad", 0.9, "FastWalk", 0.25), -- ~2.5 studs/s
}

return {
	-- Plots: 10 slots in a circle around the burrow. This many are open on an
	-- empty server; one more opens per player (NPC elves count) up to all 10.
	StartSlots = 4,
	SpawnRadius = 26, -- elves appear this far from the map center (outside the burrow mound, inside the ring)

	-- Rounds
	RoundLength = 55,
	IntermissionLength = 6,

	-- Movement
	ElfWalkSpeed = 28, -- always running (Roblox default walk is 16)
	NpcElfSpeed = 20,

	-- Economy
	StartingCoins = 100,
	BeaverBonkReward = 2, -- bonk bounty (#9): coins for every beaver you knock out, at any tree. Keep it small next to the round-end payout
	-- Round end is the only tree payout (core loop fix #2): a standing tree pays
	-- CoinsPerFoot for each foot of its (ever-climbing) height plus each decoration's roundBonus.
	CoinsPerFoot = 2,
	-- Beaver side (#8): felling a tree pays FellBaseCoins + FellCoinsPerFoot * its height (coins stay when you go back to elf)
	FellBaseCoins = 10,
	FellCoinsPerFoot = 1,
	TreeDeliveredCoins = 10, -- small extra for getting it all the way home
	-- a beaver got your tree into the lodge: a consolation shower of TreeLostCoinsPerFoot per foot (at least TreeLostCoinsMin)
	TreeLostCoinsPerFoot = 2,
	TreeLostCoinsMin = 10,
	BeaverHomeMusic = 13, -- seconds of the "made it home" beaver music after delivering a tree
	BabyLaunchPrice = 50, -- beaver ability: throw a baby beaver at any tree
	BabyLaunchCooldown = 4,
	BabyLaunchRange = 120, -- studs from the beaver player to the landing point
	BabyLaunchFlightTime = 0.9,

	-- Tree theft (#6): a felled tree is dragged to the lodge; catch the thief first.
	-- (drag speed is per family member: BeaverFamily[i].DragSpeed, set by THIEF_DRAG_PACE above)
	ThiefZigzag = 0.7, -- how hard the thief weaves side to side (0 = straight line)
	RelayRadius = 30, -- a bonked thief drops the tree; a free beaver this close grabs it and runs
	RelayWait = 4, -- seconds a relay beaver gets to reach a dropped tree
	RecoveredHealth = 0.6, -- a recovered tree is replanted a bit chewed (this share of its health)
	DroppedTreeTimeout = 60, -- a dropped tree its owner never picks up goes back on its plot after this
	BeaverLookBackMin = 3, -- a beaver whose tree vanished glances back after 3..8 s: replanted? it returns
	BeaverLookBackMax = 8,
	SaplingAfterSellStuds = 6, -- after selling to the King, the new sapling appears once you walk this far...
	SaplingAfterSellMax = 3, -- ...or after this many seconds

	-- Cash in (#10): chop your own tree with an axe and sell it to the King Beaver on the burrow
	CashInCoinsPerFoot = 6, -- 3x what the tree pays per round, before decorations
	KingBeaverRange = 12, -- sell prompt reach, from the front of the King's desk

	-- Trees
	DragScale = 0.5, -- eaten trees shrink to at most this (12.5 ft) while a beaver drags them
	CarryScale = 0.35, -- biggest size a tree is carried at (a new 6 ft tree is carried at full size)
	TreeStartScale = 0.24, -- a new tree is 25 * 0.24 = 6 ft, about player height
	-- Growth (core loop fix #3): the feet counter climbs TreeGrowFeet every survived round,
	-- forever. The model follows it 1:1 up to TreeSoftCapFeet, then halves the remaining gap
	-- to TreeMaxFeet every TreeHalvingFeet, so it always grows a little but never passes the cap.
	TreeGrowFeet = 3, -- 6 ft -> 9 -> 12: stays bush-sized for the first couple of rounds
	TreeSoftCapFeet = 30,
	TreeMaxFeet = 45, -- the model never gets taller than this (scale 1.8)
	TreeHalvingFeet = 6,
	TreeBaseHealth = 8, -- a new tree: one beaver eats it in about 3 seconds
	TreeHealthExponent = 2, -- health grows with size squared: 6 ft = 8, 25 ft = 145, 35 ft = 276, 45 ft = 450
	FeetPerStud = 1,

	-- Trains
	TrainRadius = 12, -- matches the Ring in the place file and the Blender track (art/train)
	TrainSpeed = 18, -- studs per second around the ring
	TrainHitRadius = 3.6,
	RagdollTime = 2.2,
	TrainHitCooldown = 3,
	TrainStartupTime = 2, -- seconds a parked train takes to get up to speed once its plot has a tree

	-- Beavers
	-- NPC and player beavers each spawn as a random family member (Weight = how often).
	-- Size and speed come from the member: see BEAVER_FAMILY above.
	BeaverFamily = BEAVER_FAMILY,
	PlayerBeaverMember = "Baby", -- players always come back as the fast Baby (Mom and Dad felt too slow)
	BeaverChewPerSecond = 3, -- tree health per second, per NPC beaver (stacks: 3 beavers chew 3x as fast)
	PlayerBeaverBite = 3, -- damage per click when a beaver player chews
	PlayerBeaverBiteCooldown = 0.25,
	-- Waves (core loop fix #1): every tree is attacked on its own clock, by its own beavers.
	-- Nothing about other players (or NPC elves) changes a tree's waves.
	-- First wave: TreeFirstWave seconds into each round (or after planting).
	-- Then a break before the next one, picked from the row for the tree's height.
	TreeFirstWave = { 6, 12 },
	TreeWaveBreaks = {
		{ feet = 0, min = 24, max = 32 }, -- bushes get long breathers
		{ feet = 15, min = 20, max = 28 },
		{ feet = 30, min = 16, max = 24 },
	},
	-- Size = WaveBase + WavePerGrowth * rounds survived + WavePerDecoration * decorations,
	-- times 1 +- WaveRandomness. Every BigWaveEvery-th wave on a tree is a big one.
	WaveBase = 1,
	WavePerGrowth = 0.5,
	WavePerDecoration = 0.15,
	WaveRandomness = 0.25, -- each wave is 75% to 125% of the formula
	BigWaveEvery = 4,
	BigWaveMultiplier = 1.75,
	TreeWaveMax = 8, -- biggest a single tree's wave can be
	WaveSpawnInterval = 0.5, -- seconds between beavers coming out of the doors
	MaxBeavers = 40, -- safety cap on NPC beavers alive at once, across all trees
	BeaverHits = 3, -- club hits before a beaver is knocked out
	BeaverBonkGrace = 1.5, -- seconds a player beaver can't be bonked again after getting up

	-- Club
	ClubStun = 1.5,

	-- NPC elves
	NpcElves = 4,
	NpcMaxBulbs = 10,
	NpcSwingCooldown = 1.8, -- slower than a player so beavers get a chance
	NpcGuardRadius = 18, -- how far from its tree the NPC elf chases beavers

	-- Weapons (#5): everything but the Stick is consumable, so the shop trip is a
	-- repeated choice. kind: club (durability = hits before it breaks), wand (charges),
	-- bomb (single use), coal (feeds your train), axe (chop your own tree to cash in).
	-- Every elf always has the Stick: running out is a downgrade, never helplessness.
	Clubs = {
		{ id = "Stick", kind = "club", rarity = "Common", name = "Stick", price = 0, free = true, knockback = 9, range = 8, cooldown = 0.35, length = 3.5, color = Color3.fromRGB(150, 150, 150) },
		{ id = "Club", kind = "club", rarity = "Common", name = "Club", price = 30, durability = 20, knockback = 14, range = 10, cooldown = 0.45, length = 4.5, color = Color3.fromRGB(110, 110, 110) },
		{ id = "BigClub", kind = "club", rarity = "Epic", name = "Big Club", price = 70, durability = 15, knockback = 22, range = 13, cooldown = 0.7, length = 6.5, color = Color3.fromRGB(70, 70, 70) },
		{ id = "IceWand", kind = "wand", rarity = "Rare", name = "Ice Wand", price = 45, charges = 5, range = 45, cooldown = 0.6, freeze = 6, length = 3.1, color = Color3.fromRGB(120, 200, 255) },
		{ id = "TimeBomb", kind = "bomb", rarity = "Rare", name = "Time Bomb", price = 35, fuse = 2.5, radius = 14, length = 2.2, color = Color3.fromRGB(40, 40, 40) },
		{ id = "Coal", kind = "coal", rarity = "Common", name = "Coal", price = 25, burn = 50, length = 1.6, color = Color3.fromRGB(30, 30, 30) },
		-- the Axe isn't in the shop: only the King Beaver sells it (KingBeaver.luau)
		{ id = "Axe", kind = "axe", rarity = "Rare", name = "Axe", price = 40, length = 4.2, color = Color3.fromRGB(160, 110, 60) },
	},
	-- rarity: the colour of its card in the shop and bag (UI only)
	Decorations = {
		{ id = "Bulb", name = "Bulb", rarity = "Common", price = 10, roundBonus = 5 },
		{ id = "CandyCane", name = "Candy Cane", rarity = "Rare", price = 40, roundBonus = 15 },
		{ id = "Garland", name = "Silver Garland", rarity = "Epic", price = 70, roundBonus = 25 },
		{ id = "Star", name = "Star", rarity = "Legendary", price = 120, roundBonus = 40 },
	},
	DecorationShopRange = 24, -- decorations can only be bought standing at the shop (you haul them)

	-- Tree falls
	TreeFallTime = 1.6, -- slow tip, then a crash

	-- First-time tutorial
	TutorialInStudio = false, -- true: always run the tutorial in Studio (or type /ftureset)
	AdminUserIds = {} :: { number }, -- besides the game's owner (and anyone in Studio)
	TutorialBeaverChewFactor = 0.35, -- the tutorial beaver chews at this share of normal speed (~8 s for a new tree)
	TutorialWatchDistance = 35, -- it waits until the new player is this close before chewing
}
