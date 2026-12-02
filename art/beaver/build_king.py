"""
Elf v Beavers - the King Beaver: the regular beaver (beaver.blend, built by build_beaver.py)
posed standing up on his hind legs, tail flat on the ground behind as a prop, front paws resting
on the top of his trading desk. Baked into a static mesh (no bones) for the burrow.

Run (after build_beaver.py has saved beaver.blend):
  /Applications/Blender.app/Contents/MacOS/Blender -b --python build_king.py -- [design] [export]
  design : renders/king_*.png (with a stand-in desk)
  export : export/KingBeaver.fbx  (uses the beaver's BeaverPaint.png: same UV scheme)

Exported in studs at SCALE (studs = model units x 7.5 x SCALE), facing -Z; the desk top is
DESK_TOP studs high and its back edge DESK_BACK studs in front of his feet (src/server/KingBeaver.luau).
"""
import bpy, math, os, sys, random
from mathutils import Vector, Matrix, Euler

HERE = os.path.dirname(os.path.abspath(__file__))
ARGS = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
REND = os.path.join(HERE, "renders")
EXPORT = os.path.join(HERE, "export")
SCALE = 1.35                # the King is a big beaver
STUDS = 7.5 * SCALE         # studs per model unit for him
DESK_TOP = 3.0 / STUDS      # model units (desk is 3 studs tall)
DESK_BACK = -2.0 / STUDS    # back edge of the desk (y), the king faces -Y

# keep in step with build_beaver.export_roblox (same palette texture)
CW, CH = 16, 32


def s01(x):
    x = max(0.0, min(1.0, x))
    return x * x * (3 - 2 * x)


def pose(pb, rot=(0, 0, 0), off=(0, 0, 0)):
    """Rotate (degrees, armature axes, pivot = bone head) and offset, relative to the parent."""
    B = pb.bone.matrix_local
    h = B.to_translation()
    R = Euler(tuple(math.radians(a) for a in rot), "XYZ").to_matrix().to_4x4()
    D = Matrix.Translation(Vector(off)) @ Matrix.Translation(h) @ R @ Matrix.Translation(-h)
    pb.matrix_basis = B.inverted() @ D @ B


def paint_uvs(me):
    """The beaver's palette UVs (rest-pose heights), so BeaverPaint.png colours him the same."""
    nmat = len(me.materials)
    W_ = CW * nmat
    uv = me.uv_layers.new(name="UV")
    random.seed(7)
    for poly in me.polygons:
        col = random.randrange(CW)
        u = (poly.material_index * CW + col + 0.5) / W_
        for li in poly.loop_indices:
            z = me.vertices[me.loops[li].vertex_index].co.z
            v = (0.5 + (CH - 1) * s01((z - 0.05) / 0.55)) / CH
            uv.data[li].uv = (u, v)


def stand(rig):
    P = rig.pose.bones
    for pb in P:
        pb.matrix_basis.identity()
    LEAN = -78                          # body up from horizontal, leaning a little toward the desk
    pose(P["torso"], rot=(LEAN, 0, 0), off=(0, 0.04, 0.06))
    pose(P["pelvis"], rot=(42, 0, 0))    # rump back down toward the ground
    pose(P["chest"], rot=(-2, 0, 0))
    pose(P["head"], rot=(74, 0, 0))      # look ahead again, over the desk
    pose(P["tail1"], rot=(34, 0, 0))     # tail laid flat behind: the third leg of the tripod
    pose(P["tail2"], rot=(8, 0, 0))
    pose(P["tail3"], rot=(4, 0, 0))
    for s, sx in ((1, "L"), (-1, "R")):
        # big flat hind feet planted under the hips, toes out a touch
        pose(P["foot_ik." + sx], rot=(0, 0, -12 * s), off=(0.03 * s, -0.12, 0))
        # front paws on the desk top
        pose(P["hand_ik." + sx], rot=(-10, 0, 0), off=(-0.01 * s, DESK_BACK - 0.06 - (-0.12), DESK_TOP - 0.05 + 0.02))


