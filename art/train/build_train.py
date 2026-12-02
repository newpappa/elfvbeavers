"""
Elf v Beavers - low-poly Christmas steam train (engine + present gondola + caboose) and ring track.

Run:
  /Applications/Blender.app/Contents/MacOS/Blender -b --python build_train.py -- [design] [loop] [rods] [export]

Always builds and saves train.blend (animated: one lap = 96 frames @ 24 fps).
  design : stills in renders/ (train_34.png, engine_*.png, cars_34.png)
  loop   : renders/train_loop.gif - full-speed lap around the ring (Config.TrainSpeed ~18 studs/s)
  rods   : renders/train_rods.gif - slow-motion side close-up of the driving wheels and rods
  export : export/{Engine,Car1,Car2,Track}.fbx + TrainPaint.png at rest (no animation); exits before animating

Units are studs. Track centreline radius = Config.TrainRadius (12). Vehicles face -Y, Z up,
origin on the rail-top plane midway between the vehicle's pivots.

Motion research (see README.md):
  * Wheels roll without slipping: spin = distance / wheel radius. Wheel sizes are picked so every
    wheel turns a whole number of times per lap (driver r .75 -> 16 turns, pilot .375 -> 32,
    car .5 -> 24), so the lap loops seamlessly.
  * Steam drivers are tied by a coupling (side) rod pinned at the same crank angle on every
    driver: the rod never rotates, it translates around a circle the size of the crank throw.
  * The main rod links the crank pin to a crosshead that slides straight in its guides, so the
    piston motion is not a pure sine (it lingers at front dead centre).
  * Left and right cranks are "quartered" (90 deg apart) so the engine can always start.
  * Two double-acting cylinders exhaust 4 times per driver turn: one puff per chuff.
  * Wheel treads are coned and flanged on the inside; on a curve a rigid wheelbase sits as a chord
    and each car's two bogies swivel to stay tangent to the rail.
"""
import bpy, math, os, sys, random
from mathutils import Vector, Matrix, Euler

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(HERE, "..", "common"))
import lowpoly as lp  # noqa: E402
from lowpoly import Geo, lerp, s01  # noqa: E402

ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
REND = os.path.join(HERE, "renders")
EXPORT = os.path.join(HERE, "export")
BEAVER_BLEND = os.path.join(HERE, "..", "beaver", "beaver.blend")

R = 12.0            # track centreline radius (Config.TrainRadius)
HALF_G = 1.2        # rail centre offset (gauge 2.4)
RAIL_TOP = 0.40     # rail head height above ground (ties on the ground, rails on the ties)
LAP = 96            # frames per lap @ 24 fps -> 18.8 studs/s
FPS = 24
DRV_R, PILOT_R, CAR_R = 0.75, 0.375, 0.5
CRANK = 0.40        # crank throw
MAIN_ROD = 2.2
X_ROD, X_MAIN = 1.52, 1.66   # coupling rod plane, main rod / crosshead plane
DRIVERS = (-1.25, 0.35, 1.95)
MAIN_Y = DRIVERS[1]
PILOT_Y = -3.3

PALETTE = {
    "red":        ("#B3261E", 0.55),
    "red_dark":   ("#7E1A15", 0.6),
    "green":      ("#2E6B45", 0.5),
    "green_dark": ("#1E4630", 0.6),
    "black":      ("#26211F", 0.55),
    "iron":       ("#3D3734", 0.45),
    "brass":      ("#D9A441", 0.3),
    "cream":      ("#EFE3C8", 0.7),
    "window":     ("#FFCF73", 0.4, 1.6),
    "lamp":       ("#FFE6A8", 0.2, 6.0),
    "wood":       ("#8A5A36", 0.9),
    "wood_dark":  ("#5E3B22", 0.9),
    "rail":       ("#6B4E3D", 0.7),
    "rail_top":   ("#B9B4AE", 0.25),
    "ballast":    ("#8E877C", 1.0),
    "gift_red":   ("#C8352B", 0.6),
    "gift_blue":  ("#3C6FB4", 0.6),
    "gift_white": ("#F1ECE2", 0.6),
    "gift_gold":  ("#E2B53E", 0.35),
    "gift_green": ("#4E9A4A", 0.6),
    "steam":      ("#F5F2EC", 1.0),
}
FLAT = ("window", "lamp", "steam")


def add(g, vf, mat):
    return g.add(vf[0], vf[1], mat)


