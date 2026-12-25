"""Dragon loot: weapons (kit frame: +Y forward, +Z up), items and armor (Roblox frame: x right, y up, front -z)."""
from models2 import *
import kit
from models import limbs
def rbx(name, seed=1): m = Model(name, seed); m.push(rx=90); return m
def fslab(m, o, z, th, face, side, kind='main', bev=.03, back=False, pos=(0, 0, 0)):
    """bevelled plate that looks to the front (-z); outline = (right, up) points around its own middle"""
    m.push(pos, ry=-90 if back else 90); slab(m, [(q, (-p if back else p)) for p, q in o], z, z + th, face, side, kind, bev); m.pop()
PALS = {
 'Ember': dict(d='#3a1a1e', b='#8e2420', l='#e2542a', g1='#ff6a1e', g2='#ffe06a', t=gold, cloth='#2a1418'),
 'Tide': dict(d='#0d3a56', b='#1a7c98', l='#6fe0d8', g1='#36c8f0', g2='#e0ffff', t=gold, cloth='#123048'),
 'Granite': dict(d='#4a4650', b='#7d7884', l='#b9b4ba', g1='#ff9a2a', g2='#ffe89a', t=bronze, cloth='#3a2c26'),
 'Gale': dict(d='#3a3a78', b='#7a80c8', l='#e8ecff', g1='#50f0e0', g2='#e8fffa', t=silver, cloth='#26264e')}
# ================================================================= weapons
def EmberBlade():
    m = Model('EmberBlade', 71)
    m.wrap(-.62, .52, .115, '#5a1c1a', '#2e1013', 9); m.tube([v(0, y, 0) for y in L(-.7, .6, 5)], .085, '#2a1214', n=7)
    # pommel: claw around an ember
    m.gem((0, -.86, 0), .15, '#fff0a0', '#ff5a1a', axis=(0, 1, 0), h=.9)
    for k in range(4): a = k * PI / 2 + PI / 4; d = v(cs(a), 0, sn(a)); m.tube(curve3([d * .07 + v(0, -.64, 0), d * .20 + v(0, -.80, 0), d * .13 + v(0, -1.04, 0)]), [.05, .05, .042, .03, .004], gold, 'metal', n=5)
    # guard: two dragon wings
    m.ball((0, .60, 0), .20, '#8e2420', n=9, m=6, sc=(.8, 1, 1)); 
    for s in (1, -1):
        root = v(0, .60, s * .14)
        for k, (a, ln) in enumerate(((8, .62), (38, .70), (66, .64), (92, .48))):
            r = math.radians(a); d = v(0, sn(r) * .9 - .10, s * cs(r)); m.tube([root, root + d * ln * .55, root + d * ln], [.05, .035, .006], gold, 'metal', n=5)
            if k: 
                r0 = math.radians((8, 38, 66, 92)[k - 1]); d0 = v(0, sn(r0) * .9 - .10, s * cs(r0)); l0 = (.62, .70, .64, .48)[k - 1]; mid = root + (d + d0) * .5 * (ln + l0) * .36
                for sg in (1, -1): m.face([root + X * .02 * sg, root + d0 * l0 * .93 + X * .01 * sg, mid + X * .03 * sg, root + d * ln * .93 + X * .01 * sg], X * sg, mix('#8e2420', '#ff7a3a', .25 + .2 * k))
        for sg in (1, -1): m.gem((sg * .15, .62, 0), .10, '#fff0a0', '#ff5a1a', axis=(sg, 0, 0), h=.6)
    # blade: obsidian sabre with flame teeth on the back and a molten channel
    P = curve([(.74, 0), (1.5, .02), (2.3, .12), (3.1, .34), (3.95, .78)], 26)
    W = lambda t: float(np.interp(t, [0, .10, .55, .82, 1], [.20, .25, .30, .25, .004]))
    m.blade(P, W, lambda t: W(t) * .62, lambda t: .095 * (1 - .6 * t), lambda t, p: mix('#2a1a24', '#6a2a2c', t), lambda t, p: ramp([(0, '#ff7a2a'), (.6, '#ffb84a'), (1, '#fff2b0')], t), jitter=.04)
    fr = m.frames(P)
    for i in range(2, 23, 3):
        p, T, N, B = fr[i]; t = i / 25; b = p - N * W(t) * .50; m.shard(b, b - N * (.30 - .10 * t) + T * .30, .085, lambda q, j, z: ramp([(0, '#8e2420'), (1, '#ffb43a')], q), n=5, flat=.5)
    for sg in (1, -1):
        Q = [fr[i][0] + X * sg * (.088 - .045 * i / 25) + fr[i][2] * .03 * sn(i * 1.7) for i in range(1, 23)]; m.tube(Q, lambda t: .040 * (1 - .7 * t), lambda t, j, p: ramp([(0, '#ff5a1a'), (1, '#ffe27a')], .5 + .5 * sn(t * 14)), 'glow', n=4)
    return m
def curve3(pts, n=5): 
    a, b, c = [np.asarray(p, float) for p in pts]; return [a * (1 - t) ** 2 + (b * 2 - (a + c) / 2) * 2 * t * (1 - t) + c * t * t for t in L(0, 1, n)]
