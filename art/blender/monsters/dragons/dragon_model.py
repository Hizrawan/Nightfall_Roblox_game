"""Elemental dragons: one skeleton, four bodies (Fire, Earth, Wind, Water).

1 unit = 1 stud, front = +Y, up = +Z, left = -X (same convention as RAX_Monsters.blend).
Every face takes its colour from one small palette texture: column = material, row = shade / gradient.
"""
import bpy, bmesh, math, random
from mathutils import Vector, Matrix

V = Vector
COLS = ["body", "plate", "belly", "membrane", "horn", "spike", "wingbone", "claw", "eye", "mouth", "teeth", "moss", "glow", "dark"]
GLOW = {"eye": 1.0, "mouth": .9, "glow": 1.0}

def hx(s): return tuple(int(s[i:i+2], 16)/255 for i in (0, 2, 4))

# gradient stops: row 0 (dark / base) -> row 1 (light / tip)
STYLES = {
    "Fire": dict(
        body=["1d1013", "3b2026", "6a3436"], plate=["2b1216", "641c1a", "c23a1c"], belly=["a8663e", "dba66c", "f7d8a4"],
        membrane=["5a0f0c", "c42a0c", "ff6a12", "ffd24a"], horn=["5a1410", "e0480f", "ffc046"], spike=["7a1a0e", "ff5a10", "ffd050"],
        wingbone=["1c0f13", "3a1c22", "5a2a2c"], claw=["c22c0c", "ff7a1c", "ffe08a"], eye=["ff9a18", "ffe060", "fff6c0"],
        mouth=["b01808", "ff6a10", "ffd860"], teeth=["d8c8a8", "f6ecd8", "ffffff"], moss=["c22c0c", "ff6a10", "ffc040"],
        glow=["ff4a08", "ff9a20", "ffe880"], dark=["120a0c", "1a0e10", "241416"],
        girth=1.04, leg=1.12, horns="flame", tail="flame", member_glow=.55, limb="ridge"),
    "Earth": dict(
        body=["3a2e28", "66523f", "94795c"], plate=["57453a", "927556", "c4a478"], belly=["8d7253", "bd9f76", "e2cba2"],
        membrane=["6a4526", "a87440", "d39a58", "f0c884"], horn=["6a5a4c", "a89078", "dccbb0"], spike=["6b5a4a", "a48a6c", "d6bd98"],
        wingbone=["3c322e", "64544a", "8d7a68"], claw=["857260", "b9a68e", "e6dac4"], eye=["ff7a10", "ffb030", "ffe690"],
        mouth=["7a3418", "c8642c", "f0a050"], teeth=["d8c8a8", "f0e6d0", "ffffff"], moss=["3f5420", "6b8030", "98ac50"],
        glow=["e07818", "ffb040", "ffe090"], dark=["241d1d", "2e2626", "3a3030"],
        girth=1.1, leg=1.28, horns="rock", tail="rock", member_glow=.15, limb="rock"),
    "Wind": dict(
        body=["35345a", "585a88", "8a8fbc"], plate=["4d4f7c", "7a80ae", "b6bfe0"], belly=["98a0b4", "ccd4de", "f6faff"],
        membrane=["2c6f7c", "4cb0b0", "80e0d2", "ccfff0"], horn=["3c8a94", "6cd4cc", "d6fff4"], spike=["3a8c96", "66d6cc", "ccfff2"],
        wingbone=["34335a", "53558a", "7c82b4"], claw=["48aeb0", "8ce8dc", "eafffa"], eye=["70f040", "b8ff70", "f0ffd0"],
        mouth=["2c5a74", "4ab0b8", "a0f0e8"], teeth=["d8e0e8", "f0f6fa", "ffffff"], moss=["48aeb0", "8ce8dc", "eafffa"],
        glow=["40d8cc", "8cfff0", "e8fffc"], dark=["23223e", "2c2b4c", "38385e"],
        girth=.93, leg=.98, horns="feather", tail="swoop", member_glow=.25, limb="fin"),
    "Water": dict(
        body=["0c1c50", "163a92", "2f68cc"], plate=["102a6c", "1e54b8", "4a96ee"], belly=["8a9cba", "c2d0e2", "f4faff"],
        membrane=["0e3688", "1c6cd8", "44b0ff", "b0ecff"], horn=["1450b0", "2f98f4", "a8ecff"], spike=["1656bc", "34a4fa", "b4f0ff"],
        wingbone=["0b1a4c", "15347e", "2a58b0"], claw=["2a90ee", "7cd4ff", "ecfcff"], eye=["28c8ff", "8cf0ff", "f0ffff"],
        mouth=["0e4088", "2a90e8", "90e0ff"], teeth=["d8e4f0", "f0f8ff", "ffffff"], moss=["2a90ee", "7cd4ff", "ecfcff"],
        glow=["2098ff", "60d0ff", "e0faff"], dark=["081238", "0c1a48", "12245a"],
        girth=.98, leg=1.06, horns="fin", tail="splash", member_glow=.35, limb="splash"),
}

# ---------------------------------------------------------------- skeleton
SPINE = [  # name, head (y, z)
    ("Tail6", (-23.2, 2.7)), ("Tail5", (-20.0, 1.7)), ("Tail4", (-16.8, 1.9)), ("Tail3", (-13.6, 3.2)), ("Tail2", (-10.6, 5.2)),
    ("Tail1", (-7.8, 7.1)), ("Hips", (-5.2, 8.3)), ("Spine", (-2.2, 9.0)), ("Chest", (1.0, 10.2)), ("Neck1", (4.4, 12.5)),
    ("Neck2", (6.1, 14.8)), ("Neck3", (6.7, 17.2)), ("Neck4", (7.0, 19.5)), ("Head", (8.0, 21.4)),
]
HEAD_END = (13.4, 20.4)
TAIL_END = (-26.4, 5.0)
HEAD_AXIS = V((0, 5.4, -.75)).normalized()

