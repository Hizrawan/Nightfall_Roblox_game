"""Build Nightfall assets headless:
  blender -b --factory-startup -P art/blender/build_nightfall.py -- [name patterns] [--sheet]

Per asset: parts are built with mhg primitives, unwrapped and baked (EMIT) to a hand-painted
PBR-ish colour texture, exported as a single GLB (baked texture embedded, solid Neon/Glass
parts become emissive/transparent Principled) to art/out/glb/, the EditableMesh luau data to
art/out/meshes/ (mhg), a preview render to art/previews/, and a manifest entry (roblox size,
tris, part list, origin convention) to art/out/manifest.json.
"""

import fnmatch
import math
import os
import sys
import time
import traceback

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

import bpy  # noqa: E402

import mhg  # noqa: E402
import assets_nightfall  # noqa: E402,F401  (registers assets)

GLB_DIR = os.path.join(mhg.ART, "out", "glb")
os.makedirs(GLB_DIR, exist_ok=True)

# Origin conventions for the manifest/installer (Blender: front -Y, up +Z, 1 unit = 1 stud).
ORIGIN_NOTES = {
    "Foundation": "bottom-centre; top surface at +3 (BuildingService surfaceY = pivot + 3)",
    "Wall": "foundation-top line at z=0; wall 0..+8, skirt -2..0",
    "Door": "foundation-top line at z=0; Frame feet at -2, Panel 0..+7 (separate part, swings)",
    "Roof": "bottom-centre; sits on the wall-top line",
    "Window": "foundation-top line at z=0 like Wall",
    "Fence": "foundation-top line at z=0 like Wall",
    "Stairs": "bottom-centre of the cell; flight rises towards +Y (back)",
    "Ramp": "bottom-centre of the cell; slope rises towards +Y (back) to +4",
}
TOOLS = {"StoneAxe", "StonePickaxe", "IronAxe", "IronPickaxe", "Machete", "WoodenSpear", "HuntingBow", "Arrow"}


def glb_material_for_solid(first, name):
    """Replace an mhg solid() emission-only material with a Principled glTF can export."""
    kind = first["rbx_material"]
    color = mhg.srgb(first["rbx_color"])
    mat = bpy.data.materials.new(f"{name}_glb")
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = 0.15 if kind == "Glass" else 0.45
    if "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = color
    elif "Emission" in bsdf.inputs:
        bsdf.inputs["Emission"].default_value = color
    strength = 2.0 if kind == "Neon" else 0.0
    if "Emission Strength" in bsdf.inputs:
        bsdf.inputs["Emission Strength"].default_value = strength
    if kind == "Glass":
        bsdf.inputs["Alpha"].default_value = 1.0 - float(first["rbx_transparency"])
    return mat


def build_one(name):
    spec = mhg.ASSETS[name]
    mhg.reset()
    mhg._materials.clear()
    parts = spec["fn"]()
    if not isinstance(parts, dict):
        parts = {"Main": parts}
    entry = {"category": spec["category"], "collide": spec["collide"], "parts": []}
    entry["origin"] = ORIGIN_NOTES.get(name, "grip (held tool)" if name in TOOLS else "ground-centre (bottom)")
    objects = []
    for part_name, obj in parts.items():
        mhg._apply_modifiers(obj)
        mhg._clean_materials(obj)
        mhg.smooth(obj, obj.get("smooth_angle", 40))
        first = obj.data.materials[0] if obj.data.materials else None
        textured = first is not None and "rbx_material" not in first
        record = {"name": part_name, "collide": bool(obj.get("rbx_collide", True))}
        if textured:
            mhg._unwrap(obj)
            image = None
            for attempt in range(3):
                image, _ = mhg._bake(obj, name, part_name, spec["texture"])
                # Metal GPU bakes can silently come back black; retry before accepting it.
                import numpy as np

                px = np.empty(image.size[0] * image.size[1] * 4, dtype=np.float32)
                image.pixels.foreach_get(px)
                if float(px[::4019].mean()) > 0.02:
                    break
                print(f"[art] WARN {name}_{part_name} bake came back black (attempt {attempt + 1}), retrying")
            record["texture"] = f"{name}_{part_name}.png"
            record["material"] = obj.get("rbx_material", "SmoothPlastic")
            obj.data.materials.clear()
            obj.data.materials.append(mhg._preview_material(image))
            try:
                image.pack()
            except Exception:
                pass
        else:
            record["material"] = first["rbx_material"] if first else "SmoothPlastic"
            record["color"] = mhg.rgb255(first["rbx_color"]) if first else [200, 200, 200]
            record["transparency"] = first["rbx_transparency"] if first else 0
            if first is not None:
                obj.data.materials.clear()
                obj.data.materials.append(glb_material_for_solid(first, f"{name}_{part_name}"))
        record.update(mhg._export_mesh(obj, name, part_name))
        obj.name = part_name
        obj.data.name = part_name
        entry["parts"].append(record)
        objects.append(obj)
    for obj in bpy.context.scene.objects:
        obj.select_set(False)
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    glb_path = os.path.join(GLB_DIR, f"{name}.glb")
    bpy.ops.export_scene.gltf(filepath=glb_path, export_format="GLB", use_selection=True, export_yup=True)
    entry["glb"] = f"{name}.glb"
    entry["glbBytes"] = os.path.getsize(glb_path)
    mhg._render_preview(name, objects)
    return entry


