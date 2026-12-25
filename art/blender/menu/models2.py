"""RAX menu art: class icons + class hats, rank crests, badge medals. Emblems are drawn in the plane y = right, z = up, +x = to the viewer."""
import math, random
import numpy as np
from kit import Model, v, mix, ramp, C, unit, X
from models import curve, gold, L
cs, sn, PI = math.cos, math.sin, math.pi
silver = lambda t, j, p: mix('#8d9bb4', '#f6faff', .5 + .5 * sn(j * 1.8 + t * 2))
bronze = lambda t, j, p: mix('#8a4f28', '#e8a468', .5 + .5 * sn(j * 1.7 + t * 2))
iron = lambda t, j, p: mix('#4a5162', '#8e98ac', .5 + .5 * sn(j * 1.7 + t * 2))
def emblem(name, seed=1):
    m = Model(name, seed); m.push(rz=-90); return m
def hat(name, seed=1):
    m = Model(name, seed); m.push(rx=90); return m   # local frame = Roblox: x right, y up, -z front
def circ(R, n=24, c=(0, 0), ph=0, sy=1): return [(c[0] + cs(2 * PI * i / n + ph) * R * sy, c[1] + sn(2 * PI * i / n + ph) * R) for i in range(n)]
def star(R, r, n=5, c=(0, 0), ph=PI / 2): return [(c[0] + cs(ph + PI * i / n) * (R if i % 2 == 0 else r), c[1] + sn(ph + PI * i / n) * (R if i % 2 == 0 else r)) for i in range(2 * n)]
def at(m, x, f, *a, y=0, z=0, rx=0, **k): m.push((x, y, z), rx=rx); f(*a, **k); m.pop()
def ringpath(m, R, r, col, kind='metal', x=0, n=28, k=6, flat=1): m.ring((x, 0, 0), R, r, col, kind, axis=(1, 0, 0), n=n, k=k, flat=flat)
def slab(m, outline, x0, x1, face, side, kind='main', bev=.04):
    """solid with bevelled front; outline must be star shaped around its centre"""
    o = [v(0, *p) for p in outline]; c = sum(o) / len(o); inn = [c + (p - c) * (1 - bev / max(.05, np.linalg.norm(p - c))) for p in o]; k = len(o)
    f = lambda q, p: q(p) if callable(q) else C(q)
    for i in range(k):
        j = (i + 1) % k; a, b = o[i], o[j]; mid = (a + b) / 2 - c
        m.face([a + X * x0, b + X * x0, b + X * (x1 - bev), a + X * (x1 - bev)], mid, f(side, (a + b) / 2), kind)
        m.face([a + X * (x1 - bev), b + X * (x1 - bev), inn[j] + X * x1, inn[i] + X * x1], mid + X * .2, C(f(side, (a + b) / 2)) * 1.12, kind)
        m.face([c + X * x1, inn[i] + X * x1, inn[j] + X * x1], X, f(face, (inn[i] + inn[j] + c) / 3), kind)
        m.face([c + X * x0, a + X * x0, b + X * x0], -X, C(f(side, c)) * .7, kind)
def shield(w, h, top=.0, n=9):
    """heater shield outline, clockwise from the top left"""
    r = [(w * cs(a), -h * abs(sn(a)) ** 1.25) for a in L(0, PI, 2 * n)]
    return r[:0] + [(w, .62)] + [(p[0], p[1]) for p in r] + [(-w, .62), (-w * .5, .72 + top * .5), (0, .66 + top), (w * .5, .72 + top * .5)]
def leaf(m, b, t, w, c1, c2, x=0, th=.05, bend=.12, side=1): m.feather(v(x, *b), v(x, *t), w, th, lambda q: mix(c1, c2, q), bend=bend, side=side, n=6)
def wing(m, s, base, spread, cols, x=-.1, n=6, ln=(.9, 1.15, 1.3, 1.25, 1.05, .8), a0=78, da=20, w=.15):
    for k in range(n):
        a = math.radians(a0 - k * da); d = v(0, cs(a) * s, sn(a)); b = v(x - k * .012, base[0] * s, base[1] - k * .09)
        m.feather(b, b + d * ln[k] * spread, w, .06, cols, side=s, bend=.13)

# ---------------------------------------------------------------- rank crests
def IconTierCastaway():
    m = emblem('IconTierCastaway', 2)
    for i, (y, h0, h1) in enumerate(((-.60, -.62, .66), (-.30, -.86, .82), (0, -.92, .74), (.30, -.84, .86), (.60, -.60, .60))):
        c = ('#a9774a', '#8c5d38', '#b98656', '#94643d', '#a47046')[i]
        slab(m, [(y - .14, h0), (y + .14, h0 + .06), (y + .14, h1 - .05), (y - .14, h1)], -.10, .10 + .03 * (i % 2), lambda p, c=c: mix(c, '#d9ab78', .15 + .25 * p[2]), mix(c, '#3a2418', .35), bev=.03)
    for z in (.42, -.42):
        for off in (-.045, .045): m.tube(curve([(.14, -.80, z + off), (.19, -.3, z + off - .05), (.17, .1, z + off + .02), (.19, .4, z + off - .03), (.14, .80, z + off)], 13), .052, lambda t, j, p: mix('#c9b27c', '#f0e0b4', (j % 2)), n=6)
    # scallop shell
    for k in range(9):
        a = math.radians(-70 + 140 * k / 8); d = v(0, sn(a), cs(a)); b = v(.20, 0, -.38)
        m.tube([b, b + d * .42 + X * .13, b + d * .74 + X * .02], [.05, .105, .075], lambda t, j, p, k=k: mix('#ff9d86', '#fff0e2', t * .9 + .12 * (k % 2)), n=6)
    m.ball((.24, 0, -.40), .11, '#ffb7a0', n=7, m=4)
    m.ball((.36, 0, -.12), .13, lambda t, j, p: mix('#d6f7ff', '#ffffff', .5 + .5 * sn(j * 2)), 'glow', 8, 5)
    for s in (1, -1):
        for a, l in ((8, .78), (38, .86), (66, .74)):
            a = math.radians(a); leaf(m, (s * .62, .40), (s * (.62 + cs(a) * l), .40 + sn(a) * l * .8), .13, '#2f8a4c', '#a6de6a', x=-.12, side=-s, bend=.2)
    return m
def gear(R, r, n):
    o = []
    for i in range(n):
        a = 2 * PI * i / n; w = 2 * PI / n
        for q, rr in ((-.32, r), (-.22, R), (.22, R), (.32, r)): o.append((cs(a + q * w) * rr, sn(a + q * w) * rr))
    return o