def limb_points(side):  # side: -1 left, +1 right
    m = lambda x, y, z: V((x*side, y, z))
    return {
        "FUpper": m(2.2, 3.0, 9.9), "FFore": m(3.5, 1.5, 6.1), "FPaw": m(3.3, 3.9, 1.7), "FPawEnd": m(3.4, 5.6, .45),
        "BThigh": m(1.8, -5.0, 8.3), "BShin": m(3.3, -2.7, 5.2), "BFoot": m(3.2, -6.6, 2.9), "BPaw": m(3.3, -5.4, .85), "BPawEnd": m(3.4, -3.7, .45),
        "WUpper": m(1.5, 1.4, 12.6), "WFore": m(6.0, -2.4, 16.2), "WHand": m(10.6, .6, 21.8), "WThumb": m(11.0, 2.0, 23.4),
        "W1a": m(10.6, .6, 21.8), "W1b": m(17.0, -2.4, 22.2), "W1End": m(23.6, -7.4, 18.4),
        "W2a": m(10.6, .5, 21.6), "W2b": m(16.0, -4.2, 18.4), "W2End": m(20.4, -9.6, 11.8),
        "W3a": m(10.5, .4, 21.4), "W3b": m(13.4, -5.6, 16.0), "W3End": m(15.2, -11.4, 9.0),
        "W4a": m(10.4, .3, 21.2), "W4b": m(10.2, -6.0, 15.2), "W4End": m(9.2, -11.4, 9.0),
    }

LIMB_BONES = [  # name, parent, head key, tail key
    ("FUpper", "Chest", "FUpper", "FFore"), ("FFore", "FUpper", "FFore", "FPaw"), ("FPaw", "FFore", "FPaw", "FPawEnd"),
    ("BThigh", "Hips", "BThigh", "BShin"), ("BShin", "BThigh", "BShin", "BFoot"), ("BFoot", "BShin", "BFoot", "BPaw"), ("BPaw", "BFoot", "BPaw", "BPawEnd"),
    ("WUpper", "Chest", "WUpper", "WFore"), ("WFore", "WUpper", "WFore", "WHand"), ("WHand", "WFore", "WHand", "WThumb"),
] + [(f"W{i}a", "WHand", f"W{i}a", f"W{i}b") for i in range(1, 5)] + [(f"W{i}b", f"W{i}a", f"W{i}b", f"W{i}End") for i in range(1, 5)]

def make_rig(name):
    arm = bpy.data.armatures.new(name+"Rig"); ob = bpy.data.objects.new(name+"Rig", arm)
    bpy.context.scene.collection.objects.link(ob); bpy.context.view_layer.objects.active = ob
    bpy.ops.object.mode_set(mode="EDIT"); eb = arm.edit_bones
    def add(n, h, t, p=None, deform=True):
        b = eb.new(n); b.head, b.tail = h, t; b.use_deform = deform; b.align_roll(V((1, 0, 0)))
        if p: b.parent = eb[p]
        return b
    add("Root", V((0, 0, 0)), V((0, 3, 0)))
    pts = {n: V((0, *p)) for n, p in SPINE}; names = [n for n, _ in SPINE]
    fw = names[names.index("Hips"):]
    par = "Root"
    for i, n in enumerate(fw):
        add(n, pts[n], pts[fw[i+1]] if i+1 < len(fw) else V((0, *HEAD_END)), par); par = n
    par = "Hips"
    for i in range(1, 7):
        add(f"Tail{i}", pts[f"Tail{i}"], pts[f"Tail{i+1}"] if i < 6 else V((0, *TAIL_END)), par); par = f"Tail{i}"
    h = pts["Head"]
    add("Jaw", h+V((0, .7, -.75)), h+V((0, 4.6, -1.75)), "Head")
    add("Mouth", h+V((0, 5.2, -1.3)), h+V((0, 7.2, -1.6)), "Head")  # VFX socket
    for s, sd in (("_L", -1), ("_R", 1)):
        p = limb_points(sd)
        for n, pa, a, b in LIMB_BONES:
            add(n+s, p[a], p[b], pa if pa in ("Chest", "Hips") else pa+s)
        add("IK_F"+s, p["FPaw"], p["FPawEnd"], "Root", False)
        add("IK_B"+s, p["BFoot"], p["BPaw"], "Root", False)
    bpy.ops.object.mode_set(mode="POSE")
    for s in ("_L", "_R"):
        for tgt, ik, foot in (("IK_F", "FFore", "FPaw"), ("IK_B", "BShin", "BFoot")):
            c = ob.pose.bones[ik+s].constraints.new("IK"); c.target = ob; c.subtarget = tgt+s; c.chain_count = 2; c.iterations = 60; c.use_stretch = False
            c = ob.pose.bones[foot+s].constraints.new("COPY_ROTATION"); c.target = ob; c.subtarget = tgt+s
    for b in ob.pose.bones: b.rotation_mode = "QUATERNION"
    bpy.ops.object.mode_set(mode="OBJECT")
    col = arm.collections.new("Controls (IK)"); d = arm.collections.new("Bones")
    for b in arm.bones: (col if b.name.startswith("IK_") else d).assign(b)
    ob.show_in_front = True; arm.display_type = "STICK"
    return ob

# ---------------------------------------------------------------- mesh helpers
class Geo:
    def __init__(self, seed): self.v = []; self.w = []; self.f = []; self.rng = random.Random(seed)
    def vert(self, p, w): self.v.append(V(p)); self.w.append(w); return len(self.v)-1
    def face(self, idx, col, vv=None, flip=False):
        # vv: None = shade from the normal, number = flat, list = per corner
        self.f.append((list(idx), col, vv, flip))

def catmull(rows, t):  # rows of equal length tuples, t in 0..len-1
    i = min(int(t), len(rows)-2); u = t-i
    g = lambda k: rows[max(0, min(len(rows)-1, k))]
    a, b, c, d = g(i-1), g(i), g(i+1), g(i+2)
    return [.5*(2*q+(r-p)*u+(2*p-5*q+4*r-s)*u*u+(3*q-p-3*r+s)*u**3) for p, q, r, s in zip(a, b, c, d)]

def blend(a, b, t):
    o = {k: x*(1-t) for k, x in a.items()}
    for k, x in b.items(): o[k] = o.get(k, 0)+x*t
    return o

def chain_weight(bounds, s, soft=.42):
    """bounds: [(bone, start, end)] along one line; smooth change of bone around every joint."""
    for i, (n, a, b) in enumerate(bounds):
        if s <= b or i == len(bounds)-1:
            L = b-a; w = {n: 1.0}
            if i+1 < len(bounds):
                z = min(L, bounds[i+1][2]-bounds[i+1][1])*soft
                if s > b-z: return blend(w, {bounds[i+1][0]: 1.0}, .5*(s-(b-z))/z)
            if i > 0:
                z = min(L, bounds[i-1][2]-bounds[i-1][1])*soft
                if s < a+z: return blend(w, {bounds[i-1][0]: 1.0}, .5*((a+z)-s)/z)
            return w

