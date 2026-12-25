"""blender -b RAX_Dragons.blend -P export_roblox.py : everything Roblox needs, nothing in the .blend is changed.

  assets/monsters/<Element>Dragon.glb        mesh + 53 bones + textures, rest pose (upload as Model)
  <work folder>/Dragon_anim.glb              the baked clips of the shared rig (-> glb_to_clips.py)
  src/tools/DragonMeshes/<Element>.json       the VFX meshes (DragonInstaller uploads them)
  src/shared/DragonFx/<Element>.json         the VFX paths, one per piece (client DragonFx plays them)
usage: ... -P export_roblox.py -- <work folder>
"""
import bpy, json, os, sys
HERE = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.abspath(HERE+"/../../../..")
WORK = sys.argv[sys.argv.index("--")+1]
ELEMENTS = ("Fire", "Earth", "Wind", "Water")
# clip -> (strip in the Showcase track, VFX actions that belong to it)
FX = {"Claw": ("Attack1_Claw", "Attack1_Claw"), "Attack2": ("Attack2", "Attack2"), "Roar": ("Roar", "Roar"), "TakeOff": ("TakeOff", "Movement"), "Land": ("Land", "Movement")}

def select(scene, objects):
    bpy.context.window.scene = scene
    for o in bpy.context.view_layer.objects: o.select_set(False)
    for o in objects: o.hide_set(False); o.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]

def shared(name):
    """Variants of one round piece look the same in motion: one mesh is enough. Cracks and swirls differ."""
    return name if any(k in name for k in ("Crack", "Swirl", "Wave")) else name.split(".")[0]

def fcurves(ob):
    ad = ob.animation_data
    for layer in ad.action.layers:
        for strip in layer.strips:
            for bag in strip.channelbags:
                if bag.slot == ad.action_slot: return {(f.data_path, f.array_index): f for f in bag.fcurves}

def fx_mesh(me, image):
    """Triangles with one colour per corner, read from the gradient texture; axes as in Roblox (x, z, -y)."""
    me.calc_loop_triangles(); uv = me.uv_layers[0].data if me.uv_layers else None; px = image and image[0]; W, H = (image[1], image[2]) if image else (0, 0)
    verts = [[round(v.co.x, 3), round(v.co.z, 3), round(-v.co.y, 3)] for v in me.vertices]; tris = []; cols = []; index = {}
    for t in me.loop_triangles:
        tris += list(t.vertices)
        for l in t.loops:
            if px:
                u, v = uv[l].uv; x = min(W-1, max(0, int(u*W))); y = min(H-1, max(0, int(v*H))); o = (y*W+x)*4; c = tuple(round(px[o+k]*255) for k in range(3))
            else: c = (196, 184, 168)
            cols.append(index.setdefault(c, len(index)))
    return {"V": [x for v in verts for x in v], "F": tris, "C": cols, "P": [list(c) for c in index]}

os.makedirs(WORK, exist_ok=True); [os.makedirs(ROOT+d, exist_ok=True) for d in ("/src/shared/DragonFx", "/src/tools/DragonMeshes")]
for E in ELEMENTS:
    scene = bpy.data.scenes[E+" Dragon"]; rig = bpy.data.objects[E+"DragonRig"]; body = bpy.data.objects[E+"Dragon"]
    bpy.context.window.scene = scene
    track = rig.animation_data.nla_tracks["Showcase"]; start = {s.name: s.frame_start for s in track.strips}
    # --- effects: every piece is a child of the rig object, so its keys are already relative to the dragon
    images = {}; meshes = {}; clips = {k: [] for k in FX}
    for ob in sorted(bpy.data.collections[E+" VFX"].objects, key=lambda o: o.name):
        action = ob.animation_data.action.name.replace(f"VFX_{E}_", ""); curves = fcurves(ob); times = sorted({k.co.x for k in curves[("scale", 0)].keyframe_points})
        clip = next((k for k, (_, a) in FX.items() if a == action), None)
        if action == "Movement":
            clip = "TakeOff" if start["TakeOff"] <= times[0] < start["Fly"] else "Land" if start["Land"] <= times[0] <= start["Hurt"] else None
        if clip is None: continue
        base = start[FX[clip][0]]; me = ob.data; name = shared(me.name)
        if name not in meshes:
            tex = next((n.image for m in me.materials for n in m.node_tree.nodes if n.type == "TEX_IMAGE" and "Emissive" not in n.image.name), None)
            if tex and tex.name not in images: images[tex.name] = (list(tex.pixels), tex.size[0], tex.size[1])
            meshes[name] = fx_mesh(me, images[tex.name] if tex else None)
        keys = []
        for t in times:
            g = lambda path, i, d: curves[(path, i)].evaluate(t) if (path, i) in curves else d
            l = [g("location", i, 0) for i in range(3)]; q = [g("rotation_quaternion", i, (1, 0, 0, 0)[i]) for i in range(4)]; s = [g("scale", i, 1) for i in range(3)]
            n = sum(x*x for x in q)**.5 or 1; q = [x/n for x in q]
            keys.append([round((t-base)/30, 3), round(l[0], 2), round(l[2], 2), round(-l[1], 2), round(q[1], 3), round(q[3], 3), round(-q[2], 3), round(q[0], 3), round(s[0], 2), round(s[2], 2), round(s[1], 2)])
        clips[clip].append({"M": name.replace("VFX_", "").replace(E+"_", ""), "K": keys})
    for c in clips.values(): c.sort(key=lambda p: p["K"][0][0])
    meshes = {k.replace("VFX_", "").replace(E+"_", ""): v for k, v in meshes.items()}
    for folder, data in (("shared/DragonFx", clips), ("tools/DragonMeshes", meshes)):
        text = json.dumps(data, separators=(",", ":")).replace(".0,", ",").replace(".0]", "]")
        open(f"{ROOT}/src/{folder}/{E}.json", "w").write(text+"\n")
    print("FX", E, len(text), {k: len(v) for k, v in clips.items()}, {k: len(v["F"])//3 for k, v in meshes.items()})
    # --- model
    select(scene, [rig, body])
    for t in rig.animation_data.nla_tracks: t.mute = True
    rig.animation_data.action = None; scene.frame_set(0); rig.location = (0, 0, 0)
    for b in rig.pose.bones: b.matrix_basis.identity()
    bpy.ops.export_scene.gltf(filepath=f"{ROOT}/assets/monsters/{E}Dragon.glb", use_selection=True, use_active_scene=True, export_animations=False, export_def_bones=True, export_yup=True, export_rest_position_armature=True)

# --- clips: the four rigs are the same, so the fire dragon's is enough
scene = bpy.data.scenes["Fire Dragon"]; rig = bpy.data.objects["FireDragonRig"]; body = bpy.data.objects["FireDragon"]; select(scene, [rig])
for t in list(rig.animation_data.nla_tracks): rig.animation_data.nla_tracks.remove(t)
for a in sorted((a for a in bpy.data.actions if a.name.startswith("Dragon_")), key=lambda a: a.name):
    t = rig.animation_data.nla_tracks.new(); t.name = a.name; s = t.strips.new(a.name, int(a.frame_range[0]), a); s.action_slot = a.slots[0]
bpy.ops.export_scene.gltf(filepath=WORK+"/Dragon_anim.glb", use_selection=True, use_active_scene=True, export_animations=True, export_animation_mode="NLA_TRACKS", export_force_sampling=True, export_def_bones=True, export_optimize_animation_size=False, export_yup=True)