# ---------------------------------------------------------------- wheels
def wheel(g, side, r, n, driver=False, pin_ang=None):
    """One flanged wheel at x = side*HALF_G, axle along X. side = +1 right, -1 left."""
    xi, xo = 0.12, 0.14           # inner / outer face offsets from rail centre
    prof = [(r * 0.86, -xi - 0.06), (r + 0.09, -xi - 0.06), (r + 0.09, -xi), (r, -xi + 0.02),
            (r, xo), (r * 0.82, xo)]
    vs, fs = lp.lathe(prof, n=n, axis="X", off=math.pi / n)
    vs = [(side * (HALF_G + x), y, z) for x, y, z in vs]
    b = g.add(vs, [], "iron")
    bands = len(prof) - 1
    for k, fc in enumerate(fs):
        if k < bands * n:
            mat = "black" if k // n in (1, 2) else "iron"
        else:
            mat = "red" if k >= bands * n + n else "iron"
        g.f.append(([b + i for i in fc], mat))
    xf = side * (HALF_G + xo)
    # hub
    vs, fs = lp.lathe([(r * 0.22, 0), (r * 0.18, 0.06)], n=6, axis="X")
    add(g, ([(xf + side * x, y, z) for x, y, z in vs], fs), "brass")
    # spokes, slightly proud of the wheel face
    sp = 8 if driver else 6
    for k in range(sp):
        a = 2 * math.pi * (k + 0.5) / sp
        d = Vector((0, math.cos(a), math.sin(a)))
        p0 = Vector((xf + side * 0.02, 0, 0)) + d * r * 0.22
        p1 = Vector((xf + side * 0.02, 0, 0)) + d * r * 0.8
        add(g, lp.tube(p0, p1, r * 0.07, r * 0.05, n=4), "red_dark")
    if driver and pin_ang is not None:
        # counterweight crescent opposite the crank pin
        cw = []
        a0 = pin_ang + math.pi
        for k in range(7):
            a = a0 + math.radians(-55 + 110 * k / 6)
            cw.append((math.cos(a), math.sin(a)))
        ring_o = [(xf + side * 0.03, r * 0.8 * c, r * 0.8 * s) for c, s in cw]
        ring_i = [(xf + side * 0.03, r * 0.45 * c, r * 0.45 * s) for c, s in reversed(cw)]
        outline = ring_o + ring_i
        front = [(x + side * 0.05, y, z) for x, y, z in outline]
        m = len(outline)
        faces = [tuple(range(m)), tuple(m + i for i in reversed(range(m)))]
        for i in range(m):
            j = (i + 1) % m
            faces.append((i, j, m + j, m + i))
        add(g, (outline + front, faces), "red")
        # crank pin boss
        pin = Vector((0, CRANK * math.cos(pin_ang), CRANK * math.sin(pin_ang)))
        add(g, lp.tube(Vector((xf, 0, 0)) + pin, Vector((side * (X_MAIN + 0.12), 0, 0)) + pin, 0.09, 0.09, n=6), "brass")


def wheelset(r, n, driver=False):
    g = Geo()
    # left crank at 0 rad, right leads by 90 deg (quartering)
    wheel(g, -1, r, n, driver, 0.0 if driver else None)
    wheel(g, 1, r, n, driver, math.pi / 2 if driver else None)
    add(g, lp.tube((-HALF_G, 0, 0), (HALF_G, 0, 0), 0.1, 0.1, n=6), "iron")
    return g


def obj(name, g, parent=None, loc=(0, 0, 0), zr=None, col=None):
    ob = lp.build_object(name, g, PALETTE, flat_mats=FLAT, z_range=zr, collection=col)
    ob.location = loc
    if parent:
        ob.parent = parent
    return ob


# ---------------------------------------------------------------- engine
def roof(g, y0, y1, half_w, z, rise, th, mat, n=7):
    top = [(-half_w + 2 * half_w * i / (n - 1)) for i in range(n)]
    sec = [(x, z + rise * (1 - (x / half_w) ** 2)) for x in top]
    sec_b = [(x, zz - th) for x, zz in reversed(sec)]
    prof = sec + sec_b
    rings = [[(x, y, zz) for x, zz in prof] for y in (y0, y1)]
    vs, fs = lp.loft(rings, True, True)
    add(g, (vs, [tuple(reversed(f)) for f in fs]), mat)


