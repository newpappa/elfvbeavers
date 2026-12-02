"""
Elf v Beavers - low-poly beaver: model, rig and walk cycle.

Run:
  /Applications/Blender.app/Contents/MacOS/Blender -b --python build_beaver.py -- [design] [walk]

Always builds and saves beaver.blend next to this script.
  design : renders turnaround views to renders/design_*.png
  walk   : renders the walk loop (side + 3/4) to renders/walk_side/ and renders/walk_34/

Conventions: Z up, beaver faces -Y, 1 unit ~= 1 m (beaver ~1.1 m nose to rump, tail extra).

Gait reference (see README.md): lateral-sequence walk, duty factor 0.70,
footfall order LH -> LF -> RH -> RF at 0 / .25 / .5 / .75 of the cycle.
Plantigrade hind feet (heel peels last, lands flat), waddle = body sways and
leans over the supporting hind leg, hips/shoulders counter-yaw, tail drags
with follow-through.
"""
import bpy, bmesh, math, os, sys, random
from mathutils import Vector, Matrix, Euler

HERE = os.path.dirname(os.path.abspath(__file__))
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
REND = os.path.join(HERE, "renders")

FPS = 24
CYCLE = 32            # frames per loop (1.33 s) - slow, heavy waddle
DUTY = 0.70           # fraction of the cycle each foot is planted
STRIDE = 0.22         # distance a planted foot slides back per stance (in-place walk)
PHASE = {"thigh.L": 0.0, "upperarm.L": 0.25, "thigh.R": 0.5, "upperarm.R": 0.75}