def IconTierScavenger():
    m = emblem('IconTierScavenger', 3)
    slab(m, gear(1.02, .82, 12), -.10, .10, lambda p: mix('#9a5a30', '#d98f52', .5 + .4 * p[2]), '#7a4424', 'metal', .04)
    ringpath(m, .66, .06, bronze, x=.12)
    slab(m, circ(.62, 20), .05, .15, lambda p: mix('#33505c', '#4f7f8c', .5 + p[2] * .6), '#24383f')
    for s in (1, -1):   # crossed wrenches
        m.push((.22, 0, 0), rx=s * 45)
        slab(m, [(-.075, -.52), (.075, -.52), (.075, .5), (-.075, .5)], 0, .09, '#c3cddb', '#8793a8', 'metal', .02)
        for q in (1, -1): slab(m, [(-.2, q * .50), (-.2, q * .74), (-.09, q * .80), (-.09, q * .66), (0, q * .60), (.09, q * .66), (.09, q * .80), (.2, q * .74), (.2, q * .50), (0, q * .40)], 0, .10, '#dfe7f2', '#93a0b6', 'metal', .02)
        m.pop()
    slab(m, circ(.2, 6, ph=.5), .28, .44, '#ffb45a', '#c06a2a', 'metal', .04); m.gem((.46, 0, 0), .1, '#ffd27a', '#ff8a2a', axis=(1, 0, 0), h=.5)
    for i in range(12):
        a = 2 * PI * i / 12 + PI / 12; m.ball((.13, cs(a) * .74, sn(a) * .74), .04, '#f6c690', 'metal', 6, 3)
    return m
def IconTierForager():
    m = emblem('IconTierForager', 4)
    S = shield(.78, 1.05, .12)
    slab(m, S, -.12, .06, '#7a5232', lambda p: mix('#5c3c26', '#9a6a40', .5 + p[2] * .5), bev=.05)
    slab(m, [(y * .82, z * .82) for y, z in S], .04, .14, lambda p: mix('#1f6b43', '#4fb866', .5 + p[2] * .5), '#17512f', bev=.05)
    # big veined leaf
    P = curve([(-.62, -.62), (-.18, -.12), (.10, .18), (.46, .56)], 12)
    W = [.02, .14, .24, .32, .37, .39, .38, .34, .28, .20, .11, .01]
    for s in (1, -1):
        for i in range(11):
            T = unit(P[i + 1] - P[i]); N = v(0, -T[2], T[1]) * s; h = lambda k, q: P[k] + N * W[k] * q + X * (.18 + .16 * (1 - q) + .02)
            m.face([h(i, 0), h(i + 1, 0), h(i + 1, 1), h(i, 1)], X + N * .5, mix('#8fe05a', '#d6ff94', (i % 2) * .6 + (.4 if s > 0 else 0)))
            m.face([q - X * .05 for q in (h(i, 0), h(i + 1, 0), h(i + 1, 1), h(i, 1))], -X, '#3c8a3a')
    m.tube([p + X * .36 for p in P], lambda t: .035 - .02 * t, '#f2ffd0', n=5)
    for s in (1, -1):   # antlers of branch with berries
        m.tube(curve([(-.05, s * .55, .62), (-.05, s * .86, .88), (-.05, s * .92, 1.26), (-.05, s * .74, 1.52)], 9), lambda t: .095 - .07 * t, lambda t, j, p: mix('#6e4a30', '#b98a58', (j % 2)), n=6)
        m.tube(curve([(-.05, s * .88, .95), (-.05, s * 1.14, 1.10), (-.05, s * 1.24, 1.34)], 6), lambda t: .065 - .05 * t, '#9a7048', n=5)
        for y, z in ((1.02, .80), (1.12, .92), (.98, .96)): m.ball((.05, s * y, z), .075, '#ff4d5e', n=7, m=4)
        leaf(m, (s * .7, .75), (s * 1.18, .62), .1, '#3f9a4a', '#b4ec6e', x=.02, side=-s)
    return m
def IconTierRaider():
    m = emblem('IconTierRaider', 5)
    for s in (1, -1):   # axes behind
        m.push((-.16, 0, .05), rx=s * 42)
        m.tube([v(0, 0, -1.25), v(0, 0, 1.2)], .055, lambda t, j, p: mix('#4a3024', '#7a5238', (j % 2)), n=6)
        slab(m, [(0, .72), (s * .18, .74), (s * .50, .56), (s * .60, .86), (s * .50, 1.18), (s * .18, 1.0), (0, 1.02)], -.05, .05, '#c6cfdd', '#eef4ff', 'metal', .05)
        m.pop()
    S = shield(.80, 1.08, .10); spike = []
    for i, (y, z) in enumerate(S): spike.append((y * (1.06 if i % 2 else 1), z * (1.06 if i % 2 else 1)))
    slab(m, spike, -.10, .08, lambda p: mix('#4a5162', '#8e98ac', .5 + p[2] * .4), '#363c4a', 'metal', .06)
    slab(m, [(y * .80, z * .80) for y, z in S], .06, .17, lambda p: mix('#6e1420', '#c8323a', .55 + p[2] * .5), '#4a0e18', bev=.05)
    for k, (y, h) in enumerate(((-.30, .42), (0, .56), (.30, .42))):   # claw marks
        m.skin([[v(.19, y + .10 * t2 + w, .34 * h / .42 - t * h * 1.7), v(.21, y + .10 * t2, .34 * h / .42 - t * h * 1.7), v(.19, y + .10 * t2 - w, .34 * h / .42 - t * h * 1.7)] for t, w, t2 in ((0, .005, 1), (.3, .062, .5), (.7, .05, -.3), (1, .004, -1))], '#ffb04a', 'glow')
    for s in (1, -1): m.tube(curve([(.02, s * .52, .62), (.10, s * .84, .82), (.12, s * .98, 1.16), (.02, s * .84, 1.46)], 9), [.17, .165, .15, .135, .115, .09, .065, .035, .003], lambda t, j, p: ramp([(0, '#5a4636'), (.5, '#cdb48c'), (1, '#fff4da')], t), n=7)
    for y, z in ((-.62, .42), (.62, .42), (0, -.86), (-.56, -.2), (.56, -.2)): m.shard((.08, y, z), (.30, y, z), .075, '#e6ecf6', 'metal', n=5, shoulder=.3)
    return m
def IconTierWarden():
    m = emblem('IconTierWarden', 6)
    for s in (1, -1): wing(m, s, (.50, .34), 1.0, lambda t: ramp([(0, '#7f9ad0'), (.5, '#c4d8f8'), (1, '#ffffff')], t))
    S = [(.70, .60), (.74, 0), (.62, -.55), (.34, -.95), (0, -1.18), (-.34, -.95), (-.62, -.55), (-.74, 0), (-.70, .60), (-.70, .92), (-.46, .92), (-.46, .74), (-.14, .74), (-.14, .98), (.14, .98), (.14, .74), (.46, .74), (.46, .92), (.70, .92)]
    slab(m, S, -.10, .10, lambda p: mix('#8d9bb4', '#eef4ff', .5 + p[2] * .4), '#6f7d98', 'metal', .06)
    I = [(.52, .48), (.55, 0), (.45, -.46), (.22, -.76), (0, -.92), (-.22, -.76), (-.45, -.46), (-.55, 0), (-.52, .48)]
    slab(m, I, .08, .18, lambda p: mix('#173a86', '#3f86e6', .5 + p[2] * .6), '#102a62', bev=.05)
    m.shard((.22, 0, -.62), (.22, 0, .44), .25, lambda t, j, p: ramp([(0, '#3f9cff'), (.6, '#9be2ff'), (1, '#f0fdff')], t + .15 * (j % 2)), 'glow', n=6, shoulder=.6, root=.3)
    for s in (1, -1): m.tube(curve([(.20, s * .08, -.74), (.30, s * .30, -.50), (.30, s * .34, -.16), (.24, s * .22, .06)], 7), [.05, .06, .06, .05, .04, .03, .004], silver, 'metal', n=5)
    for y, z in ((-.58, .70), (.58, .70)): m.gem((.14, y, z), .075, '#bdeaff', '#3f86e6', axis=(1, 0, 0), h=.6)
    return m
