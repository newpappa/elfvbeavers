"""
Elf v Beavers - item icons for the UI (Frost & Timber style).

Renders every shop / bag item, plus a tree and a beaver, from the real game meshes:
same three-quarter camera and light for all, a bark-brown outline (Freestyle), transparent
background, 512 x 512. The PNGs land in art/ui/export/ and asphalt uploads them (input "ui").

Run (once per blend; each call opens the blend, renders, and quits):
  B=/Applications/Blender.app/Contents/MacOS/Blender
  $B -b art/props/props.blend   --python art/ui/build_icons.py -- props
  $B -b art/tree/tree.blend     --python art/ui/build_icons.py -- tree
  $B -b art/beaver/beaver.blend --python art/ui/build_icons.py -- beaver
"""
import bpy, math, os, sys
from mathutils import Vector, Euler, Matrix

HERE = os.path.dirname(os.path.abspath(__file__))
EXPORT = os.path.join(HERE, "export")
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
RES = 512
BARK = (0.042, 0.016, 0.008)  # #3A2215 in linear

# object -> (icon name, lean in degrees around the view axis, yaw, camera elevation)
SETS = {
    "props": {
        "Bulb": ("Bulb", 0, 20, 18),
        "CandyCane": ("CandyCane", -12, 30, 12),
        "Garland": ("Garland", 0, 0, 52),
        "Star": ("Star", 8, 15, 10),
        "Stick": ("Stick", -38, 0, 14),
        "Club": ("Club", -38, 0, 14),
        "BigClub": ("BigClub", -38, 0, 14),
        "IceWand": ("IceWand", -32, 0, 14),
        "TimeBomb": ("TimeBomb", 0, 25, 20),
        "Coal": ("Coal", 0, 25, 24),
        "Axe": ("Axe", -34, 90, 14),
    },
    "tree": {"Tree_Grown": ("Tree", 0, 0, 10)},
    "beaver": {"Beaver": ("Beaver", 0, -35, 14)},
}


def lin(h):
    h = h.lstrip("#")
    c = [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in c) + (1.0,)


def family(ob):
    out = [ob]
    for c in ob.children_recursive:
        out.append(c)
    return out


def world_bbox(obs):
    pts = []
    dg = bpy.context.evaluated_depsgraph_get()
    for o in obs:
        if o.type != "MESH":
            continue
        e = o.evaluated_get(dg)
        m = e.to_mesh()
        pts += [e.matrix_world @ v.co for v in m.vertices]
        e.to_mesh_clear()
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi, pts


def setup():
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_EEVEE_NEXT"
    scn.eevee.taa_render_samples = 48
    scn.render.film_transparent = True
    scn.render.resolution_x = scn.render.resolution_y = RES
    scn.render.resolution_percentage = 100
    scn.render.image_settings.file_format = "PNG"
    scn.render.image_settings.color_mode = "RGBA"
    scn.view_settings.view_transform = "Standard"
    scn.view_settings.look = "None"
    # bright, toy-like light: warm key from upper left, cool fill, soft sky
    for o in list(scn.objects):
        if o.type in ("LIGHT", "CAMERA"):
            bpy.data.objects.remove(o)
    w = bpy.data.worlds.new("IconWorld")
    w.use_nodes = True
    bg = w.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = lin("#DCEBFA")
    bg.inputs["Strength"].default_value = 1.0
    scn.world = w

    def sun(name, rot, col, energy, angle):
        d = bpy.data.lights.new(name, "SUN")
        d.color = lin(col)[:3]
        d.energy = energy
        d.angle = math.radians(angle)
        o = bpy.data.objects.new(name, d)
        o.rotation_euler = Euler(tuple(math.radians(a) for a in rot))
        scn.collection.objects.link(o)
    sun("Key", (45, 0, -40), "#FFF0D8", 3.4, 6)
    sun("Fill", (70, 0, 140), "#B8CCF2", 1.0, 30)
    sun("Rim", (-30, 0, 170), "#FFFFFF", 2.0, 4)

    # bark outline
    scn.render.use_freestyle = True
    scn.render.line_thickness_mode = "ABSOLUTE"
    scn.render.line_thickness = 1.0
    vl = scn.view_layers[0]
    vl.use_freestyle = True
    fs = vl.freestyle_settings
    fs.as_render_pass = False
    ls = fs.linesets[0] if fs.linesets else fs.linesets.new("Outline")
    ls.select_by_visibility = True
    ls.visibility = "VISIBLE"
    ls.select_silhouette = True
    ls.select_border = True
    ls.select_crease = False
    ls.select_contour = True
    ls.select_external_contour = True
    ls.select_material_boundary = False
    if ls.linestyle is None:
        ls.linestyle = bpy.data.linestyles.new("Bark")
    ls.linestyle.color = BARK[:3]
    ls.linestyle.thickness = 12.0
    ls.linestyle.thickness_position = "CENTER"
    ls.linestyle.caps = "ROUND"
    ls.linestyle.chaining = "PLAIN"

    cd = bpy.data.cameras.new("IconCam")
    cd.type = "ORTHO"
    cam = bpy.data.objects.new("IconCam", cd)
    scn.collection.objects.link(cam)
    scn.camera = cam
    return cam


