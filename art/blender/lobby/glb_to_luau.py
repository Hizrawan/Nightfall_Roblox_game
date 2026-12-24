"""RAX_Lobby.glb -> <out>/LobbyMeshData/{Index,D001..}.luau for src/tools/LobbyKitBuilder.luau.

Every mesh primitive is one blob: u32 vertexCount, u32 triangleCount, vec3 low, vec3 high (f32),
then per vertex u16x3 position (quantised in low..high), i8x3 normal, u8x3 colour, then u16/u32 indices.
All blobs are joined and stored as base64 in chunks below the script source limit.
usage: python3 glb_to_luau.py RAX_Lobby.glb <output folder>
"""
import base64, json, os, struct, sys
src, dst = sys.argv[1:3]
b = open(src, "rb").read(); L = struct.unpack("<I", b[12:16])[0]
g = json.loads(b[20:20 + L]); B = b[28 + L:]
FMT = {5126: "f", 5123: "H", 5125: "I", 5121: "B"}; N = {"SCALAR": 1, "VEC3": 3, "VEC4": 4}
def acc(i):
    a = g["accessors"][i]; v = g["bufferViews"][a["bufferView"]]; t = FMT[a["componentType"]]; n = N[a["type"]]
    o = v.get("byteOffset", 0) + a.get("byteOffset", 0); s = struct.calcsize(t) * n; s = v.get("byteStride", s)
    k = {"H": 65535, "B": 255}.get(t, 1) if a.get("normalized") else 1
    return [tuple(x / k for x in struct.unpack_from("<%d%s" % (n, t), B, o + j * s)) if k > 1 else struct.unpack_from("<%d%s" % (n, t), B, o + j * s) for j in range(a["count"])]
data = bytearray(); index = []
for node in g["nodes"]:
    if "mesh" not in node: continue
    for p in g["meshes"][node["mesh"]]["primitives"]:
        at = p["attributes"]; pos = acc(at["POSITION"]); nor = acc(at["NORMAL"]); col = acc(at["COLOR_0"]); idx = [x[0] for x in acc(p["indices"])]
        lo = [min(v[k] for v in pos) for k in range(3)]; hi = [max(v[k] for v in pos) for k in range(3)]
        seen = {}; vs = []; ix = []
        for i in idx:
            q = tuple(round((pos[i][k] - lo[k]) / max(hi[k] - lo[k], 1e-9) * 65535) for k in range(3))
            key = q + tuple(round(max(-1, min(1, c)) * 127) for c in nor[i]) + tuple(max(0, min(255, round(c * 255))) for c in col[i][:3])
            if key not in seen: seen[key] = len(vs); vs.append(key)
            ix.append(seen[key])
        tri = [ix[i:i + 3] for i in range(0, len(ix), 3)]; tri = [t for t in tri if len({vs[j][:3] for j in t}) == 3]
        off = len(data); wide = len(vs) > 65535
        data += struct.pack("<II6f", len(vs), len(tri), *lo, *hi)
        for v in vs: data += struct.pack("<3H3b3B", *v)
        for t in tri: data += struct.pack("<3I" if wide else "<3H", *t)
        index.append((node["name"][2:], g["materials"][p["material"]]["name"][2:], off, len(vs), len(tri)))
z = bytes(data)
t = base64.b64encode(z).decode(); os.makedirs(dst + "/LobbyMeshData", exist_ok=True); C = 190000; n = 0
for i in range(0, len(t), C): n += 1; open(f"{dst}/LobbyMeshData/D{n:03d}.luau", "w").write('return "%s"\n' % t[i:i + C])
open(f"{dst}/LobbyMeshData/Index.luau", "w").write("return {\n\tChunks = %d,\n\tSize = %d,\n\tMeshes = {\n%s\t},\n}\n" % (n, len(data), "".join('\t\t{ "%s", "%s", %d },\n' % x[:3] for x in index)))
print(len(index), "meshes", len(data), "->", len(z), n, "chunks", max(index, key=lambda x: x[4]), max(index, key=lambda x: x[3]), sum(x[4] for x in index))
