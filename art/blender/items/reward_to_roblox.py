"""RAX_Reward.glb (scene RAX_Reward: the "you got this" reveal) -> effect meshes and the clip.

Meshes: <PropMeshes>/Map_Fx_Halo|Star|Shock.json (same format as weapons/glb_to_meshes.py).
Clip:   <clip.json> = {"Fps", "Seconds", "Nodes": {name: {"Mesh", "At": first frame, "K": flat [scale, x, y, z, turn]}}};
        `turn` is radians round +Y for the item and round +Z (towards the viewer) for the flat effects.
usage: python3 reward_to_roblox.py RAX_Reward.glb <PropMeshes folder> <clip.json>
"""
import json, math, struct, sys

src, dst, clip = sys.argv[1:4]
b = open(src, "rb").read(); L = struct.unpack("<I", b[12:16])[0]
g = json.loads(b[20:20+L]); B = b[28+L:]
FMT = {5126: "f", 5123: "H", 5125: "I", 5121: "B"}; N = {"SCALAR": 1, "VEC3": 3, "VEC4": 4}
def acc(i):
    a = g["accessors"][i]; v = g["bufferViews"][a["bufferView"]]; f = FMT[a["componentType"]]; n = N[a["type"]]
    o = v.get("byteOffset", 0)+a.get("byteOffset", 0); s = struct.calcsize(f)*n
    return [struct.unpack_from("<%d%s" % (n, f), B, o+k*s) for k in range(a["count"])]
done = set(); kind = {}
for i, node in enumerate(g["nodes"]):
    if "mesh" not in node: continue
    name = g["meshes"][node["mesh"]]["name"]; kind[i] = name.replace("Fx_", "")
    if not name.startswith("Fx_") or name in done: continue
    done.add(name); parts = []
    for p in g["meshes"][node["mesh"]]["primitives"]:
        pos = acc(p["attributes"]["POSITION"]); seen = {}; V = []; F = []
        for x in acc(p["indices"]):
            k = tuple(round(c, 3)+0.0 for c in pos[x[0]])
            if k not in seen: seen[k] = len(seen); V += k
            F.append(seen[k])
        parts.append({"Mat": g["materials"][p["material"]]["name"][2:], "V": V, "F": F})
    open(f"{dst}/Map_{name}.json", "w").write(json.dumps(parts, separators=(",", ":"))+"\n"); print(name, len(parts[0]["F"])//3, "tris")
nodes = {}
tracks = {} # the exporter writes one animation per object, all over the whole scene range
for an in g["animations"]:
    for c in an["channels"]:
        tracks.setdefault(c["target"]["node"], {})[c["target"]["path"]] = acc(an["samplers"][c["sampler"]]["output"])
frames = max(len(v) for t in tracks.values() for v in t.values())
for i, t in tracks.items():
    node = g["nodes"][i]; full = lambda path, rest: t[path] if len(t.get(path, [])) == frames else [t[path][0] if path in t else tuple(node.get(path, rest))]*frames
    S = full("scale", (1, 1, 1)); P = full("translation", (0, 0, 0)); R = full("rotation", (0, 0, 0, 1))
    axis = 1 if node["name"] == "Item" else 2; turn = []; last = 0
    for q in R:
        a = 2*math.atan2(q[axis], q[3]); a += round((last-a)/math.tau)*math.tau; turn.append(a); last = a
    on = [f for f in range(frames) if S[f][0] > .01]
    lo, hi = max(on[0]-1, 0), min(on[-1]+1, frames-1)
    nodes[node["name"]] = {"Mesh": kind[i], "At": lo, "K": [round(x, 3)+0.0 for f in range(lo, hi+1) for x in (S[f][0], *P[f], turn[f])]}
s = json.dumps({"Fps": 30, "Seconds": round((frames-1)/30, 3), "Nodes": nodes}, separators=(",", ":"))
open(clip, "w").write(s+"\n"); print(frames, "frames", len(nodes), "nodes", len(s), "bytes")
