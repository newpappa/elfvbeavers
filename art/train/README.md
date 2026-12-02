# Train: low-poly Christmas steam train and ring track

`build_train.py` builds the engine, Car1 (a gondola piled with presents), Car2 (a caboose) and the ring track. It also animates one full lap and saves `train.blend`. The layout matches `src/server/Trains.luau`: an engine plus two cars on a ring with Config.TrainRadius = 12.

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b --python build_train.py -- design loop rods
/Applications/Blender.app/Contents/MacOS/Blender -b --python build_train.py -- export   # separate run, at rest
```

Outputs:
- `renders/train_34.png`, `engine_34/side/front.png`, `cars_34.png`, `train_side.png`
- `renders/train_loop.gif`: one lap at full speed (96 frames at 24 fps, 18.8 studs/s, matching TrainSpeed 18), with steam puffs.
- `renders/train_rods.gif`: a quarter-speed side close-up of the drivers and rods.
- `export/{Engine,Car1,Car2,Track}.fbx` and `export/TrainPaint.png`, all in studs. The moving pieces are separate meshes:
  - Engine: `Engine_Driver1-3`, `Engine_Pilot`, `Engine_CouplingRod_L/R`, `Engine_MainRod_L/R`, `Engine_Crosshead_L/R`
  - Each car: `CarN_Truck1/2`, each with `_Axle1/2`

Triangle counts: engine about 5.0k, gondola about 3.6k, caboose about 3.1k, track about 6.9k.

## Motion rules (driving them in game)
Let `s` be the distance travelled along the centreline. All values are vehicle-local; the vehicle faces -Y with Z up.
- **Wheel spin:** each axle rotates about local X by `s / r`. Radii are drivers 0.75, pilot 0.375 and car wheels 0.5, so they turn 16, 32 and 24 times per lap and the lap loops exactly.
- **Quartering:** the left crank pin is at angle `phi = s / 0.75`, and the right pin leads it by 90°.
- **Coupling rod:** it never rotates. Its position is (±1.52, 0.35 + 0.4·cos a, 0.75 + 0.4·sin a).
- **Main rod and crosshead:** the pin is P = (0.35 + 0.4·cos a, 0.75 + 0.4·sin a). The crosshead sits at y = Py − sqrt(2.2² − (0.75 − Pz)²) with z = 0.75. The rod angle about X is `atan2(-(0.75-Pz), -(crossY-Py))`. See `crank_state()`.
- **On the curve:** both pivots of a vehicle sit on the circle, so the body is a chord. The engine's pivots are the pilot axle and the rear driver; a car's pivots are its two trucks. Each car truck yaws so it stays tangent to the rail. See `place()`.
- **Steam:** two double-acting cylinders give 4 chuffs per driver turn. The preview spawns one puff every 2 frames, and the puffs stay in world space so they trail behind.

## Research behind it
- **Rod mechanics:** the coupling rod is offset on crank pins and translates in a circle. The piston and crosshead move in a straight line, and counterweights sit opposite the pins (Wikipedia: Coupling rod; Steam locomotive work animation).
- **Animation practice:** the crank pin is the reference point. Rods are keyed off the driver's rotation, with the piston and crosshead sliding back and forth (Steam4me rod animation tutorials).
- **Wheels:** treads are coned and flanges sit on the inside. Coning steers the wheelset, and the flange is only a backup on tight curves (Wikipedia: Hunting oscillation).

## Sources
- https://en.Wikipedia.com/wiki/Coupling_rod
- https://commons.wikipedia.com/wiki/File:Steam_locomotive_work.gif
- https://Www.Wikipedia.org/wiki/Driving_axle
- https://nekocoaster.github.io/steam4me/tutorials/3dc_rod_an.html
- https://nekocoaster.github.io/steam4me/tutorials/animate.html
- https://en.wikipedia.org/wiki/Hunting_oscillation

## In the game
- `asphalt sync` uploads `export/*` and writes the asset ids to `src/shared/AssetLibrary/train.luau`.
- `src/server/TrainMesh.luau` loads the Engine, Car1 and Car2 models into `ReplicatedStorage.TrainAssets` and puts the Track mesh on every plot's Ring. The gray segments become invisible and non-colliding.
- `src/shared/TrainPath.luau` gives each train's position from server time and the plot's `TrainPhase`. The server uses it for hits (`src/server/Trains.luau`).
- `src/client/TrainRenderer.luau` clones the vehicles and drives the wheels, trucks, rods and steam every frame. It uses `BulkMoveTo` and skips trains more than 320 studs away.
- Gotcha: the FBX importer folds a 90° X turn into every MeshPart's `PivotOffset`. Both loaders keep the pivot point and drop that rotation.
- If you change the vehicle layout in Blender, update `TrainPath.VEHICLES` (pivots and ends) and the rod constants at the top of `TrainRenderer`.
