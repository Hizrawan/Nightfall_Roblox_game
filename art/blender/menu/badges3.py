from models2 import *
import models2
def digit(m, ch, y, z, w, h, x0, x1, col, side, kind='glow'):
    seg = {'0': 'abcdef', '1': 'bc', '5': 'afgcd'}[ch]; t = w * .30
    B = {'a': (-w/2, h/2 - t, w/2, h/2), 'd': (-w/2, -h/2, w/2, -h/2 + t), 'g': (-w/2, -t/2, w/2, t/2), 'b': (w/2 - t, 0, w/2, h/2), 'c': (w/2 - t, -h/2, w/2, 0), 'f': (-w/2, 0, -w/2 + t, h/2), 'e': (-w/2, -h/2, -w/2 + t, 0)}
    for q in seg:
        a, b, c, d = B[q]; slab(m, [(y + a, z + b), (y + c, z + b), (y + c, z + d), (y + a, z + d)], x0, x1, col, side, kind, .012)
def IconBadgeDragonSlayer():
    m = medal('IconBadgeDragonSlayer', 'g', '#2a0a18', '#8e1f2a', '#c0243a', 3)
    for k in range(9):   # flames behind the head
        a = math.radians(-75 + 150 * k / 8); d = v(0, sn(a), cs(a)); m.shard(v(.13, 0, -.1) + d * .30, v(.15, 0, -.1) + d * (.80 if k % 2 else .68), .12, lambda t, j, p: ramp([(0, '#ff5a1e'), (1, '#ffc23a')], t), 'glow', n=5, flat=.4)
    red = lambda p: mix('#8e1226', '#ff5a3c', .45 + p[2] * .7)
    for s in (1, -1):
        m.tube(curve([(.26, s * .26, .30), (.30, s * .52, .52), (.26, s * .66, .82), (.22, s * .56, 1.12)], 11), [.15 - .0135 * i for i in range(11)], lambda t, j, p: ramp([(0, '#6b4a34'), (.5, '#d9b98a'), (1, '#fff3d2')], t + .06 * (j % 2)), n=7)
        for k, (y, z, L_) in enumerate(((.46, .16, .34), (.42, -.04, .28), (.34, -.22, .22))): m.shard((.22, s * y * .8, z), (.16, s * (y + L_), z + .12 - .05 * k), .085, lambda t, j, p: ramp([(0, '#7a1024'), (1, '#ff9a5a')], t), n=5, flat=.6)
    slab(m, [(-.44, .30), (-.20, .50), (0, .42), (.20, .50), (.44, .30), (.40, -.02), (.25, -.30), (.24, -.56), (.12, -.68), (-.12, -.68), (-.24, -.56), (-.25, -.30), (-.40, -.02)], .12, .40, red, '#6a0f20', bev=.10)
    slab(m, [(-.12, .36), (0, .46), (.12, .36), (.17, -.10), (.21, -.44), (.10, -.58), (-.10, -.58), (-.21, -.44), (-.17, -.10)], .38, .56, lambda p: mix('#c22a30', '#ffa066', .5 + p[2] * .7), '#9a1a28', bev=.07)
    for s in (1, -1):
        slab(m, [(s * .10, .02), (s * .40, .20), (s * .36, .04), (s * .20, -.05)], .40, .47, '#fff27a', '#ffb52a', 'glow', .02)
        slab(m, [(s * .19, .00), (s * .235, .12), (s * .26, .10), (s * .225, -.01)], .46, .485, '#1a0608', '#1a0608', bev=.006)
        slab(m, [(s * .06, .10), (s * .44, .36), (s * .46, .26), (s * .12, .02)], .42, .54, '#6a0f20', '#4a0a18', bev=.03)
        m.ball((.565, s * .085, -.46), .042, '#2a0610', n=6, m=4); m.shard((.42, s * .17, -.55), (.44, s * .16, -.82), .055, '#fff6e0', n=5)
    for k in range(4): m.shard((.52 - .02 * k, 0, -.14 + .15 * k), (.64 - .02 * k, 0, .02 + .17 * k), .055, gold, 'metal', n=4)
    m.gem((.50, 0, .40), .085, '#a8f4ff', '#1e9ad8', axis=(1, 0, .3), h=.5); return m