# ---------------------------------------------------------------- helpers
def lin(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple((x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4) for x in c) + (1.0,)


def s01(x):
    x = max(0.0, min(1.0, x))
    return x * x * (3 - 2 * x)


def lerp(a, b, t):
    return a + (b - a) * t


# Palette: warm, saturated storybook browns (Last Wish leans rich + painterly)
PALETTE = {
    "fur":      ("#7B4526", 0.85),
    "belly":    ("#C9965F", 0.85),
    "dark":     ("#3F2416", 0.9),
    "tail":     ("#3A302C", 0.6),
    "feet":     ("#4A362C", 0.8),
    "nose":     ("#1C1210", 0.35),
    "teeth":    ("#F0AE4E", 0.35),
    "eyewhite": ("#F3ECDD", 0.3),
    "iris":     ("#8C5A1E", 0.3),
    "pupil":    ("#120B08", 0.2),
    "glint":    ("#FFFFFF", 0.2),
}
MATS = list(PALETTE.keys())
MI = {n: i for i, n in enumerate(MATS)}
SMOOTH_MATS = {"eyewhite", "iris", "pupil", "glint"}


# ---------------------------------------------------------------- geometry accumulator
class Geo:
    def __init__(self):
        self.v, self.f, self.w = [], [], []   # verts, (indices, mat), weights per vert

    def add(self, verts, faces, mat, weight):
        base = len(self.v)
        for p in verts:
            self.v.append(Vector(p))
            self.w.append(weight(Vector(p)) if callable(weight) else weight)
        for fc in faces:
            self.f.append(([base + i for i in fc], mat if isinstance(mat, str) else mat(fc, verts)))
        return base


G = Geo()


def ring_pts(y, zc, w, h, n=12, bottom=0.85, bw=1.0, e=0.85):
    """Cross-section in the XZ plane. theta=0 is the top. bw widens the lower half (cheeks/haunches)."""
    pts = []
    for i in range(n):
        th = 2 * math.pi * i / n
        s, c = math.sin(th), math.cos(th)
        sx = math.copysign(abs(s) ** e, s)
        cz = math.copysign(abs(c) ** e, c)
        ww = w * (1 + (bw - 1) * max(0.0, -c))
        hh = h * (bottom if c < 0 else 1.0)
        pts.append((ww * sx, y, zc + hh * cz))
    return pts


def loft(rings, cap_start=True, cap_end=True):
    n = len(rings[0])
    verts = [p for r in rings for p in r]
    faces = []
    for k in range(len(rings) - 1):
        a, b = k * n, (k + 1) * n
        for i in range(n):
            j = (i + 1) % n
            faces.append((a + i, a + j, b + j, b + i))
    if cap_start:
        c = Vector((0, 0, 0))
        for p in rings[0]:
            c += Vector(p)
        verts.append(tuple(c / n))
        ci = len(verts) - 1
        for i in range(n):
            faces.append((ci, (i + 1) % n, i))
    if cap_end:
        c = Vector((0, 0, 0))
        for p in rings[-1]:
            c += Vector(p)
        verts.append(tuple(c / n))
        ci = len(verts) - 1
        a = (len(rings) - 1) * n
        for i in range(n):
            faces.append((ci, a + i, a + (i + 1) % n))
    return verts, faces


def frame_from(d):
    d = Vector(d).normalized()
    up = Vector((0, 0, 1)) if abs(d.z) < 0.95 else Vector((1, 0, 0))
    u = up.cross(d).normalized()
    v = d.cross(u).normalized()
    return u, v, d


def tube(p0, p1, r0, r1, n=6, segs=1):
    p0, p1 = Vector(p0), Vector(p1)
    u, v, d = frame_from(p1 - p0)
    rings = []
    for k in range(segs + 1):
        t = k / segs
        c = p0.lerp(p1, t)
        r = lerp(r0, r1, t)
        rings.append([tuple(c + (u * math.cos(2 * math.pi * i / n + math.pi / n) + v * math.sin(2 * math.pi * i / n + math.pi / n)) * r)
                      for i in range(n)])
    return loft(rings)


def sphere(center, radii, seg=8, rings=6, rot=None, keep=None):
    """Low-poly UV sphere. rot: 3x3 matrix (local->world). keep(local_unit_vec)->bool trims faces."""
    rot = rot or Matrix.Identity(3)
    verts, faces = [], []
    rx, ry, rz = radii
    verts.append((0, 0, 1))
    for r in range(1, rings):
        phi = math.pi * r / rings
        for s in range(seg):
            th = 2 * math.pi * s / seg
            verts.append((math.sin(phi) * math.cos(th), math.sin(phi) * math.sin(th), math.cos(phi)))
    verts.append((0, 0, -1))
    bot = len(verts) - 1
    for s in range(seg):
        faces.append((0, 1 + s, 1 + (s + 1) % seg))
    for r in range(rings - 2):
        a, b = 1 + r * seg, 1 + (r + 1) * seg
        for s in range(seg):
            t = (s + 1) % seg
            faces.append((a + s, b + s, b + t, a + t))
    a = 1 + (rings - 2) * seg
    for s in range(seg):
        faces.append((bot, a + (s + 1) % seg, a + s))
    if keep:
        faces = [fc for fc in faces if keep(sum((Vector(verts[i]) for i in fc), Vector()) / len(fc))]
    c = Vector(center)
    out = [tuple(c + rot @ Vector((p[0] * rx, p[1] * ry, p[2] * rz))) for p in verts]
    return out, faces


def basis(x, y, z):
    """3x3 matrix with given column axes."""
    return Matrix((x, y, z)).transposed()


# ---------------------------------------------------------------- weights
def band_weights(segs, coord, blend=0.06):
    def fn(p):
        val = coord(p)
        out = {}
        for b, lo, hi in segs:
            m = s01((val - lo) / blend + 0.5) * s01((hi - val) / blend + 0.5)
            if m > 1e-4:
                out[b] = m
        tot = sum(out.values()) or 1.0
        return {k: x / tot for k, x in out.items()}
    return fn


BODY_W = band_weights([("pelvis", 0.17, 9), ("spine", -0.04, 0.17), ("chest", -0.19, -0.04), ("head", -9, -0.19)],
                      lambda p: p.y, 0.08)
_BODY_W = BODY_W


def BODY_W(p):
    """Lower muzzle/chin follows the jaw bone."""
    w = _BODY_W(p)
    j = s01((-0.36 - p.y) / 0.05) * s01((0.335 - p.z) / 0.035)
    if j > 0.01 and "head" in w:
        h = w["head"]
        w["head"] = h * (1 - j)
        w["jaw"] = h * j
    return w


TAIL_W = band_weights([("pelvis", -9, 0.48), ("tail1", 0.48, 0.63), ("tail2", 0.63, 0.80), ("tail3", 0.80, 9)],
                      lambda p: p.y, 0.07)


def W(b):
    return {b: 1.0}


# ---------------------------------------------------------------- build the beaver
def build_mesh():
    # --- body + head as one loft (beavers have almost no visible neck)
    #       y      zc    w     h    bottom  bw
    R = [
        (0.50, 0.27, 0.08, 0.07, 0.9, 1.0),    # rump tip (tail root)
        (0.43, 0.34, 0.27, 0.25, 0.85, 1.10),  # round haunch
        (0.29, 0.42, 0.35, 0.33, 0.83, 1.10),  # widest + highest: humped, pear-shaped
        (0.12, 0.41, 0.33, 0.31, 0.86, 1.04),
        (-0.05, 0.365, 0.27, 0.25, 0.86, 0.98), # chest
        (-0.17, 0.37, 0.20, 0.20, 0.85, 1.05), # neck (barely)
        (-0.27, 0.41, 0.21, 0.19, 0.88, 1.14), # back of head
        (-0.39, 0.415, 0.195, 0.17, 0.92, 1.24),  # jowly cheeks
        (-0.49, 0.385, 0.135, 0.13, 0.95, 1.12),  # muzzle
        (-0.56, 0.375, 0.08, 0.085, 1.0, 1.0),    # nose pad
    ]
    rings = [ring_pts(y, zc, w, h, 12, bt, bw) for (y, zc, w, h, bt, bw) in R]
    verts, faces = loft(rings)

    def body_mat(fc, vs):
        c = sum((Vector(vs[i]) for i in fc), Vector()) / len(fc)
        pts = [Vector(vs[i]) for i in fc[:3]]
        nrm = (pts[1] - pts[0]).cross(pts[2] - pts[0])
        # loft winding is not guaranteed outward here; use the centre offset from the spine instead
        spine_z = 0.39
        if c.y < -0.47:
            return "belly"                      # muzzle
        if c.y < -0.15 and c.z < 0.38:
            return "belly"                      # cheeks/chin
        if c.z < spine_z - 0.16 and c.y < 0.35:
            return "belly"                      # tummy
        return "fur"
    G.add(verts, faces, body_mat, BODY_W)

    # --- tail: flat scaly paddle, slopes down so the tip just touches the ground
    T = [  # y, zc, half width, half thickness
        (0.44, 0.27, 0.08, 0.05),
        (0.56, 0.215, 0.15, 0.034),
        (0.69, 0.155, 0.195, 0.028),
        (0.82, 0.10, 0.20, 0.024),
        (0.93, 0.06, 0.17, 0.02),
        (1.00, 0.045, 0.08, 0.016),
    ]
    trings = [ring_pts(y, zc, w, h, 10, 1.0, 1.0, 0.6) for (y, zc, w, h) in T]
    tv, tf = loft(trings)
    G.add(tv, tf, "tail", TAIL_W)

    # --- head features
    for s in (1, -1):
        # eyes: moderate size (not Pixar-huge), set forward-out, with a heavy DreamWorks lid
        c = Vector((0.118 * s, -0.445, 0.535))
        d = Vector((0.62 * s, -1.0, 0.18)).normalized()
        side = Vector((0, 0, 1)).cross(d).normalized()
        up = d.cross(side).normalized()
        if s < 0:
            side = -side
            up = d.cross(-side).normalized()
        r = 0.05
        rot = basis(side, up, d)   # local z points out of the eye
        v, f = sphere(c, (r, r, r), 10, 8, rot)
        G.add(v, f, "eyewhite", W("head"))
        dl = (d * 0.55 + Vector((0, -1, 0)) * 0.45).normalized()   # gaze: forward, not off to the side
        sl = Vector((0, 0, 1)).cross(dl).normalized()
        ul = dl.cross(sl).normalized()
        if ul.z < 0:
            ul = -ul
        lrot = basis(sl, ul, sl.cross(ul) if sl.cross(ul).dot(dl) > 0 else -sl.cross(ul))
        v, f = sphere(c + dl * (r * 0.80), (0.031, 0.031, 0.012), 10, 4, lrot)
        G.add(v, f, "iris", W("head"))
        v, f = sphere(c + dl * (r * 0.93), (0.017, 0.019, 0.007), 8, 4, lrot)
        G.add(v, f, "pupil", W("head"))
        v, f = sphere(c + dl * (r * 0.98) + ul * 0.012 - side * 0.008, (0.007, 0.007, 0.004), 6, 3, lrot)
        G.add(v, f, "glint", W("head"))
        # upper lid: a shell covering the top ~35% of the eye, tilted -> sleepy/sly look
        lid_axis = (up * 1.0 + d * 0.30 - side * 0.10).normalized()
        lid_rot = basis(side, (lid_axis.cross(side)).normalized() * -1, lid_axis)
        v, f = sphere(c, (r * 1.12, r * 1.12, r * 1.12), 10, 8, lid_rot, keep=lambda q: q.z > 0.24)
        G.add(v, f, "fur", W("head"))
        # brow: chunky wedge, inner end low (confident / mischievous)
        bc = c + up * 0.06 - d * 0.012
        bx = -side  # points toward the centre line
        bdir = (bx * math.cos(math.radians(-18)) + up * math.sin(math.radians(-18))).normalized()
        bup = d.cross(bdir).normalized()
        if bup.z < 0:
            bup = -bup
        v, f = sphere(bc, (0.052, 0.016, 0.018), 6, 4, basis(bdir, bup, bdir.cross(bup)))
        G.add(v, f, "dark", W("head"))

        # ears: small rounded, set back on the head
        v, f = sphere((0.165 * s, -0.27, 0.585), (0.048, 0.022, 0.045), 7, 5,
                      Euler((0, math.radians(-28 * s), math.radians(-25 * s))).to_matrix())
        G.add(v, f, "dark", W("head"))

        # teeth: two chunky orange incisors
        tc = Vector((0.019 * s, -0.548, 0.29))
        v, f = loft([
            [(tc.x - 0.017, tc.y - 0.006, tc.z + 0.03), (tc.x + 0.017, tc.y - 0.006, tc.z + 0.03),
             (tc.x + 0.017, tc.y + 0.018, tc.z + 0.03), (tc.x - 0.017, tc.y + 0.018, tc.z + 0.03)],
            [(tc.x - 0.016, tc.y - 0.012, tc.z - 0.035), (tc.x + 0.016, tc.y - 0.012, tc.z - 0.035),
             (tc.x + 0.016, tc.y + 0.008, tc.z - 0.035), (tc.x - 0.016, tc.y + 0.008, tc.z - 0.035)],
        ])
        G.add(v, f, "teeth", W("head"))
        lc = Vector((0.014 * s, -0.53, 0.262))
        v, f = loft([
            [(lc.x - 0.011, lc.y - 0.004, lc.z - 0.03), (lc.x + 0.011, lc.y - 0.004, lc.z - 0.03),
             (lc.x + 0.011, lc.y + 0.012, lc.z - 0.03), (lc.x - 0.011, lc.y + 0.012, lc.z - 0.03)],
            [(lc.x - 0.01, lc.y - 0.008, lc.z + 0.012), (lc.x + 0.01, lc.y - 0.008, lc.z + 0.012),
             (lc.x + 0.01, lc.y + 0.006, lc.z + 0.012), (lc.x - 0.01, lc.y + 0.006, lc.z + 0.012)],
        ])
        G.add(v, f, "teeth", W("jaw"))

    # nose: wide, flat-topped
    v, f = sphere((0, -0.565, 0.435), (0.055, 0.035, 0.03), 8, 5, Euler((math.radians(-20), 0, 0)).to_matrix())
    G.add(v, f, "nose", W("head"))
    # head tuft: three swept-back spikes
    for k, (x, ang) in enumerate([(-0.03, 0), (0.0, 0), (0.035, 0)]):
        base = Vector((x, -0.33 + 0.02 * k, 0.60))
        tip = base + Vector((x * 0.8, 0.10 - 0.015 * k, 0.07 - 0.01 * abs(k - 1)))
        v, f = tube(base, tip, 0.035, 0.0, 4, 1)
        G.add(v, f, "dark", W("head"))
    # chin / chest fluff
    for x in (-0.05, 0.05):
        base = Vector((x, -0.20, 0.25))
        v, f = tube(base, base + Vector((x * 0.5, -0.03, -0.07)), 0.04, 0.0, 4, 1)
        G.add(v, f, "belly", W("chest"))

    # --- limbs (geometry follows the bones exactly)
    for s, sx in ((1, "L"), (-1, "R")):
        B = bone_layout(s)
        th, kn, an = B["thigh"][0], B["thigh"][1], B["shin"][1]
        v, f = tube(th, kn, 0.09, 0.07, 6, 1);  G.add(v, f, "fur", W("thigh." + sx))
        v, f = tube(kn, an, 0.075, 0.055, 6, 1); G.add(v, f, "fur", W("shin." + sx))
        # big webbed plantigrade hind foot (built flat on the ground, slight toe-out)
        heel = Vector(an) + Vector((0, 0.04, 0))
        fwd = (Vector(B["foot"][1]) - Vector(B["foot"][0]))
        fwd.z = 0
        fwd.normalize()
        lat = Vector((0, 0, 1)).cross(fwd).normalized()   # points to the beaver's left when fwd=-Y
        outline = [(0.0, -0.06), (0.048, -0.045), (0.062, 0.07), (0.085, 0.17)]
        toes = []
        for k in range(5):
            x = lerp(0.092, -0.092, k / 4)
            tip = 0.235 + 0.03 * (1 - abs(k - 2) / 2)
            toes.append((x, tip))
            if k < 4:
                toes.append((lerp(0.092, -0.092, (k + 0.5) / 4), 0.215))
        outline += toes + [(-0.085, 0.17), (-0.062, 0.07), (-0.048, -0.045)]
        top, bot = [], []
        for (ox, oy) in outline:
            p = heel + fwd * (oy + 0.04) + lat * ox
            t = lerp(0.06, 0.026, s01((oy + 0.06) / 0.3))
            bot.append((p.x, p.y, 0.0))
            top.append((p.x, p.y, t))
        n = len(outline)
        fv = top + bot
        ff = [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))]
        for i in range(n):
            j = (i + 1) % n
            ff.append((i, n + i, n + j, j))
        G.add(fv, ff, "feet", W("foot." + sx))

        sh, el, wr = B["upperarm"][0], B["upperarm"][1], B["forearm"][1]
        v, f = tube(sh, el, 0.075, 0.058, 6, 1); G.add(v, f, "fur", W("upperarm." + sx))
        v, f = tube(el, wr, 0.058, 0.044, 6, 1); G.add(v, f, "fur", W("forearm." + sx))
        hc = Vector(B["hand"][0]).lerp(Vector(B["hand"][1]), 0.45)
        v, f = sphere((hc.x, hc.y, 0.026), (0.045, 0.062, 0.027), 6, 4,
                      Euler((0, 0, math.radians(-8 * s))).to_matrix())
        G.add(v, f, "feet", W("hand." + sx))
        for k in range(3):  # little claws
            cx = hc.x + (k - 1) * 0.026
            v, f = tube((cx, hc.y - 0.045, 0.02), (cx, hc.y - 0.075, 0.006), 0.012, 0.0, 4, 1)
            G.add(v, f, "dark", W("hand." + sx))

    # --- assemble mesh
    me = bpy.data.meshes.new("BeaverMesh")
    bm = bmesh.new()
    bv = [bm.verts.new(p) for p in G.v]
    bm.verts.ensure_lookup_table()
    for idx, mat in G.f:
        try:
            face = bm.faces.new([bv[i] for i in idx])
        except ValueError:
            continue
        face.material_index = MI[mat]
        face.smooth = mat in SMOOTH_MATS
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new("Beaver", me)
    bpy.context.scene.collection.objects.link(ob)
    for n in MATS:
        me.materials.append(make_mat(n))

    # vertex groups
    groups = {}
    for i, wd in enumerate(G.w):
        for b, x in wd.items():
            if b not in groups:
                groups[b] = ob.vertex_groups.new(name=b)
            groups[b].add([i], x, "REPLACE")

    # painterly per-facet tint: random value jitter + light from above
    random.seed(7)
    attr = me.color_attributes.new("Paint", "BYTE_COLOR", "CORNER")
    for poly in me.polygons:
        z = poly.center.z
        j = 1.0 + random.uniform(-0.07, 0.07)
        g = 0.9 + 0.2 * s01((z - 0.05) / 0.55)
        warm = 1.0 + 0.04 * s01((z - 0.3) / 0.3)
        col = (min(1, j * g * warm), min(1, j * g), min(1, j * g * (2 - warm)), 1.0)
        if MATS[poly.material_index] in SMOOTH_MATS | {"nose", "teeth"}:
            col = (1, 1, 1, 1)
        for li in poly.loop_indices:
            attr.data[li].color = col
    me.color_attributes.active_color = attr
    return ob