def IconTierApex():
    m = emblem('IconTierApex', 7)
    for i in range(16):
        a = 2 * PI * i / 16; d = v(0, cs(a), sn(a)); m.shard(d * .6 - X * .22, d * (1.42 if i % 2 == 0 else 1.12) - X * .22, .11, lambda t, j, p: ramp([(0, '#ffb52e'), (1, '#fff3b0')], t), 'glow' if i % 2 == 0 else 'metal', n=4, shoulder=.3, flat=.5)
    for s in (1, -1):   # dragon wings
        for k, (a, ln) in enumerate(((74, 1.34), (46, 1.55), (18, 1.40), (-10, 1.08))):
            a = math.radians(a); d = v(0, cs(a) * s, sn(a)); b = v(-.08, s * .46, .28 - k * .06); e = b + d * ln
            m.tube(curve([tuple(b), tuple(b + d * ln * .5 + v(0, 0, .10)), tuple(e)], 7), lambda t: .07 - .055 * t, gold, 'metal', n=5)
            if k:
                q = [v(-.10, s * .46, .3), prev, prev * .5 + e * .5 + (b - e) * .22, e]
                m.face(q, X, mix('#7a35d8', '#b06cff', .3 * k)); m.face([p - X * .03 for p in q], -X, '#4a1f90')
            prev = e
    slab(m, star(.98, .78, 8, ph=PI / 8), -.10, .10, lambda p: mix('#d08a22', '#ffe08a', .5 + p[2] * .5), '#a8701f', 'metal', .06)
    slab(m, circ(.62, 16), .08, .20, lambda p: mix('#34106a', '#7a35d8', .5 + p[2] * .7), '#240a4c', bev=.05)
    ringpath(m, .62, .055, gold, x=.18)
    m.gem((.34, 0, -.02), .34, '#ecc4ff', '#8a3aff', axis=(1, 0, 0), h=.55, n=8)
    for k in range(4):
        a = PI / 4 + k * PI / 2; d = v(0, cs(a), sn(a)); m.shard(d * .56 + X * .24, d * .26 + X * .44, .07, gold, 'metal', n=4)
    # crown
    m.push((0, 0, .86)); n = 7
    slab(m, [(-.46, 0), (.46, 0), (.50, .16), (-.50, .16)], -.02, .22, '#ffd86a', '#c98a2c', 'metal', .03)
    for k, (y, h) in enumerate(((-.42, .42), (-.21, .34), (0, .62), (.21, .34), (.42, .42))):
        m.shard((.10, y, .12), (.10, y * 1.12, .12 + h), .11, gold, 'metal', n=4, shoulder=.25, flat=.7); m.ball((.10, y * 1.12, .14 + h), .055, '#ff5a7a' if k % 2 == 0 else '#8fe8ff', 'glow', 6, 4)
    m.pop(); return m

# ---------------------------------------------------------------- badges
RIM = {'b': bronze, 's': silver, 'g': gold}
def medal(name, rim, c1, c2, rib, seed=1, faces=None):
    m = emblem(name, seed); r = RIM[rim]
    for s in (1, -1):   # ribbon tails
        slab(m, [(s * .10, -.55), (s * .62, -.62), (s * .74, -1.36), (s * .50, -1.22), (s * .30, -1.42)], -.12, -.05, lambda p: mix(rib, '#ffffff', .12 + .2 * (p[2] + 1.2)), C(rib) * .6, bev=.03)
    o = []
    for i in range(48): a = 2 * PI * i / 48; q = 1.0 + .045 * cs(a * 12); o.append((cs(a) * q, sn(a) * q))
    base = {'b': ('#a8683a', '#f0b27a', '#7a4424'), 's': ('#9aa8c0', '#f4f8ff', '#6f7d98'), 'g': ('#d8982e', '#ffe796', '#a8701f')}[rim]
    slab(m, o, -.10, .10, lambda p: mix(base[0], base[1], .5 + p[2] * .5), base[2], 'metal', .06)
    slab(m, circ(.80, 28), .06, .12, faces or (lambda p: mix(c1, c2, .5 + p[2] * .6)), C(c1) * .6, bev=.02)
    ringpath(m, .82, .055, r, x=.12, n=32)
    return m
def moon(m, c, R, col='#fff0b0', x=.16, off=(.36, .12), r=.82, n=18, th=.10, kind='glow'):
    a0 = math.atan2(off[1], off[0]); P = []; Q = []; d = math.hypot(*off) * R; rr = r * R; h = (R * R - rr * rr + d * d) / (2 * d); w = math.acos(max(-1, min(1, h / R))); w2 = math.acos(max(-1, min(1, (h - d) / rr)))
    for t in L(0, 1, n):
        a = a0 + w + (2 * PI - 2 * w) * t; b = a0 + w2 + (2 * PI - 2 * w2) * t; P.append(v(x, c[0] + cs(a) * R, c[1] + sn(a) * R)); Q.append(v(x, c[0] + off[0] * R + cs(b) * rr, c[1] + off[1] * R + sn(b) * rr))
    for i in range(n - 1):
        a, b, e, f = P[i], P[i + 1], Q[i + 1], Q[i]; m1, m2 = (a + f) / 2 + X * th, (b + e) / 2 + X * th
        m.face([a, b, m2, m1], X, C(col), kind); m.face([m1, m2, e, f], X, C(col) * .84, kind)
def IconBadgeFirstNight():
    m = medal('IconBadgeFirstNight', 'b', '#101c4e', '#35509e', '#3f63d8', 1)
    moon(m, (.12, .26), .40)
    for y, z, r in ((-.48, .38, .07), (-.30, .60, .05), (.56, -.02, .05), (-.58, .08, .045)): slab(m, star(r, r * .4, 4, (y, z)), .13, .17, '#ffffff', '#cfe0ff', 'glow', .005)
    slab(m, [(.62, -.44), (.34, -.70), (0, -.77), (-.34, -.70), (-.62, -.44), (-.2, -.34), (.25, -.36)], .10, .18, '#2f7a4c', '#1c4e34', bev=.03)
    m.push((.22, -.12, -.40))   # tent
    a, b, c, d = v(.0, -.30, -.10), v(.0, .30, -.10), v(.10, 0, .30), v(.22, 0, -.12)
    m.face([a, d, c], X - v(0, 1, 0), '#ff9a4a'); m.face([d, b, c], X + v(0, 1, 0), '#e2672e'); m.face([d + X * .01 + v(0, -.07, 0), d + X * .02, c * .45 + d * .55 + X * .02], X, '#3a1a14'); m.pop()
    for i, h in enumerate((.17, .25, .15)): m.shard((.22, .34 + .07 * (i - 1), -.52), (.24, .34 + .05 * (i - 1), -.52 + h), .06, ('#ff7a2a', '#ffd34a', '#ff7a2a')[i], 'glow', n=5, shoulder=.35)
    return m
