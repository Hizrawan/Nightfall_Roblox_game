"""Armor suits, the Hide item and the iron spear -> src/tools/PropMeshes/*.json (no Blender needed).

Armor pieces are authored around a limb that is exactly 1 x 1 x 1 (x right, y up, front = -Z); ArmorService
stretches them to the wearer's limbs. Same file format as weapons/glb_to_meshes.py.
usage: python3 make_armor.py <PropMeshes folder>
"""
import json, math, random, sys

OUT = sys.argv[1]
random.seed(7)


class Mesh:
    def __init__(self):
        self.p = {}

    def part(self, mat):
        return self.p.setdefault(mat, {"Mat": mat, "V": [], "F": []})

    def solid(self, mat, verts, faces):
        """Adds a closed or open shell; every face is turned away from the middle of the shell."""
        q = self.part(mat); base = len(q["V"]) // 3
        c = [sum(v[i] for v in verts) / len(verts) for i in range(3)]
        for v in verts: q["V"] += [round(x, 3) + 0.0 for x in v]
        for f in faces:
            a, b, d = (verts[i] for i in f[:3])
            u = [b[i] - a[i] for i in range(3)]; w = [d[i] - a[i] for i in range(3)]
            n = [u[1]*w[2]-u[2]*w[1], u[2]*w[0]-u[0]*w[2], u[0]*w[1]-u[1]*w[0]]
            m = [sum(verts[i][k] for i in f) / len(f) - c[k] for k in range(3)]
            if sum(n[k]*m[k] for k in range(3)) < 0: f = f[::-1]
            for i in range(1, len(f) - 1): q["F"] += [base + f[0], base + f[i], base + f[i+1]]

    def box(self, mat, pos, size, yaw=0.0, pitch=0.0, roll=0.0, top=1.0, jitter=0.0):
        """Box with a tapered top; yaw turns +Z towards +X, pitch leans it, roll spins it around its own Z."""
        vs = []
        for y in (-.5, .5):
            k = top if y > 0 else 1.0
            for x, z in ((-.5, -.5), (.5, -.5), (.5, .5), (-.5, .5)):
                v = [x*size[0]*k, y*size[1], z*size[2]*k]
                v = [t + random.uniform(-jitter, jitter) for t in v]
                c, s = math.cos(roll), math.sin(roll); v = [v[0]*c - v[1]*s, v[0]*s + v[1]*c, v[2]]
                c, s = math.cos(pitch), math.sin(pitch); v = [v[0], v[1]*c - v[2]*s, v[1]*s + v[2]*c]
                c, s = math.cos(yaw), math.sin(yaw); v = [v[0]*c + v[2]*s, v[1], -v[0]*s + v[2]*c]
                vs.append([v[i] + pos[i] for i in range(3)])
        self.solid(mat, vs, [[0,1,2,3],[4,5,6,7],[0,1,5,4],[1,2,6,5],[2,3,7,6],[3,0,4,7]])

    def gem(self, mat, pos, size):
        x, y, z = pos; a, b, c = (s/2 for s in size)
        vs = [[x+a,y,z],[x-a,y,z],[x,y+b,z],[x,y-b,z],[x,y,z+c],[x,y,z-c]]
        self.solid(mat, vs, [[i,j,k] for i in (0,1) for j in (2,3) for k in (4,5)])

    def loft(self, mat, rings, n=14, power=5.0, jitter=0.0, phase=0.0):
        """rings: (y, rx, rz[, cx, cz]). A tube whose ends are closed, so it never looks hollow."""
        vs = []
        for r in rings:
            y, rx, rz = r[:3]; cx, cz = r[3:] if len(r) > 3 else (0, 0)
            for i in range(n):
                x, z = ring_point((i + phase) / n * math.tau, power)
                j = 1 + random.uniform(-jitter, jitter)
                vs.append([cx + x*rx*j, y + random.uniform(-jitter, jitter)*.3, cz + z*rz*j])
        fs = [[i for i in range(n)], [(len(rings)-1)*n + i for i in range(n)]]
        for k in range(len(rings) - 1):
            for i in range(n):
                j = (i + 1) % n; fs.append([k*n+i, k*n+j, (k+1)*n+j, (k+1)*n+i])
        self.solid(mat, vs, fs)

    def save(self, name):
        s = json.dumps(list(self.p.values()), separators=(",", ":"))
        open(f"{OUT}/{name}.json", "w").write(s + "\n")
        print(name, sum(len(q["F"]) for q in self.p.values()) // 3, "tris")


def ring_point(a, power):
    c, s = math.cos(a), math.sin(a); e = 2 / power
    return math.copysign(abs(c)**e, c), math.copysign(abs(s)**e, s)


def planks(m, count, y, height, rx, rz, mats, thick=.09, power=5.0, wobble=.05, lean=0.0):
    pts = [ring_point((i / 240) * math.tau, power) for i in range(240)]
    d = [0]
    for i in range(240):
        a, b = pts[i], pts[(i+1) % 240]; d.append(d[-1] + math.hypot((b[0]-a[0])*rx, (b[1]-a[1])*rz))
    width = d[-1] / count
    for k in range(count):
        i = next(j for j in range(240) if d[j+1] >= (k + .5) * width)
        x, z = pts[i]; a, b = pts[i-3], pts[(i+3) % 240]
        t = ((b[0]-a[0])*rx, (b[1]-a[1])*rz)
        h = height + random.uniform(-wobble, wobble)
        m.box(mats[k % len(mats)], [x*rx, y, z*rz], [width*.93, h, thick], yaw=math.atan2(-t[1], t[0]), top=1+lean)


def band(m, mat, y, h, rx, rz, n=14, power=5.0, bulge=.03):
    m.loft(mat, [(y-h/2, rx, rz), (y-h/4, rx+bulge, rz+bulge), (y+h/4, rx+bulge, rz+bulge), (y+h/2, rx, rz)], n, power)


W = ["wood", "woodlight", "wood", "wooddark"]
# ---------------------------------------------------------------- wood: planks tied with rope
m = Mesh()
m.loft("leather", [(-.5, .52, .56), (.3, .53, .57), (.49, .40, .50)])
planks(m, 14, -.06, .84, .57, .64, W)
band(m, "rope", -.3, .07, .60, .69); band(m, "rope", .17, .07, .60, .69)
for s in (-1, 1): m.box("leather", [s*.27, .46, 0], [.13, .12, 1.16])
m.box("woodlight", [0, -.06, -.71], [.24, .30, .07], roll=math.pi/4); m.box("bone", [0, -.06, -.755], [.11, .15, .05], roll=math.pi/4)
m.save("WoodArmor_UpperTorso")
m = Mesh(); band(m, "leather", .3, .34, .54, .58)
planks(m, 10, -.35, 1.1, .56, .62, W, thick=.08, wobble=.12, lean=-.1); m.box("bone", [0, .3, -.62], [.2, .3, .08])
m.save("WoodArmor_LowerTorso")
m = Mesh()
m.loft("leather", [(.02, .56, .56), (.4, .60, .60), (.56, .36, .36)], 12)
for k, (y, r) in enumerate(((.10, .66), (.34, .60))): planks(m, 9, y, .30, r, r, W[k:]+W[:k], thick=.10, power=3.5, lean=-.16)
m.loft("wood", [(.46, .56, .56), (.60, .42, .42), (.68, .15, .15)], 10, 3.5); band(m, "rope", .22, .06, .66, .66, 12, 3.5)
m.save("WoodArmor_UpperArm")
m = Mesh(); planks(m, 9, -.02, .72, .56, .56, W, power=4); band(m, "rope", .20, .08, .60, .60, 12, 4); band(m, "rope", -.24, .08, .60, .60, 12, 4)
m.save("WoodArmor_LowerArm")
m = Mesh(); planks(m, 9, .02, .78, .56, .58, W, power=4); band(m, "rope", .24, .07, .60, .62, 12, 4); band(m, "rope", -.22, .07, .60, .62, 12, 4)
m.box("woodlight", [0, .36, -.66], [.44, .30, .10], top=.7)
m.save("WoodArmor_LowerLeg")

# ---------------------------------------------------------------- stone: rough slabs over leather, blue runes
def slab(m, pos, size, mat="rock", yaw=0.0, pitch=0.0, top=.86):
    m.box(mat, pos, size, yaw, pitch, top=top, jitter=.018)
m = Mesh()
m.loft("leather", [(-.5, .53, .57), (.3, .54, .58), (.49, .40, .50)])
for z, yaw in ((-.64, 0), (.64, math.pi)):
    for s in (-1, 1):
        slab(m, [s*.265, .17, z], [.49, .46, .18], "rock" if s < 0 else "rocklight", yaw)
        slab(m, [s*.20, -.27, z*.98], [.38, .36, .15], "rockdark" if s < 0 else "rock", yaw, top=1.1)
for s in (-1, 1):
    slab(m, [s*.57, -.08, 0], [.13, .66, .76], "rockdark"); slab(m, [s*.27, .47, 0], [.2, .14, 1.0], "rocklight")
band(m, "leather", -.045, .06, .60, .72)
m.gem("glowblue", [0, .1, -.75], [.15, .28, .12])
m.save("StoneArmor_UpperTorso")
m = Mesh(); band(m, "leather", .3, .36, .55, .59)
for z in (-.62, .62):
    for x in (-.36, 0, .36): slab(m, [x, -.35, z], [.33, 1.1, .13], ["rock", "rocklight", "rockdark"][int(x*3)+1], top=.95)
for s in (-1, 1): slab(m, [s*.58, -.3, 0], [.12, .95, .7], "rock")
m.save("StoneArmor_LowerTorso")
m = Mesh(); m.loft("leather", [(-.05, .55, .55), (.2, .57, .57)], 10)
m.loft("rock", [(.02, .64, .64), (.22, .74, .72), (.45, .66, .64), (.62, .40, .40), (.68, .12, .12)], 9, 2.6, .05)
m.loft("rocklight", [(.50, .52, .50), (.68, .36, .34), (.80, .10, .10)], 7, 2.4, .05); m.gem("glowblue", [.70, .26, 0], [.12, .24, .16]); m.gem("glowblue", [-.70, .26, 0], [.12, .24, .16])
m.save("StoneArmor_UpperArm")
m = Mesh(); m.loft("leather", [(-.42, .54, .54), (.42, .55, .55)], 10, 4)
m.loft("rock", [(-.30, .57, .57), (-.22, .63, .63), (.2, .68, .68), (.32, .60, .60)], 8, 3, .035); m.loft("rockdark", [(-.42, .55, .55), (-.32, .60, .60), (-.28, .56, .56)], 8, 3, .02)
m.save("StoneArmor_LowerArm")
m = Mesh(); m.loft("leather", [(-.42, .54, .56), (.42, .55, .57)], 10, 4)
m.loft("rock", [(-.34, .57, .58), (-.24, .62, .64), (.16, .66, .68), (.28, .58, .60)], 8, 3, .035)
slab(m, [0, .36, -.62], [.62, .32, .2], "rocklight"); m.gem("glowblue", [0, .02, -.70], [.12, .24, .1])
m.save("StoneArmor_LowerLeg")

# ---------------------------------------------------------------- iron: smooth plate, steel rims, gold and red
m = Mesh()
m.loft("iron", [(-.50, .53, .57), (-.34, .55, .60), (-.05, .60, .70), (.22, .61, .72), (.40, .56, .64), (.50, .38, .48)], 16)
band(m, "steel", -.44, .10, .555, .61, 16); band(m, "steel", .43, .07, .53, .61, 16)
m.box("steel", [0, -.06, -.70], [.055, .70, .10]); m.box("steel", [0, -.06, .70], [.055, .70, .10])
for s in (-1, 1):
    m.box("steel", [s*.30, .14, -.695], [.42, .05, .08], roll=-s*.30); m.box("gold", [s*.27, .47, 0], [.10, .09, 1.18])
m.box("gold", [0, .13, -.755], [.20, .27, .07], roll=math.pi/4); m.gem("glowred", [0, .13, -.79], [.13, .2, .11])
m.save("IronArmor_UpperTorso")
m = Mesh(); band(m, "leather", .3, .36, .55, .60, 16); m.box("gold", [0, .3, -.64], [.22, .36, .1])
for z in (-.63, .63):
    for s in (-1, 1):
        m.box("iron", [s*.28, -.38, z], [.45, 1.15, .11], top=.92); m.box("steel", [s*.28, -.92, z*1.02], [.47, .13, .13])
for s in (-1, 1): m.box("iron", [s*.585, -.32, 0], [.10, 1.0, .72]); m.box("steel", [s*.59, -.8, 0], [.12, .13, .74])
m.save("IronArmor_LowerTorso")
m = Mesh()
for y, r, t in ((-.06, .60, .22), (.12, .66, .24)):
    m.loft("iron", [(y, r, r), (y+t*.5, r-.01, r-.01), (y+t, r-.10, r-.10)], 14, 3); band(m, "steel", y+.02, .05, r+.005, r+.005, 14, 3, .02)
m.loft("iron", [(.30, .70, .70), (.44, .66, .66), (.60, .46, .46), (.69, .16, .16)], 14, 3); band(m, "gold", .32, .07, .705, .705, 14, 3, .025)
m.gem("gold", [0, .70, 0], [.26, .22, .26])
m.save("IronArmor_UpperArm")
m = Mesh(); m.loft("iron", [(-.44, .54, .54), (-.2, .57, .57), (.22, .64, .64), (.36, .70, .70), (.38, .56, .56)], 14, 3.6)
band(m, "steel", .33, .07, .695, .695, 14, 3.6, .02); band(m, "steel", -.40, .06, .55, .55, 14, 3.6); band(m, "gold", -.02, .05, .60, .60, 14, 3.6, .02)
m.save("IronArmor_LowerArm")
m = Mesh(); m.loft("iron", [(-.44, .54, .57), (-.2, .57, .61), (.18, .63, .68), (.32, .60, .62)], 14, 3.6)
band(m, "steel", -.40, .06, .56, .59, 14, 3.6); m.box("steel", [0, -.08, -.67], [.06, .56, .08])
m.loft("iron", [(.18, .30, .10, 0, -.62), (.34, .36, .17, 0, -.62), (.52, .22, .10, 0, -.60)], 10, 2.6); m.gem("gold", [0, .34, -.79], [.16, .18, .1])
m.save("IronArmor_LowerLeg")

# ---------------------------------------------------------------- hide: a rolled pelt tied with a strap
m = Mesh(); L = 1.9
def roll(mat, r, half, n=12):
    vs = [[x, r*math.sin(i/n*math.tau), r*math.cos(i/n*math.tau)] for x in (-half, half) for i in range(n)]
    m.solid(mat, vs, [list(range(n)), list(range(n, 2*n))] + [[i, (i+1)%n, n+(i+1)%n, n+i] for i in range(n)])
roll("hide", .52, L/2); roll("cloth", .40, L/2+.03); roll("hide", .30, L/2+.05); roll("cloth", .17, L/2+.07)
for s in (-1, 1):
    vs = [[s*.5+dx, r*math.sin(i/12*math.tau), r*math.cos(i/12*math.tau)] for dx, r in ((-.09,.56),(.09,.56)) for i in range(12)]
    m.solid("leather", vs, [list(range(12)), list(range(12, 24))] + [[i, (i+1)%12, 12+(i+1)%12, 12+i] for i in range(12)])
m.box("hide", [0, -.46, -.42], [L, .1, .7], pitch=.12)
m.save("Hide")

# ---------------------------------------------------------------- iron spear: the wooden one with an iron head
spear = json.load(open(f"{OUT}/WoodenSpear.json"))
for q in spear:
    q["Mat"] = {"stone": "iron", "stoneedge": "steel", "wood": "wooddark", "rope": "gold"}.get(q["Mat"], q["Mat"])
json.dump(spear, open(f"{OUT}/IronSpear.json", "w"), separators=(",", ":")); print("IronSpear")