def hunter(level):
    rim, bg1, bg2, rib = (('b', '#18241c', '#46704a', '#3f8a4c'), ('s', '#131c38', '#3a5a96', '#3a6ad0'), ('g', '#22103a', '#7a3ab0', '#8a35d0'))[level - 1]
    m = medal(f'IconBadgeHunter{level}', rim, bg1, bg2, rib, 10 + level); metal = RIM[rim]
    if level >= 2:   # crossed blades
        for s in (1, -1):
            m.push((.15 + .03 * s, 0, .02), rx=s * 42)
            slab(m, [(-.075, -.35), (.075, -.35), (.085, .80), (0, 1.04), (-.085, .80)], -.02, .07, lambda p: mix('#8fa0bc', '#ffffff', .5 + p[1] * 5), '#5a6a88', 'metal', .035)
            slab(m, [(-.22, -.46), (.22, -.46), (.22, -.35), (-.22, -.35)], -.03, .11, metal(0, 0, v(0, 0, .3)) if callable(metal) else metal, '#7a4c1a', 'metal', .03); m.tube([(.03, 0, -.46), (.03, 0, -.80)], .055, '#4a2a22', n=6); m.ball((.03, 0, -.86), .085, '#ff5a6a' if level == 3 else '#8fd0ff', 'glow', 7, 5); m.pop()
    fur, fur2, eye = (('#4a4f7e', '#9aa0d8', '#ffd84a'), ('#3a3560', '#8a7ad0', '#6af0ff'), ('#2a1a40', '#9a5ad8', '#ff4a5a'))[level - 1]
    m.push((0, 0, .16), sc=(1, .92, .92))
    for s in (1, -1):   # ears, cheek fur
        slab(m, [(s * .16, .28), (s * .50, .72 + .04 * level), (s * .52, .16)], .12, .28, fur2, fur, bev=.05); slab(m, [(s * .27, .30), (s * .44, .56), (s * .45, .24)], .27, .30, '#e88a9a', '#a04a5a', bev=.02)
        for k in range(3): m.shard((.20, s * .36, .10 - .15 * k), (.14, s * (.70 - .08 * k), .02 - .20 * k), .10, lambda t, j, p: ramp([(0, fur), (1, fur2)], t), n=5, flat=.6)
        if level == 3: m.tube(curve([(.26, s * .20, .40), (.36, s * .40, .66), (.32, s * .74, .78), (.26, s * .92, .62)], 10), [.10 - .009 * i for i in range(10)], lambda t, j, p: ramp([(0, '#4a3040'), (1, '#ffe8c0')], t), n=6)
    slab(m, [(-.44, .22), (-.18, .42), (.18, .42), (.44, .22), (.40, -.16), (.18, -.46), (-.18, -.46), (-.40, -.16)], .12, .38, lambda p: mix(fur, fur2, .35 + p[2] * .8), fur, bev=.10)
    slab(m, [(-.09, .20), (.09, .20), (.21, -.14), (.17, -.42), (-.17, -.42), (-.21, -.14)], .36, .54, lambda p: mix(fur2, '#f0eaff', .35), fur2, bev=.06)
    slab(m, [(-.10, -.06), (.10, -.06), (.05, -.17), (-.05, -.17)], .53, .60, '#1a1428', '#1a1428', bev=.02)
    slab(m, [(-.14, -.25), (.14, -.25), (.11, -.38), (-.11, -.38)], .53, .555, '#5a1020', '#5a1020', bev=.01)
    for s in (1, -1):
        slab(m, [(s * .10, .02), (s * .35, .17), (s * .31, .00), (s * .17, -.05)], .38, .45, eye, eye, 'glow', .02); slab(m, [(s * .07, .10), (s * .40, .30), (s * .40, .21), (s * .10, .02)], .39, .50, fur, fur, bev=.025); m.shard((.55, s * .09, -.24), (.56, s * .085, -.42), .04, '#fffaf0', n=5)
    m.pop()
    n = level   # the stars: the thing that tells the three apart
    for k in range(n):
        y = (k - (n - 1) / 2) * .47; z = -.70 + (.0 if n < 3 or k == 1 else .10) - (.04 if n == 3 and k == 1 else 0)
        slab(m, star(.29, .135, 5, (y, z)), .16, .30, '#a8641a', '#7a4410', 'metal', .02); slab(m, star(.235, .108, 5, (y, z)), .28, .40, lambda p: mix('#ffb52a', '#fff2a0', .5 + (p[2] - z) * 2), '#e08a1a', 'glow', .05)
    return m