def tube(g, rows, weight, col, n=7, rings=None, cap=True, shade=None):
    """rows: (pos, side radius, depth radius, side axis). Diamond facets: every ring is turned by half a step."""
    prev = None; R = []
    for k, (p, a, b, sidev) in enumerate(rows):
        t = (rows[min(k+1, len(rows)-1)][0]-rows[max(k-1, 0)][0]).normalized()
        s = (sidev-t*sidev.dot(t)).normalized(); d = t.cross(s); ring = []
        for j in range(n):
            th = 2*math.pi*(j+.5*(k % 2))/n
            ring.append(g.vert(p+s*(math.cos(th)*a)+d*(math.sin(th)*b), weight(k)))
        R.append(ring)
    for k in range(len(R)-1):
        A, B = R[k], R[k+1]; o = k % 2
        for j in range(n):
            j1 = (j+1) % n
            if o == 0: tr = [(A[j], A[j1], B[j]), (A[j1], B[j1], B[j])]
            else: tr = [(A[j], B[j1], B[j]), (A[j], A[j1], B[j1])]
            for f in tr: g.face(f, col, shade(k/(len(R)-1)) if shade else None)
    if cap: g.face(R[0][::-1], col); g.face(R[-1], col)
    return R

def blade(g, base, d, L, w, th, col, weight, wdir, curve=V((0, 0, 0)), seg=4, grad=(.0, 1.0), power=.85, belly=.0):
    """Curved horn / fin / flame: diamond section that runs out into a point. belly > 0 swells the middle."""
    d = d.normalized(); rows = []
    for i in range(seg):
        t = i/seg; p = base+d*(L*t)+curve*(L*t*t)
        tan = (d+curve*(2*t)).normalized(); wd = (wdir-tan*wdir.dot(tan)).normalized(); td = tan.cross(wd)
        k = (1-t)**power*(1+belly*math.sin(math.pi*min(1, t*1.35)))*(.62 if i == 0 and seg > 2 else 1)
        rows.append([g.vert(p+wd*(w*k), weight), g.vert(p+td*(th*k), weight), g.vert(p-wd*(w*k), weight), g.vert(p-td*(th*k), weight)])
    tip = g.vert(base+d*L+curve*L, weight); G = lambda t: grad[0]+(grad[1]-grad[0])*t
    for i in range(seg-1):
        for j in range(4):
            a, b, c, e = rows[i][j], rows[i][(j+1) % 4], rows[i+1][(j+1) % 4], rows[i+1][j]; u, v = G(i/seg), G((i+1)/seg)
            g.face((a, b, c, e), col, [u, u, v, v])
    for j in range(4): u = G((seg-1)/seg); g.face((rows[-1][j], rows[-1][(j+1) % 4], tip), col, [u, u, G(1)])
    g.face(rows[0][::-1], col, G(0))

def plate(g, c, along, normal, L, w, h, col, weight, vv=None):
    """Kite shaped scale with a raised ridge, the crystal look of the reference."""
    along = (along-normal*along.dot(normal)).normalized(); side = along.cross(normal).normalized()
    o = [c-along*(L*.42), c+side*(w*.5)-along*(L*.1), c+along*(L*.62)+normal*(h*.55), c-side*(w*.5)-along*(L*.1)]
    r1 = g.vert(c-along*(L*.12)+normal*h, weight); u = g.vert(c-normal*(h*.9), weight)
    i = [g.vert(p, weight) for p in o]
    for a, b in ((0, 1), (1, 2), (2, 3), (3, 0)): g.face((i[a], i[b], r1), col, vv)
    for a, b in ((0, 1), (1, 2), (2, 3), (3, 0)): g.face((i[b], i[a], u), col, vv)

def rock(g, c, r, up, weight, col="plate", moss=False, tall=1.25):
    """Irregular faceted boulder."""
    rng = g.rng; up = up.normalized(); a = up.orthogonal().normalized(); b = up.cross(a); n = 6
    low = []; mid = []
    for j in range(n):
        th = 2*math.pi*j/n; q = a*math.cos(th)+b*math.sin(th)
        low.append(g.vert(c+q*r*rng.uniform(.85, 1.05)-up*r*.55, weight))
        q = a*math.cos(th+.4)+b*math.sin(th+.4)
        mid.append(g.vert(c+q*r*rng.uniform(.6, .9)+up*r*rng.uniform(.25, .5), weight))
    t = g.vert(c+up*r*tall+a*rng.uniform(-.3, .3)*r+b*rng.uniform(-.3, .3)*r, weight)
    bot = g.vert(c-up*r, weight)
    for j in range(n):
        k = (j+1) % n
        g.face((low[j], low[k], mid[j]), col); g.face((low[k], mid[k], mid[j]), col)
        g.face((mid[j], mid[k], t), "moss" if moss else col); g.face((low[k], low[j], bot), "dark")

# ---------------------------------------------------------------- body
#        y, z, half width, up, down
BODY = [
    (-26.0, 4.7, .16, .16, .16), (-23.2, 2.75, .42, .42, .4), (-20.0, 1.75, .66, .66, .6), (-16.8, 1.95, .9, .9, .8), (-13.6, 3.2, 1.18, 1.18, 1.05),
    (-10.6, 5.2, 1.5, 1.5, 1.35), (-7.8, 7.1, 1.95, 1.85, 1.75), (-5.2, 8.3, 2.25, 2.15, 2.0), (-2.2, 9.0, 2.05, 2.1, 1.95), (1.0, 10.2, 2.65, 2.5, 2.75),
    (3.0, 11.3, 2.6, 2.3, 2.85), (4.7, 12.8, 2.0, 1.85, 2.2), (6.1, 14.8, 1.42, 1.4, 1.6), (6.75, 17.2, 1.14, 1.12, 1.25), (7.05, 19.4, 1.02, 1.0, 1.05), (7.9, 21.2, .98, .85, .9),
]