def IconBadgeSurvive3():
    m = medal('IconBadgeSurvive3', 's', '#4a0f1e', '#a8303e', '#c83a48', 2)
    for k, (y, z, R) in enumerate(((-.44, .36, .19), (0, .52, .22), (.44, .36, .19))): moon(m, (y, z), R, n=12, th=.06)
    S = [(y * .52, z * .52 - .22) for y, z in shield(.84, 1.05, .1)]
    slab(m, S, .10, .24, '#dfe7f2', '#8f9db4', 'metal', .05); slab(m, [((y) * .74, (z + .22) * .74 - .22) for y, z in S], .22, .30, lambda p: mix('#2a5cb8', '#5fa0f4', .7 + p[2]), '#1c3f82', bev=.03)
    m.skin([[v(.32, .12 * s + w, z), v(.335, .12 * s, z), v(.32, .12 * s - w, z)] for z, s, w in ((.10, .3, .01), (-.04, -.5, .035), (-.16, .4, .035), (-.32, -.5, .03), (-.50, .1, .004))], '#fff3b8', 'glow')
    return m
def IconBadgeEscapist():
    m = medal('IconBadgeEscapist', 's', '#0f5f86', '#6fd2ee', '#1f9ac4', 3, lambda p: mix('#ff9e5a', '#ffe0a0', .5 - p[2]) if p[2] > -.12 else mix('#0f4f7a', '#2f9cc4', 1 + p[2]))
    slab(m, circ(.2, 14, (-.36, .30)), .12, .15, '#fff6c8', '#ffd86a', 'glow', .02)
    slab(m, [(-.46, -.14), (.52, -.14), (.36, -.44), (-.30, -.44)], .12, .30, lambda p: mix('#8c5530', '#c98a50', .9 + p[2]), '#5c3520', bev=.04)
    slab(m, [(-.50, -.10), (.58, -.06), (.55, -.16), (-.48, -.18)], .12, .33, '#ffcf6a', '#c98a2c', 'metal', .02)
    m.tube([v(.20, .02, -.14), v(.20, .02, .64)], .032, '#5c3a26', n=5)
    m.face([v(.20, .06, .60), v(.32, .28, .20), v(.20, .54, -.02), v(.24, .06, -.02)], X, '#fff4e0'); m.face([v(.20, -.02, .50), v(.28, -.16, .18), v(.20, -.36, -.02), v(.22, -.02, -.02)], X, '#ff6a5a')
    m.face([v(.21, .02, .64), v(.21, -.22, .57), v(.21, .02, .52)], X, '#ff4a5a')
    for k, (z, x, c) in enumerate(((-.42, .20, '#3fb4dc'), (-.56, .26, '#7fdcf4'))):
        P = [v(x, y, z + .05 * sn(y * 14 + k * 2)) for y in L(-.68 + .1 * k, .68 - .1 * k, 22)]; m.tube(P, .06, lambda t, j, p, c=c: mix(c, '#ffffff', .4 * (j % 2)), n=5)
    return m
def IconBadgeAllWays():
    m = medal('IconBadgeAllWays', 'g', '#000000', '#ffffff', '#8a4ae0', 4, lambda p: mix('#8a1c2c', '#e0484e', .5 + p[2] * .6) if p[1] + p[2] * .35 < 0 else mix('#123f7a', '#3f94e0', .5 + p[2] * .6))
    m.tube([v(.15, .26, .78), v(.15, -.26, -.78)], .035, gold, 'metal', n=5)
    m.tube([v(.18, -.62, -.42), v(.18, -.50, .56)], .035, '#ffe6b0', n=5); m.ball((.18, -.49, .60), .055, '#ffd86a', 'metal', 6, 4)
    P = lambda t, u: v(.20 + .05 * sn(t * 7), -.50 + .02 + t * .50, .50 - u * .36 + .05 * sn(t * 6 + .5) - .04 * u)
    for i in range(6): a, b = i / 6, (i + 1) / 6; m.face([P(a, 0), P(b, 0), P(b, 1), P(a, 1)], X, mix('#fff2dc', '#ffd0a0', i % 2))
    m.push((.18, .36, -.10)); ringpath(m, .25, .045, lambda t, j, p: mix('#a8683a', '#f0b27a', (j % 2)), 'main', n=16)
    for k in range(8): a = k * PI / 4; d = v(0, cs(a), sn(a)); m.tube([d * .05, d * .40], [.03, .034], '#d9965a', n=5); m.ball(d * .41, .045, '#ffd86a', 'metal', 5, 3)
    m.ball((.03, 0, 0), .085, gold, 'metal', 7, 4); m.pop(); return m
def IconBadgeBuilder():
    m = medal('IconBadgeBuilder', 's', '#7a3f12', '#f0a040', '#e8862a', 5)
    st = lambda p: mix('#8c93a0', '#d6dce4', .55 + p[2] * .7)
    slab(m, [(.62, -.44), (.36, -.68), (0, -.76), (-.36, -.68), (-.62, -.44), (0, -.36)], .10, .17, '#4f8a4a', '#2c5a34', bev=.03)
    slab(m, [(-.28, -.50), (.28, -.50), (.24, .22), (-.24, .22)], .12, .34, st, '#6a7280', bev=.03)
    slab(m, [(-.34, .20), (.34, .20), (.34, .32), (-.34, .32)], .10, .40, st, '#6a7280', bev=.03)
    for y in (-.27, 0, .27): slab(m, [(y - .075, .32), (y + .075, .32), (y + .075, .47), (y - .075, .47)], .10, .40, st, '#6a7280', bev=.02)
    slab(m, [(-.10, -.50), (.10, -.50), (.10, -.26), (.06, -.18), (-.06, -.18), (-.10, -.26)], .34, .37, '#5c3520', '#3a2016', bev=.01)
    slab(m, [(-.05, -.02), (.05, -.02), (.05, .10), (-.05, .10)], .33, .36, '#ffd86a', '#ffb02e', 'glow', .01)
    m.push((.42, .26, -.16), rx=-38)
    m.tube([v(0, 0, -.40), v(0, 0, .30)], .042, lambda t, j, p: mix('#8a5a34', '#c98f58', (j % 2)), n=6); slab(m, [(-.24, .22), (.20, .22), (.28, .30), (.20, .42), (-.24, .42)], -.09, .09, '#e9eff8', '#8f9db4', 'metal', .03); m.pop(); return m
