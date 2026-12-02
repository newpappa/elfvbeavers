# Props: decorations, clubs, beaver lodge, market carts, ground

`build_props.py` builds every prop and saves `props.blend`. It uses the shared helpers in `../common/lowpoly.py`, so the props have the same flat facets and painterly jitter as the beaver, the tree and the train.

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b --python build_props.py -- design export
asphalt sync cloud   # from the repo root
```

| Prop | Replaces | Notes | Tris |
|---|---|---|---|
| Bulb (+ Bulb_Cap) | gray neon ball | The glass is untextured, so the game tints each bulb with `MeshPart.Color`. The gold cap and hook loop are a child part. | 440 |
| Star | two gray squares | Two-tone faceted 5-point star with a tree-topper sleeve. The game adds a warm PointLight. | 80 |
| CandyCane | five gray parts | The tube twists as it sweeps, so the stripes are true spirals. | 450 |
| Garland | **new** "Silver Garland" decoration | Unit ring (radius 1) of spiky tinsel swags with red and gold beads. The game scales it to the branch tier it wraps. | 1260 |
| Stick / Club / BigClub | gray handle + head | The grip end is at the bottom and the length matches `Config.Clubs`. Stick is a leafy branch with a twine grip, Club is knotted wood with a leather wrap, Big Club is a banded, studded log with a candy-stripe grip. | 210 / 380 / 560 |
| IceWand / TimeBomb / Coal / Axe | gray parts | Shop consumables (core loop #5), with the grip end at the bottom and lengths matching `Config.Clubs`. Ice Wand: twisted dark-wood handle, silver ferrule, two-tone hexagonal ice crystal with shards. Time Bomb: round iron shell, clock face on the front, red bow, lit fuse (it is also the dropped bomb). Coal: burlap sack tied with twine and heaped with lumps. Axe: ash handle, leather grip, iron head with a silver edge facing front. | 290 / 490 / 270 / 230 |
| Burrow | gray dome + black holes | Beaver lodge: a mud dome under about 320 sticks, a snow cap, base logs, and two log-framed doors facing ±X. Chewed stumps and wood chips sit around it. | 6.8k |
| DecorationsCart / WeaponsCart | gray shop boxes | European Christmas-market carts: spoked wheels, a pull shaft, a gable roof with snow, and a fir garland with lights. The Decorations cart has a bulb pyramid, a candy-cane bucket and stars. The Weapons cart has a stick barrel, clubs on the counter and crossed big clubs. | 4.8k / 3.3k |
| GroundChecker.png | Baseplate grid | 2×2 gray (#7C8187) and charcoal (#2C2E33) checker. Applied at 16 studs per tile, so each square is 8 studs. | |
| Leaderboard | gray TopElves / TopBeavers boards | Christmas-market notice board: 8 nailed planks (one leaderboard row each), snowy log posts, arched red header, fir garland with lights. The plank layout constants are shared with `src/server/Leaderboards.luau`. | 2.1k |
| PlotSign | **new** | Small wooden name sign in the snow at each plot, facing the middle of the map. `src/server/PlotSigns.luau` writes the plot label on it; your own sign turns gold and reads "YOUR TREE". | 320 |

## In the game
- `src/server/PropMesh.luau` loads every prop once and hands out clones with `PropMesh.get(name)`. Each caller keeps its gray box fallback. It also publishes the decorations and clubs to `ReplicatedStorage.PropAssets`, which the shop's 3D card icons use.
- `Plots.makeDecoration` uses the meshes. Garlands are sized to a skirt at its branch tips. When a tree grows at round end, its decorations are re-hung at normal size on the new stage (otherwise `ScaleTo` would inflate them).
- `Weapons.makeClub` uses the club mesh as the tool's Handle.
- `src/server/Scenery.luau` places the lodge over the Burrow dome and a cart on each shop box, then lays the checker on the Baseplate. The gray parts go invisible but keep collision, prompts and labels.
- **Silver Garland** is in `Config.Decorations`: price 70, payout 100, +25 per round. NPC elves hang them too.