def make_mat(name):
    hexc, rough = PALETTE[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes["Principled BSDF"]
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Specular IOR Level"].default_value = 0.35
    vc = nt.nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Paint"
    mix = nt.nodes.new("ShaderNodeMix")
    mix.data_type = "RGBA"
    mix.blend_type = "MULTIPLY"
    mix.inputs["Factor"].default_value = 1.0
    base_col = lin(hexc)
    if name == "tail":
        # crosshatched scales: rotated brick pattern
        tc = nt.nodes.new("ShaderNodeTexCoord")
        mp = nt.nodes.new("ShaderNodeMapping")
        mp.inputs["Rotation"].default_value = (0, 0, math.radians(45))
        mp.inputs["Scale"].default_value = (14, 14, 14)
        br = nt.nodes.new("ShaderNodeTexBrick")
        br.inputs["Color1"].default_value = lin("#463A35")
        br.inputs["Color2"].default_value = lin("#3C322E")
        br.inputs["Mortar"].default_value = lin("#241C19")
        br.inputs["Mortar Size"].default_value = 0.03
        br.inputs["Brick Width"].default_value = 0.5
        br.inputs["Row Height"].default_value = 0.5
        br.offset = 0.0
        nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])
        nt.links.new(mp.outputs["Vector"], br.inputs["Vector"])
        nt.links.new(br.outputs["Color"], mix.inputs["A"])
    else:
        mix.inputs["A"].default_value = base_col
    nt.links.new(vc.outputs["Color"], mix.inputs["B"])
    nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
    if name == "glint":
        bsdf.inputs["Emission Color"].default_value = (1, 1, 1, 1)
        bsdf.inputs["Emission Strength"].default_value = 3.0
    m.diffuse_color = base_col
    return m