class Body:
    def __init__(self, g, st):
        self.g = g; self.st = st; k = st["girth"]
        self.rows = [(y, z, w*k, u*k, d*k) for y, z, w, u, d in BODY]
        joints = [SPINE_IDX[n] for n, _ in SPINE]
        self.bounds = [(n, joints[i], joints[i+1] if i+1 < len(joints) else len(BODY)-1) for i, (n, _) in enumerate(SPINE)]
        self.bounds[0] = (self.bounds[0][0], 0, self.bounds[0][2])
    def frame(self, s):
        y, z, w, u, d = catmull(self.rows, s); e = .05
        a = catmull(self.rows, max(0, s-e)); b = catmull(self.rows, min(len(self.rows)-1.001, s+e))
        t = V((0, b[0]-a[0], b[1]-a[1])).normalized(); return V((0, y, z)), t, V((0, -t.z, t.y)), w, u, d
    def point(self, s, th, off=0.0):  # th = 0 on the back, pi at the belly
        c, t, n, w, u, d = self.frame(s); r = u if math.cos(th) > 0 else d
        nx, nn = math.sin(th)/max(w, .01), math.cos(th)/max(r, .01); q = V((nx, 0, 0))+n*nn
        return c+V((w*math.sin(th), 0, 0))+n*(r*math.cos(th))+q.normalized()*off
    def normal(self, s, th): return (self.point(s, th, 1)-self.point(s, th, 0)).normalized()
    def weight(self, s): return chain_weight(self.bounds, s)
    def build(self):
        g = self.g; N = 12; M = 46; R = []; top = len(self.rows)-1
        S = [top*i/(M-1) for i in range(M)]
        for k, s in enumerate(S):
            R.append([g.vert(self.point(min(s, top-.001), 2*math.pi*(j+.5*(k % 2))/N), self.weight(s)) for j in range(N)])
        for k in range(M-1):
            A, B = R[k], R[k+1]
            for j in range(N):
                j1 = (j+1) % N
                tr = [(A[j], A[j1], B[j]), (A[j1], B[j1], B[j])] if k % 2 == 0 else [(A[j], B[j1], B[j]), (A[j], A[j1], B[j1])]
                for f in tr: g.face(f, "body")
        g.face(R[0], "body"); g.face(R[-1], "body")
    def scutes(self):
        """Belly bands from the throat to the tail."""
        g = self.g; s = len(self.rows)-1.25; i = 0
        while s > 2.2:
            c, t, n, w, u, d = self.frame(s); step = .36 if s > 11 else .32 if s > 7 else .36
            half = 1.02 if s > 7 else .9; lift = .2+.05*min(2.5, w); m = 4
            a = [g.vert(self.point(s, math.pi+half*(2*j/m-1), .07 if j in (0, m) else lift*.55), self.weight(s)) for j in range(m+1)]
            b = [g.vert(self.point(s-step*1.12, math.pi+half*.96*(2*j/m-1), .09 if j in (0, m) else lift*1.45), self.weight(s-step)) for j in range(m+1)]
            z = [g.vert(self.point(s-step*.7, math.pi+half*.7*(2*j/m-1), -.25), self.weight(s-step)) for j in range(m+1)]
            sh = .62+.16*(i % 2)
            for j in range(m):
                e = -.14 if j in (0, m-1) else .08
                g.face((a[j], a[j+1], b[j+1], b[j]), "belly", [sh+e+.1, sh+e+.1, sh+e-.12, sh+e-.12]); g.face((b[j], b[j+1], z[j+1], z[j]), "belly", .08); g.face((z[j], z[j+1], a[j+1], a[j]), "belly", .1)
            g.face((a[0], b[0], z[0]), "belly", .1); g.face((a[-1], z[-1], b[-1]), "belly", .1)
            s -= step; i += 1

SPINE_IDX = {"Tail6": 1, "Tail5": 2, "Tail4": 3, "Tail3": 4, "Tail2": 5, "Tail1": 6, "Hips": 7, "Spine": 8, "Chest": 9, "Neck1": 10.85, "Neck2": 12, "Neck3": 13, "Neck4": 14, "Head": 15}

def scales(g, b, st):
    """Rows of kite scales on the flanks, back and neck."""
    k = st["girth"]
    for row, (th, size) in enumerate(((.42, 1.0), (.95, 1.15), (1.5, 1.0))):
        s = 14.4-.2*row
        while s > 2.6:
            c, t, n, w, u, d = b.frame(s); r = max(w, .3)
            for sd in (-1, 1):
                a = th*sd; g.rng.random()
                plate(g, b.point(s, a, .0), -t+b.normal(s, a)*.12, b.normal(s, a), r*.98*size, r*.62*size, r*.15, "plate" if (row+int(s*2.6)) % 3 == 0 else "body", b.weight(s))
            s -= .5 if s > 9 else .42

def dorsal(g, b, st):
    kind = st["horns"]; s = 14.55; i = 0
    while s > .9:
        c, t, n, w, u, d = b.frame(s); big = 1.15 if i % 2 == 0 else .72
        h = (.75+1.15*min(1, w/2.0))*big
        if 9.2 < s < 11: h *= .85
        base = b.point(s, 0, -.12); dr = n*.8-t*.75
        if kind == "rock":
            blade(g, base, n*1.0-t*.35, h*.95, h*.52, h*.42, "spike", b.weight(s), t, seg=2, power=.7, grad=(.1, .9))
        elif kind == "flame": blade(g, base, dr, h*1.45, h*.36, .13+.05*w, "spike", b.weight(s), t, curve=n*.28, grad=(0, 1))
        elif kind == "feather": blade(g, base, n*.55-t, h*1.6, h*.3, .1, "spike", b.weight(s), t, curve=n*.3, belly=.35)
        else: blade(g, base, n*.75-t*.8, h*1.45, h*.42, .1, "spike", b.weight(s), t, curve=n*.22-t*.1, belly=.3)
        s -= .47; i += 1

def tail_tip(g, b, st):
    w6 = {"Tail6": 1.0}; tip = V((0, *TAIL_END)); c, t, n, *_ = b.frame(.6); back = -t; up = n; X = V((1, 0, 0)); kind = st["tail"]
    if kind == "flame":
        for i in range(11):
            a = i*2.4; q = X*math.sin(a)*.8+up*math.cos(a); p = b.point(.12+.13*i, 0, -.25)
            blade(g, p, back*(.9-.05*i)+q*.55+V((0, 0, .45)), 3.9-.22*i, .52, .3, "glow" if i % 3 else "spike", w6 if i < 7 else b.weight(.13*i), q.cross(back), curve=V((0, 0, .32))-q*.12, belly=.5)
    elif kind == "rock":
        rock(g, tip+up*.1, 1.15, up, w6, "plate", True); rock(g, tip+back*.8+up*.4, .8, back+up, w6, "spike", False, 2.2)
        for i in range(6):
            a = i*1.05; q = X*math.sin(a)+up*math.cos(a); blade(g, tip+q*.35, q+back*.35, 2.0+.5*(i % 2), .55, .5, "spike", w6, back, seg=2, power=.7, grad=(.1, .9))
    elif kind == "swoop":
        for i, (L, cv, sx) in enumerate(((7.6, 1.0, 0), (5.6, .75, .35), (5.6, .75, -.35), (4.0, .5, .55), (4.0, .5, -.55), (3.0, 1.1, 0))):
            blade(g, b.point(.25+.2*i, 0, -.2), back*.8+up*.25+X*sx, L, .62, .12, "spike", w6, up, curve=(up*.75-back*.15)*cv, seg=6, belly=.8, power=.8)
    else:
        for i, (L, cv, sx) in enumerate(((5.8, 1.0, 0), (4.8, .9, .5), (4.8, .9, -.5), (3.6, .6, .8), (3.6, .6, -.8), (3.2, 1.3, .15), (2.8, 1.4, -.2))):
            blade(g, b.point(.2+.18*i, 0, -.2), back*.7+up*.3+X*sx, L, .72, .2, "glow" if i in (0, 5) else "spike", w6, up, curve=(up*.8-back*.2)*cv, seg=6, belly=.9, power=.75)

