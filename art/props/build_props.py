"""
Elf v Beavers - low-poly props: tree decorations, clubs, beaver lodge, Christmas-market carts, ground.

Run:
  /Applications/Blender.app/Contents/MacOS/Blender -b --python build_props.py -- [design] [export]

Always builds and saves props.blend next to this script.
  design : renders/*.png (one still per prop + props_sheet.png)
  export : export/<Prop>.fbx, export/PropsPaint.png (shared swatch texture), export/GroundChecker.png

Units are studs, Z up, fronts face -Y (Roblox -Z). Sizes match the gray box items they replace:
  Bulb 2.5 ball, Star ~3 wide, CandyCane 4.5 tall, Garland ring radius 1 (scaled to the tree tier),
  Stick/Club/BigClub 3.5/4.5/6.5 long (grip end at z=0), IceWand 3, TimeBomb 2.2, Coal 1.6, Axe 4 (same),
  Burrow = 24 stud dome with doors at x=+-10.5,
  carts on a 10 x 5 footprint (the shop box) facing -Y.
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

PALETTE = {
    "white":      ("#FFFFFF", 0.35),      # bulb glass: tinted per bulb in game (MeshPart.Color)
    "gold":       ("#E2B53E", 0.3),
    "gold_dark":  ("#A87A22", 0.4),
    "silver":     ("#D3D8DF", 0.25),
    "silver_dk":  ("#8E96A3", 0.3),
    "red":        ("#C8352B", 0.5),
    "red_dark":   ("#7E1A15", 0.6),
    "cane_white": ("#F4EFE6", 0.5),
    "green":      ("#2F6E3A", 0.8),
    "green_lt":   ("#4E9A4A", 0.7),
    "wood":       ("#8A5A36", 0.85),
    "wood_lt":    ("#B07A4A", 0.85),
    "wood_dark":  ("#5E3B22", 0.9),
    "wood_end":   ("#D8B07A", 0.9),
    "bark":       ("#6A4329", 0.9),
    "leather":    ("#7A3A22", 0.7),
    "twine":      ("#C9A66B", 0.9),
    "iron":       ("#4A4542", 0.45),
    "mud":        ("#6E5640", 1.0),
    "mud_dark":   ("#4C3A2A", 1.0),
    "snow":       ("#F2F5F7", 0.8),
    "hole":       ("#140E0B", 1.0),
    "lights":     ("#FFD36B", 0.3),
    "blue":       ("#3C6FB4", 0.5),
    "cream":      ("#EFE3C8", 0.7),
    "ice":        ("#A8E2FA", 0.15),     # Ice Wand crystal
    "ice_dk":     ("#5CA9DC", 0.2),
    "coal":       ("#26252A", 0.6),      # coal lumps, bomb shell
    "burlap":     ("#A88A5C", 1.0),      # coal sack
}
FLAT = ("white", "hole", "lights")


def add(g, vf, mat):
    return g.add(vf[0], vf[1], mat)


def sweep(g, pts, radius, n=6, mat="wood", stripe=None, closed=False, twist=0.0, spiky=None):
    """Tube along a polyline. radius: float or f(t). stripe(i_around, k_along) -> mat for spiral stripes.
    spiky: (r_in_factor) alternates vertex radius for tinsel."""
    pts = [Vector(p) for p in pts]
    m = len(pts)
    if stripe is SPIRAL and not twist:
        twist = 2 * math.pi / n * 0.5   # half a strip per segment: a steady 45-ish deg candy spiral
    rings = []
    prev_u = None
    for k, p in enumerate(pts):
        if closed:
            d = pts[(k + 1) % m] - pts[k - 1]
        else:
            d = pts[min(k + 1, m - 1)] - pts[max(k - 1, 0)]
        d.normalize()
        if prev_u is None:
            up = Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))
            u = up.cross(d).normalized()
        else:   # parallel transport keeps stripes from flipping
            u = (prev_u - d * prev_u.dot(d)).normalized()
        prev_u = u
        v = d.cross(u).normalized()
        t = k / max(1, m - 1)
        r = radius(t) if callable(radius) else radius
        ring = []
        for i in range(n):
            a = 2 * math.pi * i / n + twist * k
            rr = r * (spiky if (spiky and i % 2) else 1.0)
            ring.append(tuple(p + (u * math.cos(a) + v * math.sin(a)) * rr))
        rings.append(ring)
    verts = [q for r_ in rings for q in r_]
    base = g.add(verts, [], mat)
    segs = m if closed else m - 1
    for k in range(segs):
        a, b = k * n, ((k + 1) % m) * n
        for i in range(n):
            j = (i + 1) % n
            mm = stripe(i, k) if stripe else mat
            g.f.append(([base + a + i, base + a + j, base + b + j, base + b + i], mm))
    if not closed:
        for ring_i, flip in ((0, True), (m - 1, False)):
            c = sum((Vector(q) for q in rings[ring_i]), Vector()) / n
            ci = g.add([tuple(c)], [], mat) - 0
            a = base + ring_i * n
            for i in range(n):
                j = (i + 1) % n
                g.f.append(([ci, a + j, a + i] if flip else [ci, a + i, a + j], mat))


def SPIRAL(i, k, n=8):
    """Candy stripe: one red band spiralling at 45 deg (3/8 of the way round)."""
    return "red" if i % n < 3 else "cane_white"   # sweep() twists the tube so each strip spirals


def xform(sub, m):
    g = Geo()
    g.merge(sub, m)
    return g


# ================================================================= decorations
def build_bulb():
    ball = Geo()
    add(ball, lp.sphere((0, 0, 0), (1.25, 1.25, 1.25), seg=10, rings=7), "white")
    cap = Geo()
    add(cap, lp.lathe([(0.42, 1.08), (0.46, 1.2), (0.46, 1.42), (0.38, 1.5), (0.12, 1.56)], n=10), "gold")
    for k in range(10):   # crown ridges
        a = 2 * math.pi * k / 10
        p = Vector((math.cos(a) * 0.47, math.sin(a) * 0.47, 1.31))
        add(cap, lp.box(tuple(p), (0.08, 0.08, 0.22)), "gold_dark")
    pts = [(0.0, 0.0, 1.55)] + [(0.0, 0.18 * math.sin(a), 1.75 + 0.18 * math.cos(a) - 0.0)
                                for a in [math.pi * (1 - k / 8) * 1.0 for k in range(9)]]
    hook = []
    for k in range(13):   # wire loop
        a = math.pi + 2 * math.pi * k / 12
        hook.append((0, 0.17 * math.sin(a), 1.78 + 0.2 * math.cos(a) * -1))
    sweep(cap, hook, 0.035, n=4, mat="gold_dark")
    return [("Bulb", ball, None), ("Bulb_Cap", cap, "Bulb")]


def build_star():
    g = Geo()
    Ro, Ri, D = 1.55, 0.64, 0.42
    rim = []
    for k in range(10):
        a = math.pi / 2 + math.pi * k / 5
        r = Ro if k % 2 == 0 else Ri
        rim.append((r * math.cos(a), 0, r * math.sin(a)))
    verts = rim + [(0, -D, 0), (0, D, 0)]
    f, b = 10, 11
    faces = []
    for k in range(10):
        j = (k + 1) % 10
        faces.append((f, k, j))
        faces.append((b, j, k))
    add(g, (verts, faces), "gold")
    # inner bevel facets in a darker gold for the classic two-tone star
    inner = [(x * 0.45, 0, z * 0.45) for x, _, z in rim]
    for side, apex in ((-1, (0, -D * 1.02, 0)), (1, (0, D * 1.02, 0))):
        vs = [(x, side * D * 0.55 * 1.0, z) for x, _, z in inner] + [apex]
        fs = [(10, k, (k + 1) % 10) if side < 0 else (10, (k + 1) % 10, k) for k in range(0, 10, 2)]
        add(g, (vs, fs), "gold_dark")
    # tree-topper sleeve under the star
    add(g, lp.lathe([(0.0, -1.5), (0.22, -1.45), (0.3, -0.9), (0.18, -0.55)], n=8), "gold_dark")
    return [("Star", g, None)]


def build_candycane():
    g = Geo()
    pts = [(0, 0, -2.1 + 3.3 * k / 16) for k in range(17)]
    cz, R = 1.2, 0.68
    for k in range(1, 11):
        a = math.pi - math.pi * k / 10
        pts.append((0, R + R * math.cos(a), cz + R * math.sin(a)))
    pts.append((0, 2 * R, cz - 0.35))
    stripe = SPIRAL
    sweep(g, pts, 0.32, n=8, stripe=stripe)
    return [("CandyCane", g, None)]


def build_garland():
    """Unit ring (radius 1) of silver tinsel swags; the game scales it to the tier it hangs on."""
    g = Geo()
    swags, per = 7, 9
    pts = []
    for s in range(swags):
        for k in range(per):
            t = k / per
            a = 2 * math.pi * (s + t) / swags
            droop = 0.2 * math.sin(math.pi * t)
            r = 1.0 + 0.04 * math.sin(math.pi * t)
            pts.append((r * math.cos(a), r * math.sin(a), -droop))
    sweep(g, pts, 0.09, n=8, mat="silver", closed=True, twist=0.7, spiky=0.45,
          stripe=lambda i, k: "silver" if (i + k) % 3 else "silver_dk")
    for s in range(swags):   # a bead at every hanging point
        a = 2 * math.pi * s / swags
        add(g, lp.sphere((math.cos(a), math.sin(a), 0.02), (0.1,) * 3, seg=6, rings=4),
            "red" if s % 2 else "gold")
    return [("Garland", g, None)]


# ================================================================= clubs
def build_stick():
    g = Geo()
    L = 3.5
    pts = [(0, 0, 0), (0.04, 0.0, 0.9), (-0.06, 0.03, 1.8), (0.05, -0.02, 2.7), (-0.02, 0.0, L)]
    sweep(g, pts, lambda t: lerp(0.15, 0.1, t), n=6, mat="bark")
    sweep(g, [(0.0, 0.0, 2.1), (0.3, 0.05, 2.5), (0.5, 0.08, 2.95)], lambda t: lerp(0.06, 0.03, t), n=4, mat="bark")
    sweep(g, [(-0.04, 0.0, 1.5), (-0.28, -0.04, 1.75)], 0.04, n=4, mat="bark")
    for p, a in (((0.52, 0.08, 3.0), 0.5), ((0.4, 0.1, 2.78), -0.6), ((-0.02, 0, L + 0.02), 0.0)):
        leaf = [(0, 0, 0), (0.12, 0, 0.18), (0, 0, 0.42), (-0.12, 0, 0.18)]
        rot = Matrix.Rotation(a, 3, "Y")
        vs = [tuple(Vector(p) + rot @ Vector(v)) for v in leaf]
        add(g, (vs + [tuple(Vector(p) + rot @ Vector((0, 0.04, 0.18)))],
                [(0, 1, 4), (1, 2, 4), (2, 3, 4), (3, 0, 4), (0, 3, 2, 1)]), "green_lt")
    for z in (0.25, 0.45, 0.65, 0.85):   # twine grip
        add(g, lp.lathe([(0.165, z - 0.05), (0.165, z + 0.05)], n=6), "twine")
    return [("Stick", g, None)]


def build_club():
    g = Geo()
    L = 4.5
    prof = [(0.0, 0.0), (0.2, 0.0), (0.22, 0.12), (0.17, 0.25), (0.17, 1.35), (0.23, 1.6), (0.32, 2.4),
            (0.42, 3.2), (0.47, 3.85), (0.4, 4.3), (0.22, 4.48), (0.0, L)]
    rnd = random.Random(4)
    vs, fs = lp.lathe(prof, n=8, caps=(False, False))
    vs = [(x * rnd.uniform(0.92, 1.08), y * rnd.uniform(0.92, 1.08), z) for x, y, z in vs]
    add(g, (vs, fs), "wood")
    for z in [0.3 + 0.12 * k for k in range(9)]:   # red leather wrap
        add(g, lp.lathe([(0.185, z), (0.185, z + 0.07)], n=8, caps=(False, False)), "leather")
    for z, a in ((2.6, 0.3), (3.3, 2.4), (3.6, 4.4), (2.9, 5.5)):   # knots
        r = lerp(0.32, 0.47, (z - 2.4) / 1.45)
        add(g, lp.sphere((r * math.cos(a), r * math.sin(a), z), (0.11, 0.11, 0.14), seg=5, rings=3), "wood_dark")
    return [("Club", g, None)]


def build_bigclub():
    g = Geo()
    L = 6.5
    stripe = SPIRAL
    sweep(g, [(0, 0, 0.2 + 3.4 * k / 16) for k in range(17)], 0.26, n=8, stripe=stripe)   # candy-stripe grip
    add(g, lp.lathe([(0.0, 0.0), (0.36, 0.0), (0.38, 0.22), (0.26, 0.3)], n=8), "iron")   # pommel
    rnd = random.Random(8)
    head = [(0.3, 3.5), (0.75, 3.75), (0.95, 4.3), (1.0, 5.3), (0.95, 6.2), (0.75, L)]
    vs, fs = lp.lathe(head, n=9, caps=(False, True))
    vs = [(x * rnd.uniform(0.94, 1.06), y * rnd.uniform(0.94, 1.06), z) for x, y, z in vs]
    b = g.add(vs, [], "bark")
    for k, fc in enumerate(fs):
        g.f.append(([b + i for i in fc], "wood_end" if k >= (len(head) - 1) * 9 else "bark"))
    for z in (4.35, 5.95):   # iron bands
        add(g, lp.lathe([(1.0, z - 0.14), (1.06, z), (1.0, z + 0.14)], n=9, caps=(False, False)), "iron")
    for k in range(8):   # studs
        a = 2 * math.pi * k / 8 + 0.2
        z = 5.15 + (0.25 if k % 2 else -0.25)
        p = Vector((math.cos(a), math.sin(a), 0))
        add(g, lp.tube(p * 1.0 + Vector((0, 0, z)), p * 1.32 + Vector((0, 0, z)), 0.17, 0.02, n=4), "iron")
    return [("BigClub", g, None)]


# ================================================================= consumables (core loop #5)
def prism(poly_yz, x0, x1):
    """A flat plate: polygon in the YZ plane, extruded from x0 to x1."""
    n = len(poly_yz)
    vs = [(x0, y, z) for y, z in poly_yz] + [(x1, y, z) for y, z in poly_yz]
    fs = [tuple(reversed(range(n))), tuple(range(n, 2 * n))]
    for i in range(n):
        j = (i + 1) % n
        fs.append((i, j, n + j, n + i))
    return vs, fs


def build_icewand():
    """Ice Wand, 3 long: twisted dark-wood handle, silver ferrule, a hexagonal ice crystal with shards."""
    g = Geo()
    pts = [(0.03 * math.sin(k * 1.3), 0.03 * math.cos(k * 1.1), 2.0 * k / 8) for k in range(9)]
    sweep(g, pts, lambda t: lerp(0.13, 0.1, t), n=6, mat="wood_dark", twist=0.35)
    add(g, lp.sphere((0, 0, 0.02), (0.17, 0.17, 0.14), seg=6, rings=4), "silver")   # pommel
    for z in (0.35, 0.55, 0.75):   # silver grip rings
        add(g, lp.lathe([(0.14, z - 0.04), (0.14, z + 0.04)], n=6, caps=(False, False)), "silver_dk")
    add(g, lp.lathe([(0.11, 1.9), (0.2, 2.02), (0.22, 2.14), (0.16, 2.2)], n=6), "silver")   # ferrule
    crystal = [(0.0, 2.08), (0.24, 2.3), (0.29, 2.6), (0.2, 2.82), (0.0, 3.0)]
    vs, fs = lp.lathe(crystal, n=6)
    b = g.add(vs, [], "ice")
    for k, fc in enumerate(fs):   # alternate light and dark facets so it sparkles
        g.f.append(([b + i for i in fc], "ice" if k % 2 else "ice_dk"))
    for a in (0.4, 2.5, 4.6):   # small shards around the base
        d = Vector((math.cos(a), math.sin(a), 0))
        p0 = Vector((0, 0, 2.2)) + d * 0.15
        p1 = p0 + d * 0.32 + Vector((0, 0, 0.38))
        add(g, lp.tube(tuple(p0), tuple(p1), 0.08, 0.0, n=4), "ice")
    return [("IceWand", g, None)]


def build_timebomb():
    """Time Bomb, 2.2 tall: round iron shell, clock face on the front, a red bow, a lit fuse."""
    g = Geo()
    add(g, lp.sphere((0, 0, 0.85), (0.85, 0.85, 0.85), seg=10, rings=7), "coal")
    add(g, lp.lathe([(0.3, 1.55), (0.32, 1.72), (0.26, 1.84), (0.0, 1.86)], n=8), "iron")   # neck
    # clock face (front = -Y) with hands at ten to two
    add(g, lp.tube((0, -0.72, 0.9), (0, -0.86, 0.9), 0.42, 0.4, n=10), "gold")
    add(g, lp.tube((0, -0.85, 0.9), (0, -0.89, 0.9), 0.34, 0.34, n=10), "cream")
    for ang, ln in ((math.radians(-60), 0.24), (math.radians(60), 0.18)):
        tip = (math.sin(ang) * ln, -0.91, 0.9 + math.cos(ang) * ln)
        add(g, lp.tube((0, -0.91, 0.9), tip, 0.035, 0.02, n=4), "red_dark")
    for k in range(4):   # hour ticks
        a = math.pi / 2 * k
        add(g, lp.box((math.sin(a) * 0.27, -0.9, 0.9 + math.cos(a) * 0.27), (0.06, 0.03, 0.06)), "red_dark")
    # a festive red bow on the shoulder
    for side in (-1, 1):
        add(g, lp.sphere((side * 0.28, 0.22, 1.58), (0.22, 0.09, 0.15), seg=6, rings=4), "red")
    add(g, lp.sphere((0, 0.22, 1.6), (0.1, 0.1, 0.1), seg=6, rings=4), "red_dark")
    # fuse with a spark
    fuse = [(0, 0, 1.85), (0.05, 0, 1.98), (0.14, 0, 2.06), (0.24, 0, 2.08)]
    sweep(g, fuse, 0.05, n=4, mat="twine")
    for a in range(4):
        d = Vector((math.cos(a * math.pi / 2), 0, math.sin(a * math.pi / 2)))
        add(g, lp.tube((0.26, 0, 2.08), tuple(Vector((0.26, 0, 2.08)) + d * 0.14), 0.05, 0.0, n=3), "lights")
    return [("TimeBomb", g, None)]


def build_coal():
    """Coal, 1.6 tall: a burlap sack tied with twine, lumps of coal heaped out of the top."""
    g = Geo()
    rnd = random.Random(21)
    prof = [(0.0, 0.0), (0.46, 0.04), (0.58, 0.35), (0.56, 0.8), (0.44, 1.02), (0.5, 1.18), (0.42, 1.2)]
    vs, fs = lp.lathe(prof, n=9, caps=(True, False))
    vs = [(x * rnd.uniform(0.93, 1.07), y * rnd.uniform(0.93, 1.07), z) for x, y, z in vs]
    add(g, (vs, fs), "burlap")
    add(g, lp.lathe([(0.47, 0.98), (0.48, 1.06)], n=9, caps=(False, False)), "twine")
    add(g, lp.sphere((0, 0, 1.12), (0.42, 0.42, 0.14), seg=8, rings=3), "coal")   # heap inside the mouth
    for k in range(6):
        a = 2 * math.pi * k / 6 + rnd.uniform(-0.3, 0.3)
        r = 0.22 if k else 0.0
        c = (math.cos(a) * r, math.sin(a) * r, 1.22 + (0.2 if k == 0 else rnd.uniform(0.0, 0.1)))
        s = rnd.uniform(0.15, 0.22)
        add(g, lp.sphere(c, (s, s * rnd.uniform(0.8, 1.1), s * 0.85), seg=5, rings=3), "coal")
    return [("Coal", g, None)]


def build_axe():
    """Axe, 4 long: ash handle with a leather grip, iron head with a bright silver edge facing front (-Y)."""
    g = Geo()
    prof = [(0.0, 0.0), (0.17, 0.0), (0.19, 0.1), (0.14, 0.3), (0.13, 2.0), (0.15, 3.2), (0.14, 3.95), (0.0, 4.0)]
    add(g, lp.lathe(prof, n=7), "wood_lt")
    for z in [0.25 + 0.11 * k for k in range(7)]:   # leather wrap
        add(g, lp.lathe([(0.16, z), (0.16, z + 0.07)], n=7, caps=(False, False)), "leather")
    # iron head: a wedge around the handle top, back poll, then the bright edge
    add(g, prism([(0.32, 3.3), (0.32, 3.85), (-0.25, 3.92), (-0.85, 3.98), (-0.85, 3.12), (-0.25, 3.22)], -0.17, 0.17), "iron")
    add(g, prism([(-0.85, 3.12), (-0.85, 3.98), (-1.22, 4.22), (-1.25, 2.88)], -0.07, 0.07), "silver")
    add(g, lp.box((0, 0.36, 3.57), (0.3, 0.14, 0.42)), "iron_dk" if "iron_dk" in PALETTE else "iron")
    return [("Axe", g, None)]


# ================================================================= King Beaver
def build_santahat():
    """Santa hat for the King Beaver, 2 wide at the brim (base at z=0, front -Y): a red cone
    flopping over to the right, a white fur brim and pom-pom."""
    g = Geo()
    pts = [(0, 0, 0.12), (0, 0.02, 0.55), (0.04, 0.06, 0.95), (0.16, 0.1, 1.3), (0.42, 0.14, 1.5),
           (0.74, 0.16, 1.44), (0.95, 0.17, 1.2), (1.05, 0.17, 0.98)]
    sweep(g, pts, lambda t: lerp(0.86, 0.07, t ** 0.75), n=10, mat="red")
    # a darker fold where it bends over
    sweep(g, [(0.12, 0.09, 1.22), (0.3, 0.13, 1.42), (0.55, 0.15, 1.49)], lambda t: lerp(0.3, 0.2, t), n=8, mat="red_dark")
    # fluffy brim: a fat ring, lumpy
    rnd = random.Random(5)
    ring = []
    for k in range(14):
        a = 2 * math.pi * k / 14
        ring.append((math.cos(a) * 0.95, math.sin(a) * 0.95, 0.12 + rnd.uniform(-0.02, 0.03)))
    sweep(g, ring, lambda t: 0.2, n=7, mat="snow", closed=True)
    add(g, lp.sphere((1.07, 0.17, 0.86), (0.27, 0.27, 0.27), seg=8, rings=5), "snow")   # pom-pom
    return [("SantaHat", g, None)]


def build_kingdesk():
    """The King Beaver's trading desk, 8 wide x 3 deep x 3 tall, front -Y: plank top, a front
    panel for the "WE BUY TREES" sign (blank: the game writes on it), coin stacks, a ledger."""
    g = Geo()
    rnd = random.Random(31)
    W, D, H = 8.0, 3.0, 3.0
    add(g, lp.box((0, 0, H - 0.2), (W, D, 0.4), bevel=0.06), "wood")              # top
    add(g, lp.box((0, -D / 2 + 0.25, H / 2 - 0.15), (W - 0.4, 0.3, H - 0.6)), "wood_lt")  # front panel
    for x in (-W / 2 + 0.35, W / 2 - 0.35):                                        # side posts
        for y in (-D / 2 + 0.3, D / 2 - 0.3):
            add(g, lp.box((x, y, (H - 0.4) / 2), (0.5, 0.5, H - 0.4)), "wood_dark")
    add(g, lp.box((0, -D / 2 + 0.08, 0.25), (W - 0.2, 0.2, 0.3)), "wood_dark")      # kick board
    add(g, lp.box((0, -D / 2 + 0.08, H - 0.55), (W - 0.2, 0.18, 0.22)), "wood_dark")  # trim under the top
    # gold trim nails on the front panel corners
    for x in (-W / 2 + 0.7, W / 2 - 0.7):
        for z in (0.75, H - 0.85):
            add(g, lp.box((x, -D / 2 + 0.07, z), (0.14, 0.05, 0.14)), "gold")
    # coin stacks on the left
    for k, (x, y, n) in enumerate(((-3.0, -0.3, 6), (-2.45, 0.25, 4), (-2.2, -0.45, 3), (-3.1, 0.5, 2))):
        for i in range(n):
            add(g, lp.tube((x + rnd.uniform(-0.03, 0.03), y, H + i * 0.12), (x, y, H + (i + 1) * 0.12 - 0.01), 0.24, 0.24, n=10),
                "gold" if i % 2 else "gold_dark")
    # an open ledger on the right
    for side in (-1, 1):
        sub = Geo()
        add(sub, lp.box((0, 0, 0), (0.8, 1.1, 0.06)), "red_dark")
        add(sub, lp.box((0, 0, 0.06), (0.74, 1.0, 0.08)), "cream")
        g.merge(sub, Matrix.Translation(Vector((2.6 + side * 0.4, 0.1, H + 0.04))) @ Matrix.Rotation(side * 0.08, 4, "Y"))
    # a sprig of fir and a red bow on the front corner
    for a in (-0.5, 0.0, 0.5):
        d = Vector((math.cos(a + 2.6), -0.2, math.sin(a + 2.6) * 0.6))
        add(g, lp.tube((-W / 2 + 0.5, -D / 2, H - 0.3), Vector((-W / 2 + 0.5, -D / 2, H - 0.3)) + d * 0.9, 0.16, 0.03, n=5), "green")
    add(g, lp.sphere((-W / 2 + 0.5, -D / 2 - 0.1, H - 0.3), (0.18,) * 3, seg=5, rings=3), "red")
    return [("KingDesk", g, None)]


# ================================================================= burrow (beaver lodge)
def build_burrow():
    """24-stud dome of mud and sticks, snow on top, two log-framed doors facing +-X."""
    g = Geo()
    rnd = random.Random(21)
    RAD, H = 11.6, 8.2
    rings, seg = 6, 18
    prof = []
    for k in range(rings + 1):
        phi = (math.pi / 2) * k / rings
        prof.append((RAD * math.cos(phi) * (1.02 if k == 0 else 1.0), H * math.sin(phi)))
    prof[-1] = (0.0, H)
    vs, fs = lp.lathe(prof, n=seg, caps=(False, False))
    vs = [(x * rnd.uniform(0.95, 1.05), y * rnd.uniform(0.95, 1.05), z + (rnd.uniform(-0.3, 0.3) if z > 0.5 else 0))
          for x, y, z in vs]
    b = g.add(vs, [], "mud")
    for fc in fs:
        zc = sum(vs[i][2] for i in fc) / len(fc)
        g.f.append(([b + i for i in fc], "snow" if zc > H * 0.7 else ("mud_dark" if zc < 1.2 else "mud")))

    def dome_pt(theta, frac, lift=0.0):
        phi = (math.pi / 2) * frac
        r, z = RAD * math.cos(phi), H * math.sin(phi)
        n = Vector((math.cos(theta) * math.cos(phi) / RAD, math.sin(theta) * math.cos(phi) / RAD, math.sin(phi) / H)).normalized()
        return Vector((r * math.cos(theta), r * math.sin(theta), z)) + n * lift, n

    # sticks laid over the dome, avoiding the two doorways
    for _ in range(320):
        th = rnd.uniform(0, 2 * math.pi)
        fr = rnd.uniform(0.0, 0.72) ** 0.85
        if min(abs(math.atan2(math.sin(th), math.cos(th))), abs(math.atan2(math.sin(th - math.pi), math.cos(th - math.pi)))) < 0.35 and fr < 0.55:
            continue
        rad_s = rnd.uniform(0.14, 0.3)
        c, n = dome_pt(th, fr, rad_s * 0.7)
        tang = n.cross(Vector((0, 0, 1)))
        if tang.length < 1e-3:
            tang = Vector((1, 0, 0))
        tang.normalize()
        bit = n.cross(tang)
        ang = rnd.uniform(-1.2, 1.2)
        d = (tang * math.cos(ang) + bit * math.sin(ang)).normalized()
        ln = rnd.uniform(1.8, 4.2)
        p0, p1 = c - d * ln / 2, c + d * ln / 2
        mat = rnd.choice(["wood", "bark", "wood_dark", "wood_lt"])
        add(g, lp.tube(p0, p1, rad_s, rad_s * 0.85, n=5), mat)
    # base logs ringing the lodge
    for k in range(16):
        th = 2 * math.pi * (k + 0.5) / 16
        if abs(math.cos(th)) > 0.93:
            continue
        p = Vector((math.cos(th), math.sin(th), 0)) * (RAD + 0.4)
        t = Vector((-math.sin(th), math.cos(th), 0))
        r = rnd.uniform(0.4, 0.55)
        ln = rnd.uniform(3.6, 4.8)
        add(g, lp.tube(p - t * ln / 2 + Vector((0, 0, r)), p + t * ln / 2 + Vector((0, 0, r)), r, r, n=7), "bark")
    # doors at +-X: dark hole + log frame + snow on the lintel
    for s in (-1, 1):
        x = s * (RAD - 1.0)
        hole = []
        for k in range(12):
            a = math.pi * k / 11
            hole.append((x + s * 0.9, 3.3 * math.cos(a), 0.05 + 3.9 * math.sin(a)))
        hole_f = [tuple(range(12))] if s > 0 else [tuple(reversed(range(12)))]
        add(g, (hole, hole_f), "hole")
        # tunnel lining: a short dark half-tube into the mound
        add(g, lp.tube((x + s * 0.8, 0, 0.0), (x - s * 1.6, 0, 0.0), 3.6, 3.6, n=10), "hole")
        for y in (-3.6, 3.6):
            add(g, lp.tube((x + s * 1.2, y, -0.1), (x + s * 1.0, y * 0.95, 4.6), 0.5, 0.45, n=7), "bark")
        add(g, lp.tube((x + s * 1.3, -4.4, 4.5), (x + s * 1.3, 4.4, 4.5), 0.55, 0.55, n=7), "bark")
        add(g, lp.tube((x + s * 1.35, -4.2, 5.12), (x + s * 1.35, 4.2, 5.12), 0.42, 0.42, n=6), "snow")
        for y in (-4.45, 4.45):
            add(g, lp.lathe([(0.55, -0.02), (0.55, 0.02)], n=7, axis="Y", center=(x + s * 1.3, y, 4.5)), "wood_end")
    # chewed stumps and chips around the lodge (beaver work)
    for k, (th, d) in enumerate(((0.9, 15.0), (2.3, 14.2), (4.1, 15.4), (5.4, 14.6))):
        p = Vector((math.cos(th) * d, math.sin(th) * d, 0))
        h = rnd.uniform(1.0, 1.6)
        add(g, lp.lathe([(0.75, 0), (0.6, 0.15), (0.55, h)], n=7, center=tuple(p), caps=(False, False)), "bark")
        add(g, lp.lathe([(0.55, h), (0.05, h + 0.9)], n=7, center=tuple(p), caps=(False, False)), "wood_end")
        for _ in range(4):
            q = p + Vector((rnd.uniform(-1.6, 1.6), rnd.uniform(-1.6, 1.6), 0.05))
            add(g, lp.box(tuple(q), (0.35, 0.18, 0.08)), "wood_end")
    return [("Burrow", g, None)]


# ================================================================= market carts
def spoked_wheel(g, c, r, axis_y=True, spokes=8):
    """Wooden cart wheel facing +-X (axle along X)."""
    cx, cy, cz = c
    add(g, lp.lathe([(r, -0.14), (r, 0.14)], n=14, axis="X", center=c, caps=(False, False)), "wood_dark")
    add(g, lp.lathe([(r * 0.82, -0.12), (r * 0.82, 0.12)], n=14, axis="X", center=c, caps=(False, False)), "wood_dark")
    add(g, lp.lathe([(r + 0.02, -0.15), (r + 0.02, -0.1)], n=14, axis="X", center=c, caps=(False, False)), "iron")
    add(g, lp.lathe([(r * 0.2, -0.22), (r * 0.2, 0.22)], n=8, axis="X", center=c), "red")
    for k in range(spokes):
        a = 2 * math.pi * k / spokes
        d = Vector((0, math.cos(a), math.sin(a)))
        add(g, lp.tube(Vector(c) + d * r * 0.18, Vector(c) + d * r * 0.84, 0.07, 0.06, n=4), "wood")


def market_cart(kind):
    """European Christmas-market cart: wheeled wooden stall, gable roof with snow, fir garland + lights."""
    g = Geo()
    rnd = random.Random(31 if kind == "Decorations" else 32)
    W, D = 9.6, 4.6            # along X, along Y (front = -Y)
    deck = 1.5
    roof_col = "red" if kind == "Decorations" else "green"
    trim = "green" if kind == "Decorations" else "red"
    # wheels + axle beams
    for x in (-3.0, 3.0):
        for y in (-D / 2 - 0.05, D / 2 + 0.05):
            spoked_wheel(g, (x, y, 1.0), 1.0)
        add(g, lp.box((x, 0, 1.0), (0.25, D + 0.2, 0.25)), "iron")
    # pull shafts on the -X end
    for y in (-0.9, 0.9):
        add(g, lp.tube((-W / 2, y, deck - 0.1), (-W / 2 - 2.4, y * 0.6, 0.55), 0.1, 0.09, n=5), "wood_dark")
    add(g, lp.tube((-W / 2 - 2.4, -0.6, 0.55), (-W / 2 - 2.4, 0.6, 0.55), 0.09, 0.09, n=5), "wood_dark")
    # deck + body
    add(g, lp.box((0, 0, deck), (W, D, 0.3), bevel=0.05), "wood_dark")
    for k in range(9):   # plank body below the counter, front and sides
        x = -W / 2 + 0.53 + k * (W - 1.06) / 8
        add(g, lp.box((x, -D / 2 + 0.06, deck + 0.95), (1.0, 0.12, 1.6)), "wood" if k % 2 else "wood_lt")
    add(g, lp.box((0, D / 2 - 0.06, deck + 1.4), (W, 0.12, 2.5)), "wood")
    for s in (-1, 1):
        add(g, lp.box((s * (W / 2 - 0.06), 0, deck + 1.4), (0.12, D, 2.5)), "wood")
    counter_z = deck + 1.85
    add(g, lp.box((0, -D / 2 + 0.25, counter_z), (W + 0.3, 0.9, 0.2), bevel=0.05), "wood_lt")
    add(g, lp.box((0, -D / 2 - 0.02, deck + 1.55), (W + 0.2, 0.06, 0.25)), trim)
    # posts
    post_h = 5.6
    for x in (-W / 2 + 0.2, W / 2 - 0.2):
        for y in (-D / 2 + 0.2, D / 2 - 0.2):
            add(g, lp.box((x, y, deck + post_h / 2), (0.3, 0.3, post_h)), "wood_dark")
    top = deck + post_h
    # back shelf
    add(g, lp.box((0, D / 2 - 0.45, deck + 3.4), (W - 0.6, 0.7, 0.14)), "wood_lt")
    # gable roof (ridge along X), overhang, snow layer
    ov = 0.7
    rise = 1.9
    for side in (-1, 1):
        p0 = (-(W / 2 + ov), side * (D / 2 + ov), top - 0.15)
        p1 = ((W / 2 + ov), side * (D / 2 + ov), top - 0.15)
        p2 = ((W / 2 + ov), 0, top + rise)
        p3 = (-(W / 2 + ov), 0, top + rise)
        th = 0.18
        slab = [p0, p1, p2, p3] + [(x, y, z + th) for x, y, z in (p0, p1, p2, p3)]
        fs = [(0, 1, 2, 3), (4, 7, 6, 5), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)]
        add(g, (slab, fs if side < 0 else [tuple(reversed(f)) for f in fs]), roof_col)
        # snow: a lumpy slab on top, a bit short of the eave
        sn = [(x, y * 0.92, z + th + 0.02) for x, y, z in (p0, p1)] + [(x, y, z + th + 0.02) for x, y, z in (p2, p3)]
        bumps = 7
        verts, faces = [], []
        for k in range(bumps + 1):
            t = k / bumps
            a = Vector(sn[0]).lerp(Vector(sn[1]), t)
            b = Vector(sn[3]).lerp(Vector(sn[2]), t)
            hgt = 0.28 + 0.12 * math.sin(k * 1.7) + rnd.uniform(-0.04, 0.04)
            verts += [tuple(a), tuple(b), tuple(a + Vector((0, 0, hgt))), tuple(b + Vector((0, 0, hgt)))]
        for k in range(bumps):
            i, j = 4 * k, 4 * (k + 1)
            faces += [(i + 2, j + 2, j + 3, i + 3), (i, j, j + 2, i + 2), (i + 1, i + 3, j + 3, j + 1)]
        faces += [(0, 2, 3, 1), (4 * bumps, 4 * bumps + 1, 4 * bumps + 3, 4 * bumps + 2)]
        if side > 0:
            faces = [tuple(reversed(f)) for f in faces]
        add(g, (verts, faces), "snow")
    # gable triangles + sign medallion
    for s in (-1, 1):
        x = s * (W / 2 + 0.02)
        tri = [(x, -D / 2, top), (x, D / 2, top), (x, 0, top + rise - 0.1)]
        add(g, (tri, [(0, 1, 2) if s > 0 else (2, 1, 0)]), "wood")
    # front sign board above the opening
    add(g, lp.box((0, -D / 2 - 0.1, top + 0.15), (4.2, 0.16, 0.9), bevel=0.08), "cream")
    add(g, lp.box((0, -D / 2 - 0.05, top + 0.15), (4.5, 0.12, 1.1), bevel=0.08), trim)
    # fir garland swags + lights along the front eave
    y_e = -(D / 2 + ov) + 0.1
    z_e = top - 0.25
    pts = []
    swags = 5
    for k in range(swags * 8 + 1):
        t = k / (swags * 8)
        x = -(W / 2 + ov) + (W + 2 * ov) * t
        sag = 0.45 * abs(math.sin(math.pi * swags * t))
        pts.append((x, y_e, z_e - sag))
    sweep(g, pts, 0.2, n=6, mat="green", twist=0.9, spiky=0.55)
    for k in range(1, len(pts) - 1, 2):
        p = Vector(pts[k]) + Vector((0, -0.12, -0.18))
        add(g, lp.sphere(tuple(p), (0.11, 0.11, 0.15), seg=5, rings=3), "lights")
    for k in range(swags + 1):
        x = -(W / 2 + ov) + (W + 2 * ov) * k / swags
        add(g, lp.sphere((x, y_e - 0.15, z_e + 0.05), (0.22, 0.15, 0.22), seg=6, rings=4), "red")
    # lantern hanging inside
    add(g, lp.box((0, 0, top - 0.75), (0.45, 0.45, 0.6), bevel=0.06), "lights")
    add(g, lp.box((0, 0, top - 0.4), (0.55, 0.55, 0.1)), "iron")
    add(g, lp.tube((0, 0, top - 0.35), (0, 0, top + 0.2), 0.03, 0.03, n=4), "iron")

    # ------------------------------------------------- goods
    cz = counter_z + 0.1
    if kind == "Decorations":
        cols = ["red", "gold", "blue", "silver", "green_lt"]
        # pyramid of bulbs on the counter
        for layer, n in enumerate((5, 4, 3)):
            for k in range(n):
                x = -3.6 + (k - (n - 1) / 2) * 0.62
                y = -D / 2 + 0.25 + (0.0 if layer == 0 else 0.0)
                add(g, lp.sphere((x, y, cz + 0.3 + layer * 0.5), (0.3,) * 3, seg=7, rings=5), cols[(k + layer) % 5])
        # candy canes in a bucket
        add(g, lp.lathe([(0.45, cz), (0.55, cz + 0.8)], n=8, center=(-0.6, -D / 2 + 0.3, 0), caps=(True, False)), "silver_dk")
        stripe = SPIRAL
        for k, (dx, dy, lean) in enumerate(((-0.2, 0, -0.15), (0.15, 0.1, 0.1), (0.0, -0.15, 0.0))):
            base = Vector((-0.6 + dx, -D / 2 + 0.3 + dy, cz + 0.2))
            pts = [base + Vector((lean * t, 0, 1.6 * t)) for t in (0, 0.33, 0.66, 1.0)]
            tip = pts[-1]
            for j in range(1, 7):
                a = math.pi - math.pi * j / 6
                pts.append(tip + Vector((0.28 + 0.28 * math.cos(a), 0, 0.28 * math.sin(a))))
            sweep(g, pts, 0.09, n=6, stripe=stripe)
        # gift-wrapped stars / garland coil on the counter
        for k in range(3):
            x = 1.6 + k * 1.1
            p = Vector((x, -D / 2 + 0.3, cz + 0.62))
            rim = []
            for j in range(10):
                a = math.pi / 2 + math.pi * j / 5
                r = 0.55 if j % 2 == 0 else 0.23
                rim.append(tuple(p + Vector((r * math.cos(a), 0, r * math.sin(a)))))
            vs = rim + [tuple(p + Vector((0, -0.15, 0))), tuple(p + Vector((0, 0.15, 0)))]
            fs = [(10, j, (j + 1) % 10) for j in range(10)] + [(11, (j + 1) % 10, j) for j in range(10)]
            add(g, (vs, fs), "gold")
        # back shelf: more bulbs, a garland swag
        for k in range(9):
            add(g, lp.sphere((-3.8 + k * 0.95, D / 2 - 0.45, deck + 3.75), (0.3,) * 3, seg=7, rings=5), cols[k % 5])
        pts = [(-4.4 + 8.8 * t, D / 2 - 0.2, deck + 4.6 - 0.4 * abs(math.sin(math.pi * 3 * t))) for t in [k / 24 for k in range(25)]]
        sweep(g, pts, 0.1, n=6, mat="silver", twist=0.9, spiky=0.5)
        # big hanging ornaments under the eave
        for x, c in ((-3.2, "gold"), (3.2, "blue")):
            add(g, lp.tube((x, -D / 2 + 0.2, top - 0.2), (x, -D / 2 + 0.2, top - 0.9), 0.02, 0.02, n=4), "iron")
            add(g, lp.sphere((x, -D / 2 + 0.2, top - 1.3), (0.4,) * 3, seg=8, rings=6), c)
            add(g, lp.lathe([(0.14, top - 0.95), (0.14, top - 0.85)], n=6, center=(x, -D / 2 + 0.2, 0)), "gold")
    else:
        # barrel of sticks
        bx, by = -3.4, -D / 2 + 0.6
        add(g, lp.lathe([(0.55, cz - 0.1), (0.68, cz + 0.6), (0.55, cz + 1.3)], n=10, center=(bx, by, 0),
                        caps=(True, False)), "wood")
        for z in (0.1, 1.1):
            add(g, lp.lathe([(0.6 + 0.04, cz + z), (0.6 + 0.04, cz + z + 0.1)], n=10, center=(bx, by, 0),
                            caps=(False, False)), "iron")
        for k in range(6):
            a = 2 * math.pi * k / 6
            p0 = Vector((bx + 0.25 * math.cos(a), by + 0.25 * math.sin(a), cz + 0.5))
            p1 = p0 + Vector((0.3 * math.cos(a), 0.3 * math.sin(a), 1.9 + 0.2 * (k % 2)))
            add(g, lp.tube(p0, p1, 0.07, 0.05, n=4), "bark")
        # clubs laid on the counter
        for k, x in enumerate((-1.4, -0.4, 0.6)):
            p0 = Vector((x, -D / 2 + 0.35, cz + 0.15))
            p1 = p0 + Vector((0.45, 0.0, 0.0)) + Vector((0, 0, 0))
            add(g, lp.tube(p0 + Vector((-0.6, 0, 0)), p0 + Vector((0.2, 0, 0)), 0.1, 0.12, n=6), "leather")
            add(g, lp.tube(p0 + Vector((0.2, 0, 0)), p0 + Vector((0.95, 0, 0.05)), 0.14, 0.26, n=7), "wood")
        # wall rack with crossed big clubs
        for s in (-1, 1):
            p0 = Vector((1.8 - s * 1.2, D / 2 - 0.35, deck + 1.6))
            p1 = Vector((1.8 + s * 1.2, D / 2 - 0.35, deck + 4.6))
            d = (p1 - p0).normalized()
            stripe = SPIRAL
            sweep(g, [p0 + d * (1.6 * t) for t in (0, 0.25, 0.5, 0.75, 1.0)], 0.12, n=6, stripe=stripe)
            add(g, lp.tube(p0 + d * 1.6, p1, 0.2, 0.42, n=7), "bark")
            add(g, lp.tube(p1 - d * 0.5, p1 - d * 0.35, 0.47, 0.47, n=7), "iron")
        # pegboard with sticks on the back wall, left side
        for k in range(4):
            x = -3.6 + k * 0.55
            add(g, lp.tube((x, D / 2 - 0.25, deck + 2.0), (x + 0.12, D / 2 - 0.25, deck + 4.6), 0.07, 0.05, n=4), "bark")
        # shield-free elf flair: crossed candy-cane sign arms above the gable
        add(g, lp.box((0, D / 2 - 0.45, deck + 3.45), (2.0, 0.6, 0.18)), "wood_lt")
    return [(kind + "Cart", g, None)]


# ================================================================= signage
# Leaderboard plank layout, shared with src/server/Leaderboards.luau (Blender z = Roblox y,
# relative to the board centre; the board part is 2 x 20 x 28 studs, text on its -X face).
LB_PLANK_TOP, LB_PLANK_H, LB_GAP, LB_ROWS = 6.9, 1.5, 0.18, 8
LB_HEAD_LO, LB_HEAD_HI = 7.35, 9.35


def snow_cap(g, x0, x1, y0, y1, z, rnd, bumps=6, h=0.35, axis="y"):
    """Lumpy snow slab on top of a horizontal edge running along `axis`."""
    verts, faces = [], []
    for k in range(bumps + 1):
        t = k / bumps
        hh = h * (0.75 + 0.5 * abs(math.sin(k * 1.9))) + rnd.uniform(-0.05, 0.05)
        if axis == "y":
            y = lerp(y0, y1, t)
            verts += [(x0, y, z), (x1, y, z), (x0 - 0.05, y, z + hh * 0.7), (x1 + 0.05, y, z + hh * 0.7), ((x0 + x1) / 2, y, z + hh)]
        else:
            x = lerp(x0, x1, t)
            verts += [(x, y0, z), (x, y1, z), (x, y0 - 0.05, z + hh * 0.7), (x, y1 + 0.05, z + hh * 0.7), (x, (y0 + y1) / 2, z + hh)]
    for k in range(bumps):
        i, j = 5 * k, 5 * (k + 1)
        faces += [(i, j, j + 2, i + 2), (i + 2, j + 2, j + 4, i + 4), (i + 4, j + 4, j + 3, i + 3), (i + 3, j + 3, j + 1, i + 1)]
    faces += [(0, 2, 4, 3, 1), (5 * bumps, 5 * bumps + 1, 5 * bumps + 3, 5 * bumps + 4, 5 * bumps + 2)]
    add(g, (verts, faces), "snow")


def build_leaderboard():
    """Christmas-market notice board: nailed planks between two log posts, arched header, snow,
    fir garland with lights. Text (SurfaceGui) sits on the +X face (Roblox -X / Left)."""
    g = Geo()
    rnd = random.Random(41)
    W = 12.6
    # posts
    for y in (-13.3, 13.3):
        add(g, lp.tube((0.2, y, -10.0), (0.2, y, 9.6), 0.8, 0.72, n=8), "bark")
        add(g, lp.lathe([(0.72, 9.6), (0.6, 9.9), (0.0, 10.15)], n=8, center=(0.2, y, 0)), "snow")
        add(g, lp.sphere((0.6, y, -9.9), (1.4, 1.6, 0.55), seg=8, rings=4), "snow")   # drift at the foot
    # back battens + cross brace
    for y in (-8.0, 8.0):
        add(g, lp.box((0.25, y, 0.3), (0.5, 0.9, 15.2)), "wood_dark")
    # planks, one per leaderboard row, nailed at both ends
    for k in range(LB_ROWS):
        top = LB_PLANK_TOP - k * (LB_PLANK_H + LB_GAP)
        zc = top - LB_PLANK_H / 2
        sub = Geo()
        L = 2 * W + rnd.uniform(-0.3, 0.3)
        add(sub, lp.box((0, 0, 0), (0.42, L, LB_PLANK_H), bevel=0.06), "wood" if k % 2 else "wood_lt")
        for yy in (-L / 2 + 0.45, L / 2 - 0.45):
            for dz in (-0.38, 0.38):
                add(sub, lp.box((0.23, yy, dz), (0.06, 0.16, 0.16)), "iron")
        m = Matrix.Translation(Vector((0.72, rnd.uniform(-0.15, 0.15), zc))) @ Matrix.Rotation(rnd.uniform(-0.012, 0.012), 4, "X")
        g.merge(sub, m)
    # arched header sign, on two short uprights
    for y in (-6.5, 6.5):
        add(g, lp.box((0.65, y, (LB_PLANK_TOP + LB_HEAD_LO) / 2 + 0.2), (0.4, 0.7, LB_HEAD_LO - LB_PLANK_TOP + 0.9)), "wood_dark")
    pts_top = []
    n = 12
    for k in range(n + 1):
        t = k / n
        y = lerp(-9.6, 9.6, t)
        pts_top.append((y, LB_HEAD_HI + 0.55 * math.sin(math.pi * t)))
    front = [(0.95, y, z) for y, z in pts_top] + [(0.95, 9.6, LB_HEAD_LO), (0.95, -9.6, LB_HEAD_LO)]
    back = [(0.45, y, z) for _, y, z in front]
    m = len(front)
    faces = [tuple(range(m))[::-1] if False else tuple(range(m)), tuple(m + i for i in reversed(range(m)))]
    for i in range(m):
        j = (i + 1) % m
        faces.append((i, m + i, m + j, j))
    add(g, (front + back, faces), "red")
    inset = [(0.97, y * 0.95, LB_HEAD_LO + 0.12 + (z - LB_HEAD_LO) * 0.9) for _, y, z in front]
    add(g, (inset, [tuple(range(m))]), "cream")
    for k in range(n):   # snow along the arch
        y0, z0 = pts_top[k]
        y1, z1 = pts_top[k + 1]
        hh = 0.3 + 0.12 * math.sin(k * 2.1)
        add(g, ([(0.4, y0, z0), (1.0, y0, z0), (1.0, y1, z1), (0.4, y1, z1),
                 (0.45, y0, z0 + hh), (0.95, y0, z0 + hh), (0.95, y1, z1 + hh), (0.45, y1, z1 + hh)],
                [(0, 1, 2, 3), (4, 7, 6, 5), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)]), "snow")
    # snow on the top plank and the header's shoulders
    snow_cap(g, 0.5, 0.95, -12.6, 12.6, LB_PLANK_TOP, rnd, bumps=10, h=0.3)
    # fir garland under the header + lights + bows
    pts = []
    sw = 4
    for k in range(sw * 8 + 1):
        t = k / (sw * 8)
        y = lerp(-13.0, 13.0, t)
        pts.append((1.15, y, LB_HEAD_LO - 0.05 - 0.5 * abs(math.sin(math.pi * sw * t))))
    sweep(g, pts, 0.24, n=6, mat="green", twist=0.9, spiky=0.55)
    for k in range(1, len(pts) - 1, 2):
        add(g, lp.sphere(tuple(Vector(pts[k]) + Vector((0.15, 0, -0.22))), (0.12, 0.12, 0.16), seg=5, rings=3),
            "lights" if k % 4 == 1 else "red")
    for y in (-13.0, 0.0, 13.0):
        z = LB_HEAD_LO - 0.05 if y else LB_HEAD_HI + 0.75
        for s_ in (-1, 1):
            add(g, lp.tube((1.2, y, z), (1.25, y + s_ * 0.55, z + 0.3), 0.08, 0.2, n=4), "red")
        add(g, lp.sphere((1.25, y, z), (0.16,) * 3, seg=5, rings=3), "red_dark")
    return [("Leaderboard", g, None)]


def build_plotsign():
    """Little wooden name sign stuck in the snow by each plot. Front = -Y (Roblox -Z)."""
    g = Geo()
    rnd = random.Random(43)
    add(g, lp.tube((0, 0.2, -0.6), (0, 0.2, 3.3), 0.2, 0.17, n=6), "bark")
    for k, (z, mat) in enumerate(((2.75, "wood_lt"), (1.95, "wood"))):
        sub = Geo()
        add(sub, lp.box((0, 0, 0), (4.6 + rnd.uniform(-0.1, 0.1), 0.22, 0.78), bevel=0.05), mat)
        for x in (-2.05, 2.05):
            add(sub, lp.box((x, -0.12, 0), (0.12, 0.05, 0.12)), "iron")
        g.merge(sub, Matrix.Translation(Vector((0, 0, z))) @ Matrix.Rotation(rnd.uniform(-0.03, 0.03), 4, "Y"))
    snow_cap(g, -2.3, 2.3, -0.11, 0.11, 3.14, rnd, bumps=7, h=0.22, axis="x")
    add(g, lp.sphere((0, 0.2, -0.05), (0.7, 0.7, 0.25), seg=7, rings=4), "snow")
    # sprig of fir + red bow on the top corner
    for a in (-0.5, 0.0, 0.5):
        d = Vector((math.cos(a + 2.4), -0.15, math.sin(a + 2.4)))
        add(g, lp.tube((-1.9, -0.2, 3.1), Vector((-1.9, -0.2, 3.1)) + d * 0.7, 0.13, 0.03, n=5), "green")
    add(g, lp.sphere((-1.9, -0.28, 3.12), (0.13,) * 3, seg=5, rings=3), "red")
    return [("PlotSign", g, None)]


# ================================================================= ground
def checker_png(path, a="#7C8187", b="#2C2E33", px=256):
    img = bpy.data.images.new("GroundChecker", px, px)
    ca = [c for c in lp.lin(a)[:3]]
    cb = [c for c in lp.lin(b)[:3]]
    # Roblox wants sRGB in the file; images.new is linear float -> write sRGB values directly
    def srgb(hexc):
        h = hexc.lstrip("#")
        return [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    ca, cb = srgb(a), srgb(b)
    data = []
    half = px // 2
    for y in range(px):
        for x in range(px):
            c = ca if ((x // half) + (y // half)) % 2 == 0 else cb
            data += [c[0], c[1], c[2], 1.0]
    img.pixels = data
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    print("[export] wrote", path)


# ================================================================= main
BUILDERS = [build_bulb, build_star, build_candycane, build_garland, build_stick, build_club, build_bigclub,
            build_burrow, lambda: market_cart("Decorations"), lambda: market_cart("Weapons"),
            build_leaderboard, build_plotsign, build_icewand, build_timebomb, build_coal, build_axe,
            build_santahat, build_kingdesk]


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    lp.setup_scene(ground_hex="#E6ECEF", ground_size=300)
    col = bpy.context.scene.collection
    objs = {}
    groups = []
    for b in BUILDERS:
        items = b()
        names = []
        for name, geo, parent in items:
            zs = [v.z for v in geo.v]
            ob = lp.build_object(name, geo, PALETTE, flat_mats=FLAT, z_range=(min(zs), max(zs)), collection=col)
            if parent:
                ob.parent = objs[parent]
            objs[name] = ob
            names.append(name)
            tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
            dims = ob.dimensions
            print(f"[props] {name}: tris={tris} size=({dims.x:.2f}, {dims.y:.2f}, {dims.z:.2f})")
        groups.append(names)
    # preview tint for the bulb glass (the game colours it per bulb)
    objs["Bulb"].data.materials[0].node_tree.nodes["Mix"].inputs["A"].default_value = lp.lin("#C8352B")

    if "design" in ARGS:
        # small items in a row, big ones by themselves
        small = ["Bulb", "Star", "CandyCane", "Garland", "Stick", "Club", "BigClub"]
        x = 0
        for n in small:
            objs[n].location = (x, 0, 2.2 if n in ("Bulb", "Star", "CandyCane", "Garland") else 0)
            x += 3.4
        objs["Garland"].scale = (1.4, 1.4, 1.4)
        objs["Burrow"].location = (0, 40, 0)
        objs["DecorationsCart"].location = (-8, -30, 0)
        objs["WeaponsCart"].location = (8, -30, 0)
        cam = lp.camera("Cam_small", (10, -16, 7), (10.2, 0, 2.3), lens=40)
        lp.render_still(cam, os.path.join(REND, "props_decor_clubs.png"), (1600, 800))
        for n, loc, tgt in (("Bulb", (-1.8, -4, 3.6), (0, 0, 2.4)), ("Star", (3.4 - 1.5, -4.6, 3.2), (3.4, 0, 2.2)),
                            ("CandyCane", (6.8 - 2.5, -6, 3.0), (6.8, 0, 2.2)), ("Garland", (10.2 - 2, -4.6, 4.2), (10.2, 0, 2.0)),
                            ("BigClub", (20.4 - 3.5, -7.5, 4.0), (19.2, 0, 3.0))):
            lp.render_still(lp.camera("Cam_" + n, loc, tgt, lens=50), os.path.join(REND, f"prop_{n.lower()}.png"), (700, 700))
        lp.render_still(lp.camera("Cam_burrow", (-20, 14, 14), (0, 40, 3), lens=35), os.path.join(REND, "prop_burrow.png"), (1200, 800))
        lp.render_still(lp.camera("Cam_burrow_door", (24, 32, 5), (10, 40, 2.5), lens=35), os.path.join(REND, "prop_burrow_door.png"), (1000, 700))
        lp.render_still(lp.camera("Cam_carts", (-4, -52, 12), (0, -30, 3.5), lens=40), os.path.join(REND, "prop_carts.png"), (1400, 800))
        lp.render_still(lp.camera("Cam_deco_cart", (-12, -41, 5), (-8, -30, 3.2), lens=45), os.path.join(REND, "prop_decorations_cart.png"), (1000, 800))
        lp.render_still(lp.camera("Cam_weap_cart", (12, -41, 5), (8, -30, 3.2), lens=45), os.path.join(REND, "prop_weapons_cart.png"), (1000, 800))
        # the shop consumables, in a row
        for k, n in enumerate(("IceWand", "TimeBomb", "Coal", "Axe")):
            objs[n].location = (-30 + k * 2.6, 0, 0)
        lp.render_still(lp.camera("Cam_consumables", (-25.5, -15, 4.2), (-26.1, 0, 1.9), lens=38),
                        os.path.join(REND, "props_consumables.png"), (1400, 800))
        objs["SantaHat"].location = (-42, 0, 0)
        objs["KingDesk"].location = (-48, 0, 0)
        lp.render_still(lp.camera("Cam_king", (-45, -17, 7), (-45.5, 0, 1.6), lens=40), os.path.join(REND, "props_king.png"), (1400, 800))
        lp.render_still(lp.camera("Cam_hat", (-43.5, -4.5, 2.4), (-41.6, 0, 0.8), lens=45), os.path.join(REND, "prop_santahat.png"), (800, 700))
        objs["Leaderboard"].location = (30, 0, 10)
        objs["PlotSign"].location = (30, -20, 0.0)
        lp.render_still(lp.camera("Cam_lb", (72, -16, 13), (30, 0, 8), lens=40), os.path.join(REND, "prop_leaderboard.png"), (1200, 900))
        lp.render_still(lp.camera("Cam_sign", (33, -28, 3.5), (30, -20, 1.9), lens=45), os.path.join(REND, "prop_plotsign.png"), (900, 700))
        for o in objs.values():
            if o.parent is None:
                o.location = (0, 0, 0)
                o.scale = (1, 1, 1)

    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "props.blend"))

    if "export" in ARGS:
        os.makedirs(EXPORT, exist_ok=True)
        allm = list(objs.values())
        lp.bake_palette(allm, PALETTE, os.path.join(EXPORT, "PropsPaint.png"), flat_mats=FLAT)
        for names in groups:
            obs = [objs[n] for n in names]
            lp.export_fbx(obs, os.path.join(EXPORT, names[0] + ".fbx"))
        checker_png(os.path.join(EXPORT, "GroundChecker.png"))


main()
