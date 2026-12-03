-- One-time Studio setup for the snow look: paste into the Command Bar in Edit mode, then save
-- the place. Game scripts can't create MaterialVariants, so they live in the place file.
--   EvBSnow         plain powder snow; also set as the override for Enum.Material.Snow, so the
--                   snow drifts and packed pads (src/server/Snow.luau) use it
--   EvBSnowChecker  the same snow with the 8-stud ground checker pressed in (Baseplate only)
-- Ids come from src/shared/AssetLibrary/snow.luau (written by `asphalt sync`); re-run this after
-- rebuilding the maps with art/snow/build_snow.py.
local MaterialService = game:GetService("MaterialService")
local ids = require(game.ReplicatedStorage.Shared.AssetLibrary.snow)

local function make(name, prefix, studs, pattern)
	local old = MaterialService:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	local mv = Instance.new("MaterialVariant")
	mv.Name = name
	mv.BaseMaterial = Enum.Material.Snow
	mv.ColorMap = ids[prefix .. "_Color.png"]
	mv.NormalMap = ids[prefix .. "_Normal.png"]
	mv.RoughnessMap = ids[prefix .. "_Rough.png"]
	mv.StudsPerTile = studs
	mv.MaterialPattern = pattern
	mv.Parent = MaterialService
end

make("EvBSnow", "Snow", 32, Enum.MaterialPattern.Organic)
make("EvBSnowChecker", "SnowChecker", 32, Enum.MaterialPattern.Regular)
MaterialService:SetBaseMaterialOverride(Enum.Material.Snow, "EvBSnow")
print("[snow] MaterialVariants ready - save the place")