def make_sheet(names):
    """Contact sheet of previews on a dark backdrop (no PIL needed; Blender's own numpy)."""
    import numpy as np

    cells = []
    for name in names:
        path = os.path.join(mhg.OUT_PREVIEW, f"{name}.png")
        if not os.path.exists(path):
            continue
        img = bpy.data.images.load(path)
        w, h = img.size
        arr = np.empty(w * h * 4, dtype=np.float32)
        img.pixels.foreach_get(arr)
        arr = arr.reshape(h, w, 4)[::-1]  # to top-down rows
        cells.append((name, arr))
        bpy.data.images.remove(img)
    if not cells:
        return
    cols = 4
    cw = cells[0][1].shape[1]
    ch = cells[0][1].shape[0]
    rows = math.ceil(len(cells) / cols)
    pad = 12
    canvas = np.zeros((rows * (ch + pad) + pad, cols * (cw + pad) + pad, 4), dtype=np.float32)
    canvas[..., 0], canvas[..., 1], canvas[..., 2], canvas[..., 3] = 0.16, 0.17, 0.19, 1.0
    for i, (_name, arr) in enumerate(cells):
        r, c = divmod(i, cols)
        y0 = pad + r * (ch + pad)
        x0 = pad + c * (cw + pad)
        alpha = arr[..., 3:4]
        canvas[y0:y0 + ch, x0:x0 + cw] = arr * alpha + canvas[y0:y0 + ch, x0:x0 + cw] * (1 - alpha)
    img = bpy.data.images.new("sheet", width=canvas.shape[1], height=canvas.shape[0], alpha=True)
    img.pixels.foreach_set(canvas[::-1].ravel())
    out = os.path.join(mhg.ART, "sheet.png")
    img.filepath_raw = out
    img.file_format = "PNG"
    img.save()
    print(f"[sheet] {out} ({len(cells)} assets)")


def main():
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    if "--sheet-only" in args:
        make_sheet(list(mhg.ASSETS))
        return
    sheet = "--sheet" in args
    patterns = [a for a in args if a != "--sheet"] or ["*"]
    names = [n for n in mhg.ASSETS if any(fnmatch.fnmatch(n, p) for p in patterns)]
    entries, failed = {}, []
    for name in names:
        started = time.time()
        try:
            entry = build_one(name)
            entries[name] = entry
            tris = sum(p["tris"] for p in entry["parts"])
            print(f"[art] OK {name}: {len(entry['parts'])} part(s), {tris} tris, "
                  f"{entry['glbBytes'] // 1024} KiB GLB, {time.time() - started:.1f}s")
        except Exception:
            failed.append(name)
            print(f"[art] FAIL {name}\n{traceback.format_exc()}")
    if entries:
        mhg.write_manifest(entries)
    if sheet:
        make_sheet(names)
    print(f"[art] done: {len(entries)} built, {len(failed)} failed {failed}")


main()