def build_engine(col):
    g = Geo()
    zA = DRV_R
    # frame and running boards
    add(g, lp.box((0, -0.5, 1.05), (1.7, 6.2, 0.5)), "black")
    for s in (-1, 1):
        add(g, lp.box((s * 1.55, -0.85, 1.62), (0.55, 3.6, 0.1)), "black")
        add(g, lp.box((s * 1.83, -0.85, 1.52), (0.06, 3.6, 0.22)), "brass")
    # buffer beam + cowcatcher
    add(g, lp.box((0, -3.05, 1.15), (3.3, 0.35, 0.5), bevel=0.06), "red")
    cc = [(-1.45, -3.2, 0.95), (1.45, -3.2, 0.95), (1.45, -3.2, 0.12), (-1.45, -3.2, 0.12),
          (0, -4.05, 0.12), (0, -3.6, 0.95)]
    add(g, (cc, [(0, 3, 2, 1), (3, 0, 5, 4), (1, 2, 4, 5), (2, 3, 4), (0, 1, 5)]), "red")
    for k in range(5):   # slats
        t = (k + 0.5) / 5
        for s in (-1, 1):
            p0 = Vector((s * 1.45 * (1 - t), -3.2 - 0.85 * t, 0.12))
            add(g, lp.tube(p0 + Vector((0, 0.02, 0)), p0 + Vector((0, 0.22 - 0.07, 0.83)) * 1.0, 0.05, 0.05, n=4),
                "red_dark")
    # boiler (slightly pudgy) + smokebox
    prof = [(0.98, -2.0), (1.02, -1.2), (1.05, -0.3), (1.02, 0.6), (0.98, 1.05)]
    add(g, lp.lathe(prof, n=12, axis="Y", center=(0, 0, 2.45), off=math.pi / 12), "green")
    add(g, lp.lathe([(1.05, -2.85), (1.05, -2.0)], n=12, axis="Y", center=(0, 0, 2.45), off=math.pi / 12), "black")
    add(g, lp.lathe([(0.98, -2.95), (0.82, -2.87)], n=12, axis="Y", center=(0, 0, 2.45), off=math.pi / 12), "iron")
    add(g, lp.lathe([(0.86, -3.0), (0.86, -2.94)], n=12, axis="Y", center=(0, 0, 2.45), off=math.pi / 12,
                    caps=(False, False)), "brass")
    for y in (-1.95, -0.7, 0.4):   # brass boiler bands
        add(g, lp.lathe([(1.07, y - 0.06), (1.07, y + 0.06)], n=12, axis="Y", center=(0, 0, 2.45),
                        off=math.pi / 12, caps=(False, False)), "brass")
    # smokebox saddle down to the frame
    add(g, lp.box((0, -2.45, 1.55), (1.6, 0.9, 0.7)), "black")
    # balloon stack
    stack = [(0.34, 3.2), (0.30, 3.65), (0.48, 4.05), (0.78, 4.55), (0.80, 4.72), (0.56, 4.84)]
    add(g, lp.lathe(stack, n=10, center=(0, -2.15, 0)), "black")
    add(g, lp.lathe([(0.82, 4.6), (0.82, 4.74)], n=10, center=(0, -2.15, 0), caps=(False, False)), "red")
    add(g, lp.lathe([(0.36, 3.42), (0.36, 3.55)], n=10, center=(0, -2.15, 0), caps=(False, False)), "brass")
    # headlamp
    add(g, lp.box((0, -2.55, 3.75), (0.62, 0.62, 0.62), bevel=0.08), "black")
    add(g, lp.box((0, -2.55, 4.12), (0.4, 0.4, 0.12)), "brass")
    add(g, lp.lathe([(0.22, -2.9), (0.22, -2.86)], n=8, axis="Y", center=(0, 0, 3.75)), "lamp")
    add(g, lp.box((0, -2.55, 3.32), (0.3, 0.3, 0.3)), "black")
    # bell, steam dome, sand dome
    add(g, lp.lathe([(0.0, 3.85), (0.2, 3.85), (0.24, 3.55), (0.32, 3.42), (0.0, 3.42)], n=8, center=(0, -1.15, 0)),
        "brass")
    add(g, lp.box((0, -1.15, 3.55), (0.08, 0.08, 0.5)), "black")
    dome = [(0.52, 3.2), (0.5, 3.55), (0.4, 3.85), (0.22, 3.98), (0.0, 4.0)]
    add(g, lp.lathe(dome, n=10, center=(0, -0.3, 0)), "brass")
    add(g, lp.lathe([(0.45, 3.2), (0.43, 3.5), (0.3, 3.72), (0.0, 3.78)], n=10, center=(0, 0.55, 0)), "green")
    add(g, lp.lathe([(0.12, 3.75), (0.12, 3.85), (0.0, 3.88)], n=6, center=(0, 0.55, 0)), "brass")
    # whistle
    add(g, lp.tube((0.35, 1.0, 3.3), (0.35, 1.0, 3.75), 0.06, 0.07, n=6), "brass")
    # cab
    cy0, cy1 = 1.0, 3.05
    add(g, lp.box((0, (cy0 + cy1) / 2, 1.42), (3.0, cy1 - cy0, 0.25)), "black")
    for s in (-1, 1):   # side walls with a big window
        x = s * 1.42
        add(g, lp.box((x, (cy0 + cy1) / 2, 2.1), (0.16, cy1 - cy0, 1.1)), "red")
        add(g, lp.box((x, cy0 + 0.25, 3.15), (0.16, 0.5, 1.0)), "red")
        add(g, lp.box((x, cy1 - 0.2, 3.15), (0.16, 0.4, 1.0)), "red")
        add(g, lp.box((x, (cy0 + cy1) / 2, 3.75), (0.16, cy1 - cy0, 0.22)), "red")
        add(g, lp.box((x - s * 0.05, (cy0 + cy1) / 2 + 0.05, 3.15), (0.06, 1.15, 1.0)), "window")
        add(g, lp.box((x + s * 0.09, (cy0 + cy1) / 2, 2.62), (0.06, cy1 - cy0 + 0.04, 0.08)), "brass")
    add(g, lp.box((0, cy0 + 0.08, 2.9), (2.7, 0.16, 2.0)), "red")          # front wall (behind boiler)
    for s in (-1, 1):
        add(g, lp.box((s * 0.85, cy0 + 0.0, 3.4), (0.55, 0.08, 0.5)), "window")
    add(g, lp.box((0, cy1 - 0.08, 2.0), (2.7, 0.16, 1.0)), "red")           # back wall, open above
    roof(g, cy0 - 0.25, cy1 + 0.3, 1.7, 3.9, 0.4, 0.14, "green_dark")
    # cylinders + guides (per side)
    for s in (-1, 1):
        cx = s * X_MAIN
        add(g, lp.lathe([(0.36, -3.35), (0.36, -2.4)], n=10, axis="Y", center=(cx, 0, DRV_R)), "green")
        for y in (-3.38, -2.37):
            add(g, lp.lathe([(0.4, y - 0.04), (0.4, y + 0.04)], n=10, axis="Y", center=(cx, 0, DRV_R)), "brass")
        add(g, lp.box((cx, -1.6, DRV_R + 0.2), (0.1, 1.6, 0.06)), "iron")
        add(g, lp.box((cx, -1.6, DRV_R - 0.2), (0.1, 1.6, 0.06)), "iron")
        add(g, lp.box((cx - s * 0.15, -0.85, DRV_R + 0.1), (0.1, 0.1, 0.8)), "black")   # guide yoke
        add(g, lp.box((s * 1.4, -2.85, 1.2), (0.5, 0.6, 0.5)), "black")                # cylinder saddle
    # rear coupler
    add(g, lp.box((0, 3.2, 0.95), (0.4, 0.5, 0.3)), "iron")
    body = obj("Engine", g, zr=(0, 4.8), col=col)

    parts = {"body": body, "axles": [], "rods": {}}
    for i, y in enumerate(DRIVERS):
        a = obj(f"Engine_Driver{i + 1}", wheelset(DRV_R, 14, driver=True), body, (0, y, DRV_R), zr=(-DRV_R, DRV_R), col=col)
        parts["axles"].append((a, DRV_R))
    a = obj("Engine_Pilot", wheelset(PILOT_R, 10), body, (0, PILOT_Y, PILOT_R), zr=(-PILOT_R, PILOT_R), col=col)
    parts["axles"].append((a, PILOT_R))
    span = DRIVERS[2] - DRIVERS[0]
    for s, sx in ((-1, "L"), (1, "R")):
        g = Geo()   # coupling rod, origin at the main driver's crank pin
        add(g, lp.box((0, (DRIVERS[0] + DRIVERS[2]) / 2 - MAIN_Y, 0), (0.1, span + 0.3, 0.18), bevel=0.04), "iron")
        for y in DRIVERS:
            add(g, lp.lathe([(0.15, -0.06), (0.15, 0.06)], n=6, axis="X", center=(0, y - MAIN_Y, 0)), "iron")
        parts["rods"]["coupling" + sx] = obj(f"Engine_CouplingRod_{sx}", g, body, (s * X_ROD, MAIN_Y, DRV_R), zr=(-1, 1), col=col)
        g = Geo()   # main rod, origin at crank pin, pointing -Y to the crosshead
        add(g, lp.tube((0, 0, 0), (0, -MAIN_ROD, 0), 0.1, 0.075, n=4, twist=math.pi / 4), "red_dark")
        add(g, lp.lathe([(0.17, -0.07), (0.17, 0.07)], n=6, axis="X"), "red_dark")
        add(g, lp.lathe([(0.12, -0.06), (0.12, 0.06)], n=6, axis="X", center=(0, -MAIN_ROD, 0)), "red_dark")
        parts["rods"]["main" + sx] = obj(f"Engine_MainRod_{sx}", g, body, (s * X_MAIN, MAIN_Y, DRV_R), zr=(-1, 1), col=col)
        g = Geo()   # crosshead + piston rod into the cylinder
        add(g, lp.box((0, 0, 0), (0.2, 0.4, 0.34)), "brass")
        add(g, lp.tube((0, 0, 0), (0, -1.2, 0), 0.05, 0.05, n=5), "rail_top")
        parts["rods"]["xhead" + sx] = obj(f"Engine_Crosshead_{sx}", g, body, (s * X_MAIN, MAIN_Y - MAIN_ROD, DRV_R), zr=(-1, 1), col=col)
    parts["pivots"] = (PILOT_Y, DRIVERS[2])
    parts["ends"] = (-4.05, 3.45)
    parts["stack"] = Vector((0, -2.15, 4.85))
    return parts