def IconBadgeHunter1(): return hunter(1)
def IconBadgeHunter2(): return hunter(2)
def IconBadgeHunter3(): return hunter(3)
def IconBadgeDays100():
    m = medal('IconBadgeDays100', 'g', '#ff8a3a', '#ffd46a', '#ff7a2a', 21)
    for k in range(16): a = 2 * PI * k / 16; d = v(0, cs(a), sn(a)); slab(m, [tuple(d[1:] * .30 + v(0, -d[2], d[1])[1:] * .02), tuple(d[1:] * .78 + v(0, -d[2], d[1])[1:] * .09), tuple(d[1:] * .78 - v(0, -d[2], d[1])[1:] * .09)], .11, .15, '#fff0b0', '#ffc24a', 'glow' if k % 2 else 'main', .01)
    m.push((0, 0, -.02), rx=-5)
    slab(m, [(-.60, -.50), (.60, -.50), (.60, .46), (-.60, .46)], .12, .26, '#d8d2c4', '#a89c8a', bev=.04); slab(m, [(-.56, -.44), (.56, -.44), (.56, .46), (-.56, .46)], .25, .34, lambda p: mix('#e8e0d0', '#ffffff', .6 + p[2]), '#c8bca8', bev=.03)
    slab(m, [(-.62, .24), (.62, .24), (.62, .60), (-.62, .60)], .12, .42, lambda p: mix('#c8283a', '#ff6a5a', .5 + (p[2] - .4) * 3), '#8a1a2a', bev=.05)
    for y in (-.34, 0, .34): m.ring((.36, y, .60), .12, .035, silver, 'metal', axis=(0, 1, 0), n=14, k=6)
    for ch, y in (('1', -.40), ('0', -.03), ('0', .33)): digit(m, ch, y, -.10, .27, .46, .33, .42, '#2a3a78', '#141e48', 'main')
    m.pop()
    m.push((.36, .50, -.52)); slab(m, circ(.25, 18), 0, .10, '#2fb86a', '#1a7a48', bev=.03); slab(m, [(-.14, .02), (-.08, .08), (-.03, .02), (.10, .15), (.16, .09), (-.03, -.11)], .09, .15, '#ffffff', '#d0ffe0', 'glow', .01); m.pop()
    return m