def main():
    bpy.ops.wm.open_mainfile(filepath=os.path.join(HERE, "beaver.blend"))
    ob = bpy.data.objects["Beaver"]
    rig = bpy.data.objects["BeaverRig"]
    if rig.animation_data:
        rig.animation_data.action = None
    paint_uvs(ob.data)
    stand(rig)
    bpy.context.view_layer.update()

    P = rig.pose.bones
    head = rig.matrix_world @ P["head"].head
    tip = rig.matrix_world @ P["head"].tail
    print(f"[king] head bone {tuple(round(c * STUDS, 2) for c in head)} -> {tuple(round(c * STUDS, 2) for c in tip)} studs")
    for sx in "LR":
        hp = rig.matrix_world @ P["hand." + sx].head
        gap = (P["forearm." + sx].tail - P["hand_ik." + sx].head).length
        gap2 = (P["shin." + sx].tail - P["foot_ik." + sx].head).length
        print(f"[king] paw {sx} at {tuple(round(c * STUDS, 2) for c in hp)} studs, ik gaps front={gap:.3f} hind={gap2:.3f}")

    # bake the pose into a plain mesh
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
    me.name = "KingBeaver"
    king = bpy.data.objects.new("KingBeaver", me)
    bpy.context.scene.collection.objects.link(king)
    king.matrix_world = ob.matrix_world.copy()
    ob.hide_render = True
    ob.hide_set(True)
    zs = [v.co.z for v in me.vertices]
    print(f"[king] height {max(zs) * STUDS:.2f} studs, tris={sum(len(p.vertices) - 2 for p in me.polygons)}")

    if "design" in ARGS:
        os.makedirs(REND, exist_ok=True)
        bpy.ops.mesh.primitive_cube_add(size=1)
        desk = bpy.context.active_object
        desk.scale = (8 / STUDS, 3 / STUDS, DESK_TOP)
        desk.location = (0, DESK_BACK - 1.5 / STUDS, DESK_TOP / 2)
        dm = bpy.data.materials.new("Desk")
        dm.diffuse_color = (0.45, 0.25, 0.12, 1)
        desk.data.materials.append(dm)
        scn = bpy.context.scene
        for name, loc in (("side", (-3.2, -0.1, 0.55)), ("34", (-1.6, -2.2, 1.0)), ("front", (0.0, -3.0, 0.7)),
                          ("back34", (1.8, 1.9, 1.1))):
            cam_data = bpy.data.cameras.new("KCam_" + name)
            cam = bpy.data.objects.new("KCam_" + name, cam_data)
            scn.collection.objects.link(cam)
            cam.location = loc
            d = Vector((0, -0.1, 0.5)) - Vector(loc)
            cam.rotation_euler = d.to_track_quat("-Z", "Y").to_euler()
            cam_data.lens = 50
            scn.camera = cam
            scn.render.resolution_x, scn.render.resolution_y = 800, 800
            scn.render.filepath = os.path.join(REND, f"king_{name}.png")
            bpy.ops.render.render(write_still=True)
        bpy.data.objects.remove(desk)

    if "export" in ARGS:
        os.makedirs(EXPORT, exist_ok=True)
        me.materials.clear()
        m = bpy.data.materials.new("BeaverPaint")
        me.materials.append(m)
        for p in me.polygons:
            p.material_index = 0
        king.scale = (STUDS, STUDS, STUDS)
        bpy.ops.object.select_all(action="DESELECT")
        king.select_set(True)
        bpy.context.view_layer.objects.active = king
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        bpy.context.scene.unit_settings.scale_length = 0.01
        fbx = os.path.join(EXPORT, "KingBeaver.fbx")
        bpy.ops.export_scene.fbx(filepath=fbx, use_selection=True, object_types={"MESH"},
                                 apply_scale_options="FBX_SCALE_UNITS", axis_forward="Z", axis_up="Y",
                                 bake_anim=False, mesh_smooth_type="FACE")
        print("[export] wrote", fbx)


main()
