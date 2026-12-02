# Tree: low-poly Christmas tree, from sapling to giant

`build_tree.py` builds all six growth stages and saves `tree.blend`. It uses the shared helpers in `../common/lowpoly.py`, which give the same flat facets, painterly `Paint` jitter and lighting as the beaver.

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b --python build_tree.py -- design grow export
```

| Stage | Height (studs) | Bare trunk under branches | Base width | Tris |
|---|---|---|---|---|
| Sapling | 3 | 0.9 | 1.4 | ~450 |
| Young (game start) | 6 | 1.3 | 4.1 | ~780 |
| Teen | 12 | 3.8 | 7.9 | ~1000 |
| Grown | 22 | 6.6 | 13.6 | ~1280 |
| Big | 32 | 8.0 | 18.6 | ~1560 |
| Giant | 44 | 10.1 | 22.9 | ~1870 |

Outputs:
- `renders/tree_lineup.png`, `renders/tree_lineup_34.png`, and a close-up for each stage `renders/tree_N_<stage>.png`. A Mom beaver stands in for scale.
- `renders/tree_grow.gif`: one tree growing through every stage, with squash and stretch.
- `export/Tree_<Stage>.fbx` and `export/TreePaint.png`. Units are studs, the base sits at z=0, and every stage shares one swatch texture.

## Gameplay constraint
Beavers chomp the trunk, so every stage keeps a tall bare trunk below the lowest whorl. From Grown (22 studs) up, that clearance is at least 6.6 studs, so a 5-stud player can stand under the branches and defend the tree. Branch tips never droop below 80% of the clearance. The trunks are deliberately chunky because they're the chew target.

## Research behind the shapes
- **One whorl per year:** a fir puts on one flush of growth a year from its terminal bud, so the spacing between whorls is one year's growth. Each whorl becomes one scalloped "skirt" tier, and a light-green terminal bud cluster caps the leader.
- **Slow, gangly start:** a Fraser fir grows about 1 inch in its first season and needs about 5 years to reach a 1-ft transplant. The sapling therefore has a long leader, three sparse whorls and a visible stem.
- **Market shape:** USDA grading allows a taper of 40–100%, and the ideal is about 66%. Young and Teen sit at 66–68%.
- **Old open-grown firs:** the crown narrows (taper drops to about 52%), lower limbs die off (more trunk shows), heavy branches droop, the silhouette gets lumpy, and the trunk flares into root buttresses. Colour shifts from bright yellow-green (young) to deep blue-green (old).

## Sources
- NC State Extension, Christmas tree journey: https://christmastrees.ces.ncsu.edu/christmastrees-journey-home/
- Growing Christmas trees (whorl = one year's growth): https://archive.org/download/growingchristmas00whit/growingchristmas00whit.pdf
- USDA Christmas tree grade standard (taper): https://www.ams.usda.gov/grades-standards/christmas-trees-grades-and-standards
- Oregon State Extension, PNW 684: https://extension.oregonstate.edu/sites/extd8/files/catalog/auto/PNW684.pdf
- Fraser fir: https://en.wikipedia.com/wiki/Fraser_fir

## In the game
- `asphalt sync` uploads `export/*` and writes the asset ids to `src/shared/AssetLibrary/tree.luau`. The `-- export` run also writes `src/shared/TreeShapes.luau`, the tier and trunk data for each stage.
- `src/server/TreeMesh.luau` loads every stage. `TreeMesh.apply(tree, plantedScale)` picks the stage closest in height to `25 × Scale` and draws it 25 studs tall in template space, so `ScaleTo` keeps working. It removes the gray tiers and makes the gray Trunk invisible; the Trunk stays as the logic part.
- `Plots` calls `apply` when a tree is made and again when it grows at round end. Decorations go on the current stage's skirts, and `Plots.trunkRadius` uses the stage's trunk.
- In-game growth is 6 → about 26 → 35 → 40 → about 43 ft, which shows Young, Grown, Big, Giant, Giant. Teen only appears if the growth rate changes.
