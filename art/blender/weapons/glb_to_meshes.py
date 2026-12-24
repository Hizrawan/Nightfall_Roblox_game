"""RAX_Weapons.glb (exported from the RAX_Weapons scene) -> src/tools/PropMeshes/<Id>.json.

One entry per material: {"Mat": name, "V": flat xyz list, "F": flat 0-based triangle list}, in Roblox axes
(tool forward = -Z, up = +Y, grip at the origin). Faces are flat shaded, so no normals are stored.
usage: python3 glb_to_meshes.py RAX_Weapons.glb <output folder>
"""
import json, struct, sys

src, dst = sys.argv[1:3]
b = open(src, "rb").read(); L = struct.unpack("<I", b[12:16])[0]
g = json.loads(b[20:20+L]); B = b[28+L:]
FMT = {5126: "f", 5123: "H", 5125: "I", 5121: "B"}; N = {"SCALAR": 1, "VEC3": 3}
def acc(i):
    a = g["accessors"][i]; v = g["bufferViews"][a["bufferView"]]; f = FMT[a["componentType"]]; n = N[a["type"]]
    o = v.get("byteOffset", 0)+a.get("byteOffset", 0); s = struct.calcsize(f)*n
    return [struct.unpack_from("<%d%s" % (n, f), B, o+k*s) for k in range(a["count"])]
for node in g["nodes"]:
    if "mesh" not in node: continue
    parts = []
    for p in g["meshes"][node["mesh"]]["primitives"]:
        pos = acc(p["attributes"]["POSITION"]); idx = [x[0] for x in acc(p["indices"])]
        seen = {}; V = []; F = []
        for i in idx:
            k = tuple(round(x, 3)+0.0 for x in pos[i])
            if k not in seen: seen[k] = len(seen); V += k
            F.append(seen[k])
        T = [F[i:i+3] for i in range(0, len(F), 3)]; T = [t for t in T if len(set(t)) == 3]
        parts.append({"Mat": g["materials"][p["material"]]["name"][2:], "V": V, "F": [x for t in T for x in t]})
    s = json.dumps(parts, separators=(",", ":")); open(f"{dst}/{node['name']}.json", "w").write(s+"\n"); print(node["name"], len(parts), len(s))
