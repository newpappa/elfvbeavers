"""
Elf v Beavers - low-poly Christmas tree, sapling to giant (6 growth stages).

Run:
  /Applications/Blender.app/Contents/MacOS/Blender -b --python build_tree.py -- [design] [grow] [export]

Always builds and saves tree.blend next to this script.
  design : lineup + close-up stills in renders/
  grow   : renders/tree_grow.gif - one tree growing through every stage (beaver for scale)
  export : export/Tree_<Stage>.fbx + export/TreePaint.png (one shared swatch texture)

Units are studs (1 BU = 1 stud = 1 ft in this game; a new tree is 6 ft). Z up, base at z=0.

Research that drives the shapes (see README.md):
  * Firs put on one flush of growth a year from the terminal bud, so the trunk carries
    one whorl of branches per year. Here each whorl is a stylised "skirt" tier.
  * Young trees spend years as gangly seedlings (long leader, few sparse whorls, stem
    showing) before the crown fills in.
  * Market trees are sheared to a ~66% taper (base width / height; USDA allows 40-100%).
  * Gameplay: beavers chomp the trunk, so every stage keeps a tall bare trunk under the
    lowest whorl (crownBase). From Grown (22) up the clearance is >= 6.6 studs so a
    5-stud player can stand under the branches to defend it; branch tips never droop
    below 80% of that clearance.
  * Old open-grown firs get narrower (taper falls), drop their lowest limbs (more
    trunk shows), their branches droop more under their own weight, the silhouette goes
    lumpy, and the trunk flares at the roots.
"""
import bpy, math, os, sys, random
from mathutils import Vector, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "common"))
import lowpoly as lp  # noqa: E402
from lowpoly import Geo, lerp, s01  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
REND = os.path.join(HERE, "renders")
EXPORT = os.path.join(HERE, "export")
BEAVER_BLEND = os.path.join(HERE, "..", "beaver", "beaver.blend")
MOM_BEAVER = 7.5 * 0.6   # studs per beaver model unit for the Mom beaver (BeaverFamily scale 0.6)

# Storybook greens: young growth is brighter and yellower, old crowns go deep blue-green.
PALETTE = {
    "needle_young": ("#3E8A3F", 0.85),
    "needle_mid":   ("#2F6E3A", 0.85),
    "needle_old":   ("#245A36", 0.85),
    "under":        ("#173523", 0.95),
    "bud":          ("#9CC255", 0.7),
    "bark":         ("#6A4329", 0.9),
    "bark_dark":    ("#3F281A", 0.95),
    "snow":         ("#F4F8FB", 0.8),   # last, so the other swatches keep their columns
}

#          name       H   tiers taper crownBase lobes overlap droop  needle         lumpiness
STAGES = [("Sapling",  3,  3,  0.46, 0.30,     5,   -0.45,  0.04, "needle_young", 0.00),
          ("Young",    6,  5,  0.68, 0.22,     7,    0.28,  0.16, "needle_young", 0.02),   # game start (6 ft)
          ("Teen",    12,  6,  0.66, 0.32,     8,    0.32,  0.20, "needle_mid",   0.04),
          ("Grown",   22,  7,  0.62, 0.30,     9,    0.34,  0.25, "needle_mid",   0.06),
          ("Big",     32,  8,  0.58, 0.25,    10,    0.34,  0.27, "needle_old",   0.09),
          ("Giant",   44,  9,  0.52, 0.23,    11,    0.36,  0.30, "needle_old",   0.13)]