def WaveTrident():
    m = Model('WaveTrident', 72)
    m.tube([v(0, y, 0) for y in L(-2.1, 3.0, 12)], .085, lambda t, j, p: mix('#16306a', '#2f6ac0', (j % 2) * .8), n=8)
    for ph in (0, 2.1, 4.2): m.tube([v(cs(ph + y * 2.6) * .105, y, sn(ph + y * 2.6) * .105) for y in L(.7, 2.8, 30)], lambda t: .034 + .012 * sn(t * 9), lambda t, j, p: mix('#58d8ff', '#e8ffff', t), 'glow' if ph == 0 else 'main', n=5)
    m.wrap(-.6, .55, .118, '#d8c890', '#8a7a50', 10)
    for y in (-.68, .64, 2.86): m.lathe([(y - .08, .10), (y - .03, .17), (y + .03, .17), (y + .08, .10)], gold, n=10)
    # butt: fish tail
    for s in (1, -1):
        for k in range(5): a = math.radians(14 + k * 13); d = v(0, -cs(a), s * sn(a)); m.feather(v(0, -2.05, 0), v(0, -2.05, 0) + d * (.95 - .06 * k), .10, .05, lambda t: mix('#1a7c98', '#9af4e8', t), side=s, bend=.12)
    # head: water dragon claw holds the pearl
    m.ball((0, 3.36, 0), .23, lambda t, j, p: mix('#7adcf8', '#ffffff', .5 + .5 * sn(j * .8 + t * 5)), 'glow', 12, 8)
    for k in range(4): a = k * PI / 2; d = v(cs(a), 0, sn(a)); m.tube(curve3([d * .08 + v(0, 2.92, 0), d * .34 + v(0, 3.22, 0), d * .17 + v(0, 3.60, 0)], 7), [.075, .085, .085, .075, .06, .04, .004], lambda t, j, p: mix('#12507a', '#3ab0d0', t + .2 * (j % 2)), n=6)
    # middle prong: spiralling narwhal horn
    for ph in range(3): m.tube([v(cs(ph * 2.094 + y * 5.2) * .085 * (1 - q), y, sn(ph * 2.094 + y * 5.2) * .085 * (1 - q)) for q, y in zip(L(0, 1, 26), L(3.55, 5.1, 26))], lambda t: .075 * (1 - t) + .004, lambda t, j, p: mix('#bfeef8', '#ffffff', t + .3 * (j % 2)), 'metal', n=5)
    # side prongs: breaking waves
    for s in (1, -1):
        P = curve([(3.02, s * .16), (3.12, s * .58), (3.50, s * .86), (3.98, s * .80), (4.36, s * .56), (4.60, s * .62), (4.72, s * .80)], 24)
        W = lambda t: float(np.interp(t, [0, .3, .62, .85, 1], [.09, .17, .20, .12, .004]))
        m.blade(P, W, W, lambda t: .085 * (1 - .6 * t), lambda t, p: ramp([(0, '#14508a'), (.6, '#2fa8d8'), (1, '#a8f4ff')], t), lambda t, p: mix('#9af0ff', '#ffffff', t), double=True)
        fr = m.frames(P)
        for i in range(5, 21, 3): p = fr[i][0]; out = unit(v(0, .5, s)); m.shard(p + out * .10, p + out * .36, .06, '#d8fbff', 'glow', n=4)
    return m
def QuakeHammer():
    m = Model('QuakeHammer', 73)
    m.tube([v(0, y, 0) for y in L(-1.0, 2.6, 9)], .11, lambda t, j, p: mix('#4a3024', '#8a5a3a', (j % 2) * .8), n=8, jitter=.06); m.wrap(-.8, .55, .145, '#8a5a34', '#4e3020', 9)
    for y in (-.92, .66, 1.75): m.lathe([(y - .09, .13), (y - .03, .20), (y + .03, .20), (y + .09, .13)], bronze, n=8)
    m.shard((0, -1.0, 0), (0, -1.5, 0), .16, lambda t, j, p: mix('#ff9a2a', '#ffe89a', t), 'glow', n=6)
    # head: a boulder block along z, bound by bronze, dragon jaw on the striking end
    def block(z0, z1, r0, r1, c, y=2.85, k=8):
        R = []
        for z, r in ((z0, r0 * .86), (z0 + (z1 - z0) * .12, r0), (z1 - (z1 - z0) * .12, r1), (z1, r1 * .86)): R.append([v(cs(2 * PI * (j + .5) / k) * r * .80, y + sn(2 * PI * (j + .5) / k) * r * 1.02, z) for j in range(k)])
        m.skin(R, lambda t, j, p: mix(c[0], c[1], .35 + .5 * sn(j * 2.1 + t * 3) ** 2), jitter=.07)
    block(-1.02, 1.02, .50, .50, ('#5a5560', '#a8a2ac'))
    for s in (1, -1): block(s * 1.24 if s < 0 else .92, -.92 if s < 0 else 1.24, .62, .62, ('#6a6570', '#c4bec6'))
    for z in (-.58, .58): m.skin([[v(cs(2 * PI * (j + .5) / 8) * r * .80, 2.85 + sn(2 * PI * (j + .5) / 8) * r * 1.02, z + dz) for j in range(8)] for dz, r in ((-.10, .52), (-.07, .57), (.07, .57), (.10, .52))], bronze, 'metal')
    for s in (1, -1):   # crystals burst out of both ends
        for k in range(6): a = 2 * PI * k / 6 + .4; r = .30 if k % 2 else .16; m.shard((cs(a) * r * .8, 2.85 + sn(a) * r, s * 1.16), (cs(a) * r * 1.3, 2.85 + sn(a) * r * 1.6, s * (1.52 if k % 2 else 1.70)), .12, lambda t, j, p: mix('#ff8a1e', '#fff0a0', t + .2 * (j % 2)), 'glow', n=5)
    for sg in (1, -1):  # rune on each side
        R = curve([(2.50, 0), (2.70, .16), (2.85, -.14), (3.02, .12), (3.20, 0)], 5); m.tube([p + X * sg * .43 for p in R], .045, '#ffc24a', 'glow', n=4); m.ring((sg * .42, 2.85, 0), .33, .035, '#ffb03a', 'glow', axis=(1, 0, 0), n=12, k=4)
    for k in range(5): z = -.5 + .25 * k; m.shard((0, 3.32, z), (0, 3.62 + .10 * (2 - abs(k - 2)), z - .06), .12, lambda t, j, p: mix('#5a5560', '#d8d2d8', t), n=5)
    return m
