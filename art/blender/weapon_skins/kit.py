"""Modelling kit for the RAX weapon skins. Blender axes: +Y = tool forward, +Z = up, X = thickness, grip at the origin.
Every piece is a set of flat shaded triangles with its own colour, sorted in three kinds: main (matte), metal, glow."""
import math, random
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

X = np.array([1.0, 0, 0])

def hexc(h):
    h = h.lstrip('#'); return np.array([int(h[i:i+2], 16) / 255 for i in (0, 2, 4)])
def C(h): return hexc(h) if isinstance(h, str) else np.asarray(h, float)
def mix(a, b, t):
    t = min(1, max(0, t)); return C(a) * (1 - t) + C(b) * t
def ramp(stops, t):
    t = min(1, max(0, t))
    for (a, ca), (b, cb) in zip(stops, stops[1:]):
        if t <= b: return mix(ca, cb, (t - a) / max(1e-6, b - a))
    return C(stops[-1][1])
def v(*a): return np.array(a, float)
def unit(a):
    n = np.linalg.norm(a); return a / n if n > 1e-9 else a

class Model:
    def __init__(s, name, seed=1):
        s.name = name; s.tris = []; s.rng = random.Random(seed); s.M = [np.eye(4)]
    # ---- transform stack
    def push(s, pos=(0, 0, 0), rx=0, ry=0, rz=0, sc=1):
        rx, ry, rz = map(math.radians, (rx, ry, rz))
        def R(ax, a):
            c, q = math.cos(a), math.sin(a); m = np.eye(4); i, j = [(1, 2), (2, 0), (0, 1)][ax]
            m[i, i] = c; m[i, j] = -q; m[j, i] = q; m[j, j] = c; return m
        S = np.eye(4); sc = (sc,) * 3 if np.isscalar(sc) else sc
        for i in range(3): S[i, i] = sc[i]
        T = np.eye(4); T[:3, 3] = pos
        s.M.append(s.M[-1] @ T @ R(2, rz) @ R(1, ry) @ R(0, rx) @ S); return s
    def pop(s): s.M.pop()
    def tri(s, a, b, c, col, kind):
        m = s.M[-1]; P = [m[:3, :3] @ p + m[:3, 3] for p in (a, b, c)]
        if np.linalg.det(m[:3, :3]) < 0: P = [P[0], P[2], P[1]]
        if np.linalg.norm(np.cross(P[1] - P[0], P[2] - P[0])) < 1e-6: return
        s.tris.append((P, np.array(C(col), float), kind))
    def poly(s, pts, col, kind='main'):
        for i in range(1, len(pts) - 1): s.tri(pts[0], pts[i], pts[i + 1], col, kind)
    def face(s, pts, out, col, kind='main'):
        """polygon turned so that it looks along `out`"""
        n = sum(np.cross(pts[i] - pts[0], pts[i + 1] - pts[0]) for i in range(1, len(pts) - 1))
        s.poly(pts if np.dot(n, out) > 0 else pts[::-1], col, kind)
    # ---- closed skin through rings of points (each ring counter clockwise seen from the end it grows to)
    def skin(s, rings, col, kind='main', caps=(True, True), jitter=0.0):
        """col: colour, or f(t along, segment index, face centre) -> colour"""
        rings = [np.asarray(r, float) for r in rings]; k = len(rings[0]); n = len(rings)
        solid = np.mean([r.mean(0) for r in rings], 0)
        quads = []
        for i in range(n - 1):
            for j in range(k):
                j2 = (j + 1) % k
                quads.append((i, j, [rings[i][j], rings[i][j2], rings[i + 1][j2], rings[i + 1][j]]))
        # orientation: signed volume
        vol = 0
        for _, _, q in quads:
            for a, b, c in ((q[0], q[1], q[2]), (q[0], q[2], q[3])): vol += np.dot(a - solid, np.cross(b - solid, c - solid))
        flip = vol < 0
        def shade(t, j, p):
            c = col(t, j, p) if callable(col) else C(col)
            if jitter: c = c * (1 + s.rng.uniform(-jitter, jitter))
            return c
        for i, j, q in quads:
            c = shade((i + .5) / (n - 1), j, sum(q) / 4)
            if flip: q = q[::-1]
            s.tri(q[0], q[1], q[2], c, kind); s.tri(q[0], q[2], q[3], c, kind)
        for end, on in zip((0, n - 1), caps):
            if not on: continue
            r = rings[end]; ctr = r.mean(0)
            if np.max(np.linalg.norm(r - ctr, axis=1)) < 1e-4: continue
            c = shade(end / (n - 1), 0, ctr)
            for j in range(k):
                a, b = r[j], r[(j + 1) % k]
                if (end == 0) != flip: a, b = b, a
                s.tri(ctr, a, b, c, kind)
    # ---- frames along a path; N lies in the YZ plane for planar tools
    @staticmethod
    def frames(pts):
        pts = [np.asarray(p, float) for p in pts]; out = []; B = None
        for i in range(len(pts)):
            T = unit(pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)])
            if B is None:
                B = X if abs(T[0]) < .9 else v(0, 0, 1)
            N = unit(np.cross(B, T)); B = unit(np.cross(T, N)); out.append((pts[i], T, N, B))
        return out
    def tube(s, pts, r, col, kind='main', n=8, flat=1.0, caps=(True, True), twist=0, jitter=0.0, star=0):
        fr = s.frames(pts); m = len(fr); rings = []
        for i, (p, T, N, B) in enumerate(fr):
            t = i / max(1, m - 1); rr = r(t) if callable(r) else (r[i] if hasattr(r, '__len__') else r)
            ring = []
            for j in range(n):
                a = 2 * math.pi * (j + .5) / n + twist * t; q = rr * (1 - star * (j % 2))
                ring.append(p + N * math.cos(a) * q + B * math.sin(a) * q * flat)
            rings.append(ring)
        s.skin(rings, col, kind, caps, jitter)
    # ---- blade: `edge` and `back` widths on each side of the path, bevelled, optional fuller
    def blade(s, pts, edge, back, thick, body, bright, kind='metal', bevel=.45, double=False, jitter=0.0):
        """+N side is the cutting edge. body(t,p)/bright(t,p) or colours."""
        fr = s.frames(pts); m = len(fr); rings = []
        g = lambda q, t, i: q(t) if callable(q) else (q[i] if hasattr(q, '__len__') else q)
        for i, (p, T, N, B) in enumerate(fr):
            t = i / (m - 1); e, b, th = g(edge, t, i), g(back, t, i), g(thick, t, i)
            eb = e * (1 - bevel); bb = b * (1 - bevel) if double else b * .82
            tb = 0 if double else th * .55
            rings.append([p + N * e, p + N * eb + B * th, p - N * bb + B * th, p - N * b + B * tb,
                          p - N * b - B * tb, p - N * bb - B * th, p + N * eb - B * th])
        cf = lambda c, t, p: c(t, p) if callable(c) else C(c)
        def col(t, j, p):
            if j in (0, 6): return cf(bright, t, p)
            if j in (2, 4): return cf(bright, t, p) if double else cf(body, t, p) * .8
            if j == 3: return cf(body, t, p) * .7
            return cf(body, t, p)
        s.skin(rings, col, kind, jitter=jitter)
    # ---- flat plate from an outline in the YZ plane, with a bevelled rim (outline must be star shaped around ctr)
    def plate(s, outline, thick, face, rim, kind='main', inset=.82, ctr=None, puff=1.0):
        o = [v(0, *p) for p in outline]; c = v(0, *ctr) if ctr is not None else sum(o) / len(o)
        inn = [c + (p - c) * inset for p in o]; k = len(o)
        area = sum(np.cross(o[i] - c, o[(i + 1) % k] - c)[0] for i in range(k))
        cf = lambda q, p: q(p) if callable(q) else C(q)
        for sg in (1, -1):
            for i in range(k):
                j = (i + 1) % k
                a, b, ia, ib = o[i], o[j], inn[i] + X * sg * thick, inn[j] + X * sg * thick
                cc = c + X * sg * thick * puff
                fl = (area > 0) == (sg > 0)
                q = [a, b, ib, ia]; t3 = [cc, ia, ib]
                if not fl: q = q[::-1]; t3 = t3[::-1]
                s.poly(q, cf(rim, (a + b) / 2), kind); s.poly(t3, cf(face, (ia + ib + cc) / 3), kind)
    # ---- small solids
    def ball(s, p, r, col, kind='main', n=8, m=5, sc=(1, 1, 1), jitter=0.0):
        p = np.asarray(p, float); rings = []
        for i in range(m + 1):
            a = math.pi * i / m
            rings.append([p + v(math.sin(a) * math.cos(2 * math.pi * (j + .5 * (i % 2)) / n) * r * sc[0],
                                -math.cos(a) * r * sc[1], math.sin(a) * math.sin(2 * math.pi * (j + .5 * (i % 2)) / n) * r * sc[2]) for j in range(n)])
        s.skin(rings, col, kind, (False, False), jitter)
    def shard(s, base, tip, r, col, kind='main', n=6, shoulder=.68, root=.7, jitter=.06, flat=1):
        """crystal: hexagonal prism that swells and ends in an off centre point"""
        base, tip = np.asarray(base, float), np.asarray(tip, float); d = tip - base
        T = unit(d); B = X if abs(T[0]) < .9 else v(0, 0, 1); N = unit(np.cross(B, T)); B = np.cross(T, N)
        ph = s.rng.uniform(0, 1); rings = []
        for t, q in ((0, root), (shoulder * .5, .95), (shoulder, 1), (1, 0)):
            rings.append([base + d * (t - (.10 * (j % 2) if t == shoulder else 0)) + (N * math.cos((j + ph) * 2 * math.pi / n) + B * math.sin((j + ph) * 2 * math.pi / n) * flat) * r * q for j in range(n)])
        s.skin(rings, col, kind, jitter=jitter)
    def gem(s, p, r, light, dark, kind='glow', axis=(1, 0, 0), h=.7, n=6):
        p = np.asarray(p, float); T = unit(np.asarray(axis, float)); U = unit(np.cross(T, v(0, .3, 1))); W = np.cross(T, U)
        rr = lambda q, z: [p + T * z + (U * math.cos(2 * math.pi * j / n) + W * math.sin(2 * math.pi * j / n)) * q for j in range(n)]
        s.skin([rr(r * .55, -r * h), rr(r, -r * h * .2), rr(r, r * h * .2), rr(r * .55, r * h)],
               lambda t, j, q: mix(dark, light, .5 + .5 * math.sin(j * 1.9 + t * 2)), kind)
    def ring(s, p, R, r, col, kind='metal', axis=(0, 1, 0), n=10, k=5, flat=1.0, jitter=0.0):
        p = np.asarray(p, float); T = unit(np.asarray(axis, float)); U = unit(np.cross(T, v(.1, .2, 1))); W = np.cross(T, U)
        rings = []
        for i in range(n + 1):
            a = 2 * math.pi * i / n; D = U * math.cos(a) + W * math.sin(a)
            rings.append([p + D * (R + r * math.cos(2 * math.pi * j / k)) + T * r * flat * math.sin(2 * math.pi * j / k) for j in range(k)])
        s.skin(rings, col, kind, (False, False), jitter)
    def lathe(s, prof, col, kind='metal', n=10, z=lambda y: 0, sx=1.0, jitter=0.0):
        """profile [(y, radius)] around the shaft axis"""
        s.skin([[v(math.cos(2 * math.pi * (j + .5) / n) * r * sx, y, z(y) + math.sin(2 * math.pi * (j + .5) / n) * r) for j in range(n)] for y, r in prof], col, kind, jitter=jitter)
    def wrap(s, y0, y1, r, a, b, turns=9, z=lambda y: 0, kind='main'):
        """leather/cord wound around the grip: overlapping slanted bands"""
        h = (y1 - y0) / turns
        for i in range(turns):
            y = y0 + h * i; rings = []
            for dy, q in ((-.12, .86), (.12, 1.1), (.7, 1.12), (1.06, .9)):
                rings.append([v(math.cos(t) * r * q, y + dy * h + math.sin(t) * h * .28, z(y) + math.sin(t) * r * q) for t in [2 * math.pi * (j + .5) / 8 for j in range(8)]])
            s.skin(rings, a if i % 2 else b, kind, jitter=.05)
    def feather(s, base, tip, w, thick, col, kind='main', bend=.12, side=1, n=6, x=0.0):
        base, tip = np.asarray(base, float), np.asarray(tip, float); d = tip - base; L = np.linalg.norm(d); N = unit(np.cross(X, d)) * side
        pts = [base + d * t + N * bend * L * math.sin(math.pi * t * .9) for t in np.linspace(0, 1, n)]
        W = [w * q for q in (np.interp(np.linspace(0, 1, n), [0, .25, .6, .85, 1], [.45, .9, 1, .72, .02]))]
        rings = []
        for i, (p, T, NN, B) in enumerate(s.frames(pts)):
            t = i / (n - 1); th = thick * (1 - .75 * t); p = p + X * x * (1 - t * .3)
            rings.append([p + NN * W[i], p + B * th, p - NN * W[i] * .8, p - B * th])
        s.skin(rings, lambda t, j, p: col(t) * (1.0 if j in (0, 3) else .86), kind, jitter=.03)
    # ---- ambient occlusion baked in the face colours
    def bake(s, rays=40, dist=1.1, strength=.62):
        vs, fs = [], []
        for P, _, _ in s.tris:
            fs.append((len(vs), len(vs) + 1, len(vs) + 2)); vs += [Vector(p) for p in P]
        tree = BVHTree.FromPolygons(vs, fs); rng = random.Random(7); dirs = []
        while len(dirs) < rays:
            d = Vector((rng.gauss(0, 1), rng.gauss(0, 1), rng.gauss(0, 1))); dirs.append(d.normalized())
        out = []
        for P, c, kind in s.tris:
            if kind == 'glow': out.append((P, np.clip(c, 0, 1), kind)); continue
            n = Vector(np.cross(P[1] - P[0], P[2] - P[0])).normalized(); o = Vector(sum(P) / 3) + n * .012; hit = 0
            for d in dirs:
                if d.dot(n) < 0: d = -d
                h = tree.ray_cast(o, d, dist)
                if h[0] is not None: hit += (1 - h[3] / dist) * 1.0
            ao = 1 - strength * min(1, 1.55 * hit / rays)
            out.append((P, np.clip(c * (v(1, 1, 1) * ao + v(.0, .01, .05) * (1 - ao)), 0, 1), kind))
        s.tris = out; return s