def IconBadgeFlags50():
    m = medal('IconBadgeFlags50', 'g', '#123a5a', '#3aa0c8', '#1e8ac0', 31)
    def flag(y, z, rot, H, c1, c2, x, emb=None, dirn=1):
        m.push((x, y, z), rx=rot); m.tube([(0, 0, 0), (0, 0, H)], .042, lambda t, j, p: mix('#6a4630', '#c08a58', (j % 3) / 2), n=7); m.shard((0, 0, H - .02), (0, 0, H + .20), .075, gold, 'metal', n=5)
        N = 7; W = .74; top, bot = H - .06, H - .60
        for i in range(N):
            y0, y1 = dirn * W * i / N, dirn * W * (i + 1) / N; w = lambda q: .09 * sn(q / W * 6.5) * min(1, abs(q) * 5); dz = lambda q: -.04 * sn(abs(q) * 5)
            cut = lambda q: .0 if abs(q) < W - .001 else 0
            for sg in (1, -1): m.face([v(w(y0) + .025 * sg, y0, bot + dz(y0)), v(w(y1) + .025 * sg, y1, bot + dz(y1)), v(w(y1) + .025 * sg, y1, top + dz(y1)), v(w(y0) + .025 * sg, y0, top + dz(y0))], X * sg, mix(c1, c2, .5 + .5 * sn(i * 1.9)))
        if emb: emb(W * dirn / 2, (top + bot) / 2)
        m.pop()
    flag(-.10, -.62, 30, 1.25, '#2f9a4a', '#6ae07a', .16, dirn=-1); flag(.10, -.62, -30, 1.25, '#7a3ac8', '#c08aff', .22, dirn=1)
    flag(-.32, -.66, 0, 1.66, '#e8741a', '#ffc05a', .36, lambda y, z: (slab(m, [(y + p * .27, z + q * .27) for p, q in shield(.84, 1.05, .1)], .08, .14, '#fff6e0', '#c8a878', bev=.03), slab(m, [(y + p * .17, z + .0 + q * .17) for p, q in shield(.84, 1.05, .1)], .13, .17, '#2a5cb8', '#1c3f82', bev=.02)))
    slab(m, [(-.74, -.80), (.74, -.80), (.64, -.36), (-.64, -.36)], .14, .52, lambda p: mix('#c98a2c', '#ffe08a', .5 + p[1] * .5), '#8a5a1a', 'metal', .05)
    for ch, y in (('5', -.19), ('0', .19)): digit(m, ch, y, -.58, .29, .33, .50, .58, '#6a1410', '#3a0a08', 'main')
    return m
def IconBadgeGatherer():
    m = medal('IconBadgeGatherer', 's', '#2a5a34', '#9ad05a', '#4aa83a', 41)
    for k in range(5): a = math.radians(-60 + 30 * k); leaf(m, (sn(a) * .1, .05), (sn(a) * .78, .10 + cs(a) * .74), .26, '#1e6a38', '#8ae05a', x=.15, side=1 if k % 2 else -1)
    # crystals and ore
    for y, z, h, r, c in ((-.36, -.20, .74, .15, ('#1e8ac8', '#a8f4ff')), (-.56, -.26, .46, .11, ('#1e7ab8', '#8fe8ff')), (-.16, -.24, .50, .10, ('#2a9ad8', '#c8fbff'))): m.shard((.24, y, z), (.28, y * 1.15, z + h), r, lambda t, j, p, c=c: mix(c[0], c[1], t * .7 + .25 * (j % 2)), 'glow', n=6)
    m.ball((.24, -.38, -.34), .27, lambda t, j, p: mix('#6a7088', '#b8c0d4', (j % 3) / 2 * .6 + t * .4), n=7, m=4, sc=(.8, 1.2, .8), jitter=.06)
    # logs with rings
    for y, z, x in ((.14, -.46, .30), (.50, -.46, .27), (.32, -.16, .28)):
        slab(m, circ(.185, 14, (y, z)), .10, x + .10, '#a8703e', '#5e3a24', bev=.02); slab(m, circ(.145, 14, (y, z)), x + .09, x + .13, '#f0c88a', '#c89858', bev=.01); slab(m, circ(.085, 12, (y, z)), x + .125, x + .14, '#c08a50', '#a8703e', bev=.005); slab(m, circ(.045, 10, (y, z)), x + .135, x + .15, '#f4d49a', '#c89858', bev=.005)
    # axe stuck in the top log
    m.push((.44, .34, .02), rx=-24); m.tube([(0, 0, -.18), (0, 0, .70)], .045, lambda t, j, p: mix('#7a4a2c', '#d09a62', (j % 3) / 2), n=7)
    slab(m, [(-.10, .02), (.08, .02), (.30, -.12), (.36, .10), (.30, .32), (.08, .20), (-.10, .20)], -.07, .08, lambda p: mix('#8a98b4', '#ffffff', p[1] * 2.6), '#5a6884', 'metal', .04); m.pop()
    slab(m, [(.62, -.60), (.30, -.76), (-.30, -.76), (-.62, -.60), (-.3, -.56), (.3, -.56)], .12, .34, '#3a8a44', '#1e5a30', bev=.04)
    return m