# ---------------------------------------------------------------- cars
def truck(name, body, y, col):
    g = Geo()
    for s in (-1, 1):
        sx = s * (HALF_G + 0.3)
        add(g, lp.box((sx, 0, CAR_R + 0.05), (0.14, 1.9, 0.32), bevel=0.05), "black")
        for yy in (-0.55, 0.55):
            add(g, lp.lathe([(0.16, -0.08), (0.16, 0.08)], n=6, axis="X", center=(sx + s * 0.05, yy, CAR_R)), "iron")
        add(g, lp.tube((sx, 0, CAR_R - 0.15), (sx, 0, CAR_R + 0.3), 0.12, 0.12, n=6), "brass")   # spring
    add(g, lp.box((0, 0, CAR_R + 0.35), (3.0, 0.45, 0.25)), "black")    # bolster
    tr = obj(name, g, body, (0, y, 0), zr=(0, 1.2), col=col)
    axles = []
    for k, yy in enumerate((-0.55, 0.55)):
        a = obj(f"{name}_Axle{k + 1}", wheelset(CAR_R, 10), tr, (0, yy, CAR_R), zr=(-CAR_R, CAR_R), col=col)
        axles.append((a, CAR_R))
    return tr, axles


def car_base(g, length, color, deck_z=1.25):
    add(g, lp.box((0, 0, deck_z - 0.15), (3.1, length, 0.3)), "black")
    add(g, lp.box((0, -length / 2 - 0.15, 0.95), (0.4, 0.5, 0.3)), "iron")
    add(g, lp.box((0, length / 2 + 0.15, 0.95), (0.4, 0.5, 0.3)), "iron")
    add(g, lp.box((0, -length / 2 + 0.05, deck_z - 0.1), (3.2, 0.12, 0.4)), color)
    add(g, lp.box((0, length / 2 - 0.05, deck_z - 0.1), (3.2, 0.12, 0.4)), color)


