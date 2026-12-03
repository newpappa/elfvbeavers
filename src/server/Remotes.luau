-- Creates the RemoteEvents the client and server talk through.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local folder = ReplicatedStorage:FindFirstChild("Remotes") or Instance.new("Folder")
folder.Name = "Remotes"
folder.Parent = ReplicatedStorage

local function event(name: string): RemoteEvent
	local e = folder:FindFirstChild(name) :: RemoteEvent?
	if not e then
		e = Instance.new("RemoteEvent")
		e.Name = name
		e.Parent = folder
	end
	return e :: RemoteEvent
end

return {
	Ragdoll = event("Ragdoll"), -- server -> client: (on, velocity)
	TreeEaten = event("TreeEaten"), -- server -> client: show the "beaver got your tree" popup
	EatenChoice = event("EatenChoice"), -- client -> server: "tree" | "beaver"
	BecomeElf = event("BecomeElf"), -- client -> server
	Chew = event("Chew"), -- client -> server: beaver player clicked to bite
	OpenShop = event("OpenShop"), -- server -> client: (tab)
	Buy = event("Buy"), -- client -> server: (kind "Clubs" | "Decorations", id)
	TreeFall = event("TreeFall"), -- server -> client: (position, duration) for camera shake and slow-mo
	Banner = event("Banner"), -- server -> client: (title, subtitle)
	Toast = event("Toast"), -- server -> client: (text)
	RoundResult = event("RoundResult"), -- server -> client: { survived, coins, grew, tier }
	Chase = event("Chase"), -- server -> client: ("start", tree) | ("dropped", tree) | ("saved", tree) | ("lost")
	DecorateAll = event("DecorateAll"), -- client -> server: hang your whole inventory
	TakeDecoration = event("TakeDecoration"), -- client -> server: (id) one decoration from your bag into your hands
	BuyAxe = event("BuyAxe"), -- client -> server: said yes to the King Beaver's axe
	WandFire = event("WandFire"), -- client -> server: (ray origin, ray direction) Ice Wand aimed at a click or tap
	LaunchBaby = event("LaunchBaby"), -- client -> server: (target position) beaver ability
	AnalyticsLoaded = event("AnalyticsLoaded"), -- client -> server: (seconds) loading screen finished
}
