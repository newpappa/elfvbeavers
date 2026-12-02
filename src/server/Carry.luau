-- Holding one big thing (a tree or a bulb) in an outstretched right hand.
-- No backpack: while holding, weapons are put away.
local Players = game:GetService("Players")

local Carry = {}

local held: { [Player]: Instance } = {}
local shoulderC0: { [Player]: CFrame } = {} -- original shoulder frame

-- Returns the hand, the shoulder joint, and whether the rig is R15.
local function rig(character: Model): (BasePart?, Instance?, boolean)
	local hand = character:FindFirstChild("RightHand") :: BasePart?
	local upper = character:FindFirstChild("RightUpperArm")
	if hand and upper then
		return hand, upper:FindFirstChild("RightShoulder"), true
	end
	local arm = character:FindFirstChild("Right Arm") :: BasePart?
	local torso = character:FindFirstChild("Torso")
	return arm, torso and torso:FindFirstChild("Right Shoulder"), false
end

local function jointFrame(joint: Instance): CFrame
	if joint:IsA("AnimationConstraint") then
		return (joint.Attachment0 :: Attachment).CFrame
	end
	return (joint :: Motor6D).C0
end

local function setJointFrame(joint: Instance, cf: CFrame)
	if joint:IsA("AnimationConstraint") then
		(joint.Attachment0 :: Attachment).CFrame = cf
	else
		(joint :: Motor6D).C0 = cf
	end
end

local function parts(item: Instance): { BasePart }
	local list = {}
	if item:IsA("BasePart") then
		table.insert(list, item) -- first: everything else welds to it (mesh props carry child parts)
	end
	for _, d in item:GetDescendants() do
		if d:IsA("BasePart") then
			table.insert(list, d)
		end
	end
	return list
end

function Carry.kind(player: Player): string
	return player:GetAttribute("Holding") or ""
end

function Carry.item(player: Player): Instance?
	return held[player]
end

-- offset: where the item's pivot sits, in world-up terms, relative to the hand.
-- x = right, y = up, z = toward the player (negative z = further forward)
function Carry.hold(player: Player, item: Instance, kind: string, offset: Vector3): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid then
		return false
	end
	local hand, shoulder, isR15 = rig(character)
	if not hand or not shoulder then
		return false
	end
	humanoid:UnequipTools()

	local list = parts(item)
	local main = list[1]
	local pivot = (item :: any):GetPivot() :: CFrame
	for _, p in list do
		p.Anchored = false
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.Massless = true
		if p ~= main then
			local w = Instance.new("Weld")
			w.Name = "CarryWeld"
			w.Part0 = main
			w.Part1 = p
			w.C0 = main.CFrame:Inverse() * p.CFrame
			w.Parent = p
		end
	end

	-- Arm raised forward: the hand's world-up is its local -Z and "forward" is
	-- its local -Y. On R15 the client raises the arm every frame (it owns the
	-- character's animation), see src/client. R6 rigs get their C0 rotated here.
	if not isR15 then
		if not shoulderC0[player] then
			shoulderC0[player] = jointFrame(shoulder)
		end
		setJointFrame(shoulder, shoulderC0[player] * CFrame.Angles(0, 0, math.rad(90)))
	end
	local handToItem = CFrame.new(offset.X, offset.Z, -offset.Y) * CFrame.Angles(-math.pi / 2, 0, 0)

	local weld = Instance.new("Weld")
	weld.Name = "HoldWeld"
	weld.Part0 = hand
	weld.Part1 = main
	weld.C0 = handToItem
	weld.C1 = main.CFrame:Inverse() * pivot
	weld.Parent = main

	item.Parent = character
	held[player] = item
	player:SetAttribute("Holding", kind)
	return true
end

-- Lets go of the held item (it stays wherever it is, unanchored) and returns it.
function Carry.release(player: Player): Instance?
	local item = held[player]
	held[player] = nil
	player:SetAttribute("Holding", "")
	local character = player.Character
	if character and shoulderC0[player] then
		local _, shoulder = rig(character)
		if shoulder then
			setJointFrame(shoulder, shoulderC0[player])
		end
	end
	shoulderC0[player] = nil
	if item then
		for _, d in item:GetDescendants() do
			if d:IsA("Weld") and (d.Name == "HoldWeld" or d.Name == "CarryWeld") then
				d:Destroy()
			end
		end
		if item:IsA("BasePart") then
			local w = item:FindFirstChild("HoldWeld")
			if w then
				w:Destroy()
			end
		end
	end
	return item
end

function Carry.setupCharacter(player: Player, character: Model)
	shoulderC0[player] = nil
	held[player] = nil
	player:SetAttribute("Holding", "")
	-- No weapons out while holding something.
	character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") and Carry.kind(player) ~= "" then
			task.defer(function()
				child.Parent = player:FindFirstChildOfClass("Backpack")
			end)
		end
	end)
end

Players.PlayerRemoving:Connect(function(player)
	held[player] = nil
	shoulderC0[player] = nil
end)

return Carry