def present(g, rnd, c, size, yaw):
    sx, sy, sz = size
    m = Matrix.Rotation(yaw, 3, "Z")
    cols = ["gift_red", "gift_blue", "gift_white", "gift_green", "gift_gold"]
    box_c, rib = rnd.sample(cols, 2)
    if box_c == "gift_gold":
        rib = "gift_red"
    sub = Geo()
    add(sub, lp.box((0, 0, 0), (sx, sy, sz)), box_c)
    add(sub, lp.box((0, 0, 0), (sx + 0.03, 0.14, sz + 0.03)), rib)
    add(sub, lp.box((0, 0, 0), (0.14, sy + 0.03, sz + 0.03)), rib)
    for a in (0.7, -0.7):   # bow loops
        d = Vector((math.cos(a), math.sin(a), 0.55))
        add(sub, lp.tube((0, 0, sz / 2), Vector((0, 0, sz / 2)) + d * 0.3, 0.05, 0.12, n=4), rib)
        d = Vector((-math.cos(a), -math.sin(a), 0.55))
        add(sub, lp.tube((0, 0, sz / 2), Vector((0, 0, sz / 2)) + d * 0.3, 0.05, 0.12, n=4), rib)
    g.merge(sub, Matrix.Translation(Vector(c)) @ m.to_4x4())


def build_gondola(col):
    g = Geo()
    L = 5.0
    car_base(g, L, "green_dark")
    zt = 2.45
    for s in (-1, 1):
        add(g, lp.box((s * 1.5, 0, 1.85), (0.14, L, 1.2)), "green")
        add(g, lp.box((s * 1.58, 0, zt), (0.06, L + 0.1, 0.1)), "brass")
        for k in range(6):
            y = -L / 2 + 0.2 + k * (L - 0.4) / 5
            add(g, lp.box((s * 1.6, y, 1.85), (0.1, 0.14, 1.2)), "green_dark")
    for s in (-1, 1):
        add(g, lp.box((0, s * (L / 2 - 0.07), 1.85), (3.0, 0.14, 1.2)), "green")
        add(g, lp.box((0, s * (L / 2), zt), (3.1, 0.06, 0.1)), "brass")
    rnd = random.Random(5)
    add(g, lp.box((0, 0, 1.5), (2.8, L - 0.3, 0.6)), "wood_dark")   # hidden filler the pile rests on
    # pile of presents
    spots = [(-0.7, -1.5), (0.6, -1.4), (-0.6, -0.2), (0.7, 0.0), (-0.6, 1.2), (0.6, 1.4), (0.0, -0.8), (0.05, 0.7)]
    for i, (x, y) in enumerate(spots):
        up = i >= 6
        s = (rnd.uniform(0.9, 1.25), rnd.uniform(0.9, 1.3), rnd.uniform(0.8, 1.2))
        z = 1.8 + s[2] / 2 + (0.95 if up else 0)
        present(g, rnd, (x, y, z), s, rnd.uniform(-0.35, 0.35))
    body = obj("Car1", g, zr=(0, 4.0), col=col)
    return body