# ---------------------------------------------------------------- rig
def bone_layout(s):
    """Rest positions (head, tail) of the limb bones for side s (+1 left / -1 right)."""
    return {
        "thigh":    ((0.21 * s, 0.30, 0.30), (0.245 * s, 0.19, 0.15)),
        "shin":     ((0.245 * s, 0.19, 0.15), (0.26 * s, 0.33, 0.06)),
        "foot":     ((0.26 * s, 0.33, 0.06), (0.30 * s, 0.07, 0.025)),
        "upperarm": ((0.16 * s, -0.10, 0.28), (0.19 * s, -0.03, 0.15)),
        "forearm":  ((0.19 * s, -0.03, 0.15), (0.20 * s, -0.12, 0.05)),
        "hand":     ((0.20 * s, -0.12, 0.05), (0.21 * s, -0.21, 0.02)),
    }


def build_rig(mesh_ob):
    arm = bpy.data.armatures.new("BeaverRig")
    rig = bpy.data.objects.new("BeaverRig", arm)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    eb = arm.edit_bones

    def mk(name, h, t, parent=None, connect=False, deform=True):
        b = eb.new(name)
        b.head, b.tail = Vector(h), Vector(t)
        b.roll = 0
        if parent:
            b.parent = eb[parent]
            b.use_connect = connect
        b.use_deform = deform
        return b

    mk("root", (0, 0, 0), (0, -0.25, 0), deform=False)
    mk("torso", (0, 0.05, 0.37), (0, 0.05, 0.55), "root", deform=False)
    mk("pelvis", (0, 0.05, 0.37), (0, 0.45, 0.32), "torso")
    mk("spine", (0, 0.05, 0.37), (0, -0.08, 0.38), "torso")
    mk("chest", (0, -0.08, 0.38), (0, -0.21, 0.40), "spine", True)
    mk("head", (0, -0.21, 0.40), (0, -0.58, 0.42), "chest", True)
    mk("jaw", (0, -0.36, 0.335), (0, -0.53, 0.30), "head")
    mk("tail1", (0, 0.44, 0.27), (0, 0.62, 0.20), "pelvis")
    mk("tail2", (0, 0.62, 0.20), (0, 0.80, 0.12), "tail1", True)
    mk("tail3", (0, 0.80, 0.12), (0, 1.00, 0.045), "tail2", True)
    for s, sx in ((1, "L"), (-1, "R")):
        B = bone_layout(s)
        mk("thigh." + sx, *B["thigh"], "pelvis")
        mk("shin." + sx, *B["shin"], "thigh." + sx, True)
        mk("foot_ik." + sx, *B["foot"], "root", deform=False)
        mk("foot." + sx, *B["foot"], "foot_ik." + sx)
        mk("upperarm." + sx, *B["upperarm"], "chest")
        mk("forearm." + sx, *B["forearm"], "upperarm." + sx, True)
        mk("hand_ik." + sx, *B["hand"], "root", deform=False)
        mk("hand." + sx, *B["hand"], "hand_ik." + sx)
    bpy.ops.object.mode_set(mode="POSE")
    for sx in "LR":
        for chain, tgt in (("shin." + sx, "foot_ik." + sx), ("forearm." + sx, "hand_ik." + sx)):
            c = rig.pose.bones[chain].constraints.new("IK")
            c.target, c.subtarget, c.chain_count = rig, tgt, 2
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
    bpy.ops.object.mode_set(mode="OBJECT")

    mesh_ob.parent = rig
    mod = mesh_ob.modifiers.new("Armature", "ARMATURE")
    mod.object = rig
    arm.display_type = "STICK"
    return rig


def pose(pb, rot=(0, 0, 0), off=(0, 0, 0)):
    """Rotate (degrees, about armature axes, pivot = bone head) and offset, relative to the parent."""
    B = pb.bone.matrix_local
    h = B.to_translation()
    R = Euler(tuple(math.radians(a) for a in rot), "XYZ").to_matrix().to_4x4()
    D = Matrix.Translation(Vector(off)) @ Matrix.Translation(h) @ R @ Matrix.Translation(-h)
    pb.matrix_basis = B.inverted() @ D @ B


# ---------------------------------------------------------------- walk cycle
def foot_track(p, foot_len, lift, heel_deg, flex_deg, DUTY=DUTY, STRIDE=STRIDE):
    """Returns (dy, dz, pitch_deg) of the ankle/wrist relative to rest for leg phase p in [0,1).
    pitch > 0 = heel up / toes down (rotation about +X)."""
    if p < DUTY:                          # stance: planted, slides back with the 'ground'
        u = p / DUTY
        dy = -STRIDE / 2 + STRIDE * u
        a = heel_deg * s01((u - 0.72) / 0.28)   # heel peels off late in stance, toes stay planted
        dz = 0.0
    else:                                 # swing: lift, carry forward, toes flick up, land flat
        w = (p - DUTY) / (1 - DUTY)
        e = s01(w)
        dy = STRIDE / 2 - STRIDE * e
        dz = lift * math.sin(math.pi * min(1.0, w * 1.1)) if w < 1 / 1.1 else 0.0
        if w < 0.7:
            a = lerp(heel_deg, -flex_deg, s01(w / 0.7))
        else:
            a = lerp(-flex_deg, 0.0, s01((w - 0.7) / 0.3))
    if a > 0:  # pivot around the toes: ankle rises and shifts forward
        r = math.radians(a)
        dz += foot_len * math.sin(r)
        dy += -foot_len + foot_len * math.cos(r)
    return dy, dz, a


def animate(rig):
    scn = bpy.context.scene
    act = bpy.data.actions.new("Walk")
    rig.animation_data_create()
    rig.animation_data.action = act
    P = rig.pose.bones
    keyed = ["torso", "pelvis", "spine", "chest", "head", "tail1", "tail2", "tail3",
             "foot_ik.L", "foot_ik.R", "hand_ik.L", "hand_ik.R"]
    TAU = 2 * math.pi
    for fr in range(CYCLE + 1):
        t = (fr % CYCLE) / CYCLE
        c1 = lambda ph: math.cos(TAU * (t - ph))
        c2 = lambda ph: math.cos(2 * TAU * (t - ph))
        # --- body: weight shifts over the planted hind foot (LH mid-stance at t=.35, RH at .85)
        sway = 0.022 * c1(0.35)
        lean = 6.0 * c1(0.38)              # lean toward support side (the waddle)
        bob = 0.012 * c2(0.15)             # two dips per cycle, one per hind footfall
        pitch = 1.5 * c2(0.05)
        pose(P["torso"], rot=(pitch, lean, 0), off=(sway, 0, bob))
        pose(P["pelvis"], rot=(0, 2.0 * c1(0.40), -7.0 * c1(0.0)))      # hip of the forward leg leads
        pose(P["spine"], rot=(0.8 * c2(0.10), 0, -2.0 * c1(0.12)))
        pose(P["chest"], rot=(0, 0, -5.0 * c1(0.25)))                   # shoulders lead with the front leg
        # head stabilises (counters chest yaw + body lean), small lagging nod
        pose(P["head"], rot=(2.5 * c2(0.22), -4.5 * c1(0.40), 4.0 * c1(0.27)))
        # tail drags: follows hips with increasing lag (overlap / follow-through)
        pose(P["tail1"], rot=(1.5 * c2(0.25), 0, 6.0 * c1(0.12)))
        pose(P["tail2"], rot=(1.5 * c2(0.32), 0, 8.0 * c1(0.22)))
        pose(P["tail3"], rot=(2.0 * c2(0.40), 0, 10.0 * c1(0.32)))
        # --- feet
        for leg, ph in PHASE.items():
            side = leg[-1]
            p = (t - ph) % 1.0
            if leg.startswith("thigh"):
                dy, dz, a = foot_track(p, 0.26, 0.075, 24.0, 10.0)
                pose(P["foot_ik." + side], rot=(a, 0, 0), off=(0, dy, dz))
            else:
                dy, dz, a = foot_track(p, 0.09, 0.065, 28.0, 15.0)
                pose(P["hand_ik." + side], rot=(a, 0, 0), off=(0, dy, dz))
        for n in keyed:
            P[n].keyframe_insert("location", frame=fr, group=n)
            P[n].keyframe_insert("rotation_quaternion", frame=fr, group=n)
    fcurves = act.fcurves if hasattr(act, "fcurves") else []
    for fc in fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = "LINEAR"
        fc.modifiers.new("CYCLES")
    scn.frame_start, scn.frame_end = 0, CYCLE - 1
    scn.render.fps = FPS
    return act


