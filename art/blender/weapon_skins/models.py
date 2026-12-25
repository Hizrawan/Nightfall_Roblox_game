import math, random
import numpy as np
from kit import Model, v, mix, ramp, C, unit, X
L = np.linspace
def curve(ctrl, n):
    """Catmull-Rom through (y,z) or (x,y,z) control points"""
    P = [v(0, *p) if len(p) == 2 else v(*p) for p in ctrl]; P = [2 * P[0] - P[1]] + P + [2 * P[-1] - P[-2]]
    out = []; seg = len(P) - 3
    for u in L(0, seg, n):
        i = min(int(u), seg - 1); t = u - i; a, b, c, d = P[i:i + 4]
        out.append(.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    return out
GOLD = lambda t=.5: ramp([(0, '#8a5a1c'), (.5, '#e0a93c'), (1, '#ffe08a')], t)
def gold(t, j, p): return ramp([(0, '#a8701f'), (.5, '#e6b044'), (1, '#ffe596')], .5 + .5 * math.sin(j * 1.7 + t * 3))

# ------------------------------------------------------------------ 1 KAPAK NAGA API
def AxeEmberDrake():
    m = Model('AxeEmberDrake', 3)
    zz = lambda y: .10 * math.sin((y + 1) * 1.15)
    shaft = [v(0, y, zz(y)) for y in L(-.95, 2.75, 14)]
    m.tube(shaft, lambda t: .105 + .03 * t, lambda t, j, p: mix('#2c1c22', '#4b2a2a', (j % 3) / 2), n=7, jitter=.12)
    m.wrap(-.55, .62, .135, '#7c2520', '#541a1c', 9, zz)
    for y in (.72, -.66): m.ring((0, y, zz(y)), .13, .045, gold, n=9)
    # tail tip pommel: hooked claw
    m.tube(curve([(-.85, zz(-.85)), (-1.1, -.02), (-1.28, .18), (-1.2, .42)], 7), [.15, .15, .13, .11, .08, .045, .005], lambda t, j, p: mix('#5a1717', '#e8b26a', t ** 1.6), n=6)
    # scale collar climbing the neck
    for i in range(6):
        y = .95 + i * .235
        for k in range(6):
            a = 2 * math.pi * (k + .5 * (i % 2)) / 6; d = v(math.cos(a), 0, math.sin(a)); c0 = v(0, y, zz(y)) + d * (.11 + .012 * i)
            m.shard(c0 - v(0, .10, 0), c0 + v(0, .30, 0) + d * .10, .105, mix('#6d1518', '#c23a22', i / 6), n=4, flat=.5, shoulder=.45, root=.6)
    # neck + skull, looking down (-Z), jaws around the blade
    neck = curve([(1.95, .1), (2.42, .18), (2.78, .30), (2.92, .10)], 7)
    m.tube(neck, [.17, .22, .27, .32, .35, .36, .3], lambda t, j, p: mix('#7a1719', '#b93320', (j % 2) * .6 + t * .3), n=8, flat=.85)
    red = lambda t, j, p: mix('#8e1c1b', '#dd4a26', .5 + .5 * math.sin(j * 1.35 + .5)) * (1.06 - .12 * t)
    def jaw(path, w, h, col):
        rings = []
        for (p, T, N, B), a, b in zip(m.frames(path), w, h):
            rings.append([p + N * b * .55 + B * a * .55, p + N * b * .1 + B * a, p - N * b * .55 + B * a * .8, p - N * b * .55 - B * a * .8, p + N * b * .1 - B * a, p + N * b * .55 - B * a * .55])
        m.skin(rings, col, jitter=.04)
    # T = -Z: N = +Y (outside is +Y for the upper jaw)
    jaw([v(0, 2.95, .50), v(0, 3.02, .24), v(0, 3.02, -.06), v(0, 2.93, -.36), v(0, 2.88, -.62), v(0, 2.80, -.80)], [.22, .36, .35, .25, .2, .1], [.42, .62, .60, .42, .36, .2], red)
    jaw([v(0, 2.46, .34), v(0, 2.28, .06), v(0, 2.20, -.24), v(0, 2.20, -.50), v(0, 2.27, -.68)], [.2, .28, .23, .18, .08], [.3, .30, .24, .2, .12], lambda t, j, p: mix('#6a1518', '#a22c20', (j % 2)))
    for sg in (1, -1):
        # horns, brow, eye, nostril, cheek spikes, teeth
        m.tube(curve([(sg * .22, 3.12, .28), (sg * .34, 3.34, .55), (sg * .36, 3.36, .92), (sg * .28, 3.14, 1.24), (sg * .22, 3.02, 1.42)], 9), [.12, .115, .10, .088, .075, .06, .045, .028, .003], lambda t, j, p: ramp([(0, '#3a1a1c'), (.35, '#8a5a3a'), (1, '#ffe6b0')], t), n=6, star=.08)
        m.tube(curve([(sg * .30, 2.72, .42), (sg * .42, 2.70, .70), (sg * .36, 2.56, .98)], 5), [.10, .085, .06, .035, .003], lambda t, j, p: ramp([(0, '#5a1a1a'), (1, '#f0c88c')], t), n=5)
        m.shard((sg * .30, 3.10, .22), (sg * .32, 3.22, -.34), .10, '#5d1114', n=5, flat=.6)
        m.ball((sg * .325, 2.99, -.08), .085, '#ffd23a', 'glow', 7, 4, (.55, .75, 1.15))
        m.ball((sg * .372, 2.99, -.09), .034, '#3a0a06', 'main', 5, 3, (.5, 1.7, .6))
        m.ball((sg * .13, 2.98, -.70), .04, '#ff7a1e', 'glow', 5, 3)
        for k, (z, h) in enumerate(((-.18, .15), (-.36, .2), (-.54, .16), (-.70, .2))):
            m.shard((sg * (.25 - .05 * k), 2.78 - .015 * k, z), (sg * (.23 - .05 * k), 2.78 - h, z - .03), .048, '#fff2d2', n=4, shoulder=.3)
        for z, h in ((-.26, .13), (-.44, .17), (-.60, .15)):
            m.shard((sg * .15, 2.28, z), (sg * .15, 2.28 + h, z - .02), .042, '#fff2d2', n=4, shoulder=.3)
    # crest behind the head
    for i, (y, z, h) in enumerate(((3.22, .02, .2), (3.24, .30, .34), (3.10, .54, .36), (2.76, .66, .34), (2.40, .52, .28), (2.05, .36, .2))):
        d = unit(v(0, y - 2.6, z + .15)); m.shard(v(0, y, z) - d * .12, v(0, y, z) + d * h, .11, ramp([(0, '#ffb03a'), (1, '#e0451e')], i / 5), n=4, flat=.4, shoulder=.35)
    # breath blade: dark crescent steel with a flame edge and a molten core
    ctr = v(0, 2.52, .25); outer = []; inner = []; N = 40
    for i in range(N + 1):
        t = i / N; a = math.radians(-66 + 134 * t); u = (t * 5) % 1; tongue = (u ** 1.5) * .34 if t < 1 else 0  # five flames that lick upwards
        R = 1.62 + .30 * math.sin(math.pi * t) + tongue * (.45 + .75 * math.sin(math.pi * t)); a2 = a + math.radians(9) * u ** 2
        outer.append(ctr + v(0, math.sin(a2) * R * .96, -math.cos(a2) * R)); inner.append(ctr + v(0, math.sin(a) * 1.0, -math.cos(a) * 1.08 + .08))
    edge = [ctr + (p - ctr) * ((1.62 + .30 * math.sin(math.pi * i / N)) / max(1e-6, np.linalg.norm(p - ctr))) * .90 for i, p in enumerate(outer)]
    for sg in (1, -1):
        for i in range(N):
            def at(j, q, x):
                p = inner[j] * (1 - q) + edge[j] * q if q <= 1 else outer[j]
                return p + X * sg * x
            lay = [(0, .05), (.30, .115), (.42, .115), (.82, .10), (1, .085), (2, 0)]
            cols = [('#3a3442', 'metal'), ('#ff7a1c', 'glow'), (mix('#4a4252', '#544b60', i % 2), 'metal'), ('#ffb52e', 'glow'), (ramp([(0, '#ff9a3c'), (.5, '#ffc862'), (1, '#fff0c0')], ((i + .5) / N * 5) % 1), 'metal')]
            for (qa, xa), (qb, xb), (c, k) in zip(lay, lay[1:], cols):
                m.face([at(i, qa, xa), at(i + 1, qa, xa), at(i + 1, qb, xb), at(i, qb, xb)], X * sg, C(c), k)
    for i in range(N):
        m.face([inner[i] + X * .05, inner[i + 1] + X * .05, inner[i + 1] - X * .05, inner[i] - X * .05], ctr - inner[i], '#2a2630', 'metal')
    for e, d in ((0, -1), (N, 1)):
        m.face([inner[e] + X * .05, edge[e] + X * .085, outer[e], edge[e] - X * .085, inner[e] - X * .05], v(0, d, 0), '#ffb52e', 'glow')
    return m

# ------------------------------------------------------------------ 2 KAPAK KRISTAL BEKU
def AxeFrostShard():
    m = Model('AxeFrostShard', 8)
    shaft = [v(0, y, .06 * math.sin(y * 1.6)) for y in L(-.95, 2.95, 13)]
    m.tube(shaft, lambda t: .125 - .02 * math.sin(t * 9), lambda t, j, p: mix('#7f8fb4', '#c6d3ea', (j % 3) / 2), n=7, jitter=.05)
    m.wrap(-.55, .62, .14, '#2f4a86', '#24386b', 9, lambda y: .06 * math.sin(y * 1.6))
    silver = lambda t, j, p: mix('#8ea2c4', '#f4f9ff', .5 + .5 * math.sin(j * 1.8 + 1))
    for y in (-.66, .72): m.ring((0, y, 0), .14, .05, silver, n=9)
    m.gem((0, -1.12, 0), .22, '#9fe6ff', '#2a86dc', axis=(0, 1, 0), h=1.0)
    for a in range(4):
        d = v(math.cos(a * math.pi / 2 + .78), 0, math.sin(a * math.pi / 2 + .78))
        m.tube([d * .12 + v(0, -.80, 0), d * .26 + v(0, -.98, 0), d * .25 + v(0, -1.16, 0), d * .12 + v(0, -1.32, 0)], [.05, .05, .04, .004], silver, 'metal', n=4)
    # ice veins growing up the shaft
    for i in range(9):
        a = i * 2.4; y = 1.0 + i * .13; d = v(math.cos(a), 0, math.sin(a)); m.shard(d * .08 + v(0, y, 0), d * .26 + v(0, y + .26, 0), .055, mix('#5fb4ee', '#d8f4ff', i / 9), n=5)
    ice = lambda t, j, p: ramp([(0, '#1f5fc0'), (.45, '#4fb4f2'), (.8, '#bdeaff'), (1, '#ffffff')], .15 + t * .78 + .12 * ((j % 3) - 1))
    hub = v(0, 2.42, 0)
    # heart of ice
    m.ball(hub, .30, lambda t, j, p: mix('#7fe3ff', '#e9fdff', (j % 2)), 'glow', 7, 5, (.8, 1.15, 1))
    # blade: a fan of big shards that reads as one axe edge
    for ang, ln, r, x in ((-64, 1.18, .17, .07), (-44, 1.62, .23, -.07), (-22, 1.86, .29, .06), (2, 1.72, .27, -.05), (24, 1.94, .28, .07), (46, 1.60, .22, -.06), (66, 1.12, .16, .05)):
        a = math.radians(ang); d = v(0, math.sin(a), -math.cos(a)); m.shard(hub + d * .18 + X * x, hub + d * ln + X * x * .3, r, ice, n=6, flat=.55, shoulder=.62, root=.62)
    # small shards between them, in front and behind
    for i in range(12):
        a = math.radians(-58 + i * 10.6); d = v(0, math.sin(a), -math.cos(a)); sg = 1 if i % 2 else -1
        m.shard(hub + d * .22 + X * sg * .14, hub + d * (.72 + .24 * ((i * 7) % 3)) + X * sg * .24, .10, ice, n=5, flat=.8)
    # back spikes
    for ang, ln, r in ((-34, .78, .14), (-4, 1.10, .19), (28, .86, .15)):
        a = math.radians(ang); d = v(0, math.sin(a), math.cos(a)); m.shard(hub + d * .15, hub + d * ln, r, ice, n=6, flat=.7)
    # silver claws gripping the crystal
    for sg in (1, -1):
        for ang in (-48, 0, 48):
            a = math.radians(ang); d = v(0, math.sin(a), -math.cos(a))
            m.tube(curve([tuple(hub + d * .02 + X * sg * .20 + v(0, 0, .22)), tuple(hub + d * .26 + X * sg * .33), tuple(hub + d * .58 + X * sg * .29), tuple(hub + d * .86 + X * sg * .13)], 6), [.075, .085, .078, .06, .035, .003], silver, 'metal', n=5)
        m.gem(hub + X * sg * .32, .13, '#c8f4ff', '#38b4f8', axis=(1, 0, 0), h=.5)
        m.ring(hub + X * sg * .28, .16, .04, silver, axis=(1, 0, 0), n=8)
    m.lathe([(1.80, .15), (1.86, .21), (1.98, .21), (2.04, .16), (2.16, .24)], silver, n=8)
    m.lathe([(2.72, .22), (2.86, .16), (2.93, .19), (3.02, .17), (3.08, .10)], silver, n=8)
    m.shard((0, 3.02, 0), (0, 3.42, .02), .12, ice)
    return m

# ------------------------------------------------------------------ 3 KERIS SEMBILAN LUK
def MacheteKeris():
    m = Model('MacheteKeris', 5)
    # hulu: curved pistol grip, carved
    g = curve([(-.62, .34), (-.50, .10), (-.22, -.02), (.10, .0), (.34, .03)], 12)
    m.tube(g, [.10, .20, .215, .19, .16, .145, .145, .15, .155, .15, .14, .13], lambda t, j, p: mix('#4a1f16', '#8a3f24', .5 + .5 * math.sin(j * 1.5 + t * 9)), n=8, jitter=.06)
    for t in (3, 5, 7): m.ring(g[t], .165, .032, gold, axis=tuple(g[t + 1] - g[t - 1]), n=9)
    m.gem(g[1] + v(0, -.02, .0), .15, '#ffb0c0', '#d81e50', axis=(1, 0, 0), h=1.25)
    m.ring(g[0] + v(0, -.02, .05), .10, .035, gold, axis=(0, -.6, .8), n=8)
    # mendak: jewelled cup
    m.lathe([(.32, .12), (.38, .20), (.46, .22), (.52, .15), (.56, .13)], gold, n=10)
    for k in range(6):
        a = 2 * math.pi * k / 6; m.gem((math.cos(a) * .21, .44, math.sin(a) * .21), .05, '#ff9ab0', '#d0184a', axis=(math.cos(a), 0, math.sin(a)))
    # ganja: asymmetric flared base with curls
    m.plate([(.54, .16), (.60, .50), (.74, .74), (.86, .80), (.80, .58), (.86, .30), (.94, .0), (.88, -.32), (.80, -.52), (.62, -.60), (.56, -.36), (.54, -.12)], .10, lambda p: mix('#ffe08a', '#b9791f', abs(p[2]) * 1.3), '#fff0b8', 'metal', .80, (.72, 0))
    m.tube(curve([(.66, -.54), (.60, -.74), (.76, -.84), (.88, -.72), (.80, -.62)], 9), [.07, .07, .065, .06, .055, .05, .04, .03, .005], gold, 'metal', n=5)
    m.tube(curve([(.78, .70), (.78, .92), (.96, .96), (1.02, .82), (.92, .76)], 9), [.07, .07, .065, .06, .055, .05, .04, .03, .005], gold, 'metal', n=5)
    # nine waves
    n = 56; ys = L(.86, 3.86, n)
    amp = lambda t: .17 * (1 - .55 * t); path = [v(0, y, amp(i / (n - 1)) * math.sin(i / (n - 1) * math.pi * 9)) for i, y in enumerate(ys)]
    W = lambda t: float(np.interp(t, [0, .06, .2, .75, .93, 1], [.40, .31, .25, .185, .10, .004]))
    body = lambda t, p: mix('#2b2f42', '#4b5274', .5 + .5 * math.sin(t * 57)); bright = lambda t, p: mix('#cfd9ee', '#ffffff', .5 + .5 * math.sin(t * 57 + 1))
    m.blade(path, W, W, lambda t: .10 * (1 - .75 * t), body, bright, double=True, bevel=.42)
    # pamor: glowing vein + gold damascene drops
    for sg in (1, -1):
        m.tube([p + X * sg * (.10 * (1 - .75 * i / (n - 1))) for i, p in enumerate(path[1:-5])], lambda t: .042 * (1 - .7 * t), lambda t, j, p: ramp([(0, '#ffd34a'), (.5, '#ff7a2a'), (1, '#ff3a5c')], t), 'glow', n=4, flat=.6)
        for i in range(3, n - 10, 6):
            t = i / (n - 1); s2 = 1 if (i // 6) % 2 else -1
            m.gem(path[i] + v(sg * .092 * (1 - .75 * t), 0, s2 * W(t) * .40), .05 * (1 - .4 * t), '#ffeaa8', '#d8962a', 'metal', (1, 0, 0), .35, 4)
    return m

# ------------------------------------------------------------------ 4 GOLOK HIU
def MacheteShark():
    m = Model('MacheteShark', 11)
    m.wrap(-.52, .50, .145, '#d8713a', '#b4532c', 8)
    m.tube([v(0, y, 0) for y in L(-.6, .62, 5)], .13, '#3a2a30', n=7)
    m.lathe([(.48, .15), (.54, .21), (.66, .23), (.74, .19)], lambda t, j, p: mix('#8fa0b0', '#eaf4fb', (j % 2)), n=9)
    skin = lambda p: ramp([(0, '#16324c'), (.5, '#2f6d92'), (1, '#4c9cbb')], .5 - p[2] * 1.2)
    # tail pommel: caudal fin
    tail = [(-.50, .0), (-.72, .12), (-1.02, .42), (-1.34, .62), (-1.20, .30), (-1.08, .02), (-1.18, -.24), (-1.28, -.46), (-1.0, -.32), (-.70, -.10)]
    m.plate(tail, .085, lambda p: ramp([(0, '#2f6d92'), (1, '#16324c')], abs(p[2]) * 1.8), '#7ec3dc', inset=.72, ctr=(-.88, .02))
    # body: loft of (y, top z, belly z, half width)
    prof = [(.62, .16, -.16, .14), (.86, .30, -.24, .17), (1.25, .40, -.33, .19), (1.75, .45, -.36, .20), (2.25, .44, -.33, .195), (2.75, .40, -.24, .18), (3.15, .34, -.08, .15), (3.5, .25, .02, .11), (3.78, .14, .07, .04)]
    rings = []
    for y, a, b, w in prof:
        h = a - b; rings.append([v(0, y, a), v(w * .62, y, a - h * .16), v(w, y, a - h * .42), v(w * .92, y, a - h * .62), v(w * .5, y, b + h * .06), v(0, y, b), v(-w * .5, y, b + h * .06), v(-w * .92, y, a - h * .62), v(-w, y, a - h * .42), v(-w * .62, y, a - h * .16)])
    def hide(t, j, p):
        return {0: '#1c4260', 9: '#1c4260', 1: '#2b678c', 8: '#2b678c', 2: '#3f8caf', 7: '#3f8caf'}.get(j) and C({0: '#1c4260', 9: '#1c4260', 1: '#2b678c', 8: '#2b678c', 2: '#3f8caf', 7: '#3f8caf'}[j]) if j in (0, 9, 1, 8, 2, 7) else mix('#dfeef2', '#ffffff', (j % 2))
    m.skin(rings, hide, jitter=.05)
    # fins
    m.plate([(1.30, .36), (1.52, .66), (1.72, .92), (1.90, 1.02), (1.92, .78), (2.02, .56), (2.22, .40), (1.75, .34)], .075, lambda p: ramp([(0, '#2f6d92'), (1, '#143049')], (p[2] - .4) * 1.8), '#6fb6d2', inset=.74, ctr=(1.76, .55))
    m.plate([(.80, .26), (.92, .46), (1.06, .52), (1.10, .32)], .05, '#1c4260', '#6fb6d2', inset=.7)
    for sg in (1, -1):
        m.push((sg * .15, 1.12, -.02), ry=sg * -52)
        m.plate([(-.16, 0), (-.30, .34 * 1), (-.46, .62), (-.12, .44), (.16, .06)], .035, '#2b678c', '#7ec3dc', inset=.7); m.pop()
        for k in range(4):
            y = 1.32 + k * .13; m.tube([v(sg * .20, y, .16), v(sg * .222, y - .03, .02), v(sg * .19, y - .02, -.12)], [.012, .03, .010], '#4ff2ff', 'glow', n=4)
        m.ball((sg * .165, 2.92, .20), .075, '#0c1118', n=8, m=5, sc=(.7, 1, 1)); m.ball((sg * .205, 2.945, .225), .028, '#8ff8ff', 'glow', 5, 3)
        m.shard((sg * .14, 2.78, .31), (sg * .15, 3.10, .27), .05, '#143049', n=4)
        m.ball((sg * .075, 3.52, .16), .024, '#0c1118', n=5, m=3)
        # scars
        for k in range(3): m.tube([v(sg * .196, 2.18 + k * .1, .20), v(sg * .203, 2.12 + k * .1, .02)], [.006, .014], '#9fd6e8', n=3)
    # cutting edge: gum line + rows of teeth from belly to snout
    gum = curve([(.98, -.27), (1.4, -.36), (1.9, -.37), (2.4, -.31), (2.85, -.19), (3.2, -.05), (3.46, .02)], 26)
    m.tube(gum, lambda t: .115 - .05 * t, lambda t, j, p: mix('#8e2440', '#cc4460', (j % 2)), n=6, flat=1.1)
    fr = m.frames(gum)
    for i in range(1, 25):
        p, T, N, B = fr[i]; t = i / 25; s = (1.12 if i % 2 else .8) * (1 - .45 * t)
        for sg in ((1, -1) if i % 2 == 0 else (0,)):
            b = p + B * sg * .075; tip = b - N * .46 * s - T * .10 + B * sg * .04
            m.skin([[b - T * .105 * s, b + B * .042 - N * .02, b + T * .105 * s, b - B * .042 - N * .02], [tip] * 4], lambda t, j, p: mix('#ffffff', '#d9e6ee', (j % 2)), 'metal' if i % 2 else 'main', (True, False))
    return m

# ------------------------------------------------------------------ 5 TRISULA SAMUDRA
def SpearTrident():
    m = Model('SpearTrident', 21)
    m.tube([v(0, y, 0) for y in L(-2.2, 3.0, 9)], .085, lambda t, j, p: mix('#123f52', '#1f6a78', (j % 2)), n=7, jitter=.08)
    # coral root winding around the shaft
    for ph, c1, c2 in ((0, '#ff6f61', '#ffb199'), (math.pi, '#ff8f5e', '#ffd0a0')):
        pts = [v(math.cos(ph + y * 3.4) * .11, y, math.sin(ph + y * 3.4) * .11) for y in L(.85, 2.7, 26)]
        m.tube(pts, lambda t: .055 - .02 * t, lambda t, j, p: mix(c1, c2, t), n=5)
        for i in range(3, 25, 4):
            p = pts[i]; d = unit(v(p[0], 0, p[2])); e = p + d * .20 + v(0, .16, 0)
            m.tube([p, p + d * .1 + v(0, .05, 0), e], [.035, .03, .018], C(c2), n=5); m.ball(e, .034, '#fff0dc', n=5, m=3)
            m.tube([p + d * .1 + v(0, .05, 0), p + d * .19 + v(0, .02, 0)], [.026, .014], C(c2), n=4)
    m.wrap(-.55, .60, .115, '#e7dcb8', '#b9a674', 11)
    for y in (-.64, .70): m.lathe([(y - .07, .10), (y - .03, .16), (y + .03, .16), (y + .07, .10)], gold, n=9)
    # butt: spiral shell
    for i in range(6): m.ring((0, -2.18 - i * .11, 0), .15 - i * .022, .06 - i * .007, lambda t, j, p, i=i: mix('#ffd9c2', '#ff9f8a', (i % 2) * .7 + .1 * j), 'main', n=9)
    m.shard((0, -2.75, 0), (0, -3.0, 0), .05, '#fff1e0', n=5)
    # head: scallop shell collar, pearl, three wave tines
    m.lathe([(2.72, .10), (2.82, .20), (2.92, .16), (3.02, .13)], gold, n=9)
    for sg in (1, -1):
        rib = 7
        for k in range(rib):
            a = math.radians(-66 + 132 * k / (rib - 1)); d = v(0, math.cos(a), math.sin(a))
            m.tube([v(sg * .05, 2.86, 0), v(sg * .14, 2.86, 0) + d * .24, v(sg * .09, 2.86, 0) + d * .50], [.035, .072, .045], lambda t, j, p, k=k: mix('#ff9a86', '#ffeede', t * .8 + .1 * (k % 2)), n=5)
    m.ball((0, 3.34, 0), .20, lambda t, j, p: mix('#5ae8e0', '#c8fffa', .5 + .5 * math.sin(j + t * 4)), 'glow', 9, 6)
    m.ring((0, 3.34, 0), .235, .035, gold, axis=(1, 0, 0), n=12)
    aqua = lambda t, p: ramp([(0, '#0f7f8a'), (.6, '#35c9c0'), (1, '#b8fff2')], t); br = lambda t, p: mix('#c9fff5', '#ffffff', t)
    W = lambda t: float(np.interp(t, [0, .5, .70, .72, 1], [.085, .10, .11, .21, .004]))
    m.blade(curve([(3.52, 0), (3.95, .05), (4.35, -.05), (4.75, .0), (5.0, 0)], 16), W, W, lambda t: .075 * (1 - .7 * t), aqua, br, double=True)
    for s in (1, -1):
        P = curve([(3.02, s * .10), (3.10, s * .52), (3.42, s * .72), (3.80, s * .58), (4.20, s * .68), (4.58, s * .56)], 20)
        m.blade(P, lambda t: W(t) * .92, lambda t: W(t) * .92, lambda t: .075 * (1 - .7 * t), aqua, br, double=True)
        # wave curl + droplet
        m.tube(curve([(3.10, s * .50), (2.88, s * .74), (3.0, s * .98), (3.20, s * .94), (3.18, s * .80)], 9), [.07, .075, .07, .062, .055, .046, .036, .025, .004], gold, 'metal', n=5)
        m.gem((0, 3.06, s * .88), .055, '#eaffff', '#38e0dc', axis=(1, 0, 0), h=1)
    m.tube(curve([(3.06, -.5), (2.98, -.2), (2.98, .2), (3.06, .5)], 8), .075, gold, 'metal', n=6)
    return m

# ------------------------------------------------------------------ 6 TOMBAK BULAN SABIT
def SpearMoon():
    m = Model('SpearMoon', 17)
    m.tube([v(0, y, 0) for y in L(-2.25, 3.35, 9)], .085, lambda t, j, p: mix('#241c4a', '#40337a', (j % 2)), n=6, jitter=.05)
    m.wrap(-.55, .60, .115, '#c9b8f2', '#7f6bc4', 11)
    sil = lambda t, j, p: mix('#9a96c8', '#f8f6ff', .5 + .5 * math.sin(j * 1.8))
    for y in (-.64, .70, 2.2): m.lathe([(y - .07, .09), (y - .03, .15), (y + .03, .15), (y + .07, .09)], gold, n=8)
    # inlaid constellations climbing the shaft
    for i in range(10):
        a = i * 1.9; y = .95 + i * .125; d = v(math.cos(a), 0, math.sin(a)); m.gem(d * .085 + v(0, y, 0), .034, '#ffffff', '#ffe08a', axis=tuple(d), n=4)
    # small crescent at the butt
    def crescent(cy, cz, R, r, off, rot, thick, body, br, n=22, kind='metal', span=150):
        a0 = [math.radians(rot + x) for x in L(-span, span, n)]; out = []; inn = []
        for i, a in enumerate(a0):
            t = i / (n - 1); q = max(0.0, math.sin(math.pi * t)); out.append(v(0, cy + math.cos(a) * R, cz + math.sin(a) * R))
            w = (R - r) * q ** .8; inn.append(v(0, cy + math.cos(a) * (R - w), cz + math.sin(a) * (R - w)))
        for sg in (1, -1):
            for i in range(n - 1):
                f = lambda j, q, x: inn[j] * (1 - q) + out[j] * q + X * sg * x * max(0.0, math.sin(math.pi * j / (n - 1))) ** .6
                lay = [(0, 0), (.22, thick), (.60, thick), (1, 0)]
                for (qa, xa), (qb, xb), c in zip(lay, lay[1:], (br, body, br)):
                    q4 = [f(i, qa, xa), f(i + 1, qa, xa), f(i + 1, qb, xb), f(i, qb, xb)]
                    m.face(q4, X * sg, (c(i / (n - 1)) if callable(c) else C(c)) * (1.0 if i % 2 else .94), kind)
    crescent(-2.42, 0, .26, .16, 0, 180, .05, '#e6b044', '#ffeaa6', 14)
    # head: big crescent opening forward, star blade inside
    m.lathe([(3.05, .09), (3.16, .20), (3.26, .17), (3.34, .24), (3.42, .14)], gold, n=9)
    crescent(4.20, 0, 1.06, .52, 0, 180, .12, lambda t: ramp([(0, '#b9b0ff'), (.5, '#7a68e0'), (1, '#b9b0ff')], t), lambda t: ramp([(0, '#ffffff'), (.5, '#d9d2ff'), (1, '#ffffff')], t), 30, span=138)
    crescent(4.20, 0, .87, .76, 0, 180, .15, '#ffe07a', '#ffe07a', 26, 'glow', 104)
    # face gem on the moon + wings of cloud
    for sg in (1, -1):
        m.gem((sg * .09, 3.42, 0), .12, '#cdb0ff', '#7a48ff', axis=(sg, 0, 0), h=.6)
        for s in (1, -1):
            m.tube(curve([(sg * .06, 3.30, s * .16), (sg * .10, 3.16, s * .42), (sg * .08, 3.30, s * .60), (sg * .05, 3.42, s * .50), (sg * .04, 3.36, s * .40)], 9), [.05, .055, .05, .045, .04, .035, .028, .018, .003], gold, 'metal', n=5)
    # star: five long rays, floating at the heart of the moon, long ray = spear tip
    sc = v(0, 4.34, 0)
    for k, (a, ln, r) in enumerate(((0, .98, .15), (72, .34, .12), (-72, .34, .12), (142, .36, .12), (-142, .36, .12))):
        a = math.radians(a); d = v(0, math.cos(a), math.sin(a)); s = v(0, -math.sin(a), math.cos(a))
        for sg in (1, -1):
            for w in (1, -1):
                q = [sc + X * sg * .13, sc + d * r * .9 + s * w * r * .75, sc + d * ln]
                m.face(q, X * sg, mix('#fff3b8', '#ffcf4a', .5 + .5 * w * sg), 'glow')
    m.tube([v(0, 3.42, 0), v(0, 4.24, 0)], [.05, .028], gold, 'metal', n=5)
    # hanging charms: thread, tiny moon drops
    for s, ln in ((1, .62), (-1, .86)):
        a = v(0, 3.22, s * .52); b = a + v(0, -.18, s * .05 + s * .10); e = a + v(0, -ln, s * .14)
        m.tube([a, b, e], .014, '#d8ccff', n=4); m.gem(e + v(0, -.10, 0), .075, '#d9c8ff', '#9068ff', axis=(0, 1, 0), h=1.5, n=5); m.ball((a + e) / 2, .035, '#ffd86a', 'metal', 5, 3)
    return m

# ------------------------------------------------------------------ 7 BELIUNG GOLEM
def PickaxeGolem():
    m = Model('PickaxeGolem', 31)
    shaft = curve([(-.95, .0), (0, .03), (1.0, -.04), (1.9, .03), (2.3, 0)], 12)
    m.tube(shaft, lambda t: .13 + .02 * math.sin(t * 14), lambda t, j, p: mix('#4e3626', '#7c5637', (j % 3) / 2), n=7, jitter=.1)
    m.wrap(-.55, .60, .145, '#4f6b3a', '#3a522d', 8)
    # roots gripping the head
    for k in range(5):
        a = k * 2 * math.pi / 5 + .4; f = lambda y, r, w: (math.cos(a + w) * r, y, math.sin(a + w) * r)
        m.tube(curve([f(.95, .10, -1.4), f(1.35, .17, -.7), f(1.75, .24, -.2), f(2.05, .38, 0), f(2.35, .43, .12)], 10), lambda t: .062 - .035 * t, lambda t, j, p: mix('#5d412c', '#8a6442', (j % 2)), n=5)
    m.shard((0, -.88, 0), (0, -1.32, 0), .2, lambda t, j, p: mix('#6d7480', '#a4acb4', (j % 3) / 2), n=6)
    def rock(p, sx, sy, sz, c1, c2, rot=0, k=.24):
        m.push(p, rx=rot); r = m.rng
        rings = []
        for y, q in ((-1, 1 - k), (-1 + k * 1.2, 1), (1 - k * 1.2, 1), (1, 1 - k)):
            pts = []
            for ax, az in ((1, 1 - k), (1 - k, 1), (-1 + k, 1), (-1, 1 - k), (-1, -1 + k), (-1 + k, -1), (1 - k, -1), (1, -1 + k)):
                pts.append(v(ax * q * sx * (1 + r.uniform(-.05, .05)), y * sy, az * q * sz * (1 + r.uniform(-.05, .05))))
            rings.append(pts)
        m.skin(rings, lambda t, j, p: mix(c1, c2, r.random()), jitter=.05); m.pop()
    ST = ('#868c94', '#b2b8bc'); DK = ('#626872', '#828992')
    # golem skull: face on both flat sides (x)
    rock((0, 2.62, 0), .37, .50, .56, *ST)
    rock((0, 2.98, 0), .42, .15, .60, *DK)      # brow
    rock((0, 2.26, 0), .41, .17, .44, *DK)      # jaw
    for sg in (1, -1):
        for s in (1, -1):
            rock((sg * .36, 2.72, s * .25), .05, .13, .155, '#23272c', '#2b3036')
            m.gem((sg * .40, 2.72, s * .25), .095, '#b8ff6a', '#4ad02a', axis=(sg, 0, 0), h=.45, n=5)
            m.tube([v(sg * .37, 2.80, s * .43), v(sg * .43, 2.87, s * .28), v(sg * .43, 2.82, s * .09)], [.05, .075, .05], '#565c64', n=5)
        rock((sg * .39, 2.60, 0), .055, .13, .07, *ST)
        for k in range(4): rock((sg * .395, 2.385, -.225 + k * .15), .04, .05, .055, '#b9bdb8', '#dcded6')
        # glowing cracks
        for pts in (((2.98, .46), (2.88, .34), (2.92, .24)), ((2.48, .42), (2.38, .48), (2.24, .40)), ((3.06, -.18), (2.96, -.26), (3.0, -.40))):
            m.tube([v(sg * (.435 if y > 2.86 or y < 2.4 else .385), y, z) for y, z in pts], [.012, .026, .010], '#8cff4a', 'glow', n=4)
    # picks: stacked stone that turns into green crystal
    cr = lambda t, j, p: ramp([(0, '#1c8a48'), (.5, '#4fe070'), (1, '#f0ffc0')], t * .9 + .14 * (j % 2))
    for s in (1, -1):
        rock((0, 2.62, s * .66), .27, .30, .20, *DK, rot=s * 8); rock((0, 2.60, s * .92), .215, .235, .16, *ST, rot=s * 14)
        P = curve([(2.64, s * .94), (2.72, s * 1.28), (2.62, s * 1.62), (2.34, s * 1.92), (1.92, s * 2.08)], 7)
        m.tube(P, [.27, .28, .25, .21, .155, .09, .003], cr, 'glow' if False else 'main', n=6, flat=.85)
        for (y, z, dy, dz, r, x) in ((2.76, 1.02, .30, .26, .075, .10), (2.74, 1.02, .22, .36, .06, -.12), (2.46, 1.04, -.26, .20, .06, .10), (2.48, 1.0, -.20, .12, .05, -.12)):
            m.shard((x, y, s * z), (x * 1.6, y + dy, s * (z + dz)), r, lambda t, j, p: mix('#3fe86a', '#c8ff9a', t), 'glow', n=5)
    # moss cap, mushrooms, sprout
    for (y, z, x, r) in ((3.14, .28, .1, .24), (3.16, -.12, -.08, .27), (3.12, -.42, .08, .2), (3.10, .50, -.06, .17), (2.95, .56, .22, .13), (3.06, .05, .28, .15), (3.04, -.25, -.30, .15), (2.86, -.58, -.18, .13)):
        m.ball((x, y, z), r, lambda t, j, p: mix('#5c9a34', '#b8e85a', max(0, (p[1] - 2.95) * 2.6)), n=7, m=4, sc=(1.1, .5, 1.1), jitter=.08)
    for (x, z, h, r) in ((.12, .18, .28, .13), (-.10, .36, .20, .095), (.05, -.30, .22, .10)):
        b = v(x, 3.18, z); m.tube([b, b + v(.01, h, .02)], [.035, .028], '#f1e6cf', n=5)
        m.lathe([(0, .001)], '#fff') if False else m.skin([[b + v(math.cos(a) * q * r, h + dy * r, math.sin(a) * q * r) for a in L(0, 2 * math.pi, 9)[:-1]] for dy, q in ((-.15, .5), (-.1, 1.05), (.35, .85), (.75, .1))], lambda t, j, p: mix('#d63d3d', '#ff7a5a', t), jitter=.04)
        for a in (0.5, 2.6, 4.6): m.ball(b + v(math.cos(a) * r * .8, h + .30 * r, math.sin(a) * r * .8), .022, '#fff6e4', n=5, m=3)
    return m

# ------------------------------------------------------------------ 8 PARUH GAGAK
def PickaxeRaven():
    m = Model('PickaxeRaven', 41)
    # twisted twin branch handle
    for ph, c in ((0, '#3b2f45'), (math.pi, '#57445f')):
        m.tube([v(math.cos(ph + y * 2.6) * .06, y, math.sin(ph + y * 2.6) * .06) for y in L(-.92, 2.35, 26)], .088, lambda t, j, p, c=c: C(c) * (1 + .18 * (j % 2)), n=6, jitter=.06)
    m.wrap(-.52, .60, .155, '#5b2a7e', '#40205c', 8)
    for y in (-.62, .70): m.ring((0, y, 0), .155, .045, gold, n=10)
    # talon pommel holding an orb
    m.ball((0, -1.16, 0), .155, lambda t, j, p: mix('#c08aff', '#7a35ff', .5 + .5 * math.sin(j * 2 + t * 5)), 'glow', 8, 5)
    for k in range(4):
        a = k * math.pi / 2 + .5; f = lambda y, r: (math.cos(a) * r, y, math.sin(a) * r)
        m.tube(curve([f(-.80, .09), f(-.96, .21), f(-1.18, .22), f(-1.36, .10)], 7), [.055, .06, .058, .05, .04, .024, .003], lambda t, j, p: ramp([(0, '#e6b044'), (.6, '#c98a2c'), (1, '#1c1820')], t), 'metal', n=5)
    fe = lambda t, j, p: mix('#262440', '#57548c', .5 + .5 * math.sin(j * 1.7 + t * 3))
    # ruff and head (T: up the neck then forward/-Z)
    path = curve([(1.95, .06), (2.25, .16), (2.56, .20), (2.80, .06), (2.84, -.18), (2.78, -.40)], 12)
    m.tube(path, [.14, .19, .25, .30, .335, .36, .37, .365, .34, .30, .25, .19], fe, n=9, flat=.88, jitter=.08)
    # neck feathers: rows of overlapping pointed plumes
    for row in range(4):
        y = 1.78 + row * .20; r = .15 + row * .045; zc = .04 + row * .05
        for k in range(8):
            a = 2 * math.pi * (k + .5 * (row % 2)) / 8; d = v(math.cos(a), 0, math.sin(a)); b = v(0, y + .22, zc) + d * r
            m.shard(b, b - v(0, .40, 0) + d * .15, .085, mix('#2a2844', '#605cab', (row + (k % 2)) / 5), n=4, flat=.42, shoulder=.45, root=.7)
    # beak = the pick
    bk = curve([(2.86, -.34), (2.94, -.72), (2.86, -1.10), (2.60, -1.50), (2.12, -1.78)], 14)
    m.tube(bk, [.20, .215, .21, .20, .19, .175, .16, .14, .12, .10, .08, .055, .03, .002], lambda t, j, p: ramp([(0, '#2b2733'), (.55, '#6a6478'), (1, '#f4eefc')], t * .9 + .12 * (j % 2)), 'metal', n=6, flat=.72)
    lo = curve([(2.66, -.34), (2.64, -.66), (2.54, -.94), (2.40, -1.10)], 9)
    m.tube(lo, [.13, .13, .12, .11, .095, .075, .055, .03, .002], lambda t, j, p: ramp([(0, '#211e29'), (1, '#8a8398')], t), 'metal', n=5, flat=.8)
    # gold engraving band at the base of the beak
    m.ring((0, 2.82, -.42), .235, .042, gold, axis=(0, .12, -1), n=11)
    for sg in (1, -1):
        m.ball((sg * .285, 2.90, -.12), .098, '#b46bff', 'glow', 8, 4, (.5, 1, 1)); m.ball((sg * .328, 2.90, -.13), .042, '#1a0b2b', n=6, m=3, sc=(.5, 1.5, .8))
        m.ring((sg * .285, 2.90, -.12), .115, .028, gold, axis=(1, 0, 0), n=9)
        m.shard((sg * .26, 3.0, .12), (sg * .30, 3.06, -.34), .085, '#0f0e18', n=4, flat=.55)
        m.tube(curve([(sg * .2, 2.80, -.42), (sg * .165, 2.84, -.80), (sg * .11, 2.72, -1.14)], 6), [.02, .022, .02, .016, .012, .003], '#c78bff', 'glow', n=4)
    # back pick: a swept wing of long feathers
    cols = lambda k: (lambda t: ramp([(0, '#1a1927'), (.55, mix('#2f2d4c', '#46407c', k / 6)), (.86, '#6a4fc8'), (1, '#c9a4ff')], t))
    for k in range(7):
        a = math.radians(66 - k * 17); d = v(0, math.sin(a) * .9 - .12, math.cos(a)); b = v(0, 2.90 - k * .07, .14); ln = [.72, .98, 1.22, 1.42, 1.30, 1.04, .78][k]
        m.feather(b, b + d * ln + v(0, -.10 * (k > 2), 0), .135, .07, cols(k), side=-1, bend=.10, x=.05 * (1 if k % 2 else -1))
    for sg in (1, -1):
        for k in range(5):
            a = math.radians(50 - k * 22); d = v(0, math.sin(a), math.cos(a)); b = v(sg * .20, 2.84 - k * .06, .10)
            m.feather(b, b + d * (.56 + .06 * (k % 2)) + X * sg * .03, .105, .055, lambda t: mix('#15141f', '#4c478a', t), side=-1, bend=.08)
    return m

# ------------------------------------------------------------------ 9 BUSUR SAYAP FAJAR
def limbs(m, f):
    for s in (1, -1):
        m.push(sc=(1, 1, s)); f(s); m.pop()
def BowDawnwing():
    m = Model('BowDawnwing', 51)
    m.tube([v(0, .04, z) for z in L(-.42, .42, 7)], [.12, .13, .125, .12, .125, .13, .12], '#6b2a1c', n=8)
    m.push(rx=90); m.wrap(-.34, .34, .13, '#a23a22', '#7a2a1c', 6); m.pop()
    def limb(s):
        ctrl = [(.04, .38), (.22, .70), (.30, 1.10), (.12, 1.55), (-.22, 1.86), (-.42, 1.98)]
        P = curve(ctrl, 16)
        m.tube(P, lambda t: .115 - .07 * t, gold, 'metal', n=7, flat=.85)
        m.tube(curve([(-.42, 1.98), (-.50, 2.12), (-.36, 2.24), (-.24, 2.16)], 7), [.05, .055, .05, .042, .034, .022, .003], gold, 'metal', n=6)
        m.ring((0, .05, .42), .135, .045, gold, axis=(0, .2, 1), n=10)
        col = lambda k: (lambda t: ramp([(0, '#fff7e2'), (.40, '#ffe39a'), (.74, '#ff9a35'), (1, '#e23a2a')], min(1, t * .95 + .05 * (k % 2))))
        # primaries fan forward and outward, longest in the middle
        for k in range(11):
            i = 2 + k * 1.2; p = P[int(i)] * (1 - i % 1) + P[int(i) + 1] * (i % 1); a = math.radians(4 + k * 7.6); d = v(0, math.cos(a), math.sin(a)); ln = [.50, .68, .84, .98, 1.08, 1.14, 1.14, 1.08, .98, .84, .66][k]
            m.feather(p - d * .05, p + d * ln, .165, .055, col(k), side=1, bend=.13, x=.045 * (1 if k % 2 else -1))
        for sg in (1, -1):
            for k in range(10):
                i = 1.5 + k * 1.25; p = P[int(i)] * (1 - i % 1) + P[int(i) + 1] * (i % 1) + X * sg * .07; a = math.radians(6 + k * 8.2); d = v(0, math.cos(a), math.sin(a))
                m.feather(p - d * .10, p + d * (.40 + .04 * (k % 2)) + X * sg * .03, .115, .045, lambda t: ramp([(0, '#ffffff'), (.6, '#fff0c4'), (1, '#ffc65c')], t), side=1, bend=.1)
            m.gem(P[2] + X * sg * .10, .07, '#fff6b0', '#ff7a1c', axis=(sg, 0, 0), h=.6)
    limbs(m, limb)
    # rising sun at the grip
    for sg in (1, -1): m.gem((sg * .10, .16, 0), .13, '#ffe27a', '#ff7a1c', axis=(sg, 0, 0), h=.7, n=8)
    m.ring((0, .16, 0), .165, .035, gold, axis=(1, 0, 0), n=12, flat=3)
    for k in range(7):
        a = math.radians(-66 + k * 22); d = v(0, math.cos(a), math.sin(a)); m.shard(v(0, .16, 0) + d * .17, v(0, .16, 0) + d * (.42 if k % 2 else .60), .055, '#ffcf52', 'metal', n=4, shoulder=.25, flat=.6)
    return m

# ------------------------------------------------------------------ 10 BUSUR SAKURA
def BowSakura():
    m = Model('BowSakura', 61)
    bark = lambda t, j, p: mix('#5a3a44', '#94636c', .5 + .5 * math.sin(j * 2.1 + t * 11))
    m.tube(curve([(-.02, -.46), (.06, -.2), (.03, 0), (.07, .2), (-.01, .46)], 9), .125, bark, n=8, jitter=.08)
    m.push(rx=90); m.wrap(-.30, .30, .135, '#f3e6da', '#c9485e', 6); m.pop()
    def flower(p, r, d, spin=0, deep=False):
        d = unit(d); U = unit(np.cross(d, v(.3, .5, .81))); W = np.cross(d, U)
        for k in range(5):
            a = 2 * math.pi * k / 5 + spin; e = U * math.cos(a) + W * math.sin(a); s = -U * math.sin(a) + W * math.cos(a)
            b = p + d * .02; q = [b, b + e * r * .55 + s * r * .42 + d * r * .20, b + e * r * 1.0 + s * r * .26 + d * r * .34, b + e * r * .86 + d * r * .24, b + e * r * 1.0 - s * r * .26 + d * r * .34, b + e * r * .55 - s * r * .42 + d * r * .20]
            c = mix('#ff94ba', '#ffdce8', m.rng.random()) if not deep else mix('#f2609a', '#ffa3c6', m.rng.random())
            m.face(q, d, c); m.face(q, -d, C(c) * .85)
        m.ball(p + d * r * .16, r * .2, '#ffe27a', 'glow', 5, 2)
    def leaf(p, d, ln, c='#7fb24a'):
        m.feather(p, p + d * ln, ln * .28, .02, lambda t: mix(c, '#cfe88a', t), bend=.1, n=5)
    def limb(s):
        ctrl = [(-.01, .42), (.20, .72), (.22, 1.12), (.02, 1.52), (-.26, 1.82), (-.42, 1.98)]
        P = curve(ctrl, 18); r = m.rng
        m.tube(P, lambda t: .125 - .075 * t + .014 * math.sin(t * 20), bark, n=7, jitter=.1)
        P2 = [p + v(math.cos(i * .75) * .10, math.sin(i * .75) * .10, 0) * (1 - i / 20) for i, p in enumerate(P)]
        m.tube(P2, lambda t: .05 - .025 * t, lambda t, j, p: mix('#7d4f58', '#a87078', (j % 2)), n=5)
        m.tube(curve([(-.42, 1.98), (-.44, 2.16), (-.28, 2.30), (-.12, 2.24)], 6), [.05, .045, .038, .03, .02, .004], bark, n=5)
        # twigs with blossoms
        for i, (dy, dz, ln) in ((3, (.9, .35, .42)), (6, (1, .25, .58)), (9, (.8, .65, .50)), (12, (.55, .9, .46)), (15, (.3, 1, .34)), (7, (-.7, .5, .26)), (11, (-.5, .9, .24))):
            d = unit(v(r.uniform(-.35, .35), dy, dz)); a = P[i]; e = a + d * ln
            m.tube([a, a + d * ln * .5 + v(0, .02, .03), e], [.04, .03, .016], bark, n=5)
            flower(e, .27 if ln > .4 else .2, d + v(.9 * (1 if i % 2 else -1), 0, 0), r.random() * 3, i % 3 == 0)
            flower(a + d * ln * .55, .17, v(1 if i % 2 else -1, .3, .1), r.random() * 3, i % 3 == 1)
            flower(a + d * ln * .62, .16, v(-1 if i % 2 else 1, .5, .1), r.random() * 3)
            leaf(a + d * ln * .4, unit(d + v(0, -.5, .6)), .20)
        for i in range(1, 17, 3):
            sg = 1 if (i // 3) % 2 else -1; flower(P[i] + v(sg * .10, .02, 0), r.uniform(.15, .2), v(sg, r.uniform(-.2, .6), r.uniform(-.3, .3)), r.random() * 3, r.random() > .6)
            flower(P[i] + v(-sg * .09, .05, .05), r.uniform(.10, .14), v(-sg, r.uniform(0, .8), r.uniform(-.3, .3)), r.random() * 3)
    limbs(m, limb)
    # paper lantern charm under the grip and a cord with tassel
    a = v(0, .16, -.52); m.tube([a, a + v(0, .20, -.10), a + v(0, .24, -.24)], .014, '#c9485e', n=4)
    c = a + v(0, .24, -.42)
    m.skin([[c + v(math.cos(t) * q, math.sin(t) * q, z) for t in L(0, 2 * math.pi, 9)[:-1]] for z, q in ((.17, .06), (.12, .125), (0, .15), (-.12, .125), (-.17, .06))], lambda t, j, p: mix('#ff9dbd', '#ffd9b8', (j % 2)), 'glow')
    for z in (.18, -.18): m.ring(c + v(0, 0, z), .06, .022, gold, axis=(0, 0, 1), n=7)
    m.tube([c + v(0, 0, -.2), c + v(0, 0, -.46)], [.02, .05], '#c9485e', n=6)
    return m

ALL = [AxeEmberDrake, AxeFrostShard, PickaxeGolem, PickaxeRaven, MacheteKeris, MacheteShark, SpearTrident, SpearMoon, BowDawnwing, BowSakura]