def build_caboose(col):
    g = Geo()
    L = 5.0
    car_base(g, L, "red_dark")
    bl = 3.6
    add(g, lp.box((0, 0, 2.3), (2.8, bl, 2.1)), "red")
    add(g, lp.box((0, 0, 1.4), (2.9, bl + 0.05, 0.25)), "red_dark")
    for s in (-1, 1):
        for y in (-0.9, 0.9):
            add(g, lp.box((s * 1.41, y, 2.55), (0.06, 0.7, 0.7)), "window")
            add(g, lp.box((s * 1.43, y, 2.55), (0.05, 0.85, 0.85)), "cream")
        add(g, lp.box((s * 1.42, 0, 1.85), (0.04, bl, 0.08)), "cream")
        add(g, lp.box((0, s * (bl / 2 + 0.01), 2.25), (0.8, 0.05, 1.5)), "red_dark")          # end door
        add(g, lp.box((0, s * (bl / 2 + 0.03), 2.65), (0.5, 0.04, 0.45)), "window")
        # porch railings
        yy = s * (L / 2 - 0.12)
        for x in (-1.3, 1.3):
            add(g, lp.tube((x, yy, 1.25), (x, yy, 2.4), 0.05, 0.05, n=4), "brass")
        add(g, lp.tube((-1.3, yy, 2.4), (1.3, yy, 2.4), 0.05, 0.05, n=4), "brass")
        add(g, lp.tube((-1.3, yy, 1.9), (-0.45, yy, 1.9), 0.04, 0.04, n=4), "brass")
        add(g, lp.tube((0.45, yy, 1.9), (1.3, yy, 1.9), 0.04, 0.04, n=4), "brass")
    roof(g, -bl / 2 - 0.45, bl / 2 + 0.45, 1.65, 3.35, 0.25, 0.14, "green_dark")
    # cupola
    add(g, lp.box((0, 0.3, 3.85), (1.8, 1.5, 0.85)), "red")
    for s in (-1, 1):
        add(g, lp.box((s * 0.91, 0.3, 3.9), (0.05, 1.0, 0.45)), "window")
        add(g, lp.box((0, 0.3 + s * 0.76, 3.9), (1.1, 0.05, 0.45)), "window")
    roof(g, -0.65, 1.25, 1.1, 4.3, 0.18, 0.1, "green_dark")
    # stove chimney
    add(g, lp.tube((-0.7, -1.2, 3.4), (-0.7, -1.2, 4.3), 0.12, 0.12, n=6), "black")
    add(g, lp.lathe([(0.24, 4.3), (0.2, 4.45), (0.0, 4.5)], n=6, center=(-0.7, -1.2, 0)), "black")
    # lantern at the back
    add(g, lp.box((1.15, L / 2 - 0.12, 2.6), (0.22, 0.22, 0.3)), "lamp")
    body = obj("Car2", g, zr=(0, 4.5), col=col)
    return body


def build_car(build, name, col):
    body = build(col)
    parts = {"body": body, "axles": [], "trucks": []}
    for k, y in enumerate((-1.6, 1.6)):
        tr, axles = truck(f"{name}_Truck{k + 1}", body, y, col)
        parts["trucks"].append((tr, y))
        parts["axles"] += axles
    parts["pivots"] = (-1.6, 1.6)
    parts["ends"] = (-2.8, 2.8)
    return parts


# ---------------------------------------------------------------- track
def build_track(col):
    g = Geo()
    rnd = random.Random(3)
    seg = 96
    # no ballast bed: the ties sit straight on the ground (the plot pad / baseplate)
    # ties
    n_ties = 72
    for i in range(n_ties):
        a = 2 * math.pi * (i + 0.5) / n_ties + rnd.uniform(-0.006, 0.006)
        rad = Vector((math.cos(a), math.sin(a), 0))
        tan = Vector((-math.sin(a), math.cos(a), 0))
        c = rad * (R + rnd.uniform(-0.06, 0.06)) + Vector((0, 0, 0.1))
        sub = Geo()
        add(sub, lp.box((0, 0, 0), (3.6, 0.55, 0.2), bevel=0.04), "wood" if i % 3 else "wood_dark")
        rot = Matrix((rad, tan, (0, 0, 1))).transposed().to_4x4() @ Matrix.Rotation(rnd.uniform(-0.04, 0.04), 4, "Z")
        g.merge(sub, Matrix.Translation(c) @ rot)
    # rails: profile swept around the ring (x = radial offset, z)
    prof = [(-0.16, 0.20), (0.16, 0.20), (0.06, 0.26), (0.06, 0.31), (0.11, 0.33), (0.11, RAIL_TOP),
            (-0.11, RAIL_TOP), (-0.11, 0.33), (-0.06, 0.31), (-0.06, 0.26)]
    top_edge = 5   # profile edge 5->6 is the polished running surface
    for off in (-HALF_G, HALF_G):
        rings = []
        for i in range(seg):
            a = 2 * math.pi * i / seg
            rings.append([((R + off + x) * math.cos(a), (R + off + x) * math.sin(a), z) for x, z in prof])
        vs = [p for r_ in rings for p in r_]
        n = len(prof)
        b = g.add(vs, [], "rail")
        for i in range(seg):
            j = (i + 1) % seg
            for k in range(n):
                k2 = (k + 1) % n
                g.f.append(([b + i * n + k, b + j * n + k, b + j * n + k2, b + i * n + k2],
                            "rail_top" if k == top_edge or k in (4, 6) else "rail"))
    return obj("Track", g, zr=(0, RAIL_TOP), col=col)