def IconBadgeExplorer():
    m = medal('IconBadgeExplorer', 'g', '#0f4a3a', '#36a878', '#22a06a', 6)
    for i in range(12): a = 2 * PI * i / 12 + PI / 2; m.gem((.15, cs(a) * .64, sn(a) * .64), .062, *(('#fff4c0', '#ffc23c') if i % 3 == 0 else ('#d0ffe6', '#4fd89a')), axis=(1, 0, 0), h=.5)
    for i in range(4): a = PI / 4 + i * PI / 2; d = v(0, cs(a), sn(a)); s = v(0, -sn(a), cs(a)); [m.face([X * .24, X * .14 + d * .08 + s * w * .08, X * .14 + d * .36], X, '#cfe8dc' if w > 0 else '#7fb8a0', 'metal') for w in (1, -1)]
    for i in range(4):
        a = i * PI / 2; d = v(0, cs(a), sn(a)); s = v(0, -sn(a), cs(a)); ln = .54
        for w in (1, -1): m.face([X * .32, X * .15 + d * .12 + s * w * .12, X * .15 + d * ln], X, ('#ff6a5a' if w > 0 else '#c83a3a') if i == 1 else ('#fff6e0' if w > 0 else '#d8b878'), 'metal')
    m.gem((.34, 0, 0), .085, '#ffe9a0', '#ffb02e', axis=(1, 0, 0), h=.5); return m
def heart(R, c=(0, 0)): return [(c[0] + R * 16 * sn(t) ** 3 / 17, c[1] + R * (13 * cs(t) - 5 * cs(2 * t) - 2 * cs(3 * t) - cs(4 * t)) / 17) for t in L(0, 2 * PI, 25)[:-1]]
def IconBadgeSocial():
    m = medal('IconBadgeSocial', 'g', '#5a1a6e', '#c45ad8', '#e05aa8', 7)
    for s, c in ((1, ('#ffcf5a', '#c98a2c')), (-1, ('#8fd4ff', '#3f7ae0'))):
        m.push((.20 + .03 * s, s * .20, -.06), rz=0); S = [(y * .42, z * .42) for y, z in shield(.84, 1.05, .1)]
        m.push(rx=s * -14); slab(m, S, -.06, .08, c[0], c[1], 'metal', .05); m.pop(); m.pop()
    slab(m, heart(.40, (0, .02)), .26, .44, lambda p: mix('#ff4a7a', '#ff9ab8', .6 + p[2] * 1.1), '#d8285a', 'glow', .10)
    for s in (1, -1): m.tube(curve([(.46, s * .30, -.44), (.46, s * .10, -.40), (.46, 0, -.50)], 5), .05, gold, 'metal', n=5)
    for y, z, r in ((-.54, .40, .08), (.54, .42, .08), (0, .62, .06)): slab(m, star(r, r * .4, 4, (y, z)), .13, .17, '#ffffff', '#ffe0f4', 'glow', .005)
    return m
def IconBadgeVeteran():
    m = medal('IconBadgeVeteran', 'g', '#1a1230', '#5a3f9a', '#d8a02e', 8)
    for s in (1, -1):
        P = curve([(.15, s * .10, -.62), (.15, s * .46, -.46), (.15, s * .62, -.06), (.15, s * .52, .42)], 14); m.tube(P, .025, gold, 'metal', n=4)
        for i in range(1, 14, 2):
            T = unit(P[min(13, i + 1)] - P[i - 1]); N = v(0, -T[2], T[1]) * s
            for w in (1, -1): m.feather(P[i] + X * .02, P[i] + (T * .7 + N * w * .7) * .22 + X * .07, .055, .025, lambda t: mix('#d8982e', '#fff0a8', t), 'metal', side=1, n=4)
    slab(m, star(.40, .18, 5, (0, .06)), .14, .22, '#ffd86a', '#c98a2c', 'metal', .03)
    for i in range(5):
        a = PI / 2 + i * 2 * PI / 5; c = v(0, 0, .06); d = v(0, cs(a), sn(a)); 
        for w in (1, -1): b = v(0, cs(a + w * PI / 5), sn(a + w * PI / 5)); m.face([c + X * .40, c + b * .165 + X * .22, c + d * .37 + X * .22], X, '#fff6c8' if w > 0 else '#ffc83c', 'glow')
    slab(m, [(-.24, -.42), (.24, -.42), (.30, -.52), (.24, -.62), (-.24, -.62), (-.30, -.52)], .14, .24, '#c83a48', '#7a1c28', bev=.02)
    for y in (-.13, 0, .13): m.gem((.26, y, -.52), .045, '#fff6d0', '#ffc83c', axis=(1, 0, 0), h=.4)
    return m

# ---------------------------------------------------------------- class icons (a prop on its own, also held by the preview)
def IconClassForager():
    m = emblem('IconClassForager', 11)
    m.push(rz=90); m.push(rx=90)     # basket: axis up
    weave = lambda t, j, p: mix('#a8743e', '#e0b06c', ((j + int(t * 7)) % 2))
    ys = L(-.72, .12, 8); m.lathe([(y, .52 + .26 * ((y + .72) / .84) ** .8) for y in ys], weave, 'main', n=14)
    m.pop(); m.pop()
    m.ring((0, 0, .13), .79, .075, lambda t, j, p: mix('#8a5a30', '#d9a45e', (j % 2)), 'main', axis=(0, 0, 1), n=16)
    m.tube(curve([(0, -.78, .12), (0, -.70, .78), (0, 0, 1.12), (0, .70, .78), (0, .78, .12)], 15), .075, lambda t, j, p: mix('#8a5a30', '#c98f50', (j + int(t * 14)) % 2), n=6)
    for p, r in (((.34, -.34, .30), .25), ((.10, -.02, .40), .24)): m.ball(p, r, lambda t, j, q: mix('#c8202e', '#ff6a5a', .4 + .5 * sn(j)), n=9, m=6); m.tube([v(*p) + v(0, 0, r * .8), v(*p) + v(.02, .05, r * 1.35)], .025, '#5c3a22', n=4); leaf(m, (p[1] + .03, p[2] + r * 1.1), (p[1] + .24, p[2] + r * 1.3), .06, '#4f9a3a', '#b4ec6e', x=p[0])
    m.tube([v(.36, .30, .12), v(.36, .32, .42)], [.10, .085], '#f6ead2', n=7); m.skin([[v(.36 + cs(a) * q, .32 + sn(a) * q, z) for a in L(0, 2 * PI, 10)[:-1]] for z, q in ((.36, .15), (.40, .27), (.54, .23), (.64, .04))], lambda t, j, p: mix('#e0702e', '#ffb060', t))
    for a in (.3, 2.2, 4.4): m.ball((.36 + cs(a) * .19, .32 + sn(a) * .19, .52), .04, '#fff4e0', n=5, m=3)
    for y, z, x in ((.62, .34, -.1), (-.62, .32, .05), (.12, .62, -.2), (-.3, .62, -.15)): leaf(m, (y * .6, .18), (y, z + .28), .14, '#2f8a4c', '#a6e06a', x=x, th=.04, side=1 if y > 0 else -1)
    for i in range(5): m.ball((.52 + .04 * (i % 2), -.02 + .1 * i - .06, .20 + .06 * ((i * 3) % 2)), .07, '#7a4ae0' if i % 2 else '#9a6cff', n=6, m=4)
    return m