# ---------------------------------------------------------------- faster gait tests
# Speeds are ground travel per second = stride / (duty * loop seconds), in model units (~m).
# All loop lengths divide 96 frames so a 4 s side-by-side test loops cleanly.
GAITS = {
    # lateral-sequence walk, quicker and longer-stepping than the waddle, less side roll
    "fastwalk": dict(frames=24, duty=0.62, stride=0.28, kind="walk",
                     phase={"thigh.L": 0.0, "upperarm.L": 0.25, "thigh.R": 0.5, "upperarm.R": 0.75},
                     lift=(0.085, 0.075), heel=(28, 28),
                     sway=0.014, lean=4.0, bob=0.016, pitch=1.5, hip_yaw=7.0, chest_yaw=5.0, tail=8.0),
    # trot: diagonal pairs land together (LH+RF, RH+LF), two bounces per loop
    "trot": dict(frames=16, duty=0.45, stride=0.30, kind="trot",
                 phase={"thigh.L": 0.0, "upperarm.R": 0.0, "thigh.R": 0.5, "upperarm.L": 0.5},
                 lift=(0.10, 0.09), heel=(32, 30),
                 sway=0.006, lean=2.0, bob=0.024, pitch=2.0, hip_yaw=5.0, chest_yaw=4.0, tail=6.0),
    # half-bound (the small-rodent run): hind feet land almost together, then the fronts,
    # spine flexes and extends, short flight after the front push-off
    "run": dict(frames=12, duty=0.32, stride=0.34, kind="bound",
                phase={"thigh.L": 0.0, "thigh.R": 0.06, "upperarm.L": 0.42, "upperarm.R": 0.50},
                lift=(0.11, 0.10), heel=(38, 34),
                sway=0.0, lean=0.0, bob=0.035, pitch=6.0, hip_yaw=2.0, chest_yaw=2.0, tail=4.0),
}


def gait_speed(g):
    return g["stride"] / (g["duty"] * g["frames"] / FPS)


def animate_gait(rig, name, g):
    act = bpy.data.actions.new("Gait_" + name)
    rig.animation_data.action = act
    P = rig.pose.bones
    keyed = ["torso", "pelvis", "spine", "chest", "head", "tail1", "tail2", "tail3",
             "foot_ik.L", "foot_ik.R", "hand_ik.L", "hand_ik.R"]
    TAU = 2 * math.pi
    N = g["frames"]
    for fr in range(N + 1):
        t = (fr % N) / N
        c1 = lambda ph: math.cos(TAU * (t - ph))
        c2 = lambda ph: math.cos(2 * TAU * (t - ph))
        if g["kind"] == "walk":
            mid = g["duty"] / 2   # LH mid-stance
            pose(P["torso"], rot=(g["pitch"] * c2(0.05), g["lean"] * c1(mid + 0.03), 0),
                 off=(g["sway"] * c1(mid), 0, g["bob"] * c2(0.15)))
            pose(P["pelvis"], rot=(0, 2.0 * c1(mid + 0.05), -g["hip_yaw"] * c1(0.0)))
            pose(P["spine"], rot=(0.8 * c2(0.10), 0, -2.0 * c1(0.12)))
            pose(P["chest"], rot=(0, 0, -g["chest_yaw"] * c1(0.25)))
            pose(P["head"], rot=(2.5 * c2(0.22), -0.7 * g["lean"] * c1(mid + 0.05), 0.8 * g["chest_yaw"] * c1(0.27)))
            tail_pitch = [1.5 * c2(0.25), 1.5 * c2(0.32), 2.0 * c2(0.40)]
            tail_yaw = [g["tail"] * c1(0.12), 1.3 * g["tail"] * c1(0.22), 1.6 * g["tail"] * c1(0.32)]
        elif g["kind"] == "trot":
            mid = g["duty"] / 2   # mid-stance of each diagonal pair: lowest point
            bob = -g["bob"] * c2(mid)
            pose(P["torso"], rot=(g["pitch"] * c2(mid + 0.1), g["lean"] * c1(mid), 0),
                 off=(g["sway"] * c1(mid), 0, bob + 0.012))
            # hips and shoulders roll against each other with the diagonals
            pose(P["pelvis"], rot=(0, 4.0 * c1(mid), -g["hip_yaw"] * c1(0.0)))
            pose(P["spine"], rot=(1.2 * c2(mid + 0.05), 0, 0))
            pose(P["chest"], rot=(0, -4.0 * c1(mid), g["chest_yaw"] * c1(0.0)))
            pose(P["head"], rot=(-3.0 * c2(mid + 0.12), 2.0 * c1(mid), -0.5 * g["chest_yaw"] * c1(0.05)))
            tail_pitch = [4.0 * c2(mid + 0.15), 5.0 * c2(mid + 0.22), 6.0 * c2(mid + 0.30)]
            tail_yaw = [g["tail"] * c1(0.10), 1.3 * g["tail"] * c1(0.2), 1.6 * g["tail"] * c1(0.3)]
        else:  # bound
            # hind feet strike at t=0 (back flexed, hips tucked under), fronts at ~0.45
            # (back extended), front push-off at ~0.8 then a short flight
            flex = c1(0.02)                 # +1 flexed (rounded back) .. -1 extended
            rise = max(0.0, math.sin(TAU * (t - 0.72) / 0.5)) if 0.72 <= t < 1.22 else 0.0
            rise = max(rise, max(0.0, math.sin(TAU * (t + 1 - 0.72) / 0.5)) if t < 0.22 else 0.0)
            pose(P["torso"], rot=(-g["pitch"] * c1(0.30), 0, 0),
                 off=(0, 0.02 * c1(0.45), g["bob"] * rise - 0.01))
            pose(P["pelvis"], rot=(-9.0 * flex, 0, -g["hip_yaw"] * c1(0.0)))
            pose(P["spine"], rot=(4.0 * flex, 0, 0))
            pose(P["chest"], rot=(5.0 * flex, 0, g["chest_yaw"] * c1(0.45)))
            pose(P["head"], rot=(-7.0 * flex + 3.0 * c1(0.55), 0, 0))
            tail_pitch = [6.0 + 5.0 * c1(0.15), 4.0 * c1(0.28), 5.0 * c1(0.40)]   # lifted, whipping up and down
            tail_yaw = [g["tail"] * c1(0.1), g["tail"] * c1(0.2), g["tail"] * c1(0.3)]
        for i, bn in enumerate(("tail1", "tail2", "tail3")):
            pose(P[bn], rot=(tail_pitch[i], 0, tail_yaw[i]))
        for leg, ph in g["phase"].items():
            side = leg[-1]
            p = (t - ph) % 1.0
            if leg.startswith("thigh"):
                dy, dz, a = foot_track(p, 0.26, g["lift"][0], g["heel"][0], 10.0, g["duty"], g["stride"])
                pose(P["foot_ik." + side], rot=(a, 0, 0), off=(0, dy, dz))
            else:
                dy, dz, a = foot_track(p, 0.09, g["lift"][1], g["heel"][1], 15.0, g["duty"], g["stride"])
                pose(P["hand_ik." + side], rot=(a, 0, 0), off=(0, dy, dz))
        for n in keyed:
            P[n].keyframe_insert("location", frame=fr, group=n)
            P[n].keyframe_insert("rotation_quaternion", frame=fr, group=n)
    for fc in act.fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = "LINEAR"
        fc.modifiers.new("CYCLES")
    return act