# ---------------------------------------------------------------- head
def head(g, st):
    H = V((0, *dict(SPINE)["Head"])); F = HEAD_AXIS; X = V((1, 0, 0)); U = X.cross(F).normalized(); w = {"Head": 1.0}; jw = {"Jaw": 1.0}
    P = lambda f, x, u: H+F*f+X*x+U*u; kind = st["horns"]
    # f, half width, crown, cheek height, underside
    sec = [(-.7, .8, .55, -.1, -.75), (.4, 1.12, 1.0, -.05, -.85), (1.5, 1.2, 1.12, -.1, -.72), (2.35, .92, .82, -.12, -.55), (3.3, .66, .56, -.12, -.5), (4.4, .5, .5, -.12, -.5), (5.2, .4, .56, -.14, -.6), (5.9, .24, .3, -.3, -.95), (6.15, .1, -.1, -.5, -1.25)]
    rings = []
    for f, a, top, mid, bot in sec:
        rings.append([g.vert(P(f, x, u), w) for x, u in ((0, top), (a*.55, top*.88), (a, mid+.18), (a*.9, mid-.22), (a*.62, bot), (0, bot+.06), (-a*.62, bot), (-a*.9, mid-.22), (-a, mid+.18), (-a*.55, top*.88))])
    for A, B in zip(rings, rings[1:]):
        for j in range(10):
            k = (j+1) % 10; col = "mouth" if j in (4, 5) and A is not rings[0] else "body"
            if (j+len(g.f)) % 2: g.face((A[j], A[k], B[k]), col); g.face((A[j], B[k], B[j]), col)
            else: g.face((A[j], A[k], B[j]), col); g.face((A[k], B[k], B[j]), col)
    g.face(rings[0], "body"); g.face(rings[-1], "plate")
    # lower jaw
    J = [(.6, .95, -.72, -1.45), (1.8, .82, -.8, -1.55), (3.0, .56, -.86, -1.48), (4.2, .42, -.95, -1.45), (5.1, .3, -1.02, -1.45), (5.55, .08, -1.05, -1.25)]
    jr = [[g.vert(P(f, x, u), jw) for x, u in ((-a, t), (-a*.6, b), (0, b-.1), (a*.6, b), (a, t), (0, t-.12))] for f, a, t, b in J]
    for A, B in zip(jr, jr[1:]):
        for j in range(6):
            k = (j+1) % 6; g.face((A[j], A[k], B[k], B[j]), "mouth" if j in (4, 5) else "belly" if j in (1, 2) else "body")
    g.face(jr[0], "body"); g.face(jr[-1], "body")
    blade(g, P(.9, 0, -.78), F+U*-.03, 3.6, .3, .1, "mouth", jw, X, curve=U*.05, grad=(.4, .9))  # tongue
    for sd in (-1, 1):
        for i, (f, L) in enumerate(((5.3, .62), (4.65, .42), (4.0, .5), (3.35, .36), (2.75, .32))):
            a = .33+.085*(5.3-f); blade(g, P(f, sd*a, -.45), -U+F*-.12, L, .11, .1, "teeth", w, F, seg=2, grad=(.4, 1))
        for i, (f, L) in enumerate(((5.0, .5), (4.3, .36), (3.7, .36), (3.1, .3))):
            a = .25+.085*(5.3-f); blade(g, P(f, sd*a, -.98), U+F*-.1, L, .1, .09, "teeth", jw, F, seg=2, grad=(.4, 1))
        # eye: slanted glowing blade in a dark socket, brow above it
        E = P(1.95, sd*1.02, .28); out = (X*sd+F*.32+U*.18).normalized(); al = (F-U*.32); al = (al-out*al.dot(out)).normalized(); up = out.cross(al)*(-1 if out.cross(al).dot(U) < 0 else 1)
        plate(g, E-out*.03, al, out, 1.35, .84, .1, "dark", w, .3); plate(g, E+out*.07, al, out, 1.0, .46, .08, "eye", w, .6)
        blade(g, P(2.75, sd*.72, .72), -F+X*sd*.3+U*.12, 2.1, .3, .26, "plate", w, X*sd, curve=U*.12, grad=(.35, .9))
        plate(g, P(4.3, sd*.4, .28), F, (X*sd+U*.7).normalized(), 1.5, .5, .1, "plate", w); plate(g, P(5.3, sd*.32, .25), F, (X*sd+U*.35).normalized(), .5, .22, .05, "dark", w, .2)
        plate(g, P(1.2, sd*1.05, -.42), -F, X*sd, 1.6, .8, .2, "plate", w)
        # horns
        if kind == "rock":
            blade(g, P(.4, sd*.72, .75), -F*.7+U*.8+X*sd*.28, 4.0, .66, .55, "horn", w, F, curve=-F*.25, seg=3, power=.7, grad=(0, 1))
            blade(g, P(-.1, sd*1.0, .25), -F+U*.35+X*sd*.5, 2.9, .5, .42, "horn", w, U, seg=3, power=.7); blade(g, P(.9, sd*1.08, -.55), -F+X*sd*.6-U*.2, 1.9, .42, .36, "horn", w, U, seg=2, power=.7)
            blade(g, P(-.4, sd*.35, .75), -F*.8+U*.9, 2.6, .5, .42, "horn", w, F, seg=2, power=.7)
        else:
            m = {"flame": (5.6, .5, .26), "feather": (7.2, .46, .15), "fin": (6.0, .55, .15)}[kind]; bl = {"flame": .15, "feather": .5, "fin": .5}[kind]
            blade(g, P(.5, sd*.66, .8), -F+U*.62+X*sd*.3, m[0], m[1], m[2], "horn", w, U, curve=U*.24-X*sd*.1, seg=6, belly=bl)
            blade(g, P(.0, sd*.95, .4), -F+U*.2+X*sd*.42, m[0]*.7, m[1]*.9, m[2], "horn", w, U, curve=U*.22, seg=5, belly=bl)
            blade(g, P(.5, sd*1.08, -.1), -F-U*.05+X*sd*.6, m[0]*.5, m[1]*.8, m[2]*.9, "spike", w, U, curve=U*.18, seg=4, belly=bl)
            blade(g, P(.7, sd*1.0, -.6), -F-U*.38+X*sd*.5, m[0]*.4, m[1]*.7, m[2]*.9, "spike", w, U, curve=U*.12, seg=4, belly=bl)
            blade(g, P(-.3, sd*.3, .85), -F*.8+U*.85, m[0]*.55, m[1]*.8, m[2], "spike", w, F, curve=-F*.2, seg=4, belly=bl)
        blade(g, P(2.6, sd*.42, -1.42), -U-F*.7+X*sd*.2, .95, .2, .14, "horn", jw, F, seg=2)
    blade(g, P(4.6, 0, .42), U-F*.65, 1.0, .3, .16, "horn", w, F, curve=-F*.2, seg=3); blade(g, P(3.5, 0, .5), U-F*.8, .8, .26, .14, "horn", w, F, seg=2)
    blade(g, P(5.0, 0, -1.4), -U-F*.5, 1.0, .24, .16, "horn", jw, F, seg=2)