def IconClassBuilder():
    m = emblem('IconClassBuilder', 12)
    m.push((-.12, 0, -.1), rx=40)   # blueprint roll
    m.tube([v(0, 0, -.9), v(0, 0, .9)], .17, lambda t, j, p: mix('#2f6fd8', '#6fb0ff', (j % 2) * .5 + .2), n=10); [m.ring((0, 0, z), .175, .03, '#ffffff', 'main', axis=(0, 0, 1), n=10) for z in (-.5, .5)]; m.pop()
    m.push((.18, 0, 0), rx=-40)
    m.tube([v(0, 0, -1.05), v(0, 0, .5)], .085, lambda t, j, p: mix('#8a5a34', '#d09a60', (j % 3) / 2), n=8)
    for i in range(5): m.ring((0, 0, -.90 + i * .11), .095, .03, '#c8503a', 'main', axis=(0, 0, 1), n=8)
    H = [(-.58, .40), (.50, .40), (.62, .52), (.62, .84), (.50, .96), (-.58, .96), (-.66, .86), (-.66, .50)]
    slab(m, H, .02, .30, lambda p: mix('#8f9db4', '#eef4ff', .1 + p[2]), '#67748c', 'metal', .07); m.push(ry=180, sc=(1, 1, 1)); m.pop()
    slab(m, [(-y, z) for y, z in H], -.24, .02, '#8f9db4', '#67748c', 'metal', .02)
    slab(m, [(-.14, .36), (.14, .36), (.14, 1.0), (-.14, 1.0)], -.27, .34, '#ffcf4a', '#c98a2c', 'metal', .03)
    slab(m, star(.11, .05, 5, (0, .68)), .34, .38, '#fff6c8', '#ffb02e', 'glow', .01); m.pop()
    for i, (y, z) in enumerate(((-.62, -.84), (-.24, -.88), (-.42, -.62))): m.push((.22 + .06 * i, 0, 0)); slab(m, [(y - .18, z - .10), (y + .18, z - .10), (y + .18, z + .11), (y - .18, z + .11)], -.12, .12, mix('#c8603c', '#f09a6a', i / 2), '#8a3a24', bev=.03); m.pop()
    return m
def IconClassHunter():
    m = emblem('IconClassHunter', 13)
    m.push((0, 0, 0), rx=24)   # quiver
    m.push(rz=90); m.push(rx=90); m.lathe([(-.98, .20), (-.9, .30), (-.2, .36), (.38, .40), (.46, .43), (.52, .40)], lambda t, j, p: mix('#6a3a24', '#a8683c', (j % 2)), 'main', n=10); m.pop(); m.pop()
    for z, r in ((-.72, .33), (.40, .42)): m.ring((0, 0, z), r, .05, gold, axis=(0, 0, 1), n=12)
    slab(m, [(-.16, -.44), (.16, -.44), (.20, 0), (0, .16), (-.20, 0)], .30, .42, '#4f9a5a', '#2c5e38', bev=.04); m.gem((.44, 0, -.16), .08, '#ffd98a', '#ff8a2a', axis=(1, 0, 0))
    for i, (y, x, h, c) in enumerate(((-.20, .05, 1.22, '#ff5a4a'), (.02, .16, 1.36, '#ffd24a'), (.22, .02, 1.20, '#5ac8ff'), (.06, -.16, 1.30, '#ff5a4a'))):
        m.tube([v(x, y, .3), v(x, y * 1.2, h)], .028, '#d9b07a', n=5)
        for k in range(3):
            a = k * 2 * PI / 3 + i; d = v(cs(a), sn(a), 0); b = v(x, y * 1.18, h); q = [b, b + d * .14 - v(0, 0, .06), b + d * .14 - v(0, 0, .30), b - v(0, 0, .36)]; n = np.cross(d, v(0, 0, 1)); m.face(q, n, c); m.face(q, -n, C(c) * .8)
    m.pop()
    m.push((.42, .40, -.52), rx=-52)   # roasted meat
    m.tube([v(0, 0, -.62), v(0, 0, -.1)], [.075, .06], '#fff4dc', n=6); [m.ball((0, s * .07, -.66), .09, '#fff4dc', n=6, m=4) for s in (1, -1)]
    m.tube([v(0, 0, z) for z in (-.24, -.10, .10, .30, .44, .52)], [.12, .24, .31, .29, .19, .03], lambda t, j, p: mix('#8c3a1e', '#e08a4a', .5 + .5 * sn(j * 1.4)), n=9, jitter=.05)
    for z in (-.02, .16, .32): m.tube([v(.29, -.14, z), v(.315, .02, z + .03), v(.26, .17, z + .05)], .022, '#5c2412', n=4)
    m.pop(); return m
def IconClassMedic():
    m = emblem('IconClassMedic', 14)
    m.push(rz=90); m.push(rx=90)
    m.lathe([(-.94, .30), (-.86, .56), (-.60, .76), (-.24, .82), (.08, .70), (.30, .42), (.40, .27)], lambda t, j, p: ramp([(0, '#0f9a6a'), (.55, '#3fe8a0'), (.6, '#c8fff0'), (1, '#e8fffa')], t + .03 * (j % 2)), 'main', n=14)
    m.lathe([(.38, .27), (.66, .25), (.70, .34), (.80, .34), (.82, .26)], lambda t, j, p: mix('#c8f0ee', '#ffffff', (j % 2)), 'main', n=12)
    m.lathe([(.80, .24), (1.06, .29), (1.10, .24)], lambda t, j, p: mix('#a8703c', '#dca468', (j % 2)), 'main', n=9); m.pop(); m.pop()
    m.ring((0, 0, .36), .29, .055, gold, axis=(0, 0, 1), n=12)
    slab(m, circ(.40, 20, (0, -.24)), .72, .90, '#fff8ea', '#d8c8a8', bev=.04)
    q = .26; w = .095; P = [(w, w), (q, w), (q, -w), (w, -w), (w, -q), (-w, -q), (-w, -w), (-q, -w), (-q, w), (-w, w), (-w, q), (w, q)]
    slab(m, [(y, z - .24) for y, z in P], .88, .98, '#2fe08a', '#17a860', 'glow', .02)
    m.ring((.80, 0, -.24), .40, .045, gold, axis=(1, 0, 0), n=20)
    for i in range(9): a = i * 2.4; m.ball((.55 * cs(a) * .9, .62 * sn(a), -.1 + .05 * i - .2), .05, '#eafff6', n=5, m=3)
    leaf(m, (.26, .36), (.72, .62), .13, '#2f9a5a', '#a8f07a', x=.15); leaf(m, (.26, .34), (.78, .30), .11, '#2f9a5a', '#a8f07a', x=.2)
    return m