def IconBadgeFriends():
    m = medal('IconBadgeFriends', 'b', '#ff8ab0', '#ffd6a0', '#ff5a8a', 51)
    def pal(y, x, skin, shirt, shirt2, hair, s, z=0):
        slab(m, [(y - .30, z - .70), (y + .30, z - .70), (y + .32, z - .34), (y + .16, z - .20), (y - .16, z - .20), (y - .32, z - .34)], x, x + .22, lambda p: mix(shirt, shirt2, .6 + p[2]), mix(shirt, '#000000', .35), bev=.06)
        m.tube(curve([(x + .12, y - s * .26, z - .34), (x + .16, y - s * .46, z - .10), (x + .16, y - s * .36, z + .30)], 8), .075, lambda t, j, p: C(shirt2) if t < .45 else C(skin), n=7); 
        m.ball((x + .14, y, z + .10), .27, skin, n=12, m=8, sc=(.85, 1, .98))
        for k in range(9): a = math.radians(-100 + 25 * k); m.shard((x + .10, y + sn(a) * .16, z + .18 + cs(a) * .10), (x + .12, y + sn(a) * .34, z + .16 + cs(a) * .34), .11, lambda t, j, p: mix(hair, '#ffffff', .22 * (j % 2)), n=5, flat=.8)
        for e in (1, -1): m.ball((x + .345, y + e * .095, z + .09), .036, '#22182a', n=6, m=5); m.ball((x + .32, y + e * .16, z + .00), .038, '#ff8a8a', n=6, m=4, sc=(.6, 1, .7))
        m.tube(curve([(x + .345, y - .07, z + .00), (x + .365, y, z - .045), (x + .345, y + .07, z + .00)], 6), .016, '#6a2430', n=5)
    pal(-.33, .13, '#ffd0a0', '#2a6ad0', '#6ab0ff', '#7a4426', 1); pal(.33, .16, '#b8784a', '#e86a1e', '#ffb04a', '#2a2036', -1)
    slab(m, star(.26, .11, 5, (0, .60)), .20, .34, lambda p: mix('#ffb52a', '#fff6b0', .5 + (p[2] - .6) * 2), '#e08a1a', 'glow', .05)
    for a in (-60, -25, 25, 60): r = math.radians(a); m.shard((.22, sn(r) * .33, .60 + cs(r) * .33), (.22, sn(r) * .48, .60 + cs(r) * .48), .035, '#ffffff', 'glow', n=4)
    m.push((.40, 0, -.58)); slab(m, heart(.20), 0, .12, '#ff5a7a', '#c8284a', bev=.05); m.pop(); return m
NEW = [IconBadgeDragonSlayer, IconBadgeHunter1, IconBadgeHunter2, IconBadgeHunter3, IconBadgeDays100, IconBadgeFlags50, IconBadgeGatherer, IconBadgeFriends]

def IconOnceLike():
    m = emblem('IconOnceLike', 61); sk = lambda p: mix('#f0a058', '#ffe0a8', .55 + p[2] * .5)
    slab(m, [(-.95, -.78), (-.55, -.78), (-.50, .18), (-.90, .22)], -.26, .30, lambda p: mix('#2a58c8', '#7ab4ff', .6 + p[2] * .6), '#1c3a8a', bev=.08); m.gem((.32, -.72, -.55), .10, '#fff2a0', '#ffb52a', axis=(1, 0, 0), h=.5)
    slab(m, [(-.50, -.66), (.30, -.72), (.44, .10), (-.05, .28), (-.50, .12)], -.24, .24, sk, '#c87a3a', bev=.08)
    m.tube(curve([(.0, -.34, .02), (.0, -.12, .42), (.02, .06, .76), (.02, .06, .98)], 9), [.24, .24, .235, .23, .225, .22, .205, .18, .12], lambda t, j, p: mix('#ec9c54', '#ffe4b0', .3 + t * .5 + .15 * (j % 2)), n=9)
    for k in range(4): z = .16 - .25 * k; w = (.60, .66, .62, .52)[k]; m.tube([(.12, -.02, z), (.16, w * .7, z), (.10, w, z)], [.135, .145, .10], lambda t, j, p, k=k: mix('#ec9c54', '#ffe0a8', .35 + .2 * (j % 2) + .3 * t), n=8)
    for a, q in ((38, 1.05), (66, 1.22), (94, 1.12)): r = math.radians(a); d = v(0, cs(r), sn(r)); m.shard(v(0, .12, .18) + d * q * .72, v(0, .12, .18) + d * q, .055, '#fff2a0', 'glow', n=4)
    return m