# ---------------------------------------------------------------- legs
def foot(g, base, end, size, weight, side, st):
    """Palm and four toes with long claws, flat on z = 0."""
    fwd = V((0, 1, 0)); X = V((1, 0, 0)); c = V((end.x, (base.y+end.y)/2, .62*size)); U = V((0, 0, 1))
    rows = [(V((base.x, base.y-.25, base.z+.75*size)), .56*size, .56*size, X), (V((base.x, base.y-.1, base.z)), .72*size, .7*size, X), (V((c.x, c.y-.35, c.z+.35)), .92*size, .62*size, X), (V((c.x, c.y+.6, c.z-.08)), .98*size, .5*size, X), (V((c.x, end.y+.05, .42*size)), .8*size, .36*size, X)]
    tube(g, rows, lambda k: weight, "body", 7)
    plate(g, c+V((0, .25, .55*size)), fwd, (U+fwd*.35).normalized(), 1.7*size, 1.15*size, .2, "plate", weight)
    for a, L in ((-.62, .85), (-.2, 1.05), (.2, 1.05), (.62, .85)):
        d = V((math.sin(a), math.cos(a), 0)); p = V((end.x+math.sin(a)*.75*size, end.y-.25, .42*size)); k = p+d*L*size; sd = V((d.y, -d.x, 0))
        tube(g, [(p, .33*size, .34*size, sd), (p+d*L*.5*size+V((0, 0, .1)), .36*size, .38*size, sd), (k, .29*size, .3*size, sd)], lambda _: weight, "plate", 6)
        blade(g, k-d*.1+V((0, 0, .1)), d+V((0, 0, .1)), 1.35*size, .26*size, .24*size, "claw", weight, U, curve=V((0, 0, -.36)), seg=4, power=.75)
    blade(g, V((base.x, base.y-.05, 1.0*size)), V((0, -1, -.25)), 1.5*size, .24*size, .2*size, "claw", weight, U, curve=V((0, 0, -.35)), seg=3)

def leg(g, pts, radii, bones, st, side, front):
    """pts: joints; radii: (t, side, depth) along the whole chain."""
    k = st["leg"]; X = V((1, 0, 0)); seg = [(a-b).length for a, b in zip(pts[1:], pts)]; tot = sum(seg); cum = [0]
    for s in seg: cum.append(cum[-1]+s)
    bounds = [(n, cum[i], cum[i+1]) for i, n in enumerate(bones)]
    def at(s):
        for i, L in enumerate(seg):
            if s <= cum[i+1]+1e-6: return pts[i].lerp(pts[i+1], (s-cum[i])/L)
        return pts[-1]
    rows = []; S = []
    for t, a, b in radii:
        s = t*tot; e = tot*.05; p = (at(max(0, s-e))+at(s)*2+at(min(tot, s+e)))/4; rows.append((p, a*k, b*k, X)); S.append(s)
    tube(g, rows, lambda i: chain_weight(bounds, S[i], .3), "body", 8)
    # armour plates down the outer and front side
    for i, (t, a, b) in enumerate(radii[1:-1]):
        s = t*tot; p = at(s); d = (at(min(tot, s+.4))-at(max(0, s-.4))).normalized(); out = V((side, .15, .0)); out = (out-d*out.dot(d)).normalized(); fr = V((0, 1 if front else .6, .2)); fr = (fr-d*fr.dot(d)).normalized(); wt = chain_weight(bounds, s, .3)
        if st["limb"] == "rock" and i % 2 == 0: rock(g, p+out*a*k*.75+fr*.2, a*k*.72, out+V((0, 0, .5)), wt, "plate", i % 4 == 0)
        plate(g, p+out*a*k*.92, d, out, 2.6*a*k, 1.5*b*k, .24*a+.06, "plate" if i % 2 == 0 else "body", wt)
        plate(g, p+fr*b*k*.9, d, fr, 2.3*a*k, 1.25*a*k, .2*a+.05, "body" if i % 2 == 0 else "plate", wt)
    # elbow / heel growth
    j = 1; q = pts[1]; back = V((0, -1 if front else 1, .25)); wt = {bones[1]: 1.0}; w2 = {bones[-1]: 1.0}
    kind = st["limb"]
    if kind == "rock":
        rock(g, q+back*.5*k, .72*k, back+V((0, 0, .4)), wt, "plate", True); rock(g, pts[-1].lerp(pts[-2], .35)+V((side*.3, .35, 0)), .72*k, V((side, .6, .5)), w2, "plate", front); rock(g, pts[0]+V((side*1.0, .3, .5)), 1.25, V((side, .2, 1.0)), {bones[0]: 1.0}, "plate", True, 1.35)
        blade(g, pts[0]+V((side*1.0, -.7, 1.0)), V((side*.5, -.6, 1)), 2.1, .75, .65, "spike", {bones[0]: 1.0}, V((0, 1, 0)), seg=2, power=.7, grad=(.1, .9))
    else:
        L, w, th, bl = {"ridge": (1.9, .34, .2, .1), "fin": (3.4, .5, .1, .7), "splash": (2.7, .52, .14, .8)}[kind]
        for i in range(3):
            t = .1+.3*i; p = pts[-2].lerp(pts[-1], t); d = (pts[-2]-pts[-1]).normalized(); bk = V((side*.35, -1, 0))
            blade(g, p+bk.normalized()*.35, d*.9+bk*.75, L*(1-.18*i), w, th, "claw" if kind != "ridge" else "spike", w2, d, curve=d*.25+bk*.05, seg=5, belly=bl)
        blade(g, pts[0]+V((side*1.1, -.5, .7)), V((side*.55, -.9, .8)), L*1.05, w*1.2, th*1.3, "spike", {bones[0]: 1.0}, V((0, 0, 1)), curve=V((0, -.1, .2)), seg=5, belly=bl)
        if kind == "splash":
            for i in range(4):
                a = -1.2+.8*i; e = pts[-1]; blade(g, V((e.x+math.sin(a)*.5, e.y+.2+math.cos(a)*.5, .9)), V((math.sin(a), math.cos(a)*.6, .8)), 1.5, .36, .12, "claw", {bones[-1]: 1.0}, V((math.cos(a), -math.sin(a), 0)), curve=V((0, 0, -.3)), seg=4, belly=.6)

