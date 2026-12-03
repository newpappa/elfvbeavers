"""
Elf v Beavers - low snow drifts (meshes), heaped around rings, carts, the lodge and boards.

Run:
  /Applications/Blender.app/Contents/MacOS/Blender -b --python art/snow/build_drifts.py -- [design] [export]
  asphalt sync            # from the repo root

Each drift is a unit mesh (1 x 1 footprint, 1 tall, base at z = 0) that the game stretches with
MeshPart.Size, so one mesh makes every drift from a 0.3-stud skim to a 1.2-stud bank.
  Drift_Mound : round, lumpy, a little steeper on the lee side
  Drift_Long  : wind-blown ridge along X with two humps
The edge sinks slightly below z = 0 so drifts melt into the ground instead of sitting on it.
The game paints them with Enum.Material.Snow (overridden by our EvBSnow look), untextured.
"""
import bpy, math, os, sys, random

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "common"))
import lowpoly as lp  # noqa: E402
from lowpoly import Geo  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
EXPORT = os.path.join(HERE, "export")
REND = os.path.join(HERE, "renders")
PALETTE = {"snow": ("#F4F8FB", 0.8)}

RINGS, SEGS = 6, 18


def heightfield(name, height_fn, seed):
    """Polar grid over the unit ellipse: centre vertex + RINGS rings of SEGS points."""
    rnd = random.Random(seed)
    lump = [rnd.uniform(-0.12, 0.12) for _ in range(SEGS)]
    verts = [(0, 0, height_fn(0, 0))]
    for i in range(1, RINGS + 1):
        t = i / RINGS
        for k in range(SEGS):
            a = 2 * math.pi * k / SEGS + (0.5 * math.pi / SEGS if i % 2 else 0)
            rim = 1 + lump[k] * t                      # lumpy outline
            x, y = 0.5 * t * rim * math.cos(a), 0.5 * t * rim * math.sin(a)
            z = height_fn(x, y) * (1 + rnd.uniform(-0.06, 0.06)) if i < RINGS else -0.04
            verts.append((x, y, z))
    faces = []
    for k in range(SEGS):
        faces.append((0, 1 + k, 1 + (k + 1) % SEGS))
    for i in range(1, RINGS):
        a0, a1 = 1 + (i - 1) * SEGS, 1 + i * SEGS
        for k in range(SEGS):
            j = (k + 1) % SEGS
            faces.append((a0 + k, a1 + k, a1 + j, a0 + j))
    g = Geo()
    g.add(verts, faces, "snow")
    ob = lp.build_object(name, g, PALETTE, z_range=(0, 1), seed=seed)
    tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    print(f"[drift] {name}: tris={tris}")
    return ob


def mound(x, y):
    # soft dome, crest nudged upwind (-X) so the lee (+X) side falls off steeper
    r = math.hypot((x + 0.06) / 0.5, y / 0.5)
    return max(0.0, 1 - r * r) ** 0.8


def ridge(x, y):
    # long ridge along X: two humps, gentle windward (-Y) face, steeper lee (+Y)
    across = y / 0.5
    across = across * (0.8 if across < 0 else 1.25)
    hump = 0.75 + 0.25 * math.cos(2 * math.pi * x / 0.55)
    along = max(0.0, 1 - (x / 0.5) ** 2)
    return max(0.0, 1 - across * across) ** 0.9 * along ** 0.6 * hump


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    lp.setup_scene(ground_hex="#E6ECEF", ground_size=60)
    obs = [heightfield("Drift_Mound", mound, 5), heightfield("Drift_Long", ridge, 9)]

    if "design" in ARGS:
        # game-like sizes: a half-height bank and a quarter-height skim of each
        os.makedirs(REND, exist_ok=True)
        shown = []
        for k, (ob, size) in enumerate(((obs[0], (7, 7, 1.0)), (obs[1], (12, 5, 1.1)),
                                        (obs[0], (5, 5, 0.4)), (obs[1], (9, 4, 0.45)))):
            c = ob.copy()
            c.data = ob.data
            bpy.context.scene.collection.objects.link(c)
            c.scale = size
            c.location = ((k % 2) * 14 - 7, (k // 2) * 10 - 5, 0)
            shown.append(c)
        for ob in obs:
            ob.hide_render = True
        cam = lp.camera("Cam_drifts", (0, -34, 10), (0, 0, 0), lens=40)
        lp.render_still(cam, os.path.join(REND, "drifts.png"), (1200, 700))
        for c in shown:
            bpy.data.objects.remove(c)
        for ob in obs:
            ob.hide_render = False

    if "export" in ARGS:
        os.makedirs(EXPORT, exist_ok=True)
        for ob in obs:
            ob.location = (0, 0, 0)
            lp.export_fbx([ob], os.path.join(EXPORT, ob.name + ".fbx"))


main()
