"""Animated GLB (exported from RAX_Monsters.blend) -> src/tools/MonsterClips/<Id>.json.

Each key stores, per bone, the local rotation (and translation when it moves) expressed for a rest
pose whose bone axes are world aligned. MonsterClipBuilder.luau conjugates it with the real rest
rotation of the bone in Studio, so the result does not depend on how an importer orients bones.
usage: python3 glb_to_clips.py <folder with <Id>_anim.glb> <output folder> Id...
"""
import json, struct, sys

LOOPS = {"Idle", "Walk", "Run", "Charge", "Fly"}
N = {"SCALAR": 1, "VEC3": 3, "VEC4": 4}

def qm(a, b):
    ax, ay, az, aw = a; bx, by, bz, bw = b
    return (aw*bx+ax*bw+ay*bz-az*by, aw*by-ax*bz+ay*bw+az*bx, aw*bz+ax*by-ay*bx+az*bw, aw*bw-ax*bx-ay*by-az*bz)
def qi(a): return (-a[0], -a[1], -a[2], a[3])
def rot(q, v): return qm(qm(q, (v[0], v[1], v[2], 0)), qi(q))[:3]
def mul(a, b): return (qm(a[0], b[0]), tuple(x+y for x, y in zip(a[1], rot(a[0], b[1]))))
def inv(a): q = qi(a[0]); return (q, tuple(-x for x in rot(q, a[1])))

def convert(path, name):
    b = open(path, "rb").read(); L = struct.unpack("<I", b[12:16])[0]
    g = json.loads(b[20:20+L]); B = b[28+L:]
    def acc(i):
        a = g["accessors"][i]; v = g["bufferViews"][a["bufferView"]]; n = N[a["type"]]
        o = v.get("byteOffset", 0)+a.get("byteOffset", 0); s = v.get("byteStride", 4*n)
        return [struct.unpack_from("<%df" % n, B, o+k*s) for k in range(a["count"])]
    nodes = g["nodes"]; J = g["skins"][0]["joints"]; par = {c: i for i, n in enumerate(nodes) for c in n.get("children", [])}
    order = []
    def walk(i): order.append(i); [walk(c) for c in nodes[i].get("children", []) if c in J]
    for j in J:
        if par.get(j) not in J: walk(j)
    rest = {j: (tuple(nodes[j].get("rotation", (0, 0, 0, 1))), tuple(nodes[j].get("translation", (0, 0, 0)))) for j in J}
    I = ((0, 0, 0, 1), (0, 0, 0)); W0 = {}
    for j in order: W0[j] = mul(W0.get(par.get(j), I), rest[j])
    out = {"Bones": [[nodes[j]["name"], nodes[par[j]]["name"] if par.get(j) in J else "", [round(x, 4) for x in W0[j][1]]] for j in order], "Clips": {}}
    for an in g["animations"]:
        ch = {}
        for c in an["channels"]:
            s = an["samplers"][c["sampler"]]; ch[(c["target"]["node"], c["target"]["path"])] = (acc(s["input"]), acc(s["output"]))
        T = [t[0] for t in max((v[0] for v in ch.values()), key=len)]; n = len(T); step = 1 if n <= 20 else 2 if n < 70 else 4
        fr = sorted(set(range(0, n, step)) | {n-1}); keys = []
        for f in fr:
            A = {}; row = []
            for j in order:
                def get(p, d):
                    c = ch.get((j, p)); return d if not c else c[1][min(f, len(c[1])-1)]
                l = (get("rotation", rest[j][0]), get("translation", rest[j][1])); p = par.get(j)
                W = mul(A.get(p, (I, I))[0], l); a = (qm(W[0], qi(W0[j][0])), W[1])
                pa = A.get(p, (I, I))[1]; pp = W0[p][1] if p in W0 else (0, 0, 0)
                X = mul(inv(mul(pa, (I[0], tuple(x-y for x, y in zip(W0[j][1], pp))))), a)
                A[j] = (W, a); q = X[0] if X[0][3] >= 0 else tuple(-x for x in X[0])
                e = [round(x, 4) for x in q]
                if max(abs(x) for x in X[1]) > .002: e += [round(x, 3) for x in X[1]]
                row.append(e)
            keys.append([round(T[f]-T[0], 4), row])
        c = an["name"].split("_", 1)[-1]; out["Clips"][c] = {"Loop": c in LOOPS, "Keys": keys}
    return out

src, dst = sys.argv[1:3]
for n in sys.argv[3:]:
    s = json.dumps(convert(f"{src}/{n}_anim.glb", n), separators=(",", ":")).replace(".0,", ",").replace(".0]", "]")
    open(f"{dst}/{n}.json", "w").write(s+"\n"); print(n, len(s))