def IconOnceDiscord():
    m = emblem('IconOnceDiscord', 62)
    def bubble(y, z, w, h, x, c1, c2, side, tail):
        o = [(y + math.copysign(abs(cs(a)) ** .55, cs(a)) * w, z + math.copysign(abs(sn(a)) ** .55, sn(a)) * h) for a in L(0, 2 * PI, 29)[:-1]]
        slab(m, [(y + tail * w * .25, z - h * .8), (y + tail * w * .85, z - h * .7), (y + tail * w * .95, z - h * 1.55)], x, x + .20, c1, side, bev=.03); slab(m, o, x, x + .26, lambda p: mix(c1, c2, .5 + (p[2] - z)), side, bev=.08)
    bubble(.30, .34, .66, .48, -.22, '#ff7a3a', '#ffc27a', '#b8481a', 1); bubble(-.22, -.20, .78, .54, .10, '#3a5ae0', '#8ab4ff', '#22348a', -1)
    for y in (-.56, -.22, .12): m.ball((.40, y, -.20), .115, '#ffffff', 'glow', n=10, m=6)
    m.push((.10, .66, .52)); slab(m, heart(.22), 0, .14, '#fff0f4', '#ffb0c0', 'glow', .04); m.pop(); return m
def IconOnceInvite():
    m = emblem('IconOnceInvite', 63)
    slab(m, [(-.92, -.62), (.92, -.62), (.92, .50), (-.92, .50)], -.14, .12, '#ffe2b0', '#c89858', bev=.05)
    slab(m, [(-.62, -.10), (.62, -.10), (.62, .92), (-.62, .92)], .08, .16, lambda p: mix('#e8eeff', '#ffffff', p[2]), '#a8b4d8', bev=.03)
    slab(m, star(.30, .135, 5, (0, .54)), .15, .24, lambda p: mix('#ffb52a', '#fff2a0', .5 + (p[2] - .54) * 2), '#e08a1a', 'glow', .04)
    for s in (1, -1): m.face([v(.20, s * .92, -.62), v(.20, s * .92, .46), v(.30, 0, -.14)], X, mix('#f0b868', '#ffe8c0', .4 if s > 0 else .7))
    m.face([v(.21, -.92, -.62), v(.21, .92, -.62), v(.34, .0, -.06)], X, '#ffd08a')
    slab(m, circ(.19, 12, (0, -.10)), .24, .38, '#e83a4a', '#8a1424', bev=.05); slab(m, heart(.13, (0, -.09)), .37, .42, '#ffd0c8', '#ffb0a0', bev=.02)
    m.push((.34, .72, -.50)); slab(m, circ(.34, 18), 0, .14, lambda p: mix('#1ea05a', '#6af0a0', .5 + p[2] * 1.4), '#0f6a3a', bev=.05)
    slab(m, [(-.055, -.19), (.055, -.19), (.055, .19), (-.055, .19)], .13, .20, '#ffffff', '#c8ffe0', 'glow', .015); slab(m, [(-.19, -.055), (.19, -.055), (.19, .055), (-.19, .055)], .13, .20, '#ffffff', '#c8ffe0', 'glow', .015); m.pop(); return m
NEW += [IconOnceLike, IconOnceDiscord, IconOnceInvite]