def IconClassScout():
    m = emblem('IconClassScout', 15)
    # map behind
    P = lambda i, z: v(-.16 + (.07 if i % 2 else -.03), -.86 + i * .43, z + (.04 if i % 2 else -.04))
    for i in range(4): m.face([P(i, -.80), P(i + 1, -.80), P(i + 1, .46), P(i, .46)], X, mix('#ecd6a2', '#fff0c8', i % 2)); m.face([q - X * .05 for q in (P(i, -.80), P(i + 1, -.80), P(i + 1, .46), P(i, .46))], -X, '#b89a66')
    for i, (y, z) in enumerate(((-.66, -.56), (-.48, -.38), (-.24, -.44), (-.04, -.26))): m.ball((-.06, y, z), .045, '#c83a3a', n=6, m=3)
    for s in (1, -1): m.push((-.05, .12, -.10), rx=45 * s); slab(m, [(-.035, -.13), (.035, -.13), (.035, .13), (-.035, .13)], -.02, .03, '#e0342e', '#8a1c1c', bev=.01); m.pop()
    m.push((.24, .02, .02), rx=-50)   # spyglass along local z, big lens up right
    m.push(rz=90); m.push(rx=90)
    m.lathe([(-1.10, .17), (-1.02, .21), (-.92, .17), (-.50, .17)], gold, n=12); m.lathe([(-.56, .21), (-.50, .24), (-.42, .22), (.06, .22)], lambda t, j, p: mix('#5c3020', '#96583a', (j % 2)), 'main', n=12); m.lathe([(.0, .26), (.06, .30), (.14, .27), (.72, .30), (.78, .38), (.94, .38), (.98, .32)], gold, n=12)
    m.lathe([(.93, .30), (1.02, .20), (1.05, .02)], lambda t, j, p: mix('#4fc8ff', '#e8fbff', t), 'glow', n=12); m.pop(); m.pop()
    m.ring((0, 0, .40), .29, .035, '#8a2f3a', 'main', axis=(0, 0, 1), n=12); m.pop()
    m.push((.40, -.44, -.62)); slab(m, circ(.30, 18), -.08, .06, '#fff6e0', '#c98a2c', bev=.03); ringpath(m, .30, .05, gold, x=.04, n=18)   # compass
    m.face([v(.12, 0, 0), v(.08, -.05, .02), v(.08, .12, .22)], X, '#ff4a4a', 'glow'); m.face([v(.12, 0, 0), v(.08, .06, -.02), v(.08, .12, .22)], X, '#ff8a7a', 'glow'); m.face([v(.12, 0, 0), v(.08, .05, -.02), v(.08, -.12, -.22)], X, '#5a7ab0'); m.face([v(.12, 0, 0), v(.08, -.06, .02), v(.08, -.12, -.22)], X, '#8fb0e0'); m.pop(); return m

# ---------------------------------------------------------------- class hats: head 1.2 wide round the origin, top at y = .6
def brim(m, y, r0, r1, dip, col, n=18, th=.05):
    R = []
    for r, dy in ((r0, 0), ((r0 + r1) / 2, dip * .3), (r1, dip), (r1, dip - th), ((r0 + r1) / 2, dip * .3 - th), (r0, -th)): R.append([v(cs(2 * PI * j / n) * r, y + dy + .05 * abs(cs(2 * PI * j / n)) * (r - r0), sn(2 * PI * j / n) * r) for j in range(n)])
    m.skin(R, col, caps=(False, False))
def HatForager():
    m = hat('HatForager', 21); straw = lambda t, j, p: mix('#d8a84e', '#ffe29a', ((j + int(t * 5)) % 2) * .7 + .15)
    brim(m, .36, .60, 1.12, -.10, straw); m.lathe([(.32, .68), (.50, .67), (.74, .60), (.90, .42), (.94, .02)], straw, 'main', n=16); m.lathe([(.36, .70), (.38, .715), (.52, .70), (.54, .68)], '#4f9a4a', 'main', n=16)
    for a, c in ((-1.0, '#ff7a9a'), (-1.35, '#fff4e0'), (-.68, '#ffd24a')):
        p = v(cs(a) * .74, .47, sn(a) * .74); d = unit(v(cs(a), .25, sn(a))); U = unit(np.cross(d, v(0, 1, 0))); W = np.cross(d, U)
        for k in range(6): b = 2 * PI * k / 6; e = U * cs(b) + W * sn(b); s = -U * sn(b) + W * cs(b); q = [p + d * .02, p + e * .10 + s * .06 + d * .05, p + e * .19 + d * .07, p + e * .10 - s * .06 + d * .05]; m.face(q, d, c); m.face(q, -d, C(c) * .8)
        m.ball(p + d * .06, .05, '#ff9a2a', n=6, m=3)
    m.feather(v(.55, .45, .35), v(1.05, .95, .55), .13, .03, lambda t: mix('#2f8a4c', '#a6e06a', t)); return m
def HatBuilder():
    m = hat('HatBuilder', 22); y = lambda t, j, p: mix('#f0a81e', '#ffdc5a', t + .12 * (j % 2))
    m.lathe([(.22, .72), (.42, .72), (.64, .65), (.82, .46), (.90, .20), (.92, .01)], y, 'main', n=16); brim(m, .26, .68, .86, -.03, lambda t, j, p: '#f0a81e', th=.06)
    m.skin([[v(cs(a) * r, .24 + dy, sn(a) * r - ex) for a in L(PI * 1.12, PI * 1.88, 9)] + [v(cs(a) * .6, .24 + dy, sn(a) * .6) for a in L(PI * 1.88, PI * 1.12, 9)] for dy, r, ex in ((-.06, .80, .28), (.0, .82, .30))], '#ffc83a')
    for x in (-.24, 0, .24): m.tube([v(x, .5 * 0 + y_, z_) for y_, z_ in [(lambda q: (.28 + (.70 - abs(x) * .28) * sn(q), -(.76 - abs(x) * .22) * cs(q)))(q) for q in L(.05, PI - .05, 11)]], .06, '#fff0a8', n=5)
    m.push((0, .50, -.80)); m.push(rx=0); m.ring((0, 0, 0), .17, .05, iron, axis=(0, 0, 1), n=12); m.ball((0, 0, -.02), .15, '#fff8d0', 'glow', 9, 5, (1, 1, .6)); m.pop(); m.pop()
    m.push((.72, .34, .1), rz=-12, rx=20); m.tube([v(0, -.24, 0), v(0, .34, 0)], .045, lambda t, j, p: '#ff6a3a' if t > .15 else '#5a3a24', n=6); m.pop(); return m
def HatHunter():
    m = hat('HatHunter', 23); g = lambda t, j, p: mix('#2f6a3c', '#5aa85c', .3 + t * .5 + .15 * (j % 2))
    # pointed cap with a turned up brim
    R = [[v(cs(a) * .70 * q, y + (.10 * max(0, sn(a)) if y < .5 else 0), sn(a) * .74 * q + sh) for a in L(0, 2 * PI, 17)[:-1]] for y, q, sh in ((.26, 1.0, 0), (.46, .98, 0), (.70, .78, .06), (.88, .48, .16), (.96, .16, .30), (.95, .01, .38))]
    m.skin(R, g); m.skin([[v(cs(a) * r, y - .10 * max(0, -sn(a)) + .12 * max(0, sn(a)), sn(a) * r * 1.08 - ex * max(0, -sn(a))) for a in L(0, 2 * PI, 17)[:-1]] for y, r, ex in ((.24, .70, 0), (.30, .86, .34), (.46, .84, .30), (.40, .72, 0))], lambda t, j, p: mix('#234f2e', '#3f8a4a', (j % 2)), caps=(False, False))
    m.feather(v(.62, .46, -.10), v(.92, 1.30, .62), .15, .04, lambda t: ramp([(0, '#ffd24a'), (.5, '#ff7a3a'), (1, '#c8262e')], t), bend=.2); m.gem((.72, .48, -.12), .10, '#ffe9a0', '#ffae2e', 'metal', (1, 0, 0)); return m
