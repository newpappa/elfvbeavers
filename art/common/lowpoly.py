"""
Shared helpers for the Elf v Beavers low-poly props (tree, train, track).

Same look as the beaver (art/beaver/build_beaver.py): flat facets, one material per
palette swatch, and a painterly `Paint` vertex colour (random +-7% value per facet,
warmer on top and cooler underneath). Export bakes that into a small swatch texture,
because Roblox ignores vertex colours.

Props are modelled in studs (1 Blender unit = 1 stud), Z up, facing -Y.
"""
import bpy, bmesh, math, os, random, subprocess
from mathutils import Vector, Matrix, Euler


# ---------------------------------------------------------------- math
def lin(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple((x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4) for x in c) + (1.0,)


def s01(x):
    x = max(0.0, min(1.0, x))
    return x * x * (3 - 2 * x)


def lerp(a, b, t):
    return a + (b - a) * t


def frame_from(d):
    d = Vector(d).normalized()
    up = Vector((0, 0, 1)) if abs(d.z) < 0.95 else Vector((1, 0, 0))
    u = up.cross(d).normalized()
    v = d.cross(u).normalized()
    return u, v, d


# ---------------------------------------------------------------- geometry
class Geo:
    """Accumulates verts/faces with a palette material per face."""

    def __init__(self):
        self.v, self.f = [], []

    def add(self, verts, faces, mat):
        base = len(self.v)
        self.v.extend(Vector(p) for p in verts)
        for fc in faces:
            self.f.append(([base + i for i in fc], mat))
        return base

    def merge(self, other, m=None):
        base = len(self.v)
        for p in other.v:
            self.v.append((m @ p) if m else Vector(p))
        for idx, mat in other.f:
            self.f.append(([base + i for i in idx], mat))


def loft(rings, cap_start=True, cap_end=True, closed=True):
    n = len(rings[0])
    verts = [p for r in rings for p in r]
    faces = []
    for k in range(len(rings) - 1):
        a, b = k * n, (k + 1) * n
        for i in range(n if closed else n - 1):
            j = (i + 1) % n
            faces.append((a + i, a + j, b + j, b + i))
    for cap, ring_i, flip in ((cap_start, 0, True), (cap_end, len(rings) - 1, False)):
        if not cap:
            continue
        c = sum((Vector(p) for p in rings[ring_i]), Vector()) / n
        verts.append(tuple(c))
        ci = len(verts) - 1
        a = ring_i * n
        for i in range(n):
            faces.append((ci, a + (i + 1) % n, a + i) if flip else (ci, a + i, a + (i + 1) % n))
    return verts, faces


def tube(p0, p1, r0, r1, n=6, segs=1, caps=True, twist=None):
    p0, p1 = Vector(p0), Vector(p1)
    u, v, d = frame_from(p1 - p0)
    off = math.pi / n if twist is None else twist
    rings = []
    for k in range(segs + 1):
        t = k / segs
        c = p0.lerp(p1, t)
        r = lerp(r0, r1, t)
        rings.append([tuple(c + (u * math.cos(2 * math.pi * i / n + off) + v * math.sin(2 * math.pi * i / n + off)) * r)
                      for i in range(n)])
    return loft(rings, caps, caps)


def lathe(profile, n=8, axis="Z", center=(0, 0, 0), off=0.0, caps=(True, True)):
    """profile: [(radius, height)] bottom->top. Revolved around axis."""
    c = Vector(center)
    rings = []
    for r, h in profile:
        ring = []
        for i in range(n):
            a = 2 * math.pi * i / n + off
            if axis == "Z":
                ring.append(tuple(c + Vector((r * math.cos(a), r * math.sin(a), h))))
            elif axis == "Y":
                ring.append(tuple(c + Vector((r * math.cos(a), h, r * math.sin(a)))))
            else:  # X
                ring.append(tuple(c + Vector((h, r * math.cos(a), r * math.sin(a)))))
        rings.append(ring)
    vs, fs = loft(rings, caps[0], caps[1])
    if axis == "Y":   # loft winding flips for the Y lathe (left-handed frame)
        fs = [tuple(reversed(f)) for f in fs]
    return vs, fs


def box(center, size, bevel=0.0):
    cx, cy, cz = center
    sx, sy, sz = (s / 2 for s in size)
    if bevel <= 0:
        vs = [(cx + x * sx, cy + y * sy, cz + z * sz) for z in (-1, 1) for y in (-1, 1) for x in (-1, 1)]
        fs = [(0, 2, 3, 1), (4, 5, 7, 6), (0, 1, 5, 4), (2, 6, 7, 3), (0, 4, 6, 2), (1, 3, 7, 5)]
        return vs, fs
    # chamfered box: an octagonal prism along Y with chamfered vertical edges (cheap "soft" box)
    b = bevel
    prof = [(sx - b, sz), (sx, sz - b), (sx, -sz + b), (sx - b, -sz), (-sx + b, -sz), (-sx, -sz + b), (-sx, sz - b), (-sx + b, sz)]
    rings = []
    for y in (-sy, sy):
        rings.append([(cx + px, cy + y, cz + pz) for px, pz in prof])
    vs, fs = loft(rings, True, True)
    return vs, [tuple(reversed(f)) for f in fs]


def sphere(center, radii, seg=8, rings=5):
    verts, faces = [(0, 0, 1)], []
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
    c = Vector(center)
    return [tuple(c + Vector((p[0] * radii[0], p[1] * radii[1], p[2] * radii[2]))) for p in verts], faces


# ---------------------------------------------------------------- materials / objects
def make_mat(name, hexc, rough=0.8, emit=0.0):
    m = bpy.data.materials.get(name)
    if m:
        return m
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
    mix.inputs["A"].default_value = lin(hexc)
    nt.links.new(vc.outputs["Color"], mix.inputs["B"])
    nt.links.new(mix.outputs["Result"], bsdf.inputs["Base Color"])
    if emit:
        bsdf.inputs["Emission Color"].default_value = lin(hexc)
        bsdf.inputs["Emission Strength"].default_value = emit
    m.diffuse_color = lin(hexc)
    return m


def build_object(name, geo, palette, flat_mats=(), z_range=None, seed=7, jitter=0.07, collection=None):
    """palette: {mat: (hex, roughness[, emission])}. Paint = per-facet jitter + height light."""
    mats = list(palette.keys())
    mi = {n: i for i, n in enumerate(mats)}
    used = [m for m in mats if any(f[1] == m for f in geo.f)]
    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bv = [bm.verts.new(p) for p in geo.v]
    bm.verts.ensure_lookup_table()
    for idx, mat in geo.f:
        try:
            face = bm.faces.new([bv[i] for i in idx])
        except ValueError:
            continue
        face.material_index = used.index(mat)
        face.smooth = False
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    (collection or bpy.context.scene.collection).objects.link(ob)
    for n in used:
        spec = palette[n]
        me.materials.append(make_mat(n, spec[0], spec[1], spec[2] if len(spec) > 2 else 0.0))

    zs = [v.co.z for v in me.vertices] or [0]
    z0, z1 = z_range or (min(zs), max(zs))
    rnd = random.Random(seed)
    attr = me.color_attributes.new("Paint", "BYTE_COLOR", "CORNER")
    for poly in me.polygons:
        t = s01((poly.center.z - z0) / max(1e-6, z1 - z0))
        j = 1.0 + rnd.uniform(-jitter, jitter)
        g = 0.88 + 0.22 * t
        warm = 1.0 + 0.05 * s01((t - 0.4) / 0.6)
        col = (min(1, j * g * warm), min(1, j * g), min(1, j * g * (2 - warm)), 1.0)
        if used[poly.material_index] in flat_mats:
            col = (1, 1, 1, 1)
        for li in poly.loop_indices:
            attr.data[li].color = col
    me.color_attributes.active_color = attr
    ob["z_range"] = (z0, z1)
    return ob


# ---------------------------------------------------------------- export
def bake_palette(obs, palette, png_path, flat_mats=(), seed=11):
    """Replace per-swatch materials with one swatch texture (rows = height light, cols = jitter)."""
    mats = list(palette.keys())
    CW, CH = 8, 16
    W_, H_ = CW * len(mats), CH
    name = os.path.splitext(os.path.basename(png_path))[0]
    img = bpy.data.images.new(name, W_, H_)
    px = [0.0] * (W_ * H_ * 4)
    rnd = random.Random(seed)
    jit = [1.0 + rnd.uniform(-0.07, 0.07) for _ in range(CW)]
    for k, mname in enumerate(mats):
        h = palette[mname][0].lstrip("#")
        base = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
        flat = mname in flat_mats
        for y in range(CH):
            t = y / (CH - 1)
            g = 0.88 + 0.22 * t
            warm = 1.0 + 0.05 * s01((t - 0.4) / 0.6)
            for x in range(CW):
                j = 1.0 if flat else jit[x] * g
                w = 1.0 if flat else warm
                c = (min(1, base[0] * j * w), min(1, base[1] * j), min(1, base[2] * j * (2 - w)))
                i = ((y * W_) + k * CW + x) * 4
                px[i:i + 4] = [c[0], c[1], c[2], 1.0]
    img.pixels = px
    img.filepath_raw = png_path
    img.file_format = "PNG"
    img.save()
    tex_mat = bpy.data.materials.new(name)
    tex_mat.use_nodes = True
    tn = tex_mat.node_tree.nodes.new("ShaderNodeTexImage")
    tn.image = img
    tn.interpolation = "Closest"
    tex_mat.node_tree.links.new(tn.outputs["Color"], tex_mat.node_tree.nodes["Principled BSDF"].inputs["Base Color"])
    rnd = random.Random(seed + 1)
    for ob in obs:
        me = ob.data
        z0, z1 = ob.get("z_range", (0, 1))
        uv = me.uv_layers.new(name="UV")
        for poly in me.polygons:
            k = mats.index(me.materials[poly.material_index].name.split(".")[0])
            col = rnd.randrange(CW)
            u = (k * CW + col + 0.5) / W_
            t = s01((poly.center.z - z0) / max(1e-6, z1 - z0))
            v = (0.5 + (CH - 1) * t) / H_
            for li in poly.loop_indices:
                uv.data[li].uv = (u, v)
        for poly in me.polygons:
            poly.material_index = 0
        me.materials.clear()
        me.materials.append(tex_mat)
    return img


def export_fbx(obs, path):
    """Studs in, studs out (unit scale 0.01 + FBX_SCALE_UNITS, same as Beaver.fbx)."""
    bpy.ops.object.select_all(action="DESELECT")
    for o in obs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = obs[0]
    scn = bpy.context.scene
    old = scn.unit_settings.scale_length
    scn.unit_settings.scale_length = 0.01
    bpy.ops.export_scene.fbx(filepath=path, use_selection=True, object_types={"MESH", "EMPTY"},
                             apply_scale_options="FBX_SCALE_UNITS", axis_forward="Z", axis_up="Y",
                             bake_anim=False, mesh_smooth_type="FACE")
    scn.unit_settings.scale_length = old
    print("[export] wrote", path)


# ---------------------------------------------------------------- scene
def setup_scene(ground_hex="#E4E9EC", ground_size=200, bg_hex="#D9C6A8"):
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_EEVEE_NEXT"
    scn.eevee.taa_render_samples = 32
    scn.view_settings.view_transform = "Standard"
    scn.view_settings.look = "None"
    world = bpy.data.worlds.new("World")
    scn.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = lin(bg_hex)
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
    sun("Rim", (20, 0, 180), "#FFF3D6", 3.0, 4)

    bpy.ops.mesh.primitive_plane_add(size=ground_size)
    g = bpy.context.active_object
    g.name = "Ground"
    m = bpy.data.materials.new("GroundMat")
    m.use_nodes = True
    b = m.node_tree.nodes["Principled BSDF"]
    b.inputs["Base Color"].default_value = lin(ground_hex)
    b.inputs["Roughness"].default_value = 1.0
    g.data.materials.append(m)
    return g


def camera(name, loc, target, ortho=None, lens=50, parent=None):
    cd = bpy.data.cameras.new(name)
    if ortho:
        cd.type = "ORTHO"
        cd.ortho_scale = ortho
    else:
        cd.lens = lens
    cd.clip_end = 1000
    cam = bpy.data.objects.new(name, cd)
    cam.location = loc
    bpy.context.scene.collection.objects.link(cam)
    tgt = bpy.data.objects.new(name + "_tgt", None)
    tgt.location = target
    bpy.context.scene.collection.objects.link(tgt)
    if parent:
        cam.parent = parent
        tgt.parent = parent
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


def render_anim(cam, folder, res=(640, 440)):
    scn = bpy.context.scene
    scn.camera = cam
    scn.render.resolution_x, scn.render.resolution_y = res
    scn.render.filepath = os.path.join(folder, "f_####")
    bpy.ops.render.render(animation=True)


def make_gif(folder, out, fps=24, scale=None):
    frames = sorted(os.path.join(folder, f) for f in os.listdir(folder) if f.endswith(".png"))
    cmd = ["magick", "-delay", str(round(100 / fps)), "-loop", "0"] + frames
    if scale:
        cmd += ["-resize", scale]
    cmd += ["-layers", "Optimize", out]
    subprocess.run(cmd, check=False)
    print("[gif]", out)


def append_beaver(path, scale, loc=(0, 0, 0), rot_z=0.0):
    """Rest-pose beaver mesh for scale reference (beaver.blend is in model units; scale -> studs)."""
    with bpy.data.libraries.load(path) as (src, dst):
        dst.objects = ["Beaver"]
    ob = dst.objects[0]
    bpy.context.scene.collection.objects.link(ob)
    for md in list(ob.modifiers):
        ob.modifiers.remove(md)
    ob.parent = None
    ob.scale = (scale, scale, scale)
    ob.location = loc
    ob.rotation_euler = (0, 0, rot_z)
    return ob