# ---------------------------------------------------------------- animation
def place(parts, s_front, R=R):
    """Front pivot at arc length s_front (counter-clockwise travel). Both pivots sit on the circle."""
    yf, yr = parts["pivots"]
    wb = yr - yf
    th_f = s_front / R
    th_r = th_f - 2 * math.asin(wb / (2 * R))
    pf = Vector((R * math.cos(th_f), R * math.sin(th_f), RAIL_TOP))
    pr = Vector((R * math.cos(th_r), R * math.sin(th_r), RAIL_TOP))
    back = (pr - pf) / wb
    origin = pf - back * yf
    yaw = math.atan2(-back.x, back.y)
    return origin, yaw, th_f, th_r


def crank_state(phi):
    """Rod transforms (vehicle-local) for wheel angle phi. Left pin at phi, right at phi + 90 deg."""
    out = {}
    for sx, s, a in (("L", -1, phi), ("R", 1, phi + math.pi / 2)):
        py, pz = MAIN_Y + CRANK * math.cos(a), DRV_R + CRANK * math.sin(a)
        dz = DRV_R - pz
        xy = py - math.sqrt(MAIN_ROD ** 2 - dz * dz)
        beta = math.atan2(-dz, -(xy - py))
        out[sx] = ((s * X_ROD, py, pz), (s * X_MAIN, py, pz), beta, (s * X_MAIN, xy, DRV_R))
    return out


def animate(vehicles, speed_scale=1.0, frames=LAP):
    """speed_scale < 1 slows the train (for the rod close-up). Keys every frame, linear."""
    scn = bpy.context.scene
    scn.render.fps = FPS
    scn.frame_start, scn.frame_end = 0, frames - 1
    ds = 2 * math.pi * R / LAP * speed_scale
    # arc offsets of each vehicle's front pivot behind the engine's
    offs = [0.0]
    for prev, cur in zip(vehicles, vehicles[1:]):
        gap = (prev["ends"][1] - prev["pivots"][1]) + (cur["pivots"][0] - cur["ends"][0]) + 0.05
        offs.append(offs[-1] - (prev["pivots"][1] - prev["pivots"][0]) - gap)
    for f in range(frames + 1):
        s = f * ds
        for v, off in zip(vehicles, offs):
            origin, yaw, th_f, th_r = place(v, s + off)
            b = v["body"]
            b.location = origin
            b.rotation_euler = (0, 0, yaw)
            b.keyframe_insert("location", frame=f)
            b.keyframe_insert("rotation_euler", frame=f)
            for ax, r in v["axles"]:
                ax.rotation_euler = (s / r, 0, 0)
                ax.keyframe_insert("rotation_euler", frame=f)
            for (tr, y), th in zip(v.get("trucks", []), (th_f, th_r)):
                tyaw = math.atan2(-math.sin(th), -math.cos(th))
                rel = (tyaw - yaw + math.pi) % (2 * math.pi) - math.pi
                tr.rotation_euler = (0, 0, rel)
                tr.keyframe_insert("rotation_euler", frame=f)
            if v["rods"] if "rods" in v else False:
                st = crank_state(s / DRV_R)
                for sx in "LR":
                    cr, mr, beta, xh = st[sx]
                    v["rods"]["coupling" + sx].location = cr
                    v["rods"]["main" + sx].location = mr
                    v["rods"]["main" + sx].rotation_euler = (beta, 0, 0)
                    v["rods"]["xhead" + sx].location = xh
                    for k in ("coupling", "main", "xhead"):
                        o = v["rods"][k + sx]
                        o.keyframe_insert("location", frame=f)
                    v["rods"]["main" + sx].keyframe_insert("rotation_euler", frame=f)
    for ob in bpy.data.objects:
        if ob.animation_data and ob.animation_data.action:
            for fc in ob.animation_data.action.fcurves:
                for kp in fc.keyframe_points:
                    kp.interpolation = "LINEAR"


def steam(engine, frames=LAP, speed_scale=1.0, every=2, life=26, col=None):
    """One puff per chuff-group: born at the stack, rises, swells, lags behind in world space, then vanishes."""
    scn = bpy.context.scene
    body = engine["body"]
    rnd = random.Random(9)
    puffs = []
    count = frames // every
    for k in range(count):
        g = Geo()
        for j in range(3):
            c = (rnd.uniform(-0.25, 0.25), rnd.uniform(-0.25, 0.25), rnd.uniform(-0.1, 0.25))
            rr = rnd.uniform(0.32, 0.45)
            add(g, lp.sphere(c, (rr, rr, rr * 0.9), seg=6, rings=4), "steam")
        p = obj(f"Steam{k:02d}", g, zr=(-0.5, 0.5), col=col)
        puffs.append((p, k * every, rnd.uniform(-0.3, 0.3)))
    births = {}
    for f in range(frames):
        scn.frame_set(f)
        births[f] = (body.matrix_world @ engine["stack"]).copy()
    for p, f0, wob in puffs:
        b = births[f0]
        for f in range(frames + 1):
            age = (f - f0) % frames
            if age < life:
                t = age / life
                rise = 2.6 * (1 - (1 - t) ** 2)
                out = b.copy()
                radial = Vector((b.x, b.y, 0)).normalized()
                p.location = out + Vector((0, 0, rise)) + radial * (0.8 * t + wob * t)
                sc = (0.35 + 1.5 * s01(t * 1.6)) * (1 - s01((t - 0.7) / 0.3))
                p.scale = (sc, sc, sc)
            else:
                p.location = b
                p.scale = (0, 0, 0)
            p.keyframe_insert("location", frame=f)
            p.keyframe_insert("scale", frame=f)
        for fc in p.animation_data.action.fcurves:
            for kp in fc.keyframe_points:
                kp.interpolation = "LINEAR"
    return puffs