def HatMedic():
    m = hat('HatMedic', 24); w = lambda t, j, p: mix('#e2ecf4', '#ffffff', .4 + .5 * (j % 2))
    R = [[v(cs(a) * r, y, sn(a) * r * .98 + sh) for a in L(0, 2 * PI, 17)[:-1]] for y, r, sh in ((.22, .70, 0), (.42, .72, 0), (.66, .80, .06), (.86, .74, .10), (.96, .40, .10), (.98, .01, .10))]
    m.skin(R, w); m.lathe([(.20, .71), (.22, .74), (.36, .74), (.38, .71)], '#24b478', 'main', n=16)
    m.push((0, .56, -.76), rx=-10); q, z = .20, .075; P = [(z, z), (q, z), (q, -z), (z, -z), (z, -q), (-z, -q), (-z, -z), (-q, -z), (-q, z), (-z, z), (-z, q), (z, q)]; m.push(ry=90); slab(m, [(b, -a) for a, b in P], -.02, .08, '#3cf09a', '#17a860', 'glow', .02); m.pop(); m.pop()
    for s in (1, -1): m.tube(curve([(s * .70, .30, .0), (s * .74, -.05, .02), (s * .62, -.40, .02)], 6), .035, '#3f5a72', n=5)   # stethoscope
    m.tube(curve([(.62, -.40, .02), (.40, -.66, -.30), (0, -.78, -.50), (-.40, -.66, -.30), (-.62, -.40, .02)], 11), .045, '#3f5a72', n=5); m.push((0, -.90, -.56)); m.ring((0, 0, 0), .12, .04, silver, axis=(0, 0, 1), n=10); m.ball((0, 0, 0), .10, '#cfe8ff', 'metal', 8, 4, (1, 1, .5)); m.pop(); return m
def HatScout():
    m = hat('HatScout', 25); lt = lambda t, j, p: mix('#7a4426', '#b87642', .3 + .3 * t + .25 * (j % 2))
    m.lathe([(.06, .67), (.30, .70), (.52, .68), (.72, .56), (.86, .34), (.90, .01)], lt, 'main', n=16)
    for s in (1, -1): m.skin([[v(s * (.66 + o), y, z) for z, y in ((-.24 * q, .20 - h), (.24 * q, .20 - h))] + [v(s * (.76 + o), .20 - h, .24 * q), v(s * (.76 + o), .20 - h, -.24 * q)] for h, q, o in ((0, 1, 0), (.28, .95, .0), (.50, .5, -.02), (.62, .1, -.05))], lambda t, j, p: mix('#6a3a20', '#a8683a', t)); m.ball((s * .78, .02, 0), .06, '#ffd86a', 'metal', 6, 4)
    m.ring((0, .46, 0), .71, .06, '#3a2a24', 'main', axis=(0, 1, 0), n=18)
    for s in (1, -1):
        m.push((s * .27, .52, -.68), ry=s * 14, rx=-12); m.ring((0, 0, 0), .22, .06, gold, axis=(0, 0, 1), n=14); m.skin([[v(cs(a) * r, sn(a) * r, z) for a in L(0, 2 * PI, 15)[:-1]] for z, r in ((.02, .21), (-.05, .17), (-.08, .01))], lambda t, j, p: mix('#2f9ae0', '#c8f2ff', .5 + .5 * sn(j * .9 + 1)), 'glow'); m.pop()
    m.tube([v(-.08, .52, -.76), v(.08, .52, -.76)], .045, gold, 'metal', n=5); m.lathe([(.86, .10), (.92, .06), (.94, .01)], gold, n=8); return m
ALL = [IconTierCastaway, IconTierScavenger, IconTierForager, IconTierRaider, IconTierWarden, IconTierApex, IconBadgeFirstNight, IconBadgeSurvive3, IconBadgeEscapist, IconBadgeAllWays, IconBadgeBuilder, IconBadgeExplorer, IconBadgeSocial, IconBadgeVeteran, IconClassForager, IconClassBuilder, IconClassHunter, IconClassMedic, IconClassScout, HatForager, HatBuilder, HatHunter, HatMedic, HatScout]

# ---------------------------------------------------------------- streak flame on a gold plinth
def IconStreak():
    m = emblem('IconStreak', 31)
    m.push(rz=90); m.push(rx=90)
    def flame(base, h, r, c1, c2, kind, lean=0, n=9, tw=.5, squash=.72):
        prof = ((0, .62), (.16, .96), (.34, 1.0), (.54, .74), (.74, .42), (.90, .17), (1, .005)); rings = []
        for t, q in prof:
            sway = lean * t ** 1.6 + .10 * sn(t * 6) * h * .5
            rings.append([v(base[0] + cs(2 * PI * j / n + tw * t) * r * q * (1 + .10 * (j % 2)) + sway, base[1] + t * h, base[2] + sn(2 * PI * j / n + tw * t) * r * q * squash) for j in range(n)])
        m.skin(rings, lambda t, j, p: ramp([(0, c1), (1, c2)], t + .10 * (j % 2)), kind)
    flame((0, -.60, 0), 1.95, .66, '#ff3a1e', '#ff9a2a', 'main', .16)
    flame((-.44, -.55, .05), 1.10, .34, '#e8301e', '#ff8a2a', 'main', -.20, 7); flame((.46, -.55, .05), 1.28, .36, '#e8301e', '#ff8a2a', 'main', .22, 7)
    m.pop(); m.pop()
    # bright heart in front
    for (h, w, x, c) in ((1.16, .40, .66, ('#ff9a1e', '#ffd84a')), (.74, .24, .80, ('#ffd23a', '#fff6b8'))):
        o = [(w * q * s, -.52 + h * t) for s, seq in ((1, (0, 1, 2, 3, 4)), (-1, (3, 2, 1, 0))) for t, q in [((0, .55), (.22, 1), (.48, .82), (.76, .38), (1.0, .0))[k] for k in seq]]
        slab(m, o, .10, x, lambda p, c=c, h=h: mix(c[0], c[1], (p[2] + .52) / h), c[0], 'glow', .10)
    m.push(rz=90); m.push(rx=90); m.lathe([(-.98, .58), (-.90, .72), (-.78, .72), (-.70, .56), (-.58, .52), (-.50, .66), (-.42, .60)], gold, n=14, sx=1.0); m.pop(); m.pop()
    m.gem((.70, 0, -.84), .10, '#ffb0c0', '#d81e50', axis=(1, 0, 0), h=.6)
    for y, z in ((-.62, .74), (.72, .92), (.30, 1.36), (-.30, 1.12)): m.shard((.1, y, z - .09), (.1, y, z + .10), .05, '#ffd84a', 'glow', n=4)
    return m
ALL.append(IconStreak)