def render_gait_tests(rig, ground, ground_map, walk_act):
    """Side view of each gait over 96 frames (4 s) with the ground scrolling at its speed."""
    scn = bpy.context.scene
    tests = [("waddle", walk_act, STRIDE / (DUTY * CYCLE / FPS))]
    for name, g in GAITS.items():
        tests.append((name, animate_gait(rig, name, g), gait_speed(g)))
    side = camera("Cam_gait_side", (-4, 0.18, 1.2), (0, 0.18, 0.32), 2.0)
    persp = camera("Cam_gait_34", (-2.2, -1.9, 0.9), (0, 0.15, 0.3), None, 42)
    nt = ground.data.materials[0].node_tree
    scn.frame_start, scn.frame_end = 0, 95
    scn.render.resolution_x, scn.render.resolution_y = 520, 360
    for name, act, v in tests:
        rig.animation_data.action = act
        loc = ground_map.inputs["Location"]
        if nt.animation_data:
            nt.animation_data_clear()
        loc.default_value = (0, 0, 0)
        loc.keyframe_insert("default_value", frame=0)
        loc.default_value = (0, -v * 96 / FPS, 0)
        loc.keyframe_insert("default_value", frame=96)
        for fc in nt.animation_data.action.fcurves:
            for kp in fc.keyframe_points:
                kp.interpolation = "LINEAR"
        for cam, view in ((side, "side"), (persp, "34")):
            scn.camera = cam
            scn.render.filepath = os.path.join(REND, "gaits", f"{name}_{view}", "f_####")
            bpy.ops.render.render(animation=True)
        print(f"[gait] {name}: {v:.3f} units/s")


# ---------------------------------------------------------------- family size tests (in studs)
SIZE_REF = 0.6      # scale the authored timing looks right at (today's NPC beaver)
PLAYER = dict(head=4.8, shoulder=3.7, waist=2.3)   # measured on Jason's avatar in Studio
FAMILIES = {
    "A": [("Baby", 0.30), ("Mom", 0.42), ("Dad", 0.66)],     # knee / waist / shoulder
    "B": [("Baby", 0.60), ("Mom", 0.90), ("Dad", 1.30)],     # today's NPC as the baby
}


# Jason's pick (2026-12-01): each family member gets its own gait
FAMILY_C = [("Baby", 0.30, "run"), ("Mom", 0.60, "trot"), ("Dad", 0.90, "waddle"), ("Dad", 0.90, "fastwalk")]


def scaled(g_speed, g_frames, size):
    """Dynamic similarity: bigger animals step slower but cover more ground (Froude scaling).
    Returns (studs/s, loop seconds)."""
    f = math.sqrt(size / SIZE_REF)
    return g_speed * STUDS * size / f, g_frames / FPS * f


def player_proxy(x, y):
    """Blocky R15-ish stand-in at the measured heights."""
    col = bpy.data.materials.new("Proxy")
    col.diffuse_color = lin("#5B7DB1")
    col.use_nodes = True
    col.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = lin("#5B7DB1")
    skin = bpy.data.materials.new("ProxySkin")
    skin.use_nodes = True
    skin.node_tree.nodes["Principled BSDF"].inputs["Base Color"].default_value = lin("#E8C39E")
    parts = [  # (centre z, depth x, width y, height z, mat): faces the side camera, so width is along y
        (1.15, 0.9, 1.9, 2.3, col),     # legs
        (3.0, 0.9, 1.9, 1.4, col),      # torso (top = shoulder 3.7)
        (2.95, 0.8, 2.9, 1.5, skin),    # arms either side
        (4.25, 1.05, 1.05, 1.1, skin),  # head (top = 4.8)
    ]
    obs = []
    for zc, sx, sy, sz, m in parts:
        bpy.ops.mesh.primitive_cube_add(size=1)
        o = bpy.context.active_object
        o.scale = (sx, sy, sz)
        o.location = (x, y, zc)
        o.data.materials.append(m)
        obs.append(o)
    return obs


def render_size_tests(rig, ground, ground_map, gaits, families=None):
    scn = bpy.context.scene
    ground.scale = (30, 30, 1)
    ground.location = (0, 0, 0)
    nt = ground.data.materials[0].node_tree
    if nt.animation_data:
        nt.animation_data_clear()
    nt.nodes["Checker Texture"].inputs["Scale"].default_value = 0.5 * 30   # 2-stud squares (object coords)
    proxy = player_proxy(0.0, 11.5)
    cam = camera("Cam_size", (-40, 2.0, 14.0), (0, 2.0, 4.6), 27.0)
    scn.camera = cam
    scn.render.resolution_x, scn.render.resolution_y = 600, 330
    rows = []
    if families is None:
        families = {fam: [(who, size, g) for who, size in m for g in gaits] for fam, m in FAMILIES.items()}
    for fam, members in families.items():
        for who, size, gname in members:
            rig.scale = (STUDS * size,) * 3
            if True:
                act, base_speed, frames = gaits[gname]
                v, loop = scaled(base_speed, frames, size)
                rig.animation_data.action = act
                folder = os.path.join(REND, "sizes", f"{fam}_{who}_{gname}")
                os.makedirs(folder, exist_ok=True)
                for f in range(96):
                    sec = f / FPS
                    ev = (sec / loop) * frames
                    scn.frame_set(int(ev), subframe=ev - int(ev))
                    ground_map.inputs["Location"].default_value = (0, -v * sec / 30, 0)
                    scn.render.filepath = os.path.join(folder, "f_%04d.png" % f)
                    bpy.ops.render.render(write_still=True)
                rows.append((fam, who, size, gname, v, loop))
                print(f"[size] {fam} {who} scale={size} back={5.63 * size:.1f} {gname}: {v:.1f} studs/s, loop {loop:.2f}s")
    rig.scale = (1, 1, 1)
    return rows


CHOMP = 16   # frames per chomp loop at 24 fps (0.67 s): 4 gnashes, 2 head bobs


def animate_chomp(rig):
    """Gnaw at a trunk: teeth gnash fast, head bobs down into the bite and works side to side,
    body leans in, tail thumps. Feet stay planted (IK targets at rest)."""
    act = bpy.data.actions.new("Chomp")
    rig.animation_data.action = act
    P = rig.pose.bones
    keyed = ["torso", "pelvis", "spine", "chest", "head", "jaw", "tail1", "tail2", "tail3",
             "foot_ik.L", "foot_ik.R", "hand_ik.L", "hand_ik.R"]
    TAU = 2 * math.pi
    for fr in range(CHOMP + 1):
        t = (fr % CHOMP) / CHOMP
        bite = 0.5 - 0.5 * math.cos(TAU * 4 * t)          # 0 closed .. 1 open, 4x per loop
        bob = math.sin(TAU * 2 * t)                       # head bob, 2x per loop
        pose(P["torso"], rot=(3.0 + 2.0 * bob, 0, 0), off=(0, -0.025 - 0.012 * bob, -0.01 - 0.008 * bob))
        pose(P["pelvis"], rot=(0, 0, 3.0 * math.sin(TAU * t)))
        pose(P["spine"], rot=(2.0, 0, 0))
        pose(P["chest"], rot=(3.0 + 2.5 * bob, 0, -3.0 * math.sin(TAU * t)))
        pose(P["head"], rot=(12.0 + 9.0 * bob, 0, 9.0 * math.sin(TAU * t + 0.6)),
             off=(0, -0.015 * (1 + bob), 0))
        pose(P["jaw"], rot=(22.0 * bite, 0, 0))
        thump = max(0.0, math.sin(TAU * 2 * t - 0.8))
        pose(P["tail1"], rot=(10.0 * thump, 0, 0))
        pose(P["tail2"], rot=(-4.0 * thump, 0, 0))
        pose(P["tail3"], rot=(-3.0 * thump, 0, 0))
        for n in ("foot_ik.L", "foot_ik.R", "hand_ik.L", "hand_ik.R"):
            pose(P[n])
        for n in keyed:
            P[n].keyframe_insert("location", frame=fr, group=n)
            P[n].keyframe_insert("rotation_quaternion", frame=fr, group=n)
    for fc in act.fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = "LINEAR"
        fc.modifiers.new("CYCLES")
    return act


