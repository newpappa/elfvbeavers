# Beaver: low-poly character and walk cycle

The beaver is built entirely by `build_beaver.py`. Running it creates the mesh, rig and walk animation and saves `beaver.blend`.

```bash
/Applications/Blender.app/Contents/MacOS/Blender -b --python build_beaver.py -- design walk
```

Outputs go to `renders/`: `beaver_design_sheet.png`, `beaver_walk_side.gif`, `beaver_walk_34.gif`, and the raw frames.

## Specs
- About 1,850 triangles with flat (faceted) shading. Only the eyes are smooth-shaded.
- 25 bones. The deform bones are pelvis, spine, chest, head, tail1-3, and thigh/shin/foot and upperarm/forearm/hand on each side. The control bones are root, torso, foot_ik.L/R and hand_ik.L/R. The legs use 2-bone IK.
- The walk is an in-place loop of 32 frames at 24 fps (1.33 s). The preview ground scrolls at foot speed, so the feet should look planted.
- Facing −Y with Z up. 1 unit is about 1 m (1.06 m nose to rump, plus a 0.56 m tail).

## Research notes that drove the motion
- **Footfall order:** most mammals walk in a lateral sequence: left hind, left fore, right hind, right fore. Each foot trails its opposite-side partner by half a cycle. Here the four feet are set at 0, 0.25, 0.5 and 0.75 of the cycle.
- **Duty factor 0.70:** each foot is on the ground for 70% of the cycle, so three feet are usually down. That suits a slow, heavy walker. Grazing-gait models use 0.75 with a 25% phase offset.
- **Keep the loop symmetric:** an asymmetric cycle shows as a hitch. Treat the walk as two offset biped cycles, with the hips and the shoulders each bobbing like a ball.
- **Beavers on land:** they are slow and clumsy and walk with a waddle. That gives the side-to-side sway, the lean over the planted hind foot, and the hips and shoulders turning against each other.
- **Feet:** the hind feet are large, webbed paddles and much bigger than the front paws. They land flat (plantigrade). The heel peels up last at toe-off and the toes flick up during the swing.
- **Tail:** flat, scaly and paddle-shaped, roughly a foot long and 6-7 in wide. It drags behind with follow-through lag.
- **Teeth:** the incisors are orange because the enamel contains iron. That became a signature color.

## Design notes (a low-poly take on DreamWorks' *Puss in Boots: The Last Wish* look)
- **Shape language:** pear-shaped body, highest at the hips, with almost no neck. The cheeks are jowly and widen toward the bottom. Hard facets stand in for the film's "harder edges".
- **Eyes:** moderate size, about 1/4 of head width, so not Pixar-huge. A heavy upper lid gives a sly, half-lidded look. The chunky brows angle low on the inner end. Pupils look forward.
- **Painterly feel:** every facet gets a random ±7% value jitter, plus a gradient that is warmer on top and cooler underneath. This is stored in a `Paint` color attribute.
- **Palette:** chestnut fur #7B4526, tan muzzle and belly #C9965F, dark brown accents #3F2416, slate tail #3A302C with a crosshatched scale pattern, orange teeth #F0AE4E.

## Before importing into Roblox
- Bake the IK to plain keyframes on the deform bones (NLA › Bake Action, visual keying). Then export FBX with only the deform bones.
- Roblox ignores the vertex-color `Paint` tint and the procedural tail scales. Bake both into a small texture, or drop them.
- Scale to studs: the Roblox avatar is about 5 studs tall, and the beaver should probably be 4-5 studs long.

## Sources
- Animating four-legged beasts (Game Developer): https://gamedeveloper.com/art/animating-four-legged-beasts
- Gait (Wikipedia): https://www.wikipedia.org/wiki/Gait
- Grazing gait model, DF 0.75 / phase 25%: https://rs.figshare.com/articles/SI_Movie_1_animation_of_DF_0_75_phase_25_walking_model_from_The_grazing_gait_and_implications_of_toppling_table_geometry_for_primate_footfall_sequences/6222065/1
- Beaver accelerometer behaviour study (PLOS One): https://pmc.ncbi.nlm.nih.gov/articles/PMC4552556
- American beaver (Missouri Dept. of Conservation): https://mdc.mo.gov/discover-nature/field-guide/american-beaver
- Beavers (Texas Parks & Wildlife): https://tpwd.texas.gov/publications/nonpwdpubs/introducing_mammals/beavers/index.phtml
- Beaver (Smithsonian National Zoo): https://www.nationalzoo.si.edu/node/6828
- Last Wish visual style (befores & afters): https://beforesandafters.com/2023/01/11/heres-how-dreamworks-lent-a-whole-new-brand-of-stylized-look-and-feel-to-puss-in-boots-the-last-wish
- Last Wish illustration roots (AWN): https://www.awn.com/animationworld/puss-boots-last-wish-returns-its-fairy-tale-illustration-roots