def legs(g, st):
    for sd, s in ((-1, "_L"), (1, "_R")):
        p = limb_points(sd)
        leg(g, [p["FUpper"]+V((0, 0, .9)), p["FFore"], p["FPaw"]], [(0, .9, 1.35), (.12, 1.3, 1.65), (.3, 1.18, 1.4), (.47, .82, .95), (.56, .86, 1.0), (.68, .92, .98), (.84, .7, .72), (1, .6, .6)], ["FUpper"+s, "FFore"+s], st, sd, True)
        foot(g, p["FPaw"], p["FPawEnd"], st["leg"]*.98, {"FPaw"+s: 1.0}, sd, st)
        leg(g, [p["BThigh"]+V((0, .1, .6)), p["BShin"], p["BFoot"]], [(0, .9, 1.7), (.12, 1.35, 2.0), (.28, 1.35, 1.75), (.43, .95, 1.15), (.55, .85, .95), (.68, .8, .85), (.85, .58, .6), (1, .52, .54)], ["BThigh"+s, "BShin"+s], st, sd, False)
        k = st["leg"]; X = V((1, 0, 0)); a, b = p["BFoot"], p["BPaw"]
        tube(g, [(a+V((0, .1, .15)), .5*k, .52*k, X), (a.lerp(b, .35), .56*k, .56*k, X), (a.lerp(b, .7), .52*k, .52*k, X), (b, .55*k, .5*k, X)], lambda i: [{"BShin"+s: .4, "BFoot"+s: .6}, {"BFoot"+s: 1.0}, {"BFoot"+s: 1.0}, {"BFoot"+s: .5, "BPaw"+s: .5}][i], "body", 7)
        plate(g, a+V((0, -.35, -.1)), V((0, .3, 1)), V((0, -1, .1)).normalized(), 1.5*k, .8*k, .2, "plate", {"BFoot"+s: 1.0})
        foot(g, p["BPaw"]+V((0, 0, .1)), p["BPawEnd"], k*.95, {"BPaw"+s: 1.0}, sd, st)

# ---------------------------------------------------------------- wings
def finger_curve(p, i):  # wrist -> middle joint -> tip as one bent line
    a, b, c = p[f"W{i}a"], p[f"W{i}b"], p[f"W{i}End"]
    def f(t):
        q = (b*2-(a+c)*.5); return a*(1-t)**2+q*2*t*(1-t)+c*t*t  # passes through b at t = .5
    return f

def wings(g, st):
    rng = g.rng; X = V((1, 0, 0))
    for sd, s in ((-1, "_L"), (1, "_R")):
        p = limb_points(sd); up = V((sd*.2, .3, 1))
        fw = lambda i, t: ({f"W{i}a{s}": 1.0} if t < .38 else {f"W{i}b{s}": 1.0} if t > .62 else blend({f"W{i}a{s}": 1.0}, {f"W{i}b{s}": 1.0}, (t-.38)/.24))
        # arm
        A, B, C = p["WUpper"]-V((sd*.3, 0, .9)), p["WFore"], p["WHand"]; bn = [("WUpper"+s, 0, 1), ("WFore"+s, 1, 2)]
        arm = [(0, 1.05), (.25, .98), (.55, .72), (.85, .6), (1.0, .66), (1.2, .62), (1.6, .46), (2.0, .5)]
        at = lambda t: A.lerp(B, t) if t <= 1 else B.lerp(C, t-1)
        tube(g, [(at(t), r, r*1.1, V((0, 1, 0))) for t, r in arm], lambda i: chain_weight(bn, arm[i][0], .25), "wingbone", 7)
        for t, r in arm[1:-1]:
            d = (at(min(2, t+.1))-at(max(0, t-.1))).normalized(); n = V((0, 1, .5)); n = (n-d*n.dot(d)).normalized(); plate(g, at(t)+n*r*.9, d, n, 2.4*r+.5, 1.4*r, .2, "plate", chain_weight(bn, t, .25))
        hw = {"WHand"+s: 1.0}; rock(g, C, .72, V((0, 0, 1)), hw, "wingbone")
        blade(g, C+V((0, .2, .3)), p["WThumb"]-C, 2.7, .42, .32, "horn" if st["horns"] != "rock" else "spike", hw, V((0, 1, 0)), curve=V((-sd*.05, .1, -.3)), seg=4)
        blade(g, B+V((0, -.2, .3)), V((sd*.2, -.8, .9)), 1.9, .4, .3, "spike", {"WFore"+s: 1.0}, V((0, 0, 1)), seg=3)
        F = {i: finger_curve(p, i) for i in range(1, 5)}
        for i in range(1, 5):
            T = [0, .16, .34, .5, .66, .84]; r = lambda t: .4*(1-t)**.7+.07
            tube(g, [(F[i](t), r(t), r(t), V((0, 0, 1)) if i < 3 else V((0, 1, 0))) for t in T+[.99]], lambda k, i=i: fw(i, (T+[.99])[k]), "wingbone", 5)
            tip = F[i](.97); d = (F[i](1)-F[i](.85)).normalized(); blade(g, tip, d, 1.5, .2, .16, "claw", fw(i, 1), V((0, 0, 1)), seg=2)
        def sheet(pt, wt, nu, nv, grad):
            grid = [[(pt(a/nu, b/nv), wt(a/nu, b/nv), grad(a/nu, b/nv)) for b in range(nv+1)] for a in range(nu+1)]
            mid = [[(q[0]+V((rng.uniform(-.07, .07), rng.uniform(-.12, .12), 0)) if 0 < a < nu and 0 < b < nv else q[0]) for b, q in enumerate(row)] for a, row in enumerate(grid)]
            ids = []
            for sgn in (1, -1):
                lay = []
                for a in range(nu+1):
                    lay.append([])
                    for b in range(nv+1):
                        du = mid[min(a+1, nu)][b]-mid[max(a-1, 0)][b]; dv = mid[a][min(b+1, nv)]-mid[a][max(b-1, 0)]; n = du.cross(dv); n = n.normalized() if n.length > 1e-6 else V((0, 1, 0))
                        lay[a].append(g.vert(mid[a][b]+n*(.045*sgn), grid[a][b][1]))
                ids.append(lay)
                for a in range(nu):
                    for b in range(nv):
                        q = [(a, b), (a+1, b), (a+1, b+1), (a, b+1)]
                        for tri in (((0, 1, 2), (0, 2, 3)) if (a+b) % 2 else ((0, 1, 3), (1, 2, 3))):
                            j = rng.uniform(-.07, .07); c = [q[k] for k in tri]
                            if (sgn < 0): c = c[::-1]
                            g.face([lay[x][y] for x, y in c], "membrane", [max(.01, min(.99, grid[x][y][2]*.86+j+.06)) for x, y in c], "keep")
        for i in range(1, 4):
            deep = .2 if i < 3 else .24
            def end(u): return 1-deep*math.sin(math.pi*u)**.8*(1 if st["horns"] != "feather" else 1.25)
            pt = lambda u, v, i=i: F[i](v*end(u)*.98).lerp(F[i+1](v*end(u)*.98), u)-V((0, .35*math.sin(math.pi*u)*v, 0))
            sheet(pt, lambda u, v, i=i: blend(fw(i, v*end(u)), fw(i+1, v*end(u)), u), 4, 6, lambda u, v: v**1.15)
        att = V((sd*1.5*st["girth"], -4.6, 9.8))
        def arm2(u): return at(2-1.85*u)
        def bot(u): return F[4](.98).lerp(att, u)+V((0, 1.6, 2.6))*math.sin(math.pi*u)**.9
        def wt(u, v):
            a = chain_weight(bn, 2-1.85*u, .25)
            if u < .02: return fw(4, v)
            return blend(a, blend(fw(4, v), {"Spine": .6, "Chest": .4}, u**1.3), min(1, v*1.15))
        sheet(lambda u, v: (F[4](v*.98) if u == 0 else arm2(u).lerp(bot(u), v)), wt, 5, 5, lambda u, v: v**1.15*(1-.25*u))