# ---------------------------------------------------------------- Roblox export
GAME = os.path.normpath(os.path.join(HERE, "..", ".."))
EXPORT = os.path.join(HERE, "export")
STUDS = 7.5   # studs per model unit at BeaverScale 1 (nose-to-rump ~8 studs, like the gray box)


def sample_clip(rig, action, frames):
    """Per bone, per frame: head offset from rest (model units) + rotation delta about the head,
    both in Blender armature axes. The game converts axes and scale (BeaverAnim.luau / BeaverAnimator)."""
    scn = bpy.context.scene
    rig.animation_data.action = action
    out = {b.name: [] for b in rig.data.bones}
    for fr in range(frames):
        scn.frame_set(fr)
        for pb in rig.pose.bones:
            R = pb.bone.matrix_local
            Pm = pb.matrix
            d = Pm.to_translation() - R.to_translation()
            q = (Pm.to_3x3() @ R.to_3x3().inverted()).to_quaternion().normalized()
            out[pb.name] += [d.x, d.y, d.z, q.x, q.y, q.z, q.w]
    return out


def write_anim_module(rig, clips):
    path = os.path.join(GAME, "src", "shared", "BeaverAnim.luau")
    f = lambda x: ("%.4f" % x).rstrip("0").rstrip(".").replace("-0", "-0") if abs(x) >= 5e-5 else "0"
    L = ["-- @generated by art/beaver/build_beaver.py - do not edit by hand.",
         "-- Beaver bone animation, sampled from the Blender rig. Axes are Blender's (Z up, beaver faces -Y);",
         "-- BeaverAnimator converts them. Per bone: 7 numbers per frame = head offset xyz (model units) + quat xyzw.",
         "return {",
         f"\tStuds = {STUDS}, -- studs per model unit at scale 1",
         "\tRest = { -- bone head rest positions (model units, Blender axes)"]
    for b in rig.data.bones:
        h = b.head_local
        L.append(f'\t\t["{b.name}"] = {{ {f(h.x)}, {f(h.y)}, {f(h.z)} }},')
    L.append("\t},")
    L.append("\tClips = {")
    for name, (data, frames, extra) in clips.items():
        L.append(f"\t\t{name} = {{")
        L.append(f"\t\t\tFrames = {frames},")
        for k, v in extra.items():
            L.append(f"\t\t\t{k} = {v},")
        L.append("\t\t\tBones = {")
        for bn, vals in data.items():
            if all(abs(x) < 5e-5 for i, x in enumerate(vals) if i % 7 != 6) :
                continue   # never moves: leave it at rest
            L.append(f'\t\t\t\t["{bn}"] = {{ ' + ", ".join(f(x) for x in vals) + " },")
        L.append("\t\t\t},")
        L.append("\t\t},")
    L.append("\t},")
    L.append("}")
    open(path, "w").write("\n".join(L) + "\n")
    print("[export] wrote", path)