def render(cam, root, name, lean, yaw, elev):
    scn = bpy.context.scene
    keep = set(family(root))
    for o in scn.objects:
        if o.type == "MESH":
            o.hide_render = o not in keep
    # pose the object: yaw about Z, then lean in the picture plane
    saved = root.matrix_world.copy()
    root.matrix_world = Matrix.Rotation(math.radians(yaw), 4, "Z") @ saved
    bpy.context.view_layer.update()
    lo, hi, _ = world_bbox(keep)
    centre = (lo + hi) / 2
    root.matrix_world = Matrix.Translation(-centre) @ root.matrix_world
    bpy.context.view_layer.update()
    # camera looks from the front (-Y), a little above, then rolls by `lean`
    e = math.radians(elev)
    d = Vector((0, -math.cos(e), math.sin(e)))
    cam.location = d * 50
    rot = d.to_track_quat("Z", "Y").to_euler()
    cam.rotation_euler = rot
    cam.rotation_euler.rotate_axis("Z", math.radians(lean))
    bpy.context.view_layer.update()
    # fit: project every vertex onto the camera plane
    _, _, pts = world_bbox(keep)
    inv = cam.matrix_world.inverted()
    xs = [(inv @ p).x for p in pts]
    ys = [(inv @ p).y for p in pts]
    w, h = max(xs) - min(xs), max(ys) - min(ys)
    cam.data.ortho_scale = max(w, h) * 1.16
    cam.data.shift_x = (max(xs) + min(xs)) / 2 / cam.data.ortho_scale
    cam.data.shift_y = (max(ys) + min(ys)) / 2 / cam.data.ortho_scale
    scn.render.filepath = os.path.join(EXPORT, f"Item_{name}.png")
    bpy.ops.render.render(write_still=True)
    root.matrix_world = saved
    print(f"[icons] {name} -> {scn.render.filepath}")


def main():
    which = ARGS[0] if ARGS else "props"
    os.makedirs(EXPORT, exist_ok=True)
    cam = setup()
    for ob in bpy.context.scene.objects:
        if ob.name == "Ground":
            ob.hide_render = True
    for obj_name, (name, lean, yaw, elev) in SETS[which].items():
        ob = bpy.data.objects.get(obj_name)
        if not ob:
            print("[icons] missing", obj_name)
            continue
        root = ob.parent if ob.parent and ob.parent.type == "ARMATURE" else ob
        if root is not ob:
            # rigged beaver: render the mesh, move the rig
            for o in bpy.context.scene.objects:
                if o.type == "MESH":
                    o.hide_render = o is not ob
            render_rigged(cam, root, ob, name, lean, yaw, elev)
        else:
            render(cam, ob, name, lean, yaw, elev)


def render_rigged(cam, rig, mesh, name, lean, yaw, elev):
    scn = bpy.context.scene
    saved = rig.matrix_world.copy()
    rig.matrix_world = Matrix.Rotation(math.radians(yaw), 4, "Z") @ saved
    bpy.context.view_layer.update()
    lo, hi, _ = world_bbox([mesh])
    rig.matrix_world = Matrix.Translation(-(lo + hi) / 2) @ rig.matrix_world
    bpy.context.view_layer.update()
    e = math.radians(elev)
    d = Vector((0, -math.cos(e), math.sin(e)))
    cam.location = d * 50
    cam.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    bpy.context.view_layer.update()
    _, _, pts = world_bbox([mesh])
    inv = cam.matrix_world.inverted()
    xs = [(inv @ p).x for p in pts]
    ys = [(inv @ p).y for p in pts]
    cam.data.ortho_scale = max(max(xs) - min(xs), max(ys) - min(ys)) * 1.16
    cam.data.shift_x = (max(xs) + min(xs)) / 2 / cam.data.ortho_scale
    cam.data.shift_y = (max(ys) + min(ys)) / 2 / cam.data.ortho_scale
    scn.render.filepath = os.path.join(EXPORT, f"Item_{name}.png")
    bpy.ops.render.render(write_still=True)
    rig.matrix_world = saved
    print(f"[icons] {name} -> {scn.render.filepath}")


main()
