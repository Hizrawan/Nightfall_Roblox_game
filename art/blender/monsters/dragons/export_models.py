"""blender -b -P export_models.py : builds the four dragons (dragon_model.py) and writes DragonModels.glb (rest pose, no animation)."""
import bpy, sys, os
D = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, D); sys.dont_write_bytecode = True
import dragon_model as M
bpy.ops.wm.read_factory_settings(use_empty=True)
os.makedirs(D+"/textures", exist_ok=True)
for n in M.STYLES:
    rig, ob = M.build(n, D+"/textures"); rig.data.name = n+"DragonRig"
bpy.ops.export_scene.gltf(filepath=D+"/DragonModels.glb", export_animations=False, export_def_bones=False, export_yup=True)