def export_roblox(ob, rig):
    """One skinned mesh, one swatch texture (Roblox ignores vertex colours and would split materials)."""
    os.makedirs(EXPORT, exist_ok=True)
    rig.animation_data.action = None
    for pb in rig.pose.bones:
        pb.matrix_basis.identity()
    me = ob.data
    # palette texture: one 16x32 cell per material; columns = per-facet value jitter, rows = height light
    CW, CH = 16, 32
    W_, H_ = CW * len(MATS), CH
    img = bpy.data.images.new("BeaverPaint", W_, H_)
    px = [0.0] * (W_ * H_ * 4)
    random.seed(11)
    jit = [1.0 + random.uniform(-0.07, 0.07) for _ in range(CW)]
    for mi, name in enumerate(MATS):
        h = PALETTE[name][0].lstrip("#")
        base = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
        flat = name in SMOOTH_MATS or name in ("nose", "teeth")
        for y in range(CH):
            g = 0.9 + 0.2 * s01(y / (CH - 1))
            warm = 1.0 + 0.04 * s01((y / (CH - 1) - 0.45) / 0.55)
            for x in range(CW):
                j = 1.0 if flat else jit[x] * g
                w = 1.0 if flat else warm
                c = (min(1, base[0] * j * w), min(1, base[1] * j), min(1, base[2] * j * (2 - w)))
                i = ((y * W_) + mi * CW + x) * 4
                px[i:i + 4] = [c[0], c[1], c[2], 1.0]
    img.pixels = px
    png = os.path.join(EXPORT, "BeaverPaint.png")
    img.filepath_raw = png
    img.file_format = "PNG"
    img.save()
    uv = me.uv_layers.new(name="UV")
    random.seed(7)
    for poly in me.polygons:
        col = random.randrange(CW)
        u = (poly.material_index * CW + col + 0.5) / W_
        for li in poly.loop_indices:
            z = me.vertices[me.loops[li].vertex_index].co.z
            v = (0.5 + (CH - 1) * s01((z - 0.05) / 0.55)) / H_
            uv.data[li].uv = (u, v)
    for poly in me.polygons:
        poly.material_index = 0
    me.materials.clear()
    m = bpy.data.materials.new("BeaverPaint")
    m.use_nodes = True
    tex = m.node_tree.nodes.new("ShaderNodeTexImage")
    tex.image = img
    m.node_tree.links.new(tex.outputs["Color"], m.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
    me.materials.append(m)
    ob.name = "BeaverMesh"
    # bake the stud scale into the geometry
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = rig
    rig.scale = (STUDS, STUDS, STUDS)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    bpy.context.scene.unit_settings.scale_length = 0.01   # FBX unit scale 1: a stud stays a stud
    fbx = os.path.join(EXPORT, "Beaver.fbx")
    bpy.ops.export_scene.fbx(filepath=fbx, use_selection=True, object_types={"ARMATURE", "MESH"},
                             apply_scale_options="FBX_SCALE_UNITS", axis_forward="Z", axis_up="Y",
                             add_leaf_bones=False, bake_anim=False, mesh_smooth_type="FACE",
                             use_armature_deform_only=False, primary_bone_axis="Y", secondary_bone_axis="X")
    print("[export] wrote", fbx, png)


# ---------------------------------------------------------------- scene / rendering
def setup_scene():
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_EEVEE_NEXT"
    scn.eevee.taa_render_samples = 32
    scn.view_settings.view_transform = "Standard"
    scn.view_settings.look = "None"
    world = bpy.data.worlds.new("World")
    scn.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = lin("#D9C6A8")
    bg.inputs["Strength"].default_value = 0.55

    def sun(name, rot, col, energy, angle=8):
        d = bpy.data.lights.new(name, "SUN")
        d.color = lin(col)[:3]
        d.energy = energy
        d.angle = math.radians(angle)
        o = bpy.data.objects.new(name, d)
        o.rotation_euler = Euler(tuple(math.radians(a) for a in rot))
        scn.collection.objects.link(o)
        return o
    sun("Key", (50, 0, -35), "#FFE2B5", 3.2)
    sun("Fill", (65, 0, 120), "#9FB6E8", 0.9, 30)
    sun("Rim", (20, 0, 180), "#FFF3D6", 3.5, 4)

    # ground with a scrolling checker so planted feet visibly stick to it
    bpy.ops.mesh.primitive_plane_add(size=12)
    g = bpy.context.active_object
    g.name = "Ground"
    m = bpy.data.materials.new("Ground")
    m.use_nodes = True
    nt = m.node_tree
    tc = nt.nodes.new("ShaderNodeTexCoord")
    mp = nt.nodes.new("ShaderNodeMapping")
    ck = nt.nodes.new("ShaderNodeTexChecker")
    ck.inputs["Color1"].default_value = lin("#7E8A5A")
    ck.inputs["Color2"].default_value = lin("#74804F")
    period = STRIDE / DUTY / 2          # one light+dark pair == ground travel per half cycle
    ck.inputs["Scale"].default_value = 2.0 / period
    nt.links.new(tc.outputs["Object"], mp.inputs["Vector"])
    nt.links.new(mp.outputs["Vector"], ck.inputs["Vector"])
    nt.links.new(ck.outputs["Color"], nt.nodes["Principled BSDF"].inputs["Base Color"])
    nt.nodes["Principled BSDF"].inputs["Roughness"].default_value = 1.0
    g.data.materials.append(m)
    return g, mp


def camera(name, loc, target, ortho=None, lens=50):
    cd = bpy.data.cameras.new(name)
    if ortho:
        cd.type = "ORTHO"
        cd.ortho_scale = ortho
    else:
        cd.lens = lens
    cam = bpy.data.objects.new(name, cd)
    cam.location = loc
    bpy.context.scene.collection.objects.link(cam)
    tgt = bpy.data.objects.new(name + "_tgt", None)
    tgt.location = target
    bpy.context.scene.collection.objects.link(tgt)
    c = cam.constraints.new("TRACK_TO")
    c.target = tgt
    c.track_axis, c.up_axis = "TRACK_NEGATIVE_Z", "UP_Y"
    return cam


def render_still(cam, path, res=(900, 700)):
    scn = bpy.context.scene
    scn.camera = cam
    scn.render.resolution_x, scn.render.resolution_y = res
    scn.render.filepath = path
    bpy.ops.render.render(write_still=True)


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    ob = build_mesh()
    rig = build_rig(ob)
    ground, ground_map = setup_scene()
    tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    print(f"[beaver] verts={len(ob.data.vertices)} tris={tris} bones={len(rig.data.bones)}")

    if "design" in ARGS:
        rig.animation_data_clear() if rig.animation_data else None
        tgt = (0, 0.18, 0.32)
        views = {
            "front": ((0, -4, 0.45), 1.5, None),
            "side":  ((-4, 0.18, 0.40), 1.9, None),
            "back":  ((0, 4, 0.45), 1.5, None),
            "34":    ((-2.1, -2.2, 1.25), None, 50),
            "head":  ((-0.9, -1.9, 0.75), None, 85),
            "back34": ((-2.0, 2.6, 1.6), None, 50),
        }
        for k, (loc, osc, lens) in views.items():
            cam = camera("Cam_" + k, loc, (0, -0.45, 0.45) if k == "head" else tgt, osc, lens or 50)
            render_still(cam, os.path.join(REND, f"design_{k}.png"))

    act = animate(rig)

    # ground scrolls toward +Y at foot speed so the loop reads as real walking
    v = STRIDE / (DUTY * CYCLE)
    ground_map.inputs["Location"].default_value = (0, 0, 0)
    ground_map.inputs["Location"].keyframe_insert("default_value", frame=0)
    ground_map.inputs["Location"].default_value = (0, -v * CYCLE, 0)
    ground_map.inputs["Location"].keyframe_insert("default_value", frame=CYCLE)
    nt_act = ground.data.materials[0].node_tree.animation_data.action
    for fc in nt_act.fcurves:
        for kp in fc.keyframe_points:
            kp.interpolation = "LINEAR"
        fc.modifiers.new("CYCLES")

    # sanity check: IK reaches its targets
    scn = bpy.context.scene
    for fr in (0, 8, 16, 24):
        scn.frame_set(fr)
        dg = bpy.context.evaluated_depsgraph_get()
        r = rig.evaluated_get(dg)
        for sx in "LR":
            gap = (r.pose.bones["shin." + sx].tail - r.pose.bones["foot_ik." + sx].head).length
            gap2 = (r.pose.bones["forearm." + sx].tail - r.pose.bones["hand_ik." + sx].head).length
            print(f"[ik] f{fr} {sx} hind gap={gap:.4f} front gap={gap2:.4f}")

    if "walk" in ARGS:
        side = camera("Cam_walk_side", (-4, 0.18, 1.2), (0, 0.18, 0.30), 1.9)
        persp = camera("Cam_walk_34", (-2.0, -2.0, 1.0), (0, 0.1, 0.3), None, 45)
        for cam, sub in ((side, "walk_side"), (persp, "walk_34")):
            scn.camera = cam
            scn.render.resolution_x, scn.render.resolution_y = 640, 440
            scn.render.filepath = os.path.join(REND, sub, "f_####")
            bpy.ops.render.render(animation=True)

    if "gaits" in ARGS:
        render_gait_tests(rig, ground, ground_map, act)
        rig.animation_data.action = act
    if "sizes" in ARGS:
        gaits = {"trot": (animate_gait(rig, "trot", GAITS["trot"]), gait_speed(GAITS["trot"]), GAITS["trot"]["frames"]),
                 "run": (animate_gait(rig, "run", GAITS["run"]), gait_speed(GAITS["run"]), GAITS["run"]["frames"])}
        render_size_tests(rig, ground, ground_map, gaits)
        rig.animation_data.action = act
        scn.frame_set(0)
        return   # test scene: don't overwrite beaver.blend
    if "family" in ARGS:
        gaits = {n: (animate_gait(rig, n, GAITS[n]), gait_speed(GAITS[n]), GAITS[n]["frames"])
                 for n in ("fastwalk", "trot", "run")}
        gaits["waddle"] = (act, STRIDE / (DUTY * CYCLE / FPS), CYCLE)
        render_size_tests(rig, ground, ground_map, gaits, {"C": FAMILY_C})
        rig.animation_data.action = act
        scn.frame_set(0)
        return   # test scene: don't overwrite beaver.blend
    chomp = animate_chomp(rig)
    if "chomp" in ARGS:
        rig.animation_data.action = chomp
        scn.frame_start, scn.frame_end = 0, CHOMP - 1
        for cam, sub in ((camera("Cam_chomp_side", (-4, -0.1, 1.0), (0, -0.1, 0.32), 1.5), "chomp_side"),
                         (camera("Cam_chomp_34", (-1.6, -2.2, 0.9), (0, -0.25, 0.32), None, 50), "chomp_34")):
            scn.camera = cam
            scn.render.resolution_x, scn.render.resolution_y = 640, 440
            scn.render.filepath = os.path.join(REND, sub, "f_####")
            bpy.ops.render.render(animation=True)
        scn.frame_start, scn.frame_end = 0, CYCLE - 1

    rig.animation_data.action = act
    scn.frame_set(0)
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(HERE, "beaver.blend"))

    if "export" in ARGS:
        clips = {
            "Walk": (sample_clip(rig, act, CYCLE), CYCLE,
                     {"Travel": "%.4f, -- model units the ground moves per loop (stride / duty)" % (STRIDE / DUTY)}),
            "Chomp": (sample_clip(rig, chomp, CHOMP), CHOMP, {"Fps": FPS}),
        }
        # the family gaits (Dad lumbers = fastwalk, Mom trots, Baby runs); played by distance like Walk
        for clip, gname in (("FastWalk", "fastwalk"), ("Trot", "trot"), ("Run", "run")):
            g = GAITS[gname]
            gact = animate_gait(rig, gname, g)
            clips[clip] = (sample_clip(rig, gact, g["frames"]), g["frames"],
                           {"Travel": "%.4f" % (g["stride"] / g["duty"])})
        rig.animation_data.action = act
        write_anim_module(rig, clips)
        if "animonly" not in ARGS:   # mesh unchanged: skip the FBX (no re-upload needed)
            export_roblox(ob, rig)


main()