# ---------------------------------------------------------------- assemble
def palette(name, st, folder):
    W = 16; H = 64; img = bpy.data.images.new(name+"_Color", W*8, H*4); em = bpy.data.images.new(name+"_Emissive", W*8, H*4)
    px = [0.0]*(W*8*H*4*4); pe = [0.0]*(W*8*H*4*4)
    for c in range(W):
        stops = [hx(s) for s in st[COLS[c]]] if c < len(COLS) else [(1, 0, 1)]*2; n = COLS[c] if c < len(COLS) else ""
        for y in range(H*4):
            t = y/(H*4-1)*(len(stops)-1); i = min(int(t), len(stops)-2); u = t-i; col = [a+(b-a)*u for a, b in zip(stops[i], stops[i+1])]
            k = GLOW.get(n, 0); v = y/(H*4-1)
            if n == "membrane": k = st["member_glow"]*v**1.6
            if n in ("spike", "horn", "claw") and name != "Earth": k = .6*v**1.5
            for x in range(c*8, c*8+8):
                o = (y*W*8+x)*4; px[o:o+4] = [*col, 1]; pe[o:o+4] = [col[0]*k, col[1]*k, col[2]*k, 1]
    for im, p, s in ((img, px, "Color"), (em, pe, "Emissive")):
        im.pixels = p; im.filepath_raw = f"{folder}/{name}Dragon_{s}.png"; im.file_format = "PNG"; im.save(); im.pack()
    return img, em

def material(name, img, em):
    m = bpy.data.materials.new(name+"Dragon_Mat"); m.use_nodes = True; nt = m.node_tree; b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    a = nt.nodes.new("ShaderNodeTexImage"); a.image = img; e = nt.nodes.new("ShaderNodeTexImage"); e.image = em
    nt.links.new(a.outputs[0], b.inputs["Base Color"]); nt.links.new(e.outputs[0], b.inputs["Emission Color"]); b.inputs["Emission Strength"].default_value = 1.6; b.inputs["Roughness"].default_value = .72
    a.location = (-420, 200); e.location = (-420, -120)
    return m

def build(name, folder):
    st = STYLES[name]; g = Geo(hash_seed(name)); b = Body(g, st)
    b.build(); b.scutes(); scales(g, b, st); dorsal(g, b, st); tail_tip(g, b, st); head(g, st); legs(g, st); wings(g, st)
    if name == "Earth":
        for i in range(15):  # moss and boulders on the back
            s = 3.2+i*.72; a = g.rng.uniform(.35, .9)*(1 if i % 2 else -1); w = b.frame(s)[3]; rock(g, b.point(s, a, -.15), .3+.26*w, b.normal(s, a), b.weight(s), "plate", i % 3 != 1, 1.0)
    rig = make_rig(name+"Dragon")
    me = bpy.data.meshes.new(name+"Dragon"); ob = bpy.data.objects.new(name+"Dragon", me); bpy.context.scene.collection.objects.link(ob)
    me.from_pydata([v[:] for v in g.v], [], [f[0] for f in g.f])
    bm = bmesh.new(); bm.from_mesh(me); bm.faces.ensure_lookup_table()
    bmesh.ops.recalc_face_normals(bm, faces=[bm.faces[i] for i, f in enumerate(g.f) if f[3] != "keep"]); bm.to_mesh(me); bm.free()
    uv = me.uv_layers.new(name="UV").data
    for poly, (idx, col, vv, _) in zip(me.polygons, g.f):
        u = (COLS.index(col)+.5)/16
        if vv is None: base = .5+.3*poly.normal.z+g.rng.uniform(-.17, .17); vals = {i: base for i in idx}
        elif isinstance(vv, (int, float)): vals = {i: vv for i in idx}
        else: vals = dict(zip(idx, vv))
        for li in poly.loop_indices: uv[li].uv = (u, max(.01, min(.99, vals[me.loops[li].vertex_index])))
    for i, w in enumerate(g.w):
        top = sorted(w.items(), key=lambda x: -x[1])[:4]; tot = sum(x for _, x in top)
        for n, x in top:
            if x/tot > .01: (ob.vertex_groups.get(n) or ob.vertex_groups.new(name=n)).add([i], x/tot, "REPLACE")
    me.materials.append(material(name, *palette(name, st, folder)))
    ob.parent = rig; mod = ob.modifiers.new("Armature", "ARMATURE"); mod.object = rig
    me.calc_loop_triangles(); print("MODEL", name, "tris", len(me.loop_triangles), "verts", len(me.vertices), "bones", len(rig.data.bones), [round(x, 1) for x in ob.dimensions])
    return rig, ob

def hash_seed(n): return sum(ord(c)*(i+7) for i, c in enumerate(n))