def tier(g, zb, zt, r, lobes, droop, twist, rnd, needle, lump, cx=0.0, cy=0.0, apex=None, notch=0.80, min_z=-1e9,
         snow=True):
    """One whorl as a scalloped skirt: drooping branch tips, puffy shoulder, closed underside.
    snow: the upper shoulder (and the top tier's point) wears a snow cap."""
    h = zt - zb
    L = lobes
    n = 2 * L
    angs = [twist + math.pi * k / L for k in range(n)]
    lobe_r = [1 + rnd.uniform(-0.08, 0.08) - (0.22 if rnd.random() < lump * 2.5 else 0) for _ in range(L)]

    def ring(rad_tip, rad_notch, z_tip, z_notch, jit=0.0):
        pts = []
        for k, a in enumerate(angs):
            tip = k % 2 == 0
            rr = (rad_tip * lobe_r[k // 2]) if tip else rad_notch
            zz = (z_tip if tip else z_notch) + (rnd.uniform(-jit, jit) * h if jit else 0)
            pts.append((cx + rr * math.cos(a), cy + rr * math.sin(a), zz))
        return pts

    d = max(0.0, min(droop * r, 0.45 * h, (zb - min_z) / 1.15))
    B = ring(r, notch * r, zb - d * rnd.uniform(0.85, 1.15), zb + 0.08 * h, 0.02)
    S = ring(0.76 * r, (0.64 - (0.80 - notch) * 0.8) * r, zb + 0.36 * h - 0.4 * d, zb + 0.42 * h)
    U = ring(0.40 * r, 0.34 * r, zb + 0.74 * h, zb + 0.76 * h)
    I = ring(0.50 * r, 0.42 * r, zb + 0.14 * h, zb + 0.18 * h)

    # snow line: a ring just under the shoulder, so the snow laps a little over the skirt's edge
    X = [tuple(lerp(b, s_, 0.85) for b, s_ in zip(pb, ps)) for pb, ps in zip(B, S)]

    verts = B + S + U + I + X
    faces = []
    # skirt: needles up to the snow line, snow over the shoulder (a few lobes stay bare)
    srnd = random.Random(int(zb * 1000) + 7 * n)   # own RNG: snow never shifts the tree's shape
    bare = [srnd.random() < 0.3 for _ in range(n)] if snow else [True] * n
    for k in range(n):
        j = (k + 1) % n
        faces.append(((k, j, 4 * n + j, 4 * n + k), needle))
        faces.append(((4 * n + k, 4 * n + j, n + j, n + k), needle if bare[k] else "snow"))
    for k in range(n):
        j = (k + 1) % n
        faces.append(((n + k, n + j, 2 * n + j, 2 * n + k), needle if (bare[k] and bare[j]) else "snow"))
    # top: apex point (top tier) or a small cap hidden inside the tier above
    top = (cx, cy, apex if apex is not None else zt)
    verts.append(top)
    ti = len(verts) - 1
    for k in range(n):
        faces.append(((2 * n + k, 2 * n + (k + 1) % n, ti), "snow" if snow and apex is not None else needle))
    # underside: rim -> inner ring -> trunk
    for k in range(n):
        j = (k + 1) % n
        faces.append(((j, k, 3 * n + k, 3 * n + j), "under"))
    verts.append((cx, cy, zb + 0.28 * h))
    ci = len(verts) - 1
    for k in range(n):
        faces.append(((3 * n + (k + 1) % n, 3 * n + k, ci), "under"))
    base = g.add(verts, [], needle)
    for idx, mat in faces:
        g.f.append(([base + i for i in idx], mat))


def trunk(g, H, rt, top_z, flare, rnd):
    n = 7
    prof = [(rt * (1.0 + 0.7 * flare), -0.4), (rt * (1.0 + 0.55 * flare), 0.0), (rt * (1 + 0.12 * flare), 0.05 * H),
            (rt * 0.85, 0.25 * H), (rt * 0.55, 0.6 * H), (rt * 0.18, top_z)]
    vs, fs = lp.lathe(prof, n=n, off=rnd.uniform(0, 1))
    # irregular bark: nudge every vertex a little
    vs = [(x * rnd.uniform(0.93, 1.07), y * rnd.uniform(0.93, 1.07), z) for x, y, z in vs]
    b = g.add(vs, [], "bark")
    for k, fc in enumerate(fs):
        mat = "bark_dark" if k < n or k >= len(fs) - n else "bark"
        g.f.append(([b + i for i in fc], mat))
    if flare > 0.3:   # root buttresses
        for i in range(5):
            a = 2 * math.pi * i / 5 + rnd.uniform(-0.3, 0.3)
            dvec = Vector((math.cos(a), math.sin(a), 0))
            p0 = dvec * rt * 0.6 + Vector((0, 0, 0.12 * H * rnd.uniform(0.7, 1.1)))
            p1 = dvec * rt * (1.8 + 0.3 * rnd.random()) + Vector((0, 0, -0.1))
            vs, fs = lp.tube(p0, p1, rt * 0.55, rt * 0.22, n=4)
            g.add(vs, fs, "bark_dark")


SHAPES = {}   # per stage: height, bare-trunk clearance, trunk radius, tiers (base z, radius, height) -> TreeShapes.luau


def write_shapes():
    path = os.path.join(HERE, "..", "..", "src", "shared", "TreeShapes.luau")
    lines = ["-- Generated by art/tree/build_tree.py (-- export). Do not edit by hand.",
             "-- Each growth stage of the Blender tree, in the stage's own studs (base at y = 0):",
             "-- H = height, crownBase = bare trunk under the lowest branches, trunk = trunk radius,",
             "-- tiers = { base y, skirt radius, height } bottom to top. Plots scales these to the tree.",
             "return {"]
    for name, *_ in STAGES:
        d = SHAPES[name]
        tiers = ", ".join("{ %.3f, %.3f, %.3f }" % t for t in d["tiers"])
        lines.append('\t{ name = "%s", H = %g, crownBase = %.3f, trunk = %.3f, tiers = { %s } },'
                     % (name, d["H"], d["crownBase"], d["trunk"], tiers))
    lines.append("}")
    with open(path, "w") as f:
        f.write("\n".join(lines) + "\n")
    print("[export] wrote", path)


def build_stage(i, spec, collection):
    name, H, n_t, taper, cb_f, lobes0, overlap, droop, needle, lump = spec
    rnd = random.Random(100 + i)
    g = Geo()
    cb = cb_f * H
    crown_h = H - cb
    Wc = taper * H
    rt = 0.10 + 0.031 * H   # chunky: the trunk is what beavers chomp
    # tier heights shrink toward the top (geometric), lowest tier biggest
    q = 0.86
    w = [q ** k for k in range(n_t)]
    s = sum(w)
    hs = [crown_h * x / s for x in w]
    zb = cb
    lean = Vector((rnd.uniform(-1, 1), rnd.uniform(-1, 1), 0)) * lump * 0.25
    top_tier_apex = None
    for k in range(n_t):
        h = hs[k]
        frac = (H - zb) / crown_h                      # 1 at crown base -> 0 at tip
        r = 0.5 * Wc * frac ** 0.92                    # slightly convex cone (pudgy, Pixar-ish)
        r = max(r, 0.16 * H / n_t) * (1 + rnd.uniform(-1, 1) * lump)
        lobes = lobes0 + (2 if frac > 0.66 else 1 if frac > 0.33 else 0) - (2 if k == n_t - 1 else 0)
        lobes = max(4, lobes)
        dr = droop * (1 + 0.35 * (1 - k / max(1, n_t - 1))) if i > 0 else droop
        zt = zb + h * (1 + overlap)
        apex = None
        if k == n_t - 1:
            apex = H - 0.06 * H if i > 0 else H - 0.12 * H
            zt = apex
            top_tier_apex = apex
        off = lean * (zb / H) * H * 0.05
        jx = rnd.uniform(-1, 1) * lump * r * 0.25
        jy = rnd.uniform(-1, 1) * lump * r * 0.25
        SHAPES.setdefault(name, {"H": H, "crownBase": cb, "trunk": rt, "tiers": []})["tiers"].append((zb, r, zt - zb))
        tier(g, zb, zt, r, lobes, dr, rnd.uniform(0, 2 * math.pi), rnd, needle, lump,
             cx=off.x + jx, cy=off.y + jy, apex=apex, notch=0.5 if i == 0 else 0.80 - 0.6 * lump,
             min_z=0.8 * cb)
        zb += h
    # leader: the stem above the last whorl with next year's terminal bud cluster
    lead_top = H
    vs, fs = lp.tube((0, 0, top_tier_apex - 0.04 * H), (0, 0, lead_top), 0.05 + 0.006 * H, 0.02 + 0.002 * H, n=5)
    g.add(vs, fs, needle)
    bud_r = 0.06 + 0.006 * H
    vs, fs = lp.sphere((0, 0, lead_top), (bud_r, bud_r, bud_r * 1.5), seg=5, rings=3)
    g.add(vs, fs, "bud")
    if i <= 2:   # visible lateral buds on the young ones
        for a in range(3):
            ang = a * 2 * math.pi / 3 + 0.4
            p = Vector((math.cos(ang), math.sin(ang), 0)) * bud_r * 1.6 + Vector((0, 0, lead_top - bud_r * 1.2))
            vs, fs = lp.sphere(tuple(p), (bud_r * 0.6,) * 3, seg=4, rings=3)
            g.add(vs, fs, "bud")
    trunk(g, H, rt, top_tier_apex * 0.9, flare=min(1.0, (H - 6) / 30), rnd=rnd)
    ob = lp.build_object("Tree_" + name, g, PALETTE, flat_mats=(), z_range=(0, H), seed=200 + i,
                         collection=collection)
    tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    print(f"[tree] {name}: H={H} studs  width={Wc:.1f}  tiers={n_t}  tris={tris}")
    return ob


# ---------------------------------------------------------------- growth animation
def grow_animation(trees, beaver):
    scn = bpy.context.scene
    HOLD, GROW = 14, 12
    heights = [s[1] for s in STAGES]
    seg = HOLD + GROW
    total = seg * len(trees) + 10
    scn.frame_start, scn.frame_end = 0, total - 1
    cam = lp.camera("Cam_grow", (0, -60, 8), (0, 0, 5), ortho=10)
    cam.data.type = "ORTHO"
    tgt = cam.constraints[0].target

    def h_at(f):
        k = min(len(trees) - 1, f // seg)
        t = f - k * seg
        if t < HOLD or k == len(trees) - 1:
            return k, heights[k], 0.0
        u = (t - HOLD) / GROW
        e = s01(u)
        return k, lerp(heights[k], heights[k + 1], e), u

    for f in range(total):
        k, h, u = h_at(f)
        show = k + 1 if u >= 0.5 else k
        # squash & stretch: stretch while shooting up, settle with a little overshoot
        stretch = 1 + 0.10 * math.sin(math.pi * u) if u > 0 else 1.0
        t_after = (f - k * seg) if u == 0 else 99
        if 0 <= t_after < 8 and k > 0:
            stretch = 1 - 0.06 * math.sin(math.pi * t_after / 8) * (1 - t_after / 8)
        for j, ob in enumerate(trees):
            vis = j == show
            ob.hide_render = not vis
            ob.keyframe_insert("hide_render", frame=f)
            sc = h / heights[j]
            ob.scale = (sc / math.sqrt(stretch), sc / math.sqrt(stretch), sc * stretch)
            ob.keyframe_insert("scale", frame=f)
        frame_h = max(h * 1.25, 8)
        cam.data.ortho_scale = frame_h * 1.45
        cam.data.keyframe_insert("ortho_scale", frame=f)
        tgt.location = (0, 0, frame_h * 0.42)
        tgt.keyframe_insert("location", frame=f)
        cam.location = (0, -60, frame_h * 0.6)
        cam.keyframe_insert("location", frame=f)
    for ob in trees:
        for fc in ob.animation_data.action.fcurves:
            for kp in fc.keyframe_points:
                kp.interpolation = "CONSTANT" if fc.data_path == "hide_render" else "LINEAR"
    return cam


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ground = lp.setup_scene(ground_hex="#E6ECEF", ground_size=400)
    col = bpy.context.scene.collection
    trees = [build_stage(i, s, col) for i, s in enumerate(STAGES)]
    beaver = lp.append_beaver(BEAVER_BLEND, MOM_BEAVER) if os.path.exists(BEAVER_BLEND) else None

    # lineup: smallest on the left
    x = 0.0
    xs = []
    for i, ob in enumerate(trees):
        w = STAGES[i][1] * STAGES[i][3]
        x += w / 2 + 2.0
        xs.append(x)
        x += w / 2
    for ob, xx in zip(trees, xs):
        ob.location = (xx, 0, 0)
    if beaver:
        beaver.location = (-3.0, -1.0, 0)
        beaver.rotation_euler = (0, 0, math.radians(-35))

    if "design" in ARGS:
        mid = (x - 6) / 2
        side = lp.camera("Cam_lineup", (mid, -120, 22), (mid, 0, 20), ortho=(x + 6) * 1.04)
        lp.render_still(side, os.path.join(REND, "tree_lineup.png"), (1600, 900))
        p34 = lp.camera("Cam_lineup34", (mid - 30, -95, 38), (mid + 4, 0, 13), lens=38)
        lp.render_still(p34, os.path.join(REND, "tree_lineup_34.png"), (1600, 900))
        for i, (name, H, *_rest) in enumerate(STAGES):
            cx = xs[i]
            d = max(H, 6)
            cam = lp.camera("Cam_" + name, (cx - 0.9 * d, -1.6 * d, 0.7 * d), (cx, 0, 0.42 * H), lens=50)
            if beaver and i <= 1:
                beaver.location = (cx - 0.5 * H * STAGES[i][3] - 3.2, 1.0, 0)
            lp.render_still(cam, os.path.join(REND, f"tree_{i + 1}_{name.lower()}.png"), (800, 800))
        if beaver:
            beaver.location = (-3.0, -1.0, 0)

    if "grow" in ARGS:
        for ob in trees:
            ob.location = (0, 0, 0)
        if beaver:
            beaver.location = (-4.5, -3, 0)
            beaver.rotation_euler = (0, 0, math.radians(-60))
        cam = grow_animation(trees, beaver)
        folder = os.path.join(REND, "grow")
        lp.render_anim(cam, folder, (560, 640))
        lp.make_gif(folder, os.path.join(REND, "tree_grow.gif"))
        for ob in trees:
            ob.animation_data_clear()
            ob.hide_render = False
            ob.scale = (1, 1, 1)
        for ob, xx in zip(trees, xs):
            ob.location = (xx, 0, 0)

    bpy.context.scene.frame_set(0)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "tree.blend"))

    if "export" in ARGS:
        os.makedirs(EXPORT, exist_ok=True)
        if beaver:
            bpy.data.objects.remove(beaver)
        for ob in trees:
            ob.location = (0, 0, 0)
        lp.bake_palette(trees, PALETTE, os.path.join(EXPORT, "TreePaint.png"))
        for ob in trees:
            lp.export_fbx([ob], os.path.join(EXPORT, ob.name + ".fbx"))
        write_shapes()


main()