# ---------------------------------------------------------------- main
def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ground = lp.setup_scene(ground_hex="#E6ECEF", ground_size=300)
    col = bpy.context.scene.collection
    track = build_track(col)
    engine = build_engine(col)
    car1 = build_car(build_gondola, "Car1", col)
    car2 = build_car(build_caboose, "Car2", col)
    vehicles = [engine, car1, car2]
    for v in vehicles:
        tris = sum(sum(len(p.vertices) - 2 for p in o.data.polygons)
                   for o in [v["body"]] + [c for c in v["body"].children_recursive if c.type == "MESH"])
        print(f"[train] {v['body'].name}: tris={tris}")
    print(f"[train] Track: tris={sum(len(p.vertices) - 2 for p in track.data.polygons)}")

    if "export" in ARGS:
        os.makedirs(EXPORT, exist_ok=True)
        allm = [track] + [o for v in vehicles for o in [v["body"]] + list(v["body"].children_recursive)]
        lp.bake_palette(allm, PALETTE, os.path.join(EXPORT, "TrainPaint.png"), flat_mats=FLAT)
        for v in vehicles:
            lp.export_fbx([v["body"]] + list(v["body"].children_recursive), os.path.join(EXPORT, v["body"].name + ".fbx"))
        lp.export_fbx([track], os.path.join(EXPORT, "Track.fbx"))
        return

    if "design" in ARGS:
        # parked: engine near the front of the ring for the vehicle stills
        for v, x in zip(vehicles, (0, 8, 15)):
            v["body"].location = (x + 40, 0, 0)
            v["body"].rotation_euler = (0, 0, math.radians(90))
        ex = 40
        for name, loc, tgt, lens in (("engine_34", (ex - 9, -9, 6), (ex + 0.4, 0, 2.0), 45),
                                     ("engine_side", (ex, -16, 2.4), (ex, 0, 2.2), 50),
                                     ("engine_front", (ex - 16, -1.5, 3), (ex, 0, 2.2), 55),
                                     ("cars_34", (ex + 4, -14, 8), (ex + 11, 0, 1.8), 45)):
            lp.render_still(lp.camera("Cam_" + name, loc, tgt, lens=lens), os.path.join(REND, name + ".png"), (1000, 750))
        side = lp.camera("Cam_side_ortho", (ex + 7, -40, 2.6), (ex + 7, 0, 2.4), ortho=21)
        lp.render_still(side, os.path.join(REND, "train_side.png"), (1600, 500))

    animate(vehicles)
    if "design" in ARGS:
        bpy.context.scene.frame_set(20)
        beaver = lp.append_beaver(BEAVER_BLEND, 4.5, loc=(4.0, -4.0, 0), rot_z=math.radians(150)) \
            if os.path.exists(BEAVER_BLEND) else None
        lp.render_still(lp.camera("Cam_train_34", (-24, -26, 18), (1, 1, 0), lens=40),
                        os.path.join(REND, "train_34.png"), (1400, 900))
        if beaver:
            bpy.data.objects.remove(beaver)
    puffs = steam(engine, col=col)
    if "loop" in ARGS:
        cam = lp.camera("Cam_loop", (-22, -24, 17), (0, 1, 0), lens=38)
        folder = os.path.join(REND, "loop")
        lp.render_anim(cam, folder, (720, 480))
        lp.make_gif(folder, os.path.join(REND, "train_loop.gif"))
    bpy.context.scene.frame_set(0)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "train.blend"))

    if "rods" in ARGS:
        # slow motion (1/4 speed) side close-up riding with the engine: 2 driver turns = 48 frames
        for p, *_ in puffs:
            bpy.data.objects.remove(p)
        for ob in bpy.data.objects:
            if ob.animation_data:
                ob.animation_data_clear()
        animate(vehicles, speed_scale=0.25, frames=48)
        cam = lp.camera("Cam_rods", (5.5, -1.0, 1.7), (0, -0.6, 1.1), lens=32, parent=engine["body"])
        cam.location = (11, -0.7, 1.9)
        folder = os.path.join(REND, "rods")
        lp.render_anim(cam, folder, (720, 420))
        lp.make_gif(folder, os.path.join(REND, "train_rods.gif"), fps=24)


main()