def StormBow():
    m = Model('StormBow', 74)
    m.tube([v(0, .04, z) for z in L(-.42, .42, 7)], [.12, .13, .125, .12, .125, .13, .12], '#2c2a5e', n=8); m.push(rx=90); m.wrap(-.34, .34, .13, '#4a4a90', '#2a2a5a', 6); m.pop()
    def limb(s):
        P = curve([(.04, .38), (.30, .72), (.40, 1.16), (.16, 1.60), (-.20, 1.86), (-.42, 1.98)], 18); fr = m.frames(P)
        m.tube(P, lambda t: .13 - .075 * t, lambda t, j, p: mix('#3a3a80', '#9aa4e8', t * .6 + .35 * (j % 2)), n=7, flat=.85)
        m.tube(curve([(-.42, 1.98), (-.52, 2.16), (-.34, 2.34), (-.16, 2.22), (-.22, 2.10)], 9), [.06, .062, .058, .052, .045, .036, .026, .015, .003], silver, 'metal', n=6)
        # cloud curls along the belly
        for k, i in enumerate((3, 6, 9, 12)): p = P[i]; r = (.20, .24, .20, .15)[k]; [m.ball(p + v(sg * .03, .12 + r * .5, dz * r), r * (.8 if dz else 1), lambda t, j, q: mix('#7a80c8', '#ffffff', .3 + t * .7), n=8, m=5, sc=(.6, 1, 1)) for sg in (1,) for dz in (-.7, 0, .7)]
        # feathers sweep out
        for k in range(8):
            i = 2 + int(k * 1.8); p = P[i]; a = math.radians(30 + k * 9); d = v(0, cs(a), sn(a)); ln = (.55, .75, .92, 1.0, 1.0, .9, .75, .55)[k]
            m.feather(p, p + d * ln, .13, .05, lambda t: ramp([(0, '#4a4a98'), (.5, '#a8b0f0'), (1, '#f4f8ff')], t), side=1, bend=.13, x=.05 * (1 if k % 2 else -1))
        # lightning along the limb
        for sg in (1, -1): Z = [P[i] + X * sg * .13 + fr[i][2] * (.07 if (i // 2) % 2 else -.07) for i in range(0, 17, 2)]; m.tube(Z, [.035] * 8 + [.006], '#a8fff4', 'glow', n=4)
    limbs(m, limb)
    for sg in (1, -1): m.gem((sg * .11, .10, 0), .15, '#e8fffa', '#28d8d0', axis=(sg, 0, 0), h=.7, n=8)
    m.ring((0, .10, 0), .19, .04, silver, axis=(1, 0, 0), n=12, flat=3)
    bolt = [v(0, .22, 0), v(0, .52, .12), v(0, .50, -.04), v(0, .98, .06)]; m.tube(bolt, [.07, .06, .055, .004], '#8ffff0', 'glow', n=4)
    return m
def FireArrow():
    m = Model('FireArrow', 75); m.tube([v(0, y, 0) for y in L(-1.42, 1.1, 6)], .05, lambda t, j, p: mix('#4a2018', '#8a4a2a', j % 2), n=6)
    for k in range(3): a = k * 2.094 + PI / 2; d = v(cs(a), 0, sn(a)); m.face([v(0, -1.40, 0) + d * .04, v(0, -1.48, 0) + d * .20, v(0, -1.12, 0) + d * .20, v(0, -.86, 0) + d * .04], np.cross(d, v(0, 1, 0)), '#ff8a2a'); m.face([v(0, -1.40, 0) + d * .04, v(0, -1.48, 0) + d * .20, v(0, -1.12, 0) + d * .20, v(0, -.86, 0) + d * .04], -np.cross(d, v(0, 1, 0)), '#c83a1a')
    m.lathe([(1.0, .05), (1.06, .11), (1.14, .11), (1.2, .06)], gold, n=8); m.shard((0, 1.1, 0), (0, 1.78, 0), .12, lambda t, j, p: mix('#2a1a24', '#8a3a30', j % 2), 'metal', n=4, shoulder=.3)
    for k in range(5): a = k * 1.257; d = v(cs(a), 0, sn(a)); m.shard(v(0, 1.22, 0) + d * .08, v(0, .82 - .12 * (k % 2), 0) + d * .24, .085, lambda t, j, p: ramp([(0, '#ffe67a'), (1, '#ff4a1a')], t), 'glow', n=5)
    return m
# ================================================================= trophies and tools (Roblox frame)
def EmberScale():
    m = rbx('EmberScale', 81); o = [(0, -.98), (.42, -.62), (.74, -.10), (.80, .38), (.52, .80), (.18, .92), (0, .80), (-.18, .92), (-.52, .80), (-.80, .38), (-.74, -.10), (-.42, -.62)]
    m.push((0, 1.1, 0))
    fslab(m, o, -.16, .22, lambda p: '#5a1a1c', '#3a1014', bev=.05)
    for k, (s, z, c) in enumerate(((1.0, .04, ('#7a1f1e', '#e0482a')), (.74, .16, ('#a02a22', '#ff7a34')), (.46, .27, ('#d8481e', '#ffc04a')))):
        fslab(m, [(x * s, y * s - .10 * k * .6) for x, y in o], z, .13, lambda p, c=c: mix(c[0], c[1], .55 + p[1] * .5), c[0], 'main', .08)
    for a, r0, r1 in ((250, .30, .84), (290, .30, .86), (200, .36, .80), (340, .36, .80), (150, .3, .74), (30, .3, .74), (90, .3, .70)):
        r = math.radians(a); d = v(cs(r), sn(r), 0); q = v(-sn(r), cs(r), 0); m.tube([d * r0 + v(0, -.08, -.32), d * (r0 + r1) / 2 + q * .07 + v(0, -.05, -.25), d * r1 + v(0, 0, -.16)], [.04, .035, .008], '#ffd24a', 'glow', n=4)
    m.gem((0, -.10, -.42), .17, '#fff6b0', '#ff7a1a', axis=(0, 0, 1), h=.6, n=7); m.pop(); return m
def DragonPearl():
    m = rbx('DragonPearl', 82); m.ball((0, 1.22, 0), .66, lambda t, j, p: ramp([(0, '#5ab8e8'), (.5, '#c8f4ff'), (1, '#ffffff')], .5 + p[1] * .0 + .5 * sn(t * 4 + j * .55)), 'glow', 16, 11)
    m.ring((0, 1.22, 0), .74, .05, gold, 'metal', axis=(.3, 1, .2), n=24, k=5)
    for k in range(5):   # waves curl up around it
        a = 2 * PI * k / 5 + .3; d = v(cs(a), 0, sn(a)); q = v(-sn(a), 0, cs(a)); P = [v(0, .10, 0) + d * .50, v(0, .34, 0) + d * .92 + q * .10, v(0, .86, 0) + d * .98 + q * .28, v(0, 1.28, 0) + d * .84 + q * .46, v(0, 1.44, 0) + d * .66 + q * .56, v(0, 1.30, 0) + d * .62 + q * .62]
        m.tube(P, [.24, .24, .19, .13, .08, .01], lambda t, j, p: ramp([(0, '#0f4a78'), (.6, '#2f9cd0'), (1, '#e8ffff')], t + .12 * (j % 2)), n=7, flat=.6)
    m.lathe([(.0, .62), (.06, .80), (.16, .80), (.24, .60), (.34, .50)], lambda t, j, p: mix('#12406a', '#2a80b0', (j % 2) * .6 + t * .4), 'main', n=14); return m
def StoneCore():
    m = rbx('StoneCore', 83); rr = random.Random(4)
    # half broken geode: rock shells and an amber heart
    for k in range(26):
        a = k * 2.399; y = 1 - 2 * (k + .5) / 26; r = math.sqrt(1 - y * y); d = v(cs(a) * r, y, sn(a) * r)
        if d[2] < -.35 and abs(d[0]) < .75 and d[1] > -.6: continue
        m.push(tuple(d * .66 + v(0, 1.0, 0))); m.ball((0, 0, 0), .34, mix('#5a5560', '#b8b2ba', rr.random() * .8), n=6, m=4, jitter=.10); m.pop()
    m.ball((0, 1.0, 0), .58, lambda t, j, p: mix('#ff8a1e', '#ffd86a', .5 + .5 * sn(j * 2 + t * 7)), 'glow', 9, 6)
    for k in range(13):
        a = k * 2.399; r = .16 + .10 * (k % 5); d = unit(v(cs(a) * r * 1.6, sn(a) * r * 1.6, -1)); m.shard(v(0, 1.0, 0) + d * .40, v(0, 1.0, 0) + d * (1.02 if k % 3 else 1.22), .13, lambda t, j, p: ramp([(0, '#ff7a1a'), (1, '#fff4b0')], t + .2 * (j % 2)), 'glow', n=6)
    for a in (20, 160, 270): r = math.radians(a); d = v(cs(r), sn(r), 0); m.tube([v(0, 1, -.1) + d * .72, v(0, 1, .30) + d * .98, v(0, 1, .60) + d * .74], .05, '#ffb03a', 'glow', n=4)
    return m
def StormFeather():
    m = rbx('StormFeather', 84); m.push((0, .05, 0), rz=-16); P = [v(.0, 0, 0), v(.04, .5, 0), v(.02, 1.1, 0), v(-.08, 1.7, 0), v(-.26, 2.3, 0)]
    m.tube(P, [.055, .05, .042, .03, .008], silver, 'metal', n=6)
    def at_(t): i = min(3, int(t * 4)); return P[i] * (1 - (t * 4 - i)) + P[i + 1] * (t * 4 - i)
    N_ = 11
    for s in (1, -1):
        for k in range(N_):   # broad overlapping barbs with a few splits
            t0 = .14 + .84 * k / N_; t1 = t0 + .84 / N_ * 1.06; w0 = (.70 if s > 0 else .54) * math.sin(PI * min(1, t0 * .84 + .13)) ** .7; w1 = (.70 if s > 0 else .54) * math.sin(PI * min(1, t1 * .84 + .13)) ** .7; a0, a1 = at_(t0), at_(min(1, t1)); cut = .16 if k in (3, 7) else .03
            q = [a0, a0 + v(s * w0 * .55, .22, -.05), a0 + v(s * w0, .42, .0), a1 + v(s * w1 * .96, .40 - cut, .0), a1 + v(s * w1 * .5, .20 - cut * .5, -.05), a1]; c = ramp([(0, '#4a4aa0'), (.5, '#8e9ae8'), (1, '#f4f8ff')], k / N_ * .75 + .18 * (k % 2))
            ctr = sum(q) / 6 + v(0, 0, -.05)
            for sg in (1, -1):
                for i in range(6): A, B = q[i], q[(i + 1) % 6]; m.face([ctr if sg > 0 else ctr + v(0, 0, .09), A, B], v(0, 0, -sg), mix(c, '#ffffff', .22 * (i in (1, 2))) * (1 if i in (0, 1, 2) else .86) * (1 if sg > 0 else .7))
    Z = [v(.06, .05, -.09), v(-.10, .48, -.10), v(.12, .72, -.10), v(-.10, 1.16, -.10), v(.08, 1.38, -.10), v(-.16, 1.80, -.09), v(-.22, 2.12, -.06)]; m.tube(Z, [.05, .055, .05, .05, .045, .035, .005], '#9afff0', 'glow', n=4)
    m.gem((0, -.02, 0), .12, '#e8fffa', '#28d8d0', axis=(0, 1, 0), h=.9); m.pop(); return m
def EndlessFlask():
    m = rbx('EndlessFlask', 85)
    m.lathe([(0, .40), (.08, .56), (.42, .70), (.82, .64), (1.12, .42), (1.30, .24), (1.46, .22)], lambda t, j, p: ramp([(0, '#1668b8'), (.55, '#38b8f0'), (1, '#c8f8ff')], t + .10 * sn(j * 1.3)), 'glow', n=14)
    for ph in (0, PI): m.tube([v(cs(ph + a) * r, y, sn(ph + a) * r) for a, y, r in zip(L(0, 5.2, 24), L(.10, 1.20, 24), [float(np.interp(y, [.08, .42, .82, 1.12, 1.3], [.60, .74, .68, .46, .28])) for y in L(.10, 1.20, 24)])], .05, gold, 'metal', n=5)
    m.lathe([(-.04, .30), (.0, .50), (.08, .50), (.12, .40)], gold, n=12); m.lathe([(1.42, .24), (1.48, .33), (1.58, .33), (1.64, .22)], gold, n=12); m.lathe([(1.60, .20), (1.70, .22), (1.86, .17), (1.92, .06)], '#a8683a', 'main', n=9)
    m.gem((0, 2.02, 0), .11, '#e8ffff', '#30b0f0', axis=(0, 1, 0), h=.9)
    # dragon handle
    P = [v(.62, .30, 0), v(1.02, .52, 0), v(1.06, 1.00, 0), v(.80, 1.38, 0), v(.46, 1.56, 0)]; m.tube(P, [.05, .085, .095, .09, .08], lambda t, j, p: mix('#12507a', '#4ac8d8', t * .6 + .35 * (j % 2)), n=7)
    m.push((.40, 1.62, 0), rz=24); m.ball((0, 0, 0), .15, '#3ab0c8', n=8, m=5, sc=(1.3, .85, .9)); [m.shard((.06, .08, s * .07), (.32, .28, s * .10), .035, '#ffe6b0', n=4) for s in (1, -1)]; [m.ball((-.06, .06, s * .12), .03, '#fff27a', 'glow', 5, 4) for s in (1, -1)]; m.pop()
    for i in range(1, 4): p = P[i]; m.shard(p + v(.04, .02, 0), p + v(.26, .10, 0), .06, '#a8f4ff', n=4)
    return m
def brick(m, pos, size, c1, c2, rune, yaw=0):
    m.push(pos, ry=yaw); w, h, d = size; o = [(-w, -h), (w, -h), (w, h), (-w, h)]
    m.push((0, 0, 0), ry=90); slab(m, [(q, p) for p, q in o], -d, d, lambda p: mix(c1, c2, .5 + p[1] / max(h, .01) * .4), c1, 'main', .06); m.pop()
    if rune is not None:
        for P in RUNES[rune % len(RUNES)]: m.tube([v(x * w * .72, y * h * .72, -d - .015) for x, y in P], min(w, h) * .11, '#ffb43a', 'glow', n=4)
    m.pop()
RUNES = [[[(-.5, -.8), (-.5, .8), (.4, .3), (-.5, -.1)]], [[(0, -.9), (0, .9)], [(-.6, .3), (0, .8), (.6, .3)]], [[(-.6, .8), (.6, 0), (-.6, -.8)]], [[(-.6, -.8), (0, .8), (.6, -.8)], [(-.3, 0), (.3, 0)]], [[(0, -.9), (.6, 0), (0, .9), (-.6, 0), (0, -.9)]]]
def DragonBrick():
    m = rbx('DragonBrick', 86)
    brick(m, (-.44, .26, 0), (.42, .25, .36), '#57525e', '#aaa4ae', 1, 5); brick(m, (.46, .26, .02), (.42, .25, .36), '#4e4a56', '#9c96a2', 2, -6); brick(m, (.02, .78, 0), (.46, .26, .38), '#625c68', '#bcb6be', 4, 3)
    for x, y in ((-.92, .30), (.92, .16)): m.shard((x, y - .16, -.1), (x * 1.05, y + .34, -.16), .10, lambda t, j, p: mix('#ff8a1e', '#fff0a0', t), 'glow', n=5)
    m.shard((.1, 1.0, 0), (.16, 1.42, -.05), .12, lambda t, j, p: mix('#ff8a1e', '#fff0a0', t), 'glow', n=6); return m
def Glider():
    """span 8, worn above the shoulders: the bar hangs at y 0"""
    m = rbx('Glider', 87); m.push(rx=55)
    for s in (1, -1):
        root = v(s * .18, 1.05, -.2); ends = [v(s * 3.95, .92, .10), v(s * 3.45, .74, 1.30), v(s * 2.35, .74, 1.95), v(s * 1.10, .82, 2.15)]; lead = [root, v(s * 1.2, 1.42, -.80), v(s * 2.6, 1.30, -.60), ends[0]]
        m.tube(lead, [.13, .11, .09, .03], silver, 'metal', n=7); elbow = lead[1]
        for k, e in enumerate(ends[1:]): m.tube([elbow, (elbow + e) / 2 + v(0, .16, 0), e], [.08, .06, .015], lambda t, j, p: mix('#c8d0f8', '#ffffff', j % 2), n=5)
        ribs = [[v(*p) for p in (lead[1], lead[2], ends[0])]] + [[elbow, (elbow + e) / 2 + v(0, .10, 0), e] for e in ends[1:]] + [[root, v(s * .16, .95, 1.0), v(s * .12, .86, 1.85)]]
        for k in range(len(ribs) - 1):
            A, B = ribs[k], ribs[k + 1]; scallop = (A[2] + B[2]) / 2 * .5 + (A[1] + B[1]) / 2 * .5; q = [A[0], A[1], A[2], (A[2] * .5 + B[2] * .5) * .84 + (A[1] + B[1]) / 2 * .16, B[2], B[1], B[0]]
            for sg in (1, -1):
                pts = [p + v(0, .02 * sg, 0) for p in q]; ctr = sum(pts) / len(pts) - v(0, .10, 0)
                for i in range(len(pts)):
                    a, b = pts[i], pts[(i + 1) % len(pts)]
                    if np.linalg.norm(a - b) < 1e-3: continue
                    r = np.linalg.norm((a + b) / 2 - root) / 4; m.face([ctr, a, b], v(0, sg, 0), ramp([(0, '#3f3f90'), (.5, '#7a86dc'), (1, '#e8f0ff')], r) * (1 if sg > 0 else .8))
        for k in range(5): p = lead[1] * (1 - k / 5) + lead[2] * (k / 5); m.feather(p + v(0, .05, 0), p + v(s * .25, .14, .95), .13, .04, lambda t: mix('#a8b4f0', '#ffffff', t), side=1, bend=.05)
        Z = [root + v(s * .3, .20, .1), v(s * 1.3, 1.20, .35), v(s * 1.5, 1.22, -.1), v(s * 2.7, 1.02, .55)]; m.tube(Z, [.05, .05, .045, .006], '#8ffff0', 'glow', n=4)
    m.tube([v(0, 1.02, -.9), v(0, 1.10, .2), v(0, .95, 1.9)], [.05, .12, .03], silver, 'metal', n=7); m.gem((0, 1.22, -.1), .17, '#e8fffa', '#28d8d0', axis=(0, 1, 0), h=.6, n=8); m.pop(); return m
def DragonWall():
    """8 x 8 wall piece, 0.95 deep; origin = middle of the bottom edge. Both faces look alike."""
    m = rbx('DragonWall', 88); rr = random.Random(9); D = .40
    m.push((0, 4.0, 0), ry=90); slab(m, [(-4.25, -3.98), (-4.25, 3.98), (3.98, 3.98), (3.98, -3.98)], -.26, .26, '#3a3640', '#2e2a34', 'main', .02); m.pop()
    y = -.25; row = 0
    while y < 7.9:
        h = min((.98, 1.10, 1.02, 1.16, .96, 1.08, 1.0, 1.0)[row % 8], 7.98 - y); x = -3.98; k = row % 2
        while x < 3.95:
            w = min((1.30 if k % 2 else 1.72) + rr.uniform(-.12, .12), 3.98 - x); w = 3.98 - x if 3.98 - x - w < .5 else w; c = rr.random()
            for b in (0, 180): brick(m, (x + w / 2, y + h / 2, 0), (w / 2 - .035, h / 2 - .035, D + .03 * rr.random()), mix('#4a4652', '#5e5866', c), mix('#847e8a', '#b4aeb8', c), None, b) if b == 0 else None
            x += w; k += 1
        y += h; row += 1
    for sg in (0, 180):
        m.push((0, 0, 0), ry=sg)
        ringp = [v(cs(a) * 1.62, 4.1 + sn(a) * 1.62, -.50) for a in L(0, 2 * PI, 33)]; m.tube(ringp, .11, bronze, 'metal', n=6, caps=(False, False))
        # coiled dragon relief with an amber eye
        S = [v(cs(a) * r, 4.1 + sn(a) * r, -.50) for a, r in zip(L(-.4, 5.4, 26), L(1.20, .55, 26))]; m.tube(S, lambda t: .10 + .17 * sn(PI * min(1, t * .75 + .15)), lambda t, j, p: mix('#6a6472', '#d0cad2', .5 + .4 * sn(t * 40) + .1 * (j % 2)), n=7)
        for i in range(2, 24, 3): d = unit(S[i] - v(0, 4.1, -.5)); m.shard(S[i] + d * .16 + v(0, 0, -.08), S[i] + d * .42 + v(0, 0, -.10), .08, lambda t, j, p: mix('#ff8a1e', '#ffe89a', t), 'glow', n=4)
        m.push(tuple(S[-1] + v(0, 0, -.12))); fslab(m, [(-.42, .10), (-.10, .34), (.30, .26), (.44, .02), (.20, -.22), (-.22, -.20)], .02, .22, lambda p: mix('#8a8490', '#e8e2e8', .5 + p[1]), '#5a5560', bev=.07); m.gem((.06, .10, -.28), .08, '#fff6b0', '#ff8a1e', axis=(0, 0, 1), h=.5); [m.shard((.1 + .14 * i, .24, -.10), (.34 + .16 * i, .56, -.10), .06, '#ffe6b0', n=4) for i in (0, 1)]; m.pop()
        for k, (x, yy) in enumerate(((-3.1, 6.6), (3.1, 6.6), (-3.1, 1.5), (3.1, 1.5), (0, 7.1), (0, .9))): m.push((x, yy, -.46)); [m.tube([v(-p * .30, q * .34, 0) for p, q in P], .05, '#ffb43a', 'glow', n=4) for P in RUNES[k % 5]]; m.pop()
        m.pop()
    for x, h in ((-3.7, .5), (-2.2, .34), (-.7, .46), (.9, .36), (2.4, .5), (3.6, .38)): m.shard((x, 7.9, 0), (x + .05, 8.0 + h, 0), .22, lambda t, j, p: mix('#5a5560', '#c8c2ca', t), n=5)
    return m
# ================================================================= armor: around a limb of 1 x 1 x 1
def rp(a, pw=4.0): c, s = cs(a), sn(a); e = 2 / pw; return math.copysign(abs(c) ** e, c), math.copysign(abs(s) ** e, s)
def shell(m, rings, col, n=14, pw=4.0, kind='main', jitter=.03):
    """rings (y, rx, rz)"""
    R = []
    for y, rx, rz in rings: R.append([v(rp(2 * PI * (j + .5) / n, pw)[0] * rx, y, rp(2 * PI * (j + .5) / n, pw)[1] * rz) for j in range(n)])
    m.skin(R, col if callable(col) else (lambda t, j, p: C(col)), kind, jitter=jitter)
def plate(m, c, nrm, w, h, col, tip=.5, th=.07, kind='main', up=(0, 1, 0)):
    """one scale: broad at the top, pointed at the bottom, ridge in the middle"""
    N = unit(np.asarray(nrm, float)); U = np.asarray(up, float); U = unit(U - N * U.dot(N)); S = np.cross(U, N); c = np.asarray(c, float)
    a, b, e, f, g = c + U * h * .5 - S * w * .42, c + U * h * .5 + S * w * .42, c + S * w * .5 - U * h * .02 + N * th * .5, c - U * h * tip + N * th * 1.1, c - S * w * .5 - U * h * .02 + N * th * .5
    q = c + N * th * 1.5; col = C(col)
    for P, k in (((a, b), .92), ((b, e), .78), ((e, f), .70), ((f, g), 1.10), ((g, a), 1.18)): m.face([q, P[0], P[1]], N, col * k, kind)
    back = c - N * .05; [m.face([P[0], P[1], P[1] - N * .06, P[0] - N * .06], (P[0] + P[1]) / 2 - c, col * .6, kind) for P in ((e, f), (f, g))]
def scales(m, y, count, rx, rz, w, h, c, off=0, pw=4.0, th=.07, tilt=.25, skipf=None):
    pts = [rp(2 * PI * i / 240, pw) for i in range(240)]; d = [0]
    for i in range(240): a, b = pts[i], pts[(i + 1) % 240]; d.append(d[-1] + math.hypot((b[0] - a[0]) * rx, (b[1] - a[1]) * rz))
    for k in range(count):
        t = (k + off) / count * d[-1]; i = next(j for j in range(240) if d[j + 1] >= t); x, z = pts[i]; a, b = pts[(i - 4) % 240], pts[(i + 4) % 240]; T = v((b[0] - a[0]) * rx, 0, (b[1] - a[1]) * rz); N = unit(v(T[2], 0, -T[0])); N = N if N.dot(v(x, 0, z)) > 0 else -N
        if skipf and skipf(x, z): continue
        plate(m, (x * rx, y, z * rz), N + v(0, tilt, 0), w, h, c(k) if callable(c) else c, th=th)
def band2(m, y, h, rx, rz, col, kind='metal', n=16, pw=4.0): shell(m, [(y - h / 2, rx, rz), (y - h * .3, rx + .03, rz + .03), (y + h * .3, rx + .03, rz + .03), (y + h / 2, rx, rz)], col, n, pw, kind, 0)
def armor(E):
    p = PALS[E]; out = []; cc = lambda a, b, f=.5: (lambda k: mix(p[a], p[b], f * (k % 2) + .12 * (k % 3)))
    G = lambda t, j, q: mix(p['g1'], p['g2'], t); inner = lambda t, j, q: mix(p['cloth'], p['d'], (j % 2) * .5)
    new = lambda n, s: rbx(f'{E}Armor_{n}', s)
    # ---- chest
    m = new('UpperTorso', 5); shell(m, [(-.50, .52, .56), (.30, .54, .59), (.49, .42, .50)], inner)
    if E == 'Granite':
        for sz in (1, -1):
            for i, (x, y, w, h) in enumerate(((-.27, .17, .25, .25), (.27, .17, .25, .25), (-.19, -.28, .19, .18), (.19, -.28, .19, .18), (0, -.06, .16, .10))):
                m.push((x, y, -sz * .66)); m.push(ry=0 if sz > 0 else 180); fslab(m, [(-w, -h * .8), (-w * .7, -h), (w * .7, -h), (w, -h * .8), (w, h * .8), (w * .7, h), (-w * .7, h), (-w, h * .8)], -.10, .24, lambda q, i=i: mix(p['b'], p['l'], .3 + q[1] * 1.4 + .1 * (i % 3)), p['d'], bev=.06); m.pop(); m.pop()
        for s in (1, -1): m.push((s * .57, -.05, 0)); m.ball((0, 0, 0), .34, lambda t, j, q: mix(p['d'], p['b'], (j % 3) / 2), n=7, m=4, sc=(.34, 1.1, 1.15)); m.pop()
        for sg in (1, -1): [m.shard((x, y, -sg * .74), (x * 1.3, y + .05, -sg * 1.02), .09, G, 'glow', n=5) for x, y in ((0, .06), (-.12, -.08), (.12, -.08))]
    else:
        for r, (y, c) in enumerate(((-.40, 13), (-.22, 13), (-.04, 13), (.14, 13), (.31, 12))): scales(m, y, c, .565, .615 if E != 'Gale' else .60, .30, .30, cc('d', 'b') if r % 2 else cc('b', 'l', .35), off=.5 * (r % 2), th=.075)
        for sz in (1, -1): # breast plate
            m.push(ry=0 if sz > 0 else 180); o = {'Ember': [(-.40, .30), (0, .38), (.40, .30), (.34, .02), (.14, -.16), (0, -.36), (-.14, -.16), (-.34, .02)], 'Tide': [(-.42, .20), (-.24, .36), (.24, .36), (.42, .20), (.30, -.06), (0, -.22), (-.30, -.06)], 'Gale': [(-.44, .34), (-.10, .24), (0, .36), (.10, .24), (.44, .34), (.26, .02), (0, -.20), (-.26, .02)]}[E]
            fslab(m, o, .62, .13, lambda q: mix(p['b'], p['l'], .45 + q[1] * 1.0), p['d'], bev=.07); fslab(m, [(x * .60, y * .62 + .03) for x, y in o], .74, .07, lambda q: mix(p['l'], '#ffffff', .15 + q[1] * .5), p['b'], 'metal', .05); m.pop()
        for sg in (1, -1):
            if E == 'Ember': m.gem((0, .08, -sg * .84), .13, '#fff2a0', '#ff5a1a', axis=(0, 0, 1), h=.6, n=6); [m.tube([v(s * .10, .10, -sg * .82), v(s * .24, .20, -sg * .78), v(s * .34, .16, -sg * .76)], [.03, .028, .006], '#ffb43a', 'glow', n=4) for s in (1, -1)]
            if E == 'Tide': m.ball((0, .10, -sg * .84), .13, lambda t, j, q: mix('#7adcf8', '#ffffff', .5 + .5 * sn(j + t * 5)), 'glow', 11, 7); m.ring((0, .10, -sg * .82), .165, .03, gold, axis=(0, 0, 1), n=14)
            if E == 'Gale': m.tube([v(-.02, .30, -sg * .84), v(.10, .12, -sg * .85), v(-.05, .10, -sg * .85), v(.03, -.14, -sg * .82)], [.045, .04, .038, .004], '#8ffff0', 'glow', n=4)
    band2(m, -.49, .10, .555, .60, p['t']); shell(m, [(.40, .40, .46), (.52, .47, .53), (.60, .43, .49), (.55, .34, .42)], p['t'], 14, 3.2, 'metal', 0)
    if E in ('Ember', 'Tide'): [m.shard((0, y, .62), (0, y + .10, .98 - abs(y) * .3), .085, (lambda t, j, q: mix(p['b'], p['g2'], t)), n=5, flat=.5) for y in (-.30, -.06, .18)]
    if E == 'Gale': [m.feather(v(s * .12, .30, .66), v(s * (.30 + .10 * k), -.30 - .12 * k, .84), .13, .05, lambda t: ramp([(0, p['b']), (1, '#ffffff')], t), side=s, bend=.1) for s in (1, -1) for k in range(3)]
    out.append(m)
    # ---- hips
    m = new('LowerTorso', 6); shell(m, [(.12, .53, .57), (.50, .54, .58)], inner); band2(m, .30, .28, .55, .60, p['t'])
    for sg in (1, -1): m.gem((0, .30, -sg * .68), .12, p['g2'], p['g1'], axis=(0, 0, 1), h=.5, n=6)
    if E == 'Granite':
        for sg in (1, -1):
            for x in (-.36, 0, .36): m.push((x, -.34, -sg * .60)); m.push(ry=0 if sg > 0 else 180); fslab(m, [(-.165, .50), (.165, .50), (.15, -.42), (0, -.52), (-.15, -.42)], -.06, .16, lambda q: mix(p['b'], p['l'], .3 + q[1] * .5), p['d'], bev=.05); m.pop(); m.pop()
        for s in (1, -1): m.push((s * .56, -.28, 0), ry=-90 * s); fslab(m, [(-.32, .42), (.32, .42), (.28, -.40), (-.28, -.40)], -.04, .14, p['b'], p['d'], bev=.05); m.pop()
    else:
        for r, (y, h) in enumerate(((-.62, .56), (-.30, .52), (.02, .46))): scales(m, y, 10, .55 + .02 * r, .60 + .02 * r, .40, h, (lambda k, r=r: mix(p['d'] if r % 2 else p['b'], p['l'], .15 * r + .25 * (k % 2))), off=.5 * (r % 2), th=.06, tilt=.12)
    out.append(m)
    # ---- shoulder
    m = new('UpperArm', 7); shell(m, [(-.10, .53, .53), (.30, .56, .56), (.52, .36, .36)], inner, 12, 3)
    if E == 'Granite':
        shell(m, [(-.02, .62, .62), (.18, .78, .74), (.44, .72, .68), (.66, .44, .42), (.74, .14, .14)], lambda t, j, q: mix(p['b'], p['l'], (j % 3) / 2 * .6 + t * .3), 9, 2.6, jitter=.09); [m.shard((x, .56, z), (x * 1.6, 1.02 - abs(z) * .4, z * 1.5), .12, G, 'glow', n=5) for x, z in ((0, 0), (.16, .22), (-.16, -.22))]; band2(m, .04, .09, .68, .66, p['t'], n=9, pw=2.6)
    else:
        for r, (y, R_, c) in enumerate(((.02, .60, 9), (.24, .60, 9), (.46, .50, 7))): scales(m, y, c, R_, R_, .44, .40, cc('b', 'l', .4) if r % 2 == 0 else cc('d', 'b'), off=.5 * (r % 2), pw=2.8, th=.08, tilt=.45 + .3 * r)
        shell(m, [(.52, .40, .40), (.66, .30, .30), (.74, .08, .08)], p['t'], 10, 2.6, 'metal', 0)
        if E == 'Ember': [m.tube([v(0, .56, s * .20), v(0, .86, s * .42), v(0, 1.16, s * .38)], [.12, .085, .006], lambda t, j, q: ramp([(0, '#4a3028'), (.5, '#c89a68'), (1, '#fff0d0')], t), n=6) for s in (1, -1)]
        if E == 'Tide':
            for s in (1, -1): [m.feather(v(0, .50, s * .10), v(0, .74 + .10 * k, s * (.86 - .20 * k)), .13, .05, lambda t: ramp([(0, p['b']), (1, p['g2'])], t), side=s, bend=.10) for k in range(3)]
        if E == 'Gale':
            for s in (1, -1): [m.feather(v(0, .54, s * .08), v(0, .52 + .22 * k, s * (1.02 - .16 * k)), .15, .05, lambda t, k=k: ramp([(0, p['d']), (.5, p['b']), (1, '#ffffff')], t + .06 * k), side=s, bend=.12) for k in range(4)]
    out.append(m)
    # ---- forearm
    m = new('LowerArm', 8); shell(m, [(-.44, .54, .54), (.40, .55, .55)], inner, 12, 3.4)
    if E == 'Granite': shell(m, [(-.36, .58, .58), (-.24, .68, .68), (.20, .72, .72), (.34, .60, .60)], lambda t, j, q: mix(p['b'], p['l'], (j % 3) / 2 * .6), 8, 3, jitter=.08); [m.tube([v(sx * .72, -.18, 0), v(sx * .75, .02, .08), v(sx * .72, .18, -.04)], .045, '#ffb43a', 'glow', n=4) for sx in (1, -1)]
    else: [scales(m, y, 9, .58, .58, .42, .38, cc('b', 'l', .4) if r else cc('d', 'b'), off=.5 * r, pw=3.2, th=.07, tilt=.18) for r, y in enumerate((-.12, .12))]
    band2(m, .34, .11, .58, .58, p['t'], n=12, pw=3.4); band2(m, -.36, .11, .57, .57, p['t'], n=12, pw=3.4)
    if E == 'Ember': [m.shard((0, y, s * .60), (0, y + .20, s * .92), .08, lambda t, j, q: mix(p['b'], p['g2'], t), n=5) for s in (1,) for y in (-.16, .08)]
    if E == 'Tide': [m.feather(v(0, .22 - .22 * k, .58), v(0, .34 - .20 * k, .98 - .08 * k), .11, .045, lambda t: ramp([(0, p['b']), (1, p['g2'])], t), side=1, bend=.1) for k in range(3)]
    if E == 'Gale': [m.feather(v(0, .24 - .16 * k, .56), v(0, .40 - .16 * k, 1.06 - .10 * k), .10, .045, lambda t: ramp([(0, p['b']), (1, '#ffffff')], t), side=1, bend=.1) for k in range(4)]
    out.append(m)
    # ---- shin
    m = new('LowerLeg', 9); shell(m, [(-.44, .54, .56), (.42, .55, .57)], inner, 12, 3.4)
    if E == 'Granite': shell(m, [(-.38, .58, .60), (-.24, .66, .68), (.18, .70, .72), (.32, .60, .62)], lambda t, j, q: mix(p['b'], p['l'], (j % 3) / 2 * .6), 8, 3, jitter=.08)
    else: [scales(m, y, 9, .575, .60, .42, .40, cc('b', 'l', .4) if r % 2 else cc('d', 'b'), off=.5 * (r % 2), pw=3.2, th=.065, tilt=.16) for r, y in enumerate((-.24, .0, .22))]
    m.push((0, .38, -.60)); fslab(m, [(-.30, .10), (0, .30), (.30, .10), (.22, -.16), (0, -.30), (-.22, -.16)], .0, .15, lambda q: mix(p['b'], p['l'], .5 + q[1]), p['d'], bev=.07); m.gem((0, .0, -.17), .085, p['g2'], p['g1'], axis=(0, 0, 1), h=.5); m.pop()
    band2(m, -.38, .10, .57, .59, p['t'], n=12, pw=3.4)
    if E == 'Gale': [m.feather(v(s * .46, .26, .12), v(s * .72, .52 - .12 * k, .62 - .1 * k), .11, .045, lambda t: ramp([(0, p['b']), (1, '#ffffff')], t), side=s, bend=.1) for s in (1, -1) for k in range(2)]
    if E == 'Ember': m.shard((0, .50, -.66), (0, .86, -.80), .09, lambda t, j, q: mix('#c89a68', '#fff0d0', t), n=5)
    out.append(m); return out
WEAPONS = [EmberBlade, WaveTrident, QuakeHammer, StormBow, FireArrow]
ITEMS = [EmberScale, DragonPearl, StoneCore, StormFeather, EndlessFlask, DragonBrick, Glider, DragonWall]
SPOT = {'UpperTorso': ((2, 1.6, 1), [(0, 0, 0)]), 'LowerTorso': ((2, .4, 1), [(0, -1, 0)]), 'UpperArm': ((1, 1.17, 1), [(1.55, .2, 0), (-1.55, .2, 0)]), 'LowerArm': ((1, 1.05, 1), [(1.55, -.75, 0), (-1.55, -.75, 0)]), 'LowerLeg': ((1, 1.2, 1), [(.55, -2.6, 0), (-.55, -2.6, 0)])}
def suit(E):
    """the five meshes on a body, to look at"""
    o = Model(E + 'Suit', 1)
    for m in armor(E):
        n = m.name.split('_')[1]; sz, at_ = SPOT[n]
        for a in at_:
            for P, c, k in m.tris: o.tris.append(([v(q[0] * sz[0] + a[0], q[1] * sz[2] - a[2], q[2] * sz[1] + a[1]) for q in P], c, k))
    return o
