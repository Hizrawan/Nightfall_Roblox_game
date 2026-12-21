#!/usr/bin/env python3
"""Raptor Lizard monster builder for Roblox (RAX).

Builds the whole asset from code in Blender 5.x:
  * organic body (lofts -> voxel remesh -> decimated game mesh)
  * jaw, teeth, amber eyes, crimson crest/dorsal blades, fingers, claws, toes, sickle claws
  * 30-bone armature (29 deform) with skin weights and rigid detail weights
  * baked 2K PBR maps (Color / Normal / Roughness) from procedural vertex paint + scale bump
  * 12 animation clips (Idle, Walk, Run, Attack, Bite, ClawSlash, TailWhip, Roar, Charge, Leap, Hurt, Death)
  * FBX (12 takes), GLB, .blend, PNG textures, export manifest and Cycles preview renders

Usage (from repo root):
    blender -b --factory-startup -P art/blender/raptor_lizard/build_raptor.py -- --run
    blender -b --factory-startup -P art/blender/raptor_lizard/build_raptor.py -- --run --fast
    blender -b --factory-startup -P art/blender/raptor_lizard/build_raptor.py -- --anim-test --clips Idle,Walk --preview /tmp/anim
    blender -b --factory-startup -P art/blender/raptor_lizard/build_raptor.py -- --pose-test --preview /tmp/pose

Extra flags: --no-anim --no-export --no-bake --cs 2048 --ns 2048 --preview DIR.
--run takes ~2 minutes (2048 bake + 4 Cycles previews); --no-bake skips the texture bake.

Coordinates: 1 Blender unit = 1 Roblox stud, forward = -Y, up = +Z, origin at ground centre.
Target size: ~25 studs long, ~15 studs tall = 3x WildBoar (8.33) / NightStalker (8.22).
"""
import bpy
import bmesh
import math
import os
import sys
import json
import time
import random
import zlib
import struct
import numpy as np
from mathutils import Vector, Matrix, Euler, Quaternion, noise

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
ASSETS = os.path.join(ROOT, "assets", "monsters")
PREVIEWS = os.path.join(ASSETS, "previews")
WORK = "/tmp/opencode/raptor"
os.makedirs(ASSETS, exist_ok=True)
os.makedirs(PREVIEWS, exist_ok=True)
os.makedirs(WORK, exist_ok=True)

CLI = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def arg_value(flag, default=None):
    if flag in CLI:
        i = CLI.index(flag)
        if i + 1 < len(CLI):
            return CLI[i + 1]
    return default


FAST = "--fast" in CLI
NO_ANIM = "--no-anim" in CLI
NO_EXPORT = "--no-export" in CLI
NO_BAKE = FAST or "--no-bake" in CLI
PREVIEW_DIR = arg_value("--preview", "")
FINAL = "--final" in CLI or not FAST
T0 = time.time()


def log(*a):
    print("[raptor]", *a, flush=True)


# ------------------------------------------------------------------------------------------------
# Palette (sRGB 0-255 -> linear, so baked ColorMap looks like these values)
# ------------------------------------------------------------------------------------------------
def srgb(c):
    def f(v):
        v = v / 255.0
        return v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return (f(c[0]), f(c[1]), f(c[2]))


SKIN_MID = srgb((106, 108, 116))
SKIN_TOP = srgb((70, 72, 82))
SKIN_DEEP = srgb((47, 48, 58))
SKIN_LIGHT = srgb((160, 148, 134))
SKIN_LIGHT2 = srgb((124, 113, 102))
CRIMSON = srgb((168, 34, 42))
CRIMSON_DARK = srgb((101, 19, 27))
CRIMSON_BRIGHT = srgb((204, 52, 55))
EYE_AMBER = srgb((255, 188, 42))
EYE_DARK = srgb((52, 28, 12))
PUPIL = srgb((8, 6, 6))
TOOTH = srgb((224, 214, 188))
TOOTH_ROOT = srgb((145, 108, 92))
CLAW_DARK = srgb((38, 33, 35))
CLAW_TIP = srgb((94, 84, 77))
MOUTH_DARK = srgb((61, 16, 21))
TONGUE = srgb((158, 54, 65))
NOSTRIL = srgb((24, 20, 22))


def mixc(a, b, t):
    t = max(0.0, min(1.0, t))
    return (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t)


def scale_c(a, k):
    return (max(0.0, a[0] * k), max(0.0, a[1] * k), max(0.0, a[2] * k))


def smoothstep(a, b, x):
    if a == b:
        return 0.0 if x < a else 1.0
    t = max(0.0, min(1.0, (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def nz(x, y, z):
    return noise.noise(Vector((x, y, z)))


# ------------------------------------------------------------------------------------------------
# Scene / mesh helpers
# ------------------------------------------------------------------------------------------------
def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    sc = bpy.context.scene
    sc.unit_settings.system = "METRIC"
    sc.unit_settings.scale_length = 1.0
    sc.render.fps = 30
    return sc


def new_obj(name, verts, faces, cols=None, roughs=None, group=None, mat=None, flat=False, smooth=True, bump=0.55):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in verts], [], faces)
    me.update()
    for p in me.polygons:
        p.use_smooth = (not flat) and smooth
    col = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    rgh = me.color_attributes.new("Rgh", "FLOAT_COLOR", "POINT")
    bmp = me.color_attributes.new("Bump", "FLOAT_COLOR", "POINT")
    if cols is None:
        cols = [SKIN_MID] * len(verts)
    if roughs is None:
        roughs = [0.72] * len(verts)
    for i in range(len(verts)):
        c = cols[i]
        col.data[i].color = (c[0], c[1], c[2], 1.0)
        r = roughs[i] if not isinstance(roughs, (int, float)) else roughs
        rgh.data[i].color = (r, r, r, 1.0)
        bmp.data[i].color = (bump, bump, bump, 1.0)
    me.color_attributes.active_color = col
    me.color_attributes.render_color_index = 0
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    if group:
        vg = ob.vertex_groups.new(name=group)
        vg.add(list(range(len(verts))), 1.0, "REPLACE")
    if mat:
        me.materials.append(mat)
    return ob


def loft_data(centers, radii, sides=14, exp=1.0, tip_cap=False):
    """Elliptical/superelliptical loft along a polyline. rx = lateral (X-ish), rz = thickness."""
    n = len(centers)
    pts = [Vector(c) for c in centers]
    verts, faces = [], []
    for i in range(n):
        if i == 0:
            T = (pts[1] - pts[0]).normalized()
        elif i == n - 1:
            T = (pts[-1] - pts[-2]).normalized()
        else:
            T = (pts[i + 1] - pts[i - 1]).normalized()
        B = Vector((1, 0, 0)) - T * T.x
        if B.length < 1e-4:
            B = Vector((0, 1, 0))
        B.normalize()
        N = B.cross(T).normalized()
        rx, rz = radii[i]
        for k in range(sides):
            a = 2 * math.pi * k / sides
            c, s = math.cos(a), math.sin(a)
            if exp != 1.0:
                c = math.copysign(abs(c) ** exp, c)
                s = math.copysign(abs(s) ** exp, s)
            verts.append(pts[i] + B * (rx * c) + N * (rz * s))
    for i in range(n - 1):
        for k in range(sides):
            a = i * sides + k
            b = i * sides + (k + 1) % sides
            c = (i + 1) * sides + (k + 1) % sides
            d = (i + 1) * sides + k
            faces.append((a, b, c, d))
    # caps
    if tip_cap:
        tip = len(verts)
        verts.append(pts[-1] + (pts[-1] - pts[-2]).normalized() * 0.02)
        base = (n - 1) * sides
        for k in range(sides):
            faces.append((tip, base + k, base + (k + 1) % sides))
    else:
        c1 = len(verts)
        verts.append(pts[-1] + (pts[-1] - pts[-2]).normalized() * 0.08)
        base = (n - 1) * sides
        for k in range(sides):
            faces.append((c1, base + k, base + (k + 1) % sides))
    c0 = len(verts)
    verts.append(pts[0] - (pts[1] - pts[0]).normalized() * 0.08)
    for k in range(sides):
        faces.append((c0, (k + 1) % sides, k))
    return verts, faces


def loft_obj(name, centers, radii, sides=14, exp=1.0, **kw):
    v, f = loft_data(centers, radii, sides=sides, exp=exp)
    return new_obj(name, v, f, **kw)


def ellipsoid_data(center, scale, rot=(0, 0, 0), segs=12, rings=8):
    me = bpy.data.meshes.new("tmp")
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segs, v_segments=rings, radius=1.0)
    mat = Matrix.Translation(Vector(center)) @ Euler(rot).to_matrix().to_4x4() @ Matrix.Diagonal(Vector((*scale, 1)))
    bmesh.ops.transform(bm, matrix=mat, verts=bm.verts)
    bm.to_mesh(me)
    bm.free()
    verts = [v.co.copy() for v in me.vertices]
    faces = [tuple(p.vertices) for p in me.polygons]
    bpy.data.meshes.remove(me)
    return verts, faces


def ellipsoid_obj(name, center, scale, rot=(0, 0, 0), segs=12, rings=8, **kw):
    v, f = ellipsoid_data(center, scale, rot, segs, rings)
    return new_obj(name, v, f, **kw)


def bezier(p0, p1, p2, t):
    return p0 * (1 - t) ** 2 + p1 * (2 * t * (1 - t)) + p2 * (t * t)


# ------------------------------------------------------------------------------------------------
# Geometry constants (studs) - see docs/RAPTOR_LIZARD.md
# ------------------------------------------------------------------------------------------------
SPINE = [
    ((0, 14.00, 9.35), (0.10, 0.12)),
    ((0, 13.45, 8.85), (0.28, 0.36)),
    ((0, 12.50, 8.05), (0.48, 0.58)),
    ((0, 11.25, 7.20), (0.72, 0.85)),
    ((0, 9.75, 6.66), (0.93, 1.06)),
    ((0, 8.15, 6.32), (1.14, 1.30)),
    ((0, 6.45, 6.24), (1.34, 1.56)),
    ((0, 4.70, 6.55), (1.64, 1.90)),
    ((0, 3.20, 7.10), (1.98, 2.26)),
    ((0, 2.00, 7.55), (2.27, 2.48)),
    ((0, 0.50, 7.90), (2.18, 2.34)),
    ((0, -0.80, 8.12), (2.10, 2.30)),
    ((0, -2.10, 8.35), (2.52, 2.78)),
    ((0, -3.30, 8.65), (2.58, 2.90)),
    ((0, -4.25, 9.15), (2.05, 2.25)),
    ((0, -4.80, 9.95), (1.64, 1.80)),
    ((0, -5.35, 10.75), (1.44, 1.52)),
    ((0, -5.95, 11.35), (1.42, 1.48)),
    ((0, -6.55, 11.65), (1.52, 1.52)),
]

SKULL = [
    ((0, -6.35, 11.66), (1.54, 1.54)),
    ((0, -6.95, 11.76), (1.76, 1.70)),
    ((0, -7.55, 11.82), (1.70, 1.68)),
    ((0, -8.12, 11.68), (1.50, 1.46)),
    ((0, -8.80, 11.48), (1.30, 1.22)),
    ((0, -9.50, 11.30), (1.14, 1.02)),
    ((0, -10.10, 11.16), (1.00, 0.86)),
    ((0, -10.58, 11.08), (0.80, 0.68)),
    ((0, -10.84, 11.04), (0.36, 0.36)),
]

ARM = [
    ((1.95, -3.65, 8.50), (0.95, 0.95)),
    ((2.50, -3.95, 7.86), (0.92, 0.92)),
    ((2.92, -4.33, 7.30), (0.76, 0.78)),
    ((3.08, -4.66, 6.86), (0.64, 0.66)),
    ((3.00, -5.20, 6.58), (0.77, 0.77)),
    ((2.83, -5.78, 6.40), (0.60, 0.60)),
    ((2.65, -6.20, 6.28), (0.48, 0.48)),
    ((2.45, -6.95, 6.10), (0.62, 0.54)),
]

LEG = [
    ((1.75, 1.50, 7.55), (1.42, 1.45)),
    ((2.02, 0.85, 6.65), (1.28, 1.36)),
    ((2.26, 0.15, 5.85), (1.04, 1.12)),
    ((2.36, -0.82, 5.22), (0.74, 0.80)),
    ((2.40, -0.15, 4.75), (0.88, 0.92)),
    ((2.36, 0.62, 4.12), (0.70, 0.68)),
    ((2.32, 1.25, 3.45), (0.52, 0.54)),
    ((2.27, 0.90, 2.55), (0.47, 0.49)),
    ((2.25, 0.40, 1.70), (0.47, 0.49)),
    ((2.25, -0.05, 1.00), (0.62, 0.57)),
    ((2.25, -0.42, 0.62), (0.88, 0.55)),
]


def mirror_pts(points, sx):
    return [(sx * x, y, z) for (x, y, z) in points]


# ------------------------------------------------------------------------------------------------
# Paint: body palette + jagged crimson war paint
# ------------------------------------------------------------------------------------------------
def band_mask(y, z, pts, hw, seed=0.0, wobble=0.28):
    dmin = 1e9
    for i in range(len(pts) - 1):
        y0, z0 = pts[i]
        y1, z1 = pts[i + 1]
        dy, dz = y1 - y0, z1 - z0
        L2 = dy * dy + dz * dz
        t = max(0.0, min(1.0, ((y - y0) * dy + (z - z0) * dz) / L2)) if L2 > 1e-9 else 0.0
        py, pz = y0 + dy * t, z0 + dz * t
        d = math.hypot(y - py, z - pz)
        if d < dmin:
            dmin = d
    n1 = nz(y * 1.9, z * 1.9, 11.3 + seed)
    n2 = nz(y * 5.7, z * 5.7, 27.1 + seed)
    edge = hw * (1.0 + wobble * n1) + 0.09 * n2
    return 1.0 - smoothstep(edge - 0.07, edge + 0.04, dmin)


BACK_ZIG = [(-4.05, 10.72), (-3.45, 9.92), (-3.05, 10.45), (-2.35, 9.56), (-1.85, 10.30),
            (-1.05, 9.66), (-0.45, 10.28), (0.35, 9.95), (0.98, 10.22)]
FLANK_SLASHES = [
    [(-3.25, 9.55), (-2.62, 8.86), (-1.98, 8.64)],
    [(-1.45, 9.52), (-0.86, 8.55), (-0.16, 8.55)],
    [(0.25, 9.45), (0.76, 8.76), (1.28, 8.62)],
]
THIGH_SLASHES = [
    [(1.92, 7.62), (1.26, 7.16), (0.86, 6.46), (1.06, 5.86)],
    [(0.46, 7.66), (-0.10, 7.02), (-0.46, 6.26)],
    [(-0.68, 7.28), (-0.96, 6.76)],
]
ARM_SLASHES = [
    [(-4.75, 8.06), (-4.26, 7.66), (-4.04, 7.10)],
    [(-5.56, 6.86), (-5.16, 6.50)],
]
TAIL_RINGS = [
    [(4.10, 5.60), (4.45, 6.60), (4.18, 7.62)],
    [(6.10, 5.50), (6.42, 6.40), (6.14, 7.46)],
    [(8.15, 5.70), (8.42, 6.55), (8.18, 7.40)],
    [(10.05, 6.25), (10.26, 7.00), (10.04, 7.70)],
    [(11.76, 7.25), (11.92, 7.90), (11.74, 8.52)],
]
TAIL_TOP = [(2.60, 8.82), (3.80, 8.40), (5.20, 8.05), (6.80, 7.84), (8.40, 7.72),
            (10.00, 7.84), (11.50, 8.24), (12.80, 8.92)]
FACE_SNOUT = [(-10.56, 11.44), (-9.96, 11.62), (-9.36, 11.76), (-8.76, 11.96),
              (-8.20, 12.08), (-7.62, 12.36), (-7.12, 12.46)]
FACE_EYE = [(-8.18, 11.82), (-7.72, 11.46), (-7.16, 11.28), (-6.66, 11.56), (-6.24, 11.96)]
FACE_CHEEK = [(-6.96, 11.42), (-6.36, 11.16), (-5.90, 11.46)]
NECK_WASH = [(-5.60, 12.22), (-4.92, 11.72), (-4.36, 11.46)]


def war_paint(p, n):
    ax = abs(p.x)
    y, z = p.y, p.z
    m = 0.0
    # torso zigzag + flank slashes
    if -4.4 < y < 1.4 and z > 7.8 and n.z > -0.45:
        m = max(m, band_mask(y, z, BACK_ZIG, 0.20, 1.0))
        if ax > 1.05 and z > 8.35:
            for i, s in enumerate(FLANK_SLASHES):
                m = max(m, band_mask(y, z, s, 0.19, 2.0 + i))
    # thighs
    if ax > 1.22 and -1.5 < y < 2.35 and 4.95 < z < 8.25 and n.z > -0.5:
        for i, s in enumerate(THIGH_SLASHES):
            m = max(m, band_mask(y, z, s, 0.20, 5.0 + i))
    # arms
    if ax > 2.28 and -5.9 < y < -3.55 and 6.45 < z < 8.5:
        for i, s in enumerate(ARM_SLASHES):
            m = max(m, band_mask(y, z, s, 0.18, 8.0 + i))
    # tail
    if y > 2.75 and n.z > -0.25:
        if n.z > 0.05:
            m = max(m, band_mask(y, z, TAIL_TOP, 0.23, 10.0) * smoothstep(0.0, 0.35, n.z))
        if y > 3.4:
            for i, s in enumerate(TAIL_RINGS):
                m = max(m, band_mask(y, z, s, 0.19, 12.0 + i))
    # head
    if y < -6.0 and z > 10.75:
        if z > 11.05 and ax < 1.75:
            m = max(m, band_mask(y, z, FACE_SNOUT, 0.20, 16.0))
        if ax > 0.55 and y < -6.05:
            m = max(m, band_mask(y, z, FACE_EYE, 0.24, 17.0))
            m = max(m, band_mask(y, z, FACE_CHEEK, 0.18, 18.0) * 0.95)
    # neck crest-base wash
    if -6.05 < y < -4.05 and 10.85 < z < 12.7 and n.z > 0.0:
        m = max(m, 0.85 * band_mask(y, z, NECK_WASH, 0.30, 19.0) * smoothstep(-0.05, 0.35, n.z))
    # soften underside
    m *= smoothstep(-0.62, -0.12, n.z)
    return max(0.0, min(1.0, m))


def skin_color(p, n, jaw=False):
    ax = abs(p.x)
    y, z = p.y, p.z
    sign = 1.0 if p.x >= 0 else -1.0
    dorsal = smoothstep(0.0, 0.8, n.z)
    under = smoothstep(0.08, -0.7, n.z)
    # pale throat / chest / belly front
    if -7.0 < y < 1.8:
        front = smoothstep(0.05, -0.75, n.y) * smoothstep(10.4, 8.1, z)
        under = max(under, 0.9 * front)
    # inner limbs
    if ax > 0.85 and z < 8.45:
        inner = smoothstep(0.15, -0.7, n.x * sign)
        if z < 8.2:
            under = max(under, 0.72 * inner)
    col = mixc(SKIN_MID, SKIN_TOP, 0.62 * dorsal)
    col = mixc(col, SKIN_LIGHT2, 0.80 * under)
    col = mixc(col, SKIN_LIGHT, 0.42 * smoothstep(0.55, 1.0, under))
    # lower legs & wrists slightly darker
    limb_dark = smoothstep(4.6, 1.2, z) * smoothstep(0.55, 0.0, under)
    col = mixc(col, SKIN_TOP, 0.38 * limb_dark)
    # subtle mottling
    v = 1.0 + 0.09 * nz(p.x * 1.35, p.y * 1.35, p.z * 1.35) + 0.045 * nz(p.x * 3.8, p.y * 3.8, p.z * 3.8 + 5)
    col = scale_c(col, v)
    # dark dorsal line along the spine / tail top
    if n.z > 0.45 and y > -5.2:
        col = mixc(col, SKIN_DEEP, 0.35 * smoothstep(0.45, 0.9, n.z))
    m = war_paint(p, n)
    if jaw:
        m = 0.0
        if ax > 0.35 and 9.2 < z < 10.7:
            m = max(m, band_mask(y, z, [(-8.7, 9.92), (-8.05, 10.12), (-7.35, 10.22)], 0.15, 21.0) * 0.8)
    if m > 0.002:
        red = mixc(CRIMSON_DARK, CRIMSON, 0.55 + 0.25 * nz(y * 2.2, z * 2.2, 4.0))
        red = mixc(red, CRIMSON_BRIGHT, 0.35 * smoothstep(0.2, 0.9, n.z))
        col = mixc(col, scale_c(red, 1.0 + 0.08 * nz(p.x * 2.5, y * 2.5, z * 2.5 + 9)), m * 0.93)
    return col


def body_roughness(p, n):
    # slightly glossier on the back/crest, matte on belly & limbs
    return 0.74 - 0.10 * smoothstep(0.2, 0.9, n.z) + 0.06 * smoothstep(0.1, -0.7, n.z)


# ------------------------------------------------------------------------------------------------
# Build organic base body
# ------------------------------------------------------------------------------------------------
def build_body_base(mat_body=None):
    parts = []
    parts.append(loft_obj("spine", [a for a, _ in SPINE], [b for _, b in SPINE], sides=18))
    parts.append(loft_obj("skull", [a for a, _ in SKULL], [b for _, b in SKULL], sides=18, exp=0.82))
    for sx in (1, -1):
        # brow ridges, jaw muscle, shoulder, hip, thigh, calf
        parts.append(ellipsoid_obj("brow", (sx * 1.20, -7.72, 12.30), (0.74, 1.18, 0.34), rot=(math.radians(-7), 0, sx * math.radians(-6))))
        parts.append(ellipsoid_obj("jawmuscle", (sx * 1.26, -6.92, 11.12), (0.58, 0.92, 0.80)))
        parts.append(ellipsoid_obj("scap", (sx * 1.55, -2.75, 9.95), (0.62, 1.55, 0.52), rot=(math.radians(10), 0, 0)))
        parts.append(ellipsoid_obj("thighm", (sx * 2.08, 0.75, 6.50), (1.34, 1.88, 1.76)))
        parts.append(ellipsoid_obj("calfm", (sx * 2.42, 0.68, 4.36), (0.70, 1.06, 1.06), rot=(math.radians(-15), 0, 0)))
        arm = [(sx * x, y, z) for (x, y, z) in [(p[0], p[1], p[2]) for p, _ in ARM]]
        parts.append(loft_obj("arm", arm, [r for _, r in ARM], sides=14))
        leg = [(sx * x, y, z) for (x, y, z) in [(p[0], p[1], p[2]) for p, _ in LEG]]
        parts.append(loft_obj("leg", leg, [r for _, r in LEG], sides=14))
    bpy.ops.object.select_all(action="DESELECT")
    for ob in parts:
        ob.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    body = bpy.context.view_layer.objects.active
    body.name = "RaptorBody"

    mod = body.modifiers.new("Remesh", "REMESH")
    mod.mode = "VOXEL"
    mod.voxel_size = 0.105
    mod.use_smooth_shade = True
    bpy.ops.object.modifier_apply(modifier=mod.name)
    mod = body.modifiers.new("Smooth", "SMOOTH")
    mod.factor = 0.55
    mod.iterations = 5
    bpy.ops.object.modifier_apply(modifier=mod.name)

    me = body.data
    me.calc_loop_triangles()
    tri = len(me.loop_triangles)
    target = 13200
    if tri > target:
        mod = body.modifiers.new("Dec", "DECIMATE")
        mod.ratio = target / tri
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)
    mod = body.modifiers.new("Smooth2", "SMOOTH")
    mod.factor = 0.4
    mod.iterations = 1
    bpy.ops.object.modifier_apply(modifier=mod.name)
    me = body.data
    for p in me.polygons:
        p.use_smooth = True
    me.update()

    # vertex colours from normals
    normals = [me.vertex_normals[i].vector.copy() for i in range(len(me.vertices))]
    cols, rgh = [], []
    for i, v in enumerate(me.vertices):
        c = skin_color(v.co, normals[i])
        cols.append(c)
        rgh.append(body_roughness(v.co, normals[i]))
    col = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT")
    rgh_a = me.color_attributes.new("Rgh", "FLOAT_COLOR", "POINT")
    bmp = me.color_attributes.new("Bump", "FLOAT_COLOR", "POINT")
    for i in range(len(me.vertices)):
        col.data[i].color = (*cols[i], 1.0)
        rgh_a.data[i].color = (rgh[i], rgh[i], rgh[i], 1.0)
        bmp.data[i].color = (1.0, 1.0, 1.0, 1.0)
    me.color_attributes.active_color = col
    me.color_attributes.render_color_index = 0
    me.calc_loop_triangles()
    log("body tris", len(me.loop_triangles), "verts", len(me.vertices))
    return body


# ------------------------------------------------------------------------------------------------
# Jaw, mouth, teeth, eyes, nostrils
# ------------------------------------------------------------------------------------------------
JAW_CENTERS = [
    ((0, -6.55, 10.33), (1.38, 0.62)),
    ((0, -7.15, 10.20), (1.46, 0.60)),
    ((0, -7.85, 10.10), (1.38, 0.54)),
    ((0, -8.55, 9.98), (1.20, 0.46)),
    ((0, -9.25, 9.86), (1.00, 0.38)),
    ((0, -9.90, 9.77), (0.82, 0.30)),
    ((0, -10.34, 9.74), (0.60, 0.22)),
    ((0, -10.54, 9.76), (0.26, 0.11)),
]


def handle_color_surface(centers, radii, sides, exp, color_fn, rough_fn=None, caps=True):
    """Return verts, faces, cols, roughs for a loft with caps (matching loft_data ordering)."""
    v, f = loft_data(centers, radii, sides=sides, exp=exp)
    # compute vertex normals numerically from geometry via accumulator
    normals = [Vector((0, 0, 0)) for _ in v]
    for face in f:
        a, b, c = v[face[0]], v[face[1]], v[face[2]]
        nrm = (b - a).cross(c - a)
        for idx in face:
            normals[idx] += nrm
    cols, roughs = [], []
    for i, p in enumerate(v):
        n = normals[i].normalized() if normals[i].length > 1e-9 else Vector((0, 0, 1))
        cols.append(color_fn(i, p, n))
        roughs.append(rough_fn(p, n) if rough_fn else 0.55)
    return v, f, cols, roughs


def jaw_colors(i, p, n):
    under = smoothstep(-0.05, 0.75, -n.z)
    col = mixc(SKIN_TOP, SKIN_MID, 0.4 + 0.25 * nz(p.x * 2, p.y * 2, p.z * 2))
    col = mixc(col, SKIN_LIGHT2, 0.85 * under)
    col = mixc(col, SKIN_LIGHT, 0.35 * smoothstep(0.6, 1.0, under))
    col = mixc(col, SKIN_DEEP, 0.35 * smoothstep(0.25, 0.85, n.z))
    # crimson cheek slash on each side
    if 9.2 < p.z < 10.7 and p.x * (1 if p.x >= 0 else -1) > 0.4:
        m = band_mask(p.y, p.z, [(-8.72, 9.92), (-8.05, 10.12), (-7.35, 10.24)], 0.15, 21.0) * smoothstep(0.0, 0.45, abs(n.x))
        col = mixc(col, CRIMSON, 0.85 * m)
    # dark inner lip along the top edge
    lip = smoothstep(0.55, 0.92, n.z) * (1.0 if abs(p.x) < 1.2 else 0.0)
    col = mixc(col, MOUTH_DARK, 0.35 * lip)
    return scale_c(col, 1.0 + 0.06 * nz(p.x * 3, p.y * 3, p.z * 3))


def make_teeth(parts):
    """Upper teeth (Head) and lower teeth (Jaw). Returns nothing, appends objects."""
    def tooth(base, direction, length, radius, curve, color_tip, color_root, group, seed):
        direction = Vector(direction).normalized()
        # quadratic bend toward `curve`
        p0 = Vector(base)
        p2 = p0 + direction * length + Vector(curve)
        p1 = p0 + direction * (length * 0.55) + Vector(curve) * 0.15
        ts = [0.0, 0.34, 0.68, 0.90]
        radii_r = [radius, radius * 0.82, radius * 0.52, radius * 0.22]
        vers, faces = [], []
        sides = 5
        for j, t in enumerate(ts):
            c = bezier(p0, p1, p2, t)
            T = (bezier(p0, p1, p2, min(1, t + 0.05)) - bezier(p0, p1, p2, max(0, t - 0.05))).normalized()
            B = Vector((1, 0, 0)) - T * T.x
            if B.length < 1e-4:
                B = Vector((0, 1, 0))
            B.normalize()
            N = B.cross(T).normalized()
            r = radii_r[j] * (0.9 + 0.2 * random.random())
            for k in range(sides):
                a = 2 * math.pi * k / sides + seed
                vers.append(c + B * (r * math.cos(a)) + N * (r * 0.82 * math.sin(a)))
        tip = len(vers)
        vers.append(bezier(p0, p1, p2, 1.0))
        for j in range(len(ts) - 1):
            for k in range(sides):
                a = j * sides + k
                b = j * sides + (k + 1) % sides
                c = (j + 1) * sides + (k + 1) % sides
                d = (j + 1) * sides + k
                faces.append((a, b, c, d))
        last = (len(ts) - 1) * sides
        for k in range(sides):
            faces.append((tip, last + k, last + (k + 1) % sides))
        # base fan
        bc = len(vers)
        vers.append(p0 - direction * 0.05)
        for k in range(sides):
            faces.append((bc, (k + 1) % sides, k))
        cols = []
        for j, t in enumerate(ts):
            c = mixc(color_root, color_tip, smoothstep(0.05, 0.75, t))
            cols += [c] * sides
        cols += [color_tip, color_root]
        return new_obj("tooth", vers, faces, cols=cols, roughs=0.38, group=group, flat=True)

    def interp_z(centers, y):
        for i in range(len(centers) - 1):
            y0, z0 = centers[i][0][1], centers[i][0][2]
            y1, z1 = centers[i + 1][0][1], centers[i + 1][0][2]
            if y1 <= y <= y0 or y0 <= y <= y1:
                t = (y - y0) / (y1 - y0)
                return z0 + (z1 - z0) * t, centers[i][1][0] + (centers[i + 1][1][0] - centers[i][1][0]) * t, \
                       centers[i][1][1] + (centers[i + 1][1][1] - centers[i][1][1]) * t
        return centers[-1][0][2], centers[-1][1][0], centers[-1][1][1]

    # upper jaw: lower edge of the skull
    upper_y = [-10.48, -10.18, -9.86, -9.54, -9.22, -8.90, -8.58, -8.28, -8.00, -7.76]
    upper_len = [0.62, 0.46, 0.68, 0.48, 0.66, 0.50, 0.62, 0.46, 0.52, 0.40]
    for sx in (1, -1):
        for i, y in enumerate(upper_y):
            zc, rx, rz = interp_z(SKULL, y)
            bottom = zc - rz
            x = sx * max(0.22, rx * 0.84)
            z = bottom + 0.16
            base = (x, y, z)
            direction = (sx * 0.08, -0.06, -1.0)
            parts.append(tooth(base, direction, upper_len[i], 0.135 + 0.03 * (i % 3 == 0), (sx * 0.05, -0.05, 0.0),
                               TOOTH, TOOTH_ROOT, "Head", i * 0.7 + sx))
    lower_y = [-10.32, -10.02, -9.72, -9.42, -9.12, -8.82, -8.52, -8.22, -7.94]
    lower_len = [0.44, 0.60, 0.42, 0.58, 0.44, 0.56, 0.40, 0.48, 0.34]
    for sx in (1, -1):
        for i, y in enumerate(lower_y):
            zc, rx, rz = interp_z(JAW_CENTERS, y)
            top = zc + rz
            x = sx * max(0.20, rx * 0.76)
            base = (x, y, top - 0.14)
            direction = (sx * 0.05, 0.02, 1.0)
            parts.append(tooth(base, direction, lower_len[i], 0.12 + 0.025 * (i % 2 == 0), (sx * 0.04, 0.05, 0.0),
                               mixc(TOOTH, TOOTH_ROOT, 0.15), TOOTH_ROOT, "Jaw", i * 0.9 - sx))


def make_eyes(parts):
    for sx in (1, -1):
        n = Vector((sx * 0.90, -0.36, 0.02)).normalized()
        c = Vector((sx * 1.37, -7.92, 11.72))
        # eyeball: amber iris, dark rim
        v, f = ellipsoid_data(c, (0.34, 0.44, 0.38), segs=14, rings=10)
        cols = []
        for p in v:
            d = (Vector(p) - c)
            d.normalize()
            fwd = d.dot(n)
            ring = smoothstep(-0.35, 0.30, fwd)
            col = mixc(EYE_DARK, srgb((255, 130, 16)), ring * 0.8)
            col = mixc(col, EYE_AMBER, smoothstep(0.15, 0.72, fwd))
            # bright lower centre
            col = mixc(col, srgb((255, 224, 120)), 0.45 * smoothstep(0.55, 1.0, fwd))
            cols.append(col)
        parts.append(new_obj("eye", v, f, cols=cols, roughs=0.22, group="Head"))
        # vertical slit pupil slightly proud of the eye surface
        pc = c + Vector((sx * 0.285, -0.075, 0.0))
        pv, pf = ellipsoid_data(pc, (0.065, 0.085, 0.275), segs=10, rings=8)
        parts.append(new_obj("pupil", pv, pf, cols=[PUPIL] * len(pv), roughs=0.15, group="Head"))
        # brow plate shadow (small dark wedge right above eye) kept subtle
        # nostril
        nc = Vector((sx * 0.50, -10.63, 11.27))
        nv, nf = ellipsoid_data(nc, (0.10, 0.13, 0.075), rot=(math.radians(-18), 0, sx * math.radians(18)), segs=8, rings=6)
        parts.append(new_obj("nostril", nv, nf, cols=[NOSTRIL] * len(nv), roughs=0.5, group="Head"))


def make_mouth(parts):
    # upper palate / mouth cavity roof (dark) - visible when jaw drops
    v, f = ellipsoid_data((0, -8.45, 10.52), (1.04, 1.62, 0.26), segs=14, rings=8)
    parts.append(new_obj("palate", v, f, cols=[MOUTH_DARK] * len(v), roughs=0.45, group="Head"))
    # throat plug at the hinge
    v, f = ellipsoid_data((0, -7.15, 10.20), (0.92, 0.72, 0.52), segs=12, rings=8)
    cols = [mixc(MOUTH_DARK, CRIMSON_DARK, 0.25 * random.random()) for _ in v]
    parts.append(new_obj("throat", v, f, cols=cols, roughs=0.45, group="Head"))
    # tongue on the jaw floor
    centers = [((0, -7.35, 10.22), (0.42, 0.16)), ((0, -8.25, 10.14), (0.50, 0.18)),
               ((0, -9.05, 10.02), (0.42, 0.15)), ((0, -9.75, 9.92), (0.25, 0.10)), ((0, -10.05, 9.9), (0.08, 0.04))]
    v, f = loft_data([c for c, _ in centers], [r for _, r in centers], sides=10)
    cols = []
    for p in v:
        t = 1.0 + 0.12 * nz(p.x * 4, p.y * 4, p.z * 4)
        cols.append(mixc(scale_c(TONGUE, t), CRIMSON_DARK, smoothstep(9.9, 10.3, p.z) * 0.3))
    parts.append(new_obj("tongue", v, f, cols=cols, roughs=0.42, group="Jaw"))


# ------------------------------------------------------------------------------------------------
# Crest / dorsal blades
# ------------------------------------------------------------------------------------------------
# (base_y, base_z, tip_y, tip_z, width, thickness, bone or None=auto)
BLADES_MID = [
    (-8.50, 12.40, -8.34, 13.72, 0.40, 0.11),
    (-8.04, 12.90, -7.50, 14.50, 0.58, 0.14),
    (-7.55, 13.22, -6.55, 15.12, 0.70, 0.17),
    (-7.02, 13.34, -5.72, 15.02, 0.74, 0.17),
    (-6.46, 13.12, -4.95, 14.62, 0.68, 0.15),
    (-5.90, 12.66, -4.25, 14.04, 0.60, 0.14),
    (-5.34, 12.04, -3.58, 13.24, 0.54, 0.13),
    (-4.68, 11.40, -2.86, 12.58, 0.48, 0.12),
    (-4.02, 11.06, -2.22, 12.12, 0.42, 0.11),
    (-3.28, 11.20, -1.54, 12.06, 0.38, 0.10),
    (-2.42, 11.10, -0.84, 11.96, 0.35, 0.10),
    (-1.52, 10.70, 0.08, 11.56, 0.33, 0.09),
    (-0.62, 10.40, 0.92, 11.14, 0.30, 0.09),
    (0.36, 10.20, 1.76, 10.88, 0.28, 0.09),
    (1.50, 9.53, 2.90, 10.00, 0.26, 0.09),
    (2.70, 8.93, 4.06, 9.24, 0.24, 0.08),
    (3.90, 8.44, 5.20, 8.60, 0.22, 0.08),
    (5.10, 8.04, 6.30, 8.14, 0.20, 0.07),
    (6.30, 7.74, 7.46, 7.80, 0.18, 0.07),
    (7.50, 7.54, 8.56, 7.54, 0.16, 0.06),
    (8.65, 7.40, 9.66, 7.45, 0.15, 0.06),
    (9.80, 7.50, 10.76, 7.66, 0.13, 0.05),
    (10.90, 7.80, 11.80, 8.10, 0.12, 0.05),
    (12.00, 8.30, 12.80, 8.76, 0.10, 0.04),
    (13.00, 8.98, 13.70, 9.50, 0.09, 0.035),
]
# side crest blades: (sx, base_xyz, tip_xyz, width, thickness)
BLADES_SIDE = [
    (1, (0.82, -7.28, 12.74), (1.15, -5.92, 13.56), 0.42, 0.095),
    (1, (1.06, -6.78, 12.30), (1.55, -5.52, 12.92), 0.36, 0.085),
    (1, (1.22, -6.35, 11.92), (1.78, -5.34, 12.38), 0.28, 0.07),
]


def bone_for_crest(y):
    if y < -6.45:
        return "Head"
    if y < -5.55:
        return "Neck2"
    if y < -4.75:
        return "Neck"
    if y < -3.15:
        return "Chest"
    if y < -0.9:
        return "Spine"
    if y < 2.75:
        return "Hips"
    for thr, b in ((4.85, "Tail1"), (7.3, "Tail2"), (9.7, "Tail3"), (11.65, "Tail4"), (13.0, "Tail5")):
        if y < thr:
            return b
    return "Tail6"


def blade_obj(name, base, tip, width, thickness, group, back_bend=0.0, x_bend=0.0, seed=1.0):
    """Curved diamond-section blade. Width lies in the YZ plane, thickness along X."""
    b, t = Vector(base), Vector(tip)
    d = t - b
    mid = (b + t) * 0.5
    ctrl = mid + Vector((x_bend * 0.5, -abs(d.z) * 0.22 + back_bend, abs(d.y) * 0.05 + 0.08))
    ts = [0.0, 0.26, 0.56, 0.84]
    prof = [0.44, 0.96, 0.86, 0.48]
    sides = 4
    verts = []
    for j, u in enumerate(ts):
        c = bezier(b, ctrl, t, u)
        T = (bezier(b, ctrl, t, min(1, u + 0.04)) - bezier(b, ctrl, t, max(0, u - 0.04))).normalized()
        # keep width vector mostly in YZ plane, following the curve
        W = Vector((0, -T.z, T.y))
        if W.length < 1e-5:
            W = Vector((0, 1, 0))
        W.normalize()
        hw = width * prof[j]
        th = thickness * (1.0 - 0.68 * u)
        xb = Vector((x_bend * (u * u), 0, 0))
        verts += [c + W * hw + xb, c + Vector((th, 0, 0)) + xb, c - W * hw + xb, c - Vector((th, 0, 0)) + xb]
    tip_i = len(verts)
    verts.append(t)
    faces = []
    for j in range(len(ts) - 1):
        for k in range(sides):
            a = j * sides + k
            b2 = j * sides + (k + 1) % sides
            c2 = (j + 1) * sides + (k + 1) % sides
            d2 = (j + 1) * sides + k
            faces.append((a, b2, c2, d2))
    last = (len(ts) - 1) * sides
    for k in range(sides):
        faces.append((tip_i, last + k, last + (k + 1) % sides))
    faces.append((3, 2, 1, 0))
    cols = []
    rng = random.Random(int(seed * 1000) + 7)
    for j, u in enumerate(ts):
        c = mixc(CRIMSON_DARK, CRIMSON, 0.35 + 0.5 * u)
        c = mixc(c, CRIMSON_BRIGHT, 0.35 * u + 0.1 * rng.random())
        c = scale_c(c, 0.92 + 0.12 * rng.random())
        cols += [c] * sides
    cols.append(mixc(CRIMSON_BRIGHT, srgb((228, 76, 72)), 0.45))
    return new_obj(name, verts, faces, cols=cols, roughs=0.5, group=group, flat=True)


def make_blades(parts):
    for i, (by, bz, ty, tz, w, th) in enumerate(BLADES_MID):
        g = bone_for_crest(by)
        xb = 0.10 * math.sin(i * 1.7) if by < 2.8 else 0.06 * math.sin(i * 1.3)
        parts.append(blade_obj("crest_mid", (0, by, bz), (0, ty, tz), w, th, g, x_bend=xb, seed=i + 1))
    for sx, base, tip, w, th in BLADES_SIDE:
        b = (sx * base[0], base[1], base[2])
        t = (sx * tip[0], tip[1], tip[2])
        parts.append(blade_obj("crest_side", b, t, w, th, "Head", x_bend=sx * 0.06, seed=30 + sx))
        parts.append(blade_obj("crest_side", (sx * 1.15, -6.25, 11.72), (sx * 1.72, -5.42, 12.12), 0.28, 0.07, "Head", x_bend=sx * 0.05, seed=33 + sx))
    # small red elbow spur on each arm (follows UpperArm)
    for sx in (1, -1):
        parts.append(blade_obj("elbow_spur", (sx * 3.05, -4.42, 7.25), (sx * 3.55, -4.05, 7.82), 0.26, 0.08,
                               "UpperArm.L" if sx > 0 else "UpperArm.R", seed=40 + sx))


# ------------------------------------------------------------------------------------------------
# Fingers, toes, sickle claws
# ------------------------------------------------------------------------------------------------
def claw_tube(name, base, ctrl_off, tip_off, rad_base, group, skin_until=0.55, sides=6, seed=1.0, color_skin=SKIN_MID, ground_clamp=None):
    p0 = Vector(base)
    p2 = p0 + Vector(tip_off)
    p1 = (p0 + p2) * 0.5 + Vector(ctrl_off)
    ts = [0.0, 0.24, 0.48, 0.70, 0.88]
    radf = [1.0, 0.94, 0.78, 0.58, 0.30]
    verts = []
    for j, u in enumerate(ts):
        c = bezier(p0, p1, p2, u)
        T = (bezier(p0, p1, p2, min(1, u + 0.04)) - bezier(p0, p1, p2, max(0, u - 0.04))).normalized()
        B = Vector((1, 0, 0)) - T * T.x
        if B.length < 1e-4:
            B = Vector((0, 1, 0))
        B.normalize()
        N = B.cross(T).normalized()
        r = rad_base * radf[j]
        for k in range(sides):
            a = 2 * math.pi * k / sides
            verts.append(c + B * (r * math.cos(a)) + N * (r * 0.9 * math.sin(a)))
    tip_i = len(verts)
    verts.append(p2)
    faces = []
    for j in range(len(ts) - 1):
        for k in range(sides):
            a = j * sides + k
            b = j * sides + (k + 1) % sides
            c = (j + 1) * sides + (k + 1) % sides
            d = (j + 1) * sides + k
            faces.append((a, b, c, d))
    last = (len(ts) - 1) * sides
    for k in range(sides):
        faces.append((tip_i, last + k, last + (k + 1) % sides))
    bc = len(verts)
    verts.append(p0 - (p2 - p0).normalized() * 0.06)
    for k in range(sides):
        faces.append((bc, (k + 1) % sides, k))
    cols = []
    rng = random.Random(int(seed * 77) + 3)
    for j, u in enumerate(ts):
        skin = 1.0 - smoothstep(skin_until - 0.10, skin_until + 0.10, u)
        cskin = scale_c(color_skin, 0.92 + 0.10 * rng.random())
        cclaw = mixc(CLAW_DARK, CLAW_TIP, smoothstep(0.55, 1.0, u) * 0.65)
        cols += [mixc(cclaw, cskin, skin)] * sides
    cols += [mixc(CLAW_DARK, CLAW_TIP, 0.6), color_skin]
    return new_obj(name, verts, faces, cols=cols, roughs=[0.46] * len(verts), group=group, flat=True)


def make_hands(parts):
    for sx in (1, -1):
        g = "Hand.L" if sx > 0 else "Hand.R"
        P = Vector((sx * 2.45, -6.95, 6.10))
        fingers = [
            ((P.x - sx * 0.28, P.y - 0.42, P.z - 0.14), (-sx * 0.48, -1.45, 0.24), (-sx * 0.20, -1.42, -0.78), 0.235, 0.56),
            ((P.x, P.y - 0.52, P.z - 0.08), (0.0, -1.65, 0.22), (0.02, -1.58, -0.96), 0.25, 0.56),
            ((P.x + sx * 0.30, P.y - 0.40, P.z + 0.02), (sx * 0.50, -1.42, 0.16), (sx * 0.26, -1.30, -0.58), 0.225, 0.56),
            ((P.x - sx * 0.38, P.y + 0.06, P.z - 0.36), (-sx * 0.36, -0.75, 0.10), (-sx * 0.16, -0.72, -0.64), 0.20, 0.45),
        ]
        for i, (base, off, tip, rad, sk) in enumerate(fingers):
            parts.append(claw_tube("finger", base, off, tip, rad, g, skin_until=sk, seed=10 + i + sx,
                                   color_skin=SKIN_MID))


def make_feet(parts):
    for sx in (1, -1):
        toe_g = "Toe.L" if sx > 0 else "Toe.R"
        foot_g = "Foot.L" if sx > 0 else "Foot.R"
        toes = [
            ((sx * 2.25, -0.72, 0.60), (0.0, -2.12, 0.06), (0.02, -1.72, -0.36), 0.40, 0.68),
            ((sx * 1.88, -0.66, 0.58), (-sx * 0.38, -1.82, 0.05), (-sx * 0.34, -1.50, -0.34), 0.365, 0.66),
            ((sx * 2.62, -0.66, 0.58), (sx * 0.42, -1.78, 0.05), (sx * 0.38, -1.40, -0.32), 0.36, 0.66),
        ]
        for i, (base, off, tip, rad, sk) in enumerate(toes):
            parts.append(claw_tube("toe", base, off, tip, rad, toe_g, skin_until=sk, seed=20 + i + sx,
                                   color_skin=mixc(SKIN_MID, SKIN_TOP, 0.45)))
        # raised raptor sickle claw on the inner side of the foot
        sb = (sx * 1.80, 0.14, 1.30)
        parts.append(claw_tube("sickle", sb, (-sx * 0.18, -0.55, -0.05), (-sx * 0.20, -0.98, -1.12), 0.235, foot_g,
                               skin_until=0.16, seed=31 + sx, color_skin=SKIN_TOP))


# ------------------------------------------------------------------------------------------------
# Armature + weights
# ------------------------------------------------------------------------------------------------
BONE_DEFS = [
    # name, head, tail, parent, deform
    ("Root", (0, 0, 0), (0, 1.0, 0), None, False),
    ("Hips", (0, 2.35, 7.55), (0, 0.72, 7.95), "Root", True),
    ("Spine", (0, 0.72, 7.95), (0, -1.2, 8.2), "Hips", True),
    ("Chest", (0, -1.2, 8.2), (0, -4.2, 9.2), "Spine", True),
    ("Neck", (0, -4.2, 9.25), (0, -5.6, 10.95), "Chest", True),
    ("Neck2", (0, -5.6, 10.95), (0, -6.85, 11.6), "Neck", True),
    ("Head", (0, -6.85, 11.6), (0, -10.1, 11.05), "Neck2", True),
    ("Jaw", (0, -6.85, 10.32), (0, -10.3, 9.8), "Head", True),
    ("Tail1", (0, 2.85, 7.3), (0, 5.0, 6.4), "Hips", True),
    ("Tail2", (0, 5.0, 6.4), (0, 7.5, 6.2), "Tail1", True),
    ("Tail3", (0, 7.5, 6.2), (0, 9.8, 6.65), "Tail2", True),
    ("Tail4", (0, 9.8, 6.65), (0, 11.7, 7.6), "Tail3", True),
    ("Tail5", (0, 11.7, 7.6), (0, 13.0, 8.5), "Tail4", True),
    ("Tail6", (0, 13.0, 8.5), (0, 14.0, 9.35), "Tail5", True),
]
for _side, _sx in (("L", 1), ("R", -1)):
    BONE_DEFS += [
        (f"UpperArm.{_side}", (_sx * 2.0, -3.62, 8.5), (_sx * 3.08, -4.66, 6.86), "Chest", True),
        (f"Forearm.{_side}", (_sx * 3.08, -4.66, 6.86), (_sx * 2.65, -6.2, 6.28), f"UpperArm.{_side}", True),
        (f"Hand.{_side}", (_sx * 2.65, -6.2, 6.28), (_sx * 2.4, -7.35, 6.05), f"Forearm.{_side}", True),
        (f"Thigh.{_side}", (_sx * 1.85, 1.5, 7.45), (_sx * 2.36, -0.85, 5.2), "Hips", True),
        (f"Shin.{_side}", (_sx * 2.36, -0.85, 5.2), (_sx * 2.32, 1.25, 3.45), f"Thigh.{_side}", True),
        (f"Metatarsus.{_side}", (_sx * 2.32, 1.25, 3.45), (_sx * 2.25, -0.1, 1.0), f"Shin.{_side}", True),
        (f"Foot.{_side}", (_sx * 2.25, -0.1, 1.0), (_sx * 2.25, -0.8, 0.55), f"Metatarsus.{_side}", True),
        (f"Toe.{_side}", (_sx * 2.25, -0.8, 0.55), (_sx * 2.25, -2.6, 0.38), f"Foot.{_side}", True),
    ]


def build_armature():
    arm_data = bpy.data.armatures.new("RaptorLizard_Rig")
    arm = bpy.data.objects.new("RaptorLizard_Rig", arm_data)
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    arm.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    ebones = {}
    for name, head, tail, parent, deform in BONE_DEFS:
        b = arm_data.edit_bones.new(name)
        b.head = Vector(head)
        b.tail = Vector(tail)
        b.roll = 0.0
        if parent:
            b.parent = ebones[parent]
            b.use_connect = False
        b.use_deform = deform
        ebones[name] = b
    bpy.ops.object.mode_set(mode="OBJECT")
    arm.select_set(False)
    return arm


def auto_weight_body(body, arm):
    jaw_b = arm.data.bones["Jaw"]
    old = jaw_b.use_deform
    jaw_b.use_deform = False
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.parent_set(type="ARMATURE_AUTO")
    jaw_b.use_deform = old
    mod = next((m for m in body.modifiers if m.type == "ARMATURE"), None)
    if mod is None:
        raise RuntimeError("auto weights failed to add an Armature modifier")
    # report weight coverage
    groups = [g.name for g in body.vertex_groups]
    missing = []
    for name, _, _, _, deform in BONE_DEFS:
        if deform and name != "Jaw" and name not in groups:
            missing.append(name)
    log("auto weights groups", len(groups), "missing", missing)


def join_details(body, details):
    bpy.ops.object.select_all(action="DESELECT")
    for d in details:
        d.select_set(True)
    bpy.context.view_layer.objects.active = details[0]
    bpy.ops.object.join()
    det = bpy.context.view_layer.objects.active
    # join details into body (body stays active, keeps armature modifier and auto weights)
    bpy.ops.object.select_all(action="DESELECT")
    det.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.join()
    body.name = "RaptorLizard"
    me = body.data
    me.name = "RaptorLizard_Mesh"
    for p in me.polygons:
        # keep explicit flat faces from details? polygon smooth flags are preserved on join
        pass
    me.calc_loop_triangles()
    log("final tris", len(me.loop_triangles), "verts", len(me.vertices))
    return body


# ------------------------------------------------------------------------------------------------
# Texture baking: crisp UV-space Color/Roughness (vectorised procedural paint) + Cycles Normal bake
# ------------------------------------------------------------------------------------------------
def write_png(path, rgb_u8):
    """rgb_u8: HxWx3 uint8, row 0 = bottom (v=0). PNG rows are written top first."""
    data = np.ascontiguousarray(rgb_u8[::-1]).astype(np.uint8)
    h, w, _ = data.shape
    raw = bytearray()
    for y in range(h):
        raw.append(0)
        raw.extend(data[y].tobytes())

    def chunk(tag, payload):
        return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", zlib.crc32(tag + payload) & 0xFFFFFFFF)

    png = b"\x89PNG\r\n\x1a\n"
    png += chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0))
    png += chunk(b"IDAT", zlib.compress(bytes(raw), 6))
    png += chunk(b"IEND", b"")
    with open(path, "wb") as f:
        f.write(png)


def linear_to_srgb_u8(a):
    a = np.clip(a, 0.0, 1.0)
    out = np.where(a <= 0.0031308, a * 12.92, 1.055 * np.power(a, 1.0 / 2.4) - 0.055)
    return np.clip(out * 255.0 + 0.5, 0, 255).astype(np.uint8)


def _ss(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def _osc(x, y, z, seed=0.0):
    return (0.50 * np.sin(x * 1.7 + y * 1.3 + z * 0.9 + seed)
            + 0.30 * np.sin(x * 3.1 - y * 2.3 + z * 1.7 + 1.7 * seed + 1.1)
            + 0.20 * np.cos(x * 5.3 + y * 4.1 - z * 3.7 - 2.3 * seed + 2.3))


def _band_np(y, z, pts, hw, seed=0.0, wobble=0.28):
    dmin = np.full(y.shape, 1e9, dtype=np.float32)
    for i in range(len(pts) - 1):
        y0, z0 = pts[i]
        y1, z1 = pts[i + 1]
        dy, dz = y1 - y0, z1 - z0
        L2 = dy * dy + dz * dz
        t = np.clip(((y - y0) * dy + (z - z0) * dz) / L2, 0.0, 1.0)
        d = np.hypot(y - (y0 + dy * t), z - (z0 + dz * t))
        dmin = np.minimum(dmin, d)
    n1 = _osc(y * 1.9, z * 1.9, 11.3 + seed, seed * 0.37)
    n2 = _osc(y * 5.7, z * 5.7, 27.1 + seed, seed * 0.71 + 2.0)
    edge = hw * (1.0 + wobble * n1) + 0.09 * n2
    return 1.0 - _ss(edge - 0.07, edge + 0.04, dmin)


def _mix_np(a, b, t):
    t = np.clip(t, 0.0, 1.0)[..., None]
    return a * (1.0 - t) + b * t


_P = lambda c: np.array(c, dtype=np.float32)


def warpaint_np(P, N):
    x, y, z = P[:, 0], P[:, 1], P[:, 2]
    nzn = N[:, 2]
    ax = np.abs(x)
    n = x.shape[0]
    m = np.zeros(n, dtype=np.float32)

    def umax(mask, vals):
        return np.where(mask, np.maximum(m, vals), m)

    # torso zigzag + flank slashes
    mask = (y > -4.4) & (y < 1.4) & (z > 7.8) & (nzn > -0.45)
    if mask.any():
        m = umax(mask, _band_np(y, z, BACK_ZIG, 0.20, 1.0))
        fm = mask & (ax > 1.05) & (z > 8.35)
        for i, s in enumerate(FLANK_SLASHES):
            m = umax(fm, _band_np(y, z, s, 0.19, 2.0 + i))
    # thighs
    mask = (ax > 1.22) & (y > -1.5) & (y < 2.35) & (z > 4.95) & (z < 8.25) & (nzn > -0.5)
    if mask.any():
        for i, s in enumerate(THIGH_SLASHES):
            m = umax(mask, _band_np(y, z, s, 0.20, 5.0 + i))
    # arms
    mask = (ax > 2.28) & (y > -5.9) & (y < -3.55) & (z > 6.45) & (z < 8.5)
    if mask.any():
        for i, s in enumerate(ARM_SLASHES):
            m = umax(mask, _band_np(y, z, s, 0.18, 8.0 + i))
    # tail
    mask = (y > 2.75) & (nzn > -0.25)
    if mask.any():
        mt = mask & (nzn > 0.05)
        if mt.any():
            m = umax(mt, _band_np(y, z, TAIL_TOP, 0.23, 10.0) * _ss(0.0, 0.35, nzn))
        mr = mask & (y > 3.4)
        for i, s in enumerate(TAIL_RINGS):
            m = umax(mr, _band_np(y, z, s, 0.19, 12.0 + i))
    # head
    mask = (y < -6.0) & (z > 10.75)
    if mask.any():
        m = umax(mask & (z > 11.05) & (ax < 1.75), _band_np(y, z, FACE_SNOUT, 0.20, 16.0))
        mh = mask & (ax > 0.55) & (y < -6.05)
        m = umax(mh, _band_np(y, z, FACE_EYE, 0.24, 17.0))
        m = umax(mh, _band_np(y, z, FACE_CHEEK, 0.18, 18.0) * 0.95)
    # neck crest-base wash
    mask = (y > -6.05) & (y < -4.05) & (z > 10.85) & (z < 12.7) & (nzn > 0.0)
    if mask.any():
        m = umax(mask, 0.85 * _band_np(y, z, NECK_WASH, 0.30, 19.0) * _ss(-0.05, 0.35, nzn))
    m = m * _ss(-0.62, -0.12, nzn)
    return np.clip(m, 0.0, 1.0)


def skin_color_np(P, N):
    x, y, z = P[:, 0], P[:, 1], P[:, 2]
    ax = np.abs(x)
    nxn, nyn, nzn = N[:, 0], N[:, 1], N[:, 2]
    sign = np.where(x >= 0, 1.0, -1.0)
    dorsal = _ss(0.0, 0.8, nzn)
    under = _ss(0.08, -0.7, nzn)
    front = _ss(0.05, -0.75, nyn) * _ss(10.4, 8.1, z) * ((y > -7.0) & (y < 1.8))
    under = np.maximum(under, 0.9 * front)
    inner = _ss(0.15, -0.7, nxn * sign) * ((ax > 0.85) & (z < 8.45))
    under = np.maximum(under, 0.72 * inner * (z < 8.2))
    col = _mix_np(_P(SKIN_MID)[None, :].repeat(len(x), 0), _P(SKIN_TOP)[None, :].repeat(len(x), 0), 0.62 * dorsal)
    col = _mix_np(col, _P(SKIN_LIGHT2), 0.80 * under)
    col = _mix_np(col, _P(SKIN_LIGHT), 0.42 * _ss(0.55, 1.0, under))
    limb_dark = _ss(4.6, 1.2, z) * _ss(0.55, 0.0, under)
    col = _mix_np(col, _P(SKIN_TOP), 0.38 * limb_dark)
    # mottled skin
    v = 1.0 + 0.075 * _osc(x * 1.35, y * 1.35, z * 1.35, 0.4) + 0.04 * _osc(x * 3.8, y * 3.8, z * 3.8 + 5, 2.2)
    col = col * v[:, None]
    # dark dorsal stripe
    dd = 0.35 * _ss(0.45, 0.9, nzn) * ((nzn > 0.45) & (y > -5.2))
    col = _mix_np(col, _P(SKIN_DEEP), dd)
    # crimson war paint
    m = warpaint_np(P, N)
    red = _mix_np(_P(CRIMSON_DARK)[None, :].repeat(len(x), 0), _P(CRIMSON)[None, :].repeat(len(x), 0),
                  0.55 + 0.25 * _osc(y * 2.2, z * 2.2, np.full(len(x), 4.0), 0.3))
    red = _mix_np(red, _P(CRIMSON_BRIGHT), 0.35 * _ss(0.2, 0.9, nzn))
    red = red * (1.0 + 0.07 * _osc(x * 2.5, y * 2.5, z * 2.5 + 9, 0.9))[:, None]
    col = _mix_np(col, red, m * 0.95)
    # nostrils and mouth corner dark accents (painted)
    nost = np.exp(-(((ax - 0.52) / 0.10) ** 2 + ((y + 10.63) / 0.12) ** 2 + ((z - 11.29) / 0.07) ** 2))
    col = _mix_np(col, _P(NOSTRIL), np.clip(nost * 1.6, 0.0, 1.0))
    return np.clip(col, 0.0, 1.0).astype(np.float32)


def body_rough_np(P, N):
    nzn = N[:, 2]
    return np.clip(0.74 - 0.10 * _ss(0.2, 0.9, nzn) + 0.06 * _ss(0.1, -0.7, nzn), 0.0, 1.0).astype(np.float32)


def dilate_rgb(buf, filled, passes=4, bg=None):
    buf = buf.copy()
    filled = filled.copy()
    if bg is not None:
        buf[~filled] = bg
    for _ in range(passes):
        acc = np.zeros_like(buf)
        cnt = np.zeros(filled.shape, dtype=np.float32)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            sh = np.roll(buf, shift=(dy, dx), axis=(0, 1))
            sf = np.roll(filled, shift=(dy, dx), axis=(0, 1)).astype(np.float32)
            acc += sh * sf[..., None]
            cnt += sf
        new = (~filled) & (cnt > 0)
        buf[new] = acc[new] / cnt[new][:, None]
        filled[new] = True
    return buf


def dilate_gray(buf, filled, passes=4, bg=0.7):
    out = dilate_rgb(np.repeat(buf[..., None], 3, axis=2), filled, passes, bg=bg)
    return out[..., 0]


def rasterize_color(ctx, body_poly_count, size):
    """Vectorised UV-space rasteriser. ctx holds mesh numpy arrays. Returns linear RGB HxWx3 + rough HxW."""
    tri_uv = ctx["tri_uv"]; tri_v = ctx["tri_v"]; tri_n = ctx["tri_n"]; tri_is_body = ctx["tri_is_body"]
    vcol = ctx["vcol"]; vrgh = ctx["vrgh"]
    H = W = size
    col_buf = np.zeros((H, W, 3), dtype=np.float32)
    rgh_buf = np.full((H, W), 0.7, dtype=np.float32)
    filled = np.zeros((H, W), dtype=bool)
    body_idx = []; body_P = []; body_N = []
    for t in range(len(tri_uv)):
        uv = tri_uv[t] * size - 0.5
        u0, v0 = uv[0]; u1, v1 = uv[1]; u2, v2 = uv[2]
        x0 = max(int(math.floor(min(u0, u1, u2))), 0); x1 = min(int(math.ceil(max(u0, u1, u2))), W - 1)
        y0 = max(int(math.floor(min(v0, v1, v2))), 0); y1 = min(int(math.ceil(max(v0, v1, v2))), H - 1)
        if x1 < x0 or y1 < y0:
            continue
        area = (v1 - v2) * (u0 - u2) + (u2 - u1) * (v0 - v2)
        if abs(area) < 1e-9:
            continue
        xs = np.arange(x0, x1 + 1, dtype=np.float32)
        ys = np.arange(y0, y1 + 1, dtype=np.float32)
        X, Y = np.meshgrid(xs, ys)
        w0 = ((v1 - v2) * (X - u2) + (u2 - u1) * (Y - v2)) / area
        w1 = ((v2 - v0) * (X - u2) + (u0 - u2) * (Y - v2)) / area
        w2 = 1.0 - w0 - w1
        mask = (w0 >= -0.03) & (w1 >= -0.03) & (w2 >= -0.03)
        if not mask.any():
            continue
        ww = np.stack([w0[mask], w1[mask], w2[mask]], axis=1).astype(np.float32)
        ww = np.clip(ww, 0.0, 1.0)
        ww /= np.maximum(ww.sum(axis=1, keepdims=True), 1e-6)
        sub_f = filled[y0:y1 + 1, x0:x1 + 1]
        pix = (Y[mask].astype(np.int64) * W + X[mask].astype(np.int64))
        if tri_is_body[t]:
            P = ww @ ctx["vco"][tri_v[t]]
            N = ww @ tri_n[t]
            N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-6)
            body_idx.append(pix); body_P.append(P.astype(np.float32)); body_N.append(N.astype(np.float32))
            sub_f[mask] = True
        else:
            C = ww @ vcol[tri_v[t]]
            Rr = ww @ vrgh[tri_v[t]]
            sub_c = col_buf[y0:y1 + 1, x0:x1 + 1]
            sub_r = rgh_buf[y0:y1 + 1, x0:x1 + 1]
            sub_c[mask] = C
            sub_r[mask] = Rr
            sub_f[mask] = True
    if body_idx:
        idx = np.concatenate(body_idx)
        P = np.concatenate(body_P)
        N = np.concatenate(body_N)
        flat_c = col_buf.reshape(-1, 3)
        flat_r = rgh_buf.reshape(-1)
        step = 120000
        for s in range(0, len(idx), step):
            e = min(len(idx), s + step)
            flat_c[idx[s:e]] = skin_color_np(P[s:e], N[s:e])
            flat_r[idx[s:e]] = body_rough_np(P[s:e], N[s:e])
    col_buf = dilate_rgb(col_buf, filled, passes=max(2, size // 256), bg=np.array(SKIN_MID, dtype=np.float32))
    rgh_buf = dilate_gray(rgh_buf, filled, passes=max(2, size // 256), bg=0.7)
    return np.clip(col_buf, 0, 1), np.clip(rgh_buf, 0, 1)


def rasterize_rough_only(ctx, size):
    tri_uv = ctx["tri_uv"]; tri_v = ctx["tri_v"]; tri_n = ctx["tri_n"]; tri_is_body = ctx["tri_is_body"]
    vcol = ctx["vcol"]; vrgh = ctx["vrgh"]
    H = W = size
    rgh_buf = np.full((H, W), 0.7, dtype=np.float32)
    filled = np.zeros((H, W), dtype=bool)
    body_idx = []; body_P = []; body_N = []
    for t in range(len(tri_uv)):
        uv = tri_uv[t] * size - 0.5
        u0, v0 = uv[0]; u1, v1 = uv[1]; u2, v2 = uv[2]
        x0 = max(int(math.floor(min(u0, u1, u2))), 0); x1 = min(int(math.ceil(max(u0, u1, u2))), W - 1)
        y0 = max(int(math.floor(min(v0, v1, v2))), 0); y1 = min(int(math.ceil(max(v0, v1, v2))), H - 1)
        if x1 < x0 or y1 < y0:
            continue
        area = (v1 - v2) * (u0 - u2) + (u2 - u1) * (v0 - v2)
        if abs(area) < 1e-9:
            continue
        xs = np.arange(x0, x1 + 1, dtype=np.float32); ys = np.arange(y0, y1 + 1, dtype=np.float32)
        X, Y = np.meshgrid(xs, ys)
        w0 = ((v1 - v2) * (X - u2) + (u2 - u1) * (Y - v2)) / area
        w1 = ((v2 - v0) * (X - u2) + (u0 - u2) * (Y - v2)) / area
        w2 = 1.0 - w0 - w1
        mask = (w0 >= -0.03) & (w1 >= -0.03) & (w2 >= -0.03)
        if not mask.any():
            continue
        ww = np.stack([w0[mask], w1[mask], w2[mask]], axis=1).astype(np.float32)
        ww = np.clip(ww, 0.0, 1.0); ww /= np.maximum(ww.sum(axis=1, keepdims=True), 1e-6)
        sub_f = filled[y0:y1 + 1, x0:x1 + 1]
        sub_r = rgh_buf[y0:y1 + 1, x0:x1 + 1]
        if tri_is_body[t]:
            pix = (Y[mask].astype(np.int64) * W + X[mask].astype(np.int64))
            P = ww @ ctx["vco"][tri_v[t]]; N = ww @ tri_n[t]
            N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-6)
            body_idx.append(pix); body_P.append(P.astype(np.float32)); body_N.append(N.astype(np.float32))
        else:
            sub_r[mask] = ww @ vrgh[tri_v[t]]
        sub_f[mask] = True
    if body_idx:
        idx = np.concatenate(body_idx); P = np.concatenate(body_P); N = np.concatenate(body_N)
        flat_r = rgh_buf.reshape(-1)
        step = 150000
        for s in range(0, len(idx), step):
            e = min(len(idx), s + step)
            flat_r[idx[s:e]] = body_rough_np(P[s:e], N[s:e])
    rgh_buf = dilate_gray(rgh_buf, filled, passes=max(2, size // 256), bg=0.7)
    return np.clip(rgh_buf, 0, 1)


def make_ctx(obj, body_poly_count):
    me = obj.data
    me.calc_loop_triangles()
    uv_data = me.uv_layers.active.data
    vco = np.array([v.co[:] for v in me.vertices], dtype=np.float32)
    vnor = np.array([me.vertex_normals[i].vector[:] for i in range(len(me.vertices))], dtype=np.float32)
    col_attr = me.color_attributes["Col"].data
    rgh_attr = me.color_attributes["Rgh"].data
    vcol = np.array([col_attr[i].color[:3] for i in range(len(me.vertices))], dtype=np.float32)
    vrgh = np.array([rgh_attr[i].color[0] for i in range(len(me.vertices))], dtype=np.float32)
    tri_uv, tri_v, tri_n, tri_body = [], [], [], []
    for tri in me.loop_triangles:
        li = tri.loops
        tri_uv.append([uv_data[li[0]].uv[:], uv_data[li[1]].uv[:], uv_data[li[2]].uv[:]])
        vi = tri.vertices
        tri_v.append(vi)
        tri_n.append([vnor[vi[0]], vnor[vi[1]], vnor[vi[2]]])
        tri_body.append(tri.polygon_index < body_poly_count)
    return {
        "tri_uv": np.array(tri_uv, dtype=np.float32), "tri_v": np.array(tri_v, dtype=np.int64),
        "tri_n": np.array(tri_n, dtype=np.float32), "tri_is_body": np.array(tri_body, dtype=bool),
        "vcol": vcol, "vrgh": vrgh, "vco": vco, "vnor": vnor,
    }


def unwrap_smart(obj, margin=0.003, angle_deg=66.0):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    if not obj.data.uv_layers:
        obj.data.uv_layers.new(name="UVMap")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(angle_deg), island_margin=margin, area_weight=0.0,
                             correct_aspect=True, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode="OBJECT")


def bake_normal_map(obj, size, path):
    """Cycles tangent-space normal bake from procedural Voronoi scale bump + micro noise."""
    sc = bpy.context.scene
    img = bpy.data.images.new("RaptorNormalBake", size, size, alpha=False, float_buffer=True, is_data=True)
    img.colorspace_settings.name = "Non-Color"
    mat = bpy.data.materials.new("RaptorBakeNormalMat")
    mat.use_nodes = True
    nt = mat.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    texco = nt.nodes.new("ShaderNodeTexCoord")
    vor = nt.nodes.new("ShaderNodeTexVoronoi")
    vor.voronoi_dimensions = "3D"
    vor.feature = "DISTANCE_TO_EDGE"
    vor.distance = "EUCLIDEAN"
    vor.inputs["Scale"].default_value = 4.4
    vor.inputs["Randomness"].default_value = 0.92
    nt.links.new(texco.outputs["Object"], vor.inputs["Vector"])
    ramp = nt.nodes.new("ShaderNodeValToRGB")
    ramp.color_ramp.elements[0].position = 0.0
    ramp.color_ramp.elements[0].color = (0.0, 0.0, 0.0, 1.0)
    ramp.color_ramp.elements[1].position = 0.30
    ramp.color_ramp.elements[1].color = (1.0, 1.0, 1.0, 1.0)
    nt.links.new(vor.outputs["Distance"], ramp.inputs["Fac"])
    noise_n = nt.nodes.new("ShaderNodeTexNoise")
    noise_n.noise_dimensions = "3D"
    noise_n.inputs["Scale"].default_value = 7.5
    noise_n.inputs["Detail"].default_value = 5.0
    noise_n.inputs["Roughness"].default_value = 0.62
    nt.links.new(texco.outputs["Object"], noise_n.inputs["Vector"])
    add = nt.nodes.new("ShaderNodeMath")
    add.operation = "MULTIPLY_ADD"
    nt.links.new(noise_n.outputs["Fac"], add.inputs[0])
    add.inputs[1].default_value = 0.34
    nt.links.new(ramp.outputs["Color"], add.inputs[2])
    bumpmask = nt.nodes.new("ShaderNodeAttribute")
    bumpmask.attribute_name = "Bump"
    mul = nt.nodes.new("ShaderNodeMath")
    mul.operation = "MULTIPLY"
    nt.links.new(add.outputs[0], mul.inputs[0])
    nt.links.new(bumpmask.outputs["Fac"], mul.inputs[1])
    bump = nt.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = 0.55
    bump.inputs["Distance"].default_value = 0.055
    nt.links.new(mul.outputs[0], bump.inputs["Height"])
    nt.links.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
    # tiny base color so material is valid
    bsdf.inputs["Base Color"].default_value = (0.25, 0.25, 0.27, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.7
    tx = nt.nodes.new("ShaderNodeTexImage")
    tx.image = img
    tx.select = True
    nt.nodes.active = tx

    old_mats = [m for m in obj.data.materials]
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    old_engine = sc.render.engine
    sc.render.engine = "CYCLES"
    try:
        sc.cycles.device = "CPU"
    except Exception:
        pass
    sc.cycles.samples = 2
    try:
        sc.cycles.use_denoising = False
    except Exception:
        pass
    t = time.time()
    bpy.ops.object.bake(type="NORMAL", normal_space="TANGENT", margin=8, use_clear=True)
    log("normal bake", size, "took", round(time.time() - t, 1), "s")
    px = np.empty(size * size * 4, dtype=np.float32)
    img.pixels.foreach_get(px)
    arr = px.reshape(size, size, 4)[:, :, :3]
    arr = np.clip(arr, 0.0, 1.0)
    write_png(path, (arr * 255.0 + 0.5).astype(np.uint8))
    # restore materials
    obj.data.materials.clear()
    for m in old_mats:
        obj.data.materials.append(m)
    bpy.data.materials.remove(mat)
    bpy.data.images.remove(img)
    sc.render.engine = old_engine
    return arr


def bake_textures(obj, body_poly_count, color_size, rough_size, normal_size):
    unwrap_smart(obj, margin=0.0035 if color_size >= 2048 else 0.006)
    me = obj.data
    me.calc_loop_triangles()
    ctx = make_ctx(obj, body_poly_count)
    log("uv tris", len(ctx["tri_uv"]), "body tris", int(ctx["tri_is_body"].sum()))
    t = time.time()
    color_lin, _ = rasterize_color(ctx, body_poly_count, color_size)
    log("color raster", color_size, round(time.time() - t, 1), "s")
    t = time.time()
    rough = rasterize_rough_only(ctx, rough_size)
    log("rough raster", rough_size, round(time.time() - t, 1), "s")
    color_path = os.path.join(ASSETS, "RaptorLizard_Color.png")
    rough_path = os.path.join(ASSETS, "RaptorLizard_Rough.png")
    normal_path = os.path.join(ASSETS, "RaptorLizard_Normal.png")
    write_png(color_path, linear_to_srgb_u8(color_lin))
    rough_rgb = np.repeat(rough[..., None], 3, axis=2)
    write_png(rough_path, np.clip(rough_rgb * 255.0 + 0.5, 0, 255).astype(np.uint8))
    t = time.time()
    bake_normal_map(obj, normal_size, normal_path)
    log("textures saved", round(time.time() - t, 1), "s")
    return color_path, normal_path, rough_path


def build_final_material(color_path, normal_path, rough_path):
    mat = bpy.data.materials.get("RaptorLizard_Baked")
    if mat is None:
        mat = bpy.data.materials.new("RaptorLizard_Baked")
    mat.use_nodes = True
    nt = mat.node_tree
    for n in list(nt.nodes):
        nt.nodes.remove(n)
    out = nt.nodes.new("ShaderNodeOutputMaterial"); out.location = (520, 0)
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled"); bsdf.location = (200, 0)
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])
    bsdf.inputs["Metallic"].default_value = 0.0
    # color
    tc = nt.nodes.new("ShaderNodeTexImage"); tc.location = (-420, 260); tc.image = bpy.data.images.load(color_path, check_existing=True)
    tc.image.colorspace_settings.name = "sRGB"
    tc.image.name = "RaptorLizard_Color"
    nt.links.new(tc.outputs["Color"], bsdf.inputs["Base Color"])
    # roughness
    tr = nt.nodes.new("ShaderNodeTexImage"); tr.location = (-420, -20); tr.image = bpy.data.images.load(rough_path, check_existing=True)
    tr.image.colorspace_settings.name = "Non-Color"; tr.image.name = "RaptorLizard_Rough"
    nt.links.new(tr.outputs["Color"], bsdf.inputs["Roughness"])
    # normal
    tn = nt.nodes.new("ShaderNodeTexImage"); tn.location = (-420, -300); tn.image = bpy.data.images.load(normal_path, check_existing=True)
    tn.image.colorspace_settings.name = "Non-Color"; tn.image.name = "RaptorLizard_Normal"
    nm = nt.nodes.new("ShaderNodeNormalMap"); nm.location = (-120, -300)
    nm.inputs["Strength"].default_value = 1.0
    nt.links.new(tn.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    # viewport fallback colour
    mat.diffuse_color = (0.36, 0.37, 0.40, 1.0)
    return mat


# ------------------------------------------------------------------------------------------------
# DEBUG preview (temporary; replaced by production main below)
# ------------------------------------------------------------------------------------------------
def preview_workbench(outdir, views=None, res=(1000, 760)):
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.image_settings.file_format = "PNG"
    sh = sc.display.shading
    sh.light = "STUDIO"
    sh.color_type = "VERTEX"
    sh.show_shadows = True
    sh.show_cavity = True
    sh.cavity_type = "BOTH"
    sh.curvature_ridge_factor = 1.0
    sh.curvature_valley_factor = 1.0
    sh.show_specular_highlight = True
    if sc.world is None:
        sc.world = bpy.data.worlds.new("W")
    sc.world.color = (0.045, 0.05, 0.065)
    camd = bpy.data.cameras.new("PreviewCam")
    cam = bpy.data.objects.new("PreviewCam", camd)
    sc.collection.objects.link(cam)
    sc.camera = cam
    camd.lens = 60
    if views is None:
        views = {
            "side": ((46, -0.6, 8.5), (0, 0.8, 7.7)),
            "hero": ((27, -31, 13.5), (0, -1.2, 7.6)),
            "front": ((0, -44, 9.5), (0, 0.5, 7.6)),
            "rear34": ((-25, 31, 14), (0, 1.0, 7.4)),
            "top": ((0, 0.8, 56), (0, 0.8, 7.2)),
        }
    os.makedirs(outdir, exist_ok=True)
    for name, (loc, tgt) in views.items():
        cam.location = Vector(loc)
        cam.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(outdir, f"{name}.png")
        bpy.ops.render.render(write_still=True)


def debug_main():
    reset_scene()
    body = build_body_base()
    log("body built", round(time.time() - T0, 2))
    arm = build_armature()
    auto_weight_body(body, arm)
    log("weighted", round(time.time() - T0, 2))
    details = []
    make_teeth(details)
    make_eyes(details)
    make_mouth(details)
    make_blades(details)
    make_hands(details)
    make_feet(details)
    jv, jf, jc, jr = handle_color_surface([c for c, _ in JAW_CENTERS], [r for _, r in JAW_CENTERS], 14, 0.82, jaw_colors)
    details.append(new_obj("jaw", jv, jf, cols=jc, roughs=jr, group="Jaw"))
    log("details", len(details), "objs", round(time.time() - T0, 2))
    body = join_details(body, details)
    log("joined", round(time.time() - T0, 2))
    # bounding box
    mn = Vector((1e9, 1e9, 1e9)); mx = Vector((-1e9, -1e9, -1e9))
    for v in body.data.vertices:
        for i in range(3):
            mn[i] = min(mn[i], v.co[i]); mx[i] = max(mx[i], v.co[i])
    log("bbox", tuple(round(x, 2) for x in mn), tuple(round(x, 2) for x in mx), "size", tuple(round(x, 2) for x in (mx - mn)))
    preview_workbench(PREVIEW_DIR or "/tmp/opencode/raptor/proto2")


if __name__ == "__main__" and "--debug" in CLI:
    debug_main()


if __name__ == "__main__" and "--bake-test" in CLI:
    reset_scene()
    body = build_body_base()
    arm = build_armature()
    auto_weight_body(body, arm)
    details = []
    make_teeth(details); make_eyes(details); make_mouth(details); make_blades(details); make_hands(details); make_feet(details)
    jv, jf, jc, jr = handle_color_surface([c for c, _ in JAW_CENTERS], [r for _, r in JAW_CENTERS], 14, 0.82, jaw_colors)
    details.append(new_obj("jaw", jv, jf, cols=jc, roughs=jr, group="Jaw"))
    body_polys = len(body.data.polygons)
    body = join_details(body, details)
    log("body polys", body_polys, "total polys", len(body.data.polygons))
    cs = int(arg_value("--cs", "1024")); ns = int(arg_value("--ns", "1024"))
    t = time.time()
    cp, npth, rp = bake_textures(body, body_polys, cs, cs, ns)
    log("bake total", round(time.time() - t, 1), "s")
    mat = build_final_material(cp, npth, rp)
    body.data.materials.clear(); body.data.materials.append(mat)
    # remove color attributes so cycle render uses baked
    for nm in ("Col", "Rgh", "Bump"):
        a = body.data.color_attributes.get(nm)
        if a: body.data.color_attributes.remove(a)
    # Cycles preview render
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"; sc.cycles.device = "CPU"; sc.cycles.samples = 24
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    try: sc.cycles.use_denoising = True
    except Exception: pass
    sc.render.resolution_x = 1000; sc.render.resolution_y = 760
    w = bpy.data.worlds.new("W"); sc.world = w; w.use_nodes = True
    w.node_tree.nodes["Background"].inputs[0].default_value = (0.05, 0.06, 0.09, 1.0)
    w.node_tree.nodes["Background"].inputs[1].default_value = 0.45
    # lights
    for loc, energy, col in (((28,-30,26), 30000, (1.0,0.92,0.82)), ((-30,-6,16), 14000, (0.5,0.65,1.0)), ((6,34,22), 18000, (1.0,0.75,0.6))):
        ld = bpy.data.lights.new("L", "AREA"); ld.energy = energy; ld.size = 22.0; ld.color = col
        lo = bpy.data.objects.new("L", ld); lo.location = loc
        lo.rotation_euler = (Vector((0,0,7.5)) - Vector(loc)).to_track_quat("-Z","Y").to_euler()
        sc.collection.objects.link(lo)
    camd = bpy.data.cameras.new("PreviewCam"); cam = bpy.data.objects.new("PreviewCam", camd); sc.collection.objects.link(cam); sc.camera = cam
    camd.lens = 60
    outdir = PREVIEW_DIR or "/tmp/opencode/raptor/proto3"
    os.makedirs(outdir, exist_ok=True)
    views = {"side": ((46, -0.6, 8.5), (0, 0.8, 7.7)), "hero": ((27, -31, 13.5), (0, -1.2, 7.6)), "rear34": ((-25, 31, 14), (0, 1.0, 7.4))}
    for name, (loc, tgt) in views.items():
        cam.location = Vector(loc)
        cam.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(outdir, f"{name}.png")
        t = time.time()
        bpy.ops.render.render(write_still=True)
        log("render", name, round(time.time() - t, 1), "s")
    log("BAKE TEST DONE")


# ================================================================================================
# ANIMATION SYSTEM
# ================================================================================================
def rest_basis(arm, name):
    return arm.data.bones[name].matrix_local.to_3x3()


def pose_quat(arm, name, rx=0.0, ry=0.0, rz=0.0):
    """Quaternion in bone-local space equivalent to armature-space Euler XYZ (degrees)."""
    Rrest = rest_basis(arm, name)
    R = Euler((math.radians(rx), math.radians(ry), math.radians(rz)), "XYZ").to_matrix()
    return (Rrest.inverted() @ R @ Rrest).to_quaternion()


def pose_loc(arm, name, vec):
    return rest_basis(arm, name).inverted() @ Vector(vec)


def apply_pose(arm, pose):
    """pose: {bone: (rx, ry, rz)} or {bone: (rx, ry, rz, (dx, dy, dz))} in armature axes (degrees/studs)."""
    for pb in arm.pose.bones:
        p = pose.get(pb.name)
        if p is None:
            pb.rotation_mode = "QUATERNION"
            pb.rotation_quaternion = (1, 0, 0, 0)
            pb.location = (0, 0, 0)
            pb.scale = (1, 1, 1)
            continue
        rx, ry, rz = p[0], p[1], p[2]
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = pose_quat(arm, pb.name, rx, ry, rz)
        if len(p) > 3 and p[3] is not None:
            pb.location = pose_loc(arm, pb.name, p[3])
        else:
            pb.location = (0, 0, 0)


def merge_pose(*poses):
    out = {}
    for p in poses:
        for k, v in p.items():
            if k in out:
                a = out[k]
                la = a[3] if len(a) > 3 else (0, 0, 0)
                lb = v[3] if len(v) > 3 else (0, 0, 0)
                out[k] = (a[0] + v[0], a[1] + v[1], a[2] + v[2], (la[0] + lb[0], la[1] + lb[1], la[2] + lb[2]))
            else:
                out[k] = v
    return out


def mirror_pose(pose):
    """Mirror left/right: swap .L/.R and negate Y/Z rotations and X translation."""
    out = {}
    for k, v in pose.items():
        if k.endswith(".L"):
            nk = k[:-2] + ".R"
        elif k.endswith(".R"):
            nk = k[:-2] + ".L"
        else:
            nk = k
        loc = v[3] if len(v) > 3 else None
        nloc = (-loc[0], loc[1], loc[2]) if loc is not None else None
        out[nk] = (v[0], -v[1], -v[2], nloc)
    return out


def scale_pose(pose, k):
    out = {}
    for b, v in pose.items():
        loc = v[3] if len(v) > 3 else None
        out[b] = (v[0] * k, v[1] * k, v[2] * k, (loc[0] * k, loc[1] * k, loc[2] * k) if loc is not None else None)
    return out


def blend_pose(a, b, t):
    keys = set(a.keys()) | set(b.keys())
    out = {}
    for k in keys:
        va = a.get(k, (0, 0, 0, None))
        vb = b.get(k, (0, 0, 0, None))
        la = va[3] if len(va) > 3 and va[3] else (0, 0, 0)
        lb = vb[3] if len(vb) > 3 and vb[3] else (0, 0, 0)
        out[k] = (va[0] + (vb[0] - va[0]) * t, va[1] + (vb[1] - va[1]) * t, va[2] + (vb[2] - va[2]) * t,
                  (la[0] + (lb[0] - la[0]) * t, la[1] + (lb[1] - la[1]) * t, la[2] + (lb[2] - la[2]) * t))
    return out


def ease(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def ease_in(t):
    t = max(0.0, min(1.0, t))
    return t * t


def ease_out(t):
    t = max(0.0, min(1.0, t))
    return 1 - (1 - t) ** 2


GROUND_Z = 0.16


def eval_min_z(mesh_obj):
    deps = bpy.context.evaluated_depsgraph_get()
    ev = mesh_obj.evaluated_get(deps)
    me = ev.data
    n = len(me.vertices)
    co = np.empty(n * 3, dtype=np.float32)
    me.vertices.foreach_get("co", co)
    return float(co.reshape(n, 3)[:, 2].min())


def key_all_bones(arm, frame, pose, ground=None):
    """ground: mesh object -> auto offset Root Z so the lowest vertex sits at GROUND_Z,
    plus the pose's own manual Root Z (used as an additive lift for hops / leaps)."""
    apply_pose(arm, pose)
    if ground is not None:
        bpy.context.view_layer.update()
        mz = eval_min_z(ground)
        root = arm.pose.bones["Root"]
        rp = pose.get("Root", (0, 0, 0, (0, 0, 0)))
        manual = rp[3] if len(rp) > 3 and rp[3] is not None else (0, 0, 0)
        dz = (GROUND_Z - mz) + manual[2]
        root.location = pose_loc(arm, "Root", (manual[0], manual[1], dz))
    for pb in arm.pose.bones:
        pb.keyframe_insert("rotation_quaternion", frame=frame)
        pb.keyframe_insert("location", frame=frame)


def new_action(arm, name):
    if arm.animation_data is None:
        arm.animation_data_create()
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    arm.animation_data.action = act
    return act


def push_nla(arm, act, name, start=0):
    arm.animation_data.action = None
    tr = arm.animation_data.nla_tracks.new()
    tr.name = name
    st = tr.strips.new(name, int(start), act)
    st.name = name
    st.action_frame_start = act.frame_range[0]
    st.action_frame_end = act.frame_range[1]
    tr.mute = True
    return tr


# ------------------------------------------------------------------------------------------------
# Pose test / animation preview (Workbench, textured, very fast)
# ------------------------------------------------------------------------------------------------
def preview_workbench_tex(outdir, views, prefix=""):
    sc = bpy.context.scene
    sc.render.engine = "BLENDER_WORKBENCH"
    sc.render.resolution_x = 640
    sc.render.resolution_y = 480
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "Standard"
    sh = sc.display.shading
    sh.light = "STUDIO"
    sh.color_type = "TEXTURE"
    sh.show_shadows = True
    sh.show_cavity = True
    sh.cavity_type = "BOTH"
    sh.show_specular_highlight = True
    if sc.world is None:
        sc.world = bpy.data.worlds.new("W")
    sc.world.color = (0.05, 0.06, 0.08)
    cam = sc.camera
    if cam is None:
        camd = bpy.data.cameras.new("PreviewCam")
        cam = bpy.data.objects.new("PreviewCam", camd)
        sc.collection.objects.link(cam)
        sc.camera = cam
        camd.lens = 60
    os.makedirs(outdir, exist_ok=True)
    for name, (loc, tgt) in views.items():
        cam.location = Vector(loc)
        cam.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(outdir, f"{prefix}{name}.png")
        bpy.ops.render.render(write_still=True)


if __name__ == "__main__" and "--pose-test" in CLI:
    reset_scene()
    body = build_body_base()
    arm = build_armature()
    auto_weight_body(body, arm)
    details = []
    make_teeth(details); make_eyes(details); make_mouth(details); make_blades(details); make_hands(details); make_feet(details)
    jv, jf, jc, jr = handle_color_surface([c for c, _ in JAW_CENTERS], [r for _, r in JAW_CENTERS], 14, 0.82, jaw_colors)
    details.append(new_obj("jaw", jv, jf, cols=jc, roughs=jr, group="Jaw"))
    body_polys = len(body.data.polygons)
    body = join_details(body, details)
    cp, npth, rp = bake_textures(body, body_polys, 512, 512, 512)
    mat = build_final_material(cp, npth, rp)
    body.data.materials.clear(); body.data.materials.append(mat)
    for nm in ("Col", "Rgh", "Bump"):
        a = body.data.color_attributes.get(nm)
        if a: body.data.color_attributes.remove(a)
    poses = {
        "p1_rest": {},
        "p2_legs": {"Thigh.L": (-35, 0, 0), "Shin.L": (45, 0, 0), "Metatarsus.L": (-35, 0, 0), "Foot.L": (10, 0, 0),
                    "Thigh.R": (25, 0, 0), "Shin.R": (10, 0, 0), "Metatarsus.R": (-10, 0, 0),
                    "UpperArm.L": (-50, 0, 0), "Forearm.L": (-40, 0, 0), "UpperArm.R": (25, 0, 0),
                    "Head": (-18, 0, 15), "Neck": (10, 0, 0), "Neck2": (8, 0, 0), "Jaw": (30, 0, 0),
                    "Tail1": (6, 0, 18), "Tail2": (4, 0, 18), "Tail3": (0, 0, 18), "Tail4": (-4, 0, 14), "Tail5": (-4, 0, 10),
                    "Spine": (-6, 0, 0), "Chest": (-6, 0, 0), "Hips": (0, 4, 0)},
    }
    out = PREVIEW_DIR or "/tmp/opencode/raptor/pose"
    for pname, pose in poses.items():
        apply_pose(arm, pose)
        bpy.context.view_layer.update()
        preview_workbench_tex(out, {"side": ((46, -0.6, 8.5), (0, 0.8, 7.7)), "hero": ((27, -31, 13.5), (0, -1.2, 7.6))}, prefix=pname + "_")
    log("POSE TEST DONE")


# ================================================================================================
# CLIP LIBRARY  (all poses in armature axes: +X rotation pitches nose DOWN, -X lifts nose UP,
#                negative X on limbs swings them FORWARD/UP, +Z on Root turns toward +X side)
# ================================================================================================
def T(pose, *more):
    """Override merge: keys in later poses replace the earlier value (use merge_pose for additive)."""
    out = dict(pose)
    for p in more:
        out.update(p)
    return out


def tail_sway(t, amp=5.0, grow=1.12, cycles=1.0, lag=0.55, lift=0.0, wx=0.0, phase=0.0):
    out = {}
    for i in range(6):
        z = amp * (grow ** i) * math.sin(2 * math.pi * cycles * t - i * lag + phase)
        x = lift + wx * math.sin(2 * math.pi * cycles * t - i * lag + 1.3 + phase)
        out[f"Tail{i + 1}"] = (x, 0.0, z)
    return out


def leg_cycle(side, ph, stride, fold, bias_thigh=0.0, bias_shin=0.0, stance_bend=5.0, hock=0.8, foot=0.35, toe_amt=0.0):
    """Digitigrade leg cycle. ph=0 front contact, ph=0.5 push-off, ph 0.5..1 swing forward."""
    ph = ph % 1.0
    thigh = -stride * math.cos(2 * math.pi * ph) + bias_thigh
    if ph < 0.5:
        knee_extra = stance_bend * math.sin(2 * math.pi * ph)
        toe = 0.0
    else:
        sw = math.sin(2 * math.pi * (ph - 0.5))
        knee_extra = fold * sw
        toe = -toe_amt * sw
    shin = bias_shin + knee_extra
    meta = -bias_shin * 0.55 - hock * knee_extra
    ft = -foot * knee_extra + toe
    return {
        f"Thigh.{side}": (thigh, 0, 0), f"Shin.{side}": (shin, 0, 0), f"Metatarsus.{side}": (meta, 0, 0),
        f"Foot.{side}": (ft, 0, 0), f"Toe.{side}": (toe * 0.6, 0, 0),
    }


def keys_eval(keys, t, easing=ease):
    """keys: [(time, pose), ...] sorted. Returns blended pose at normalized time t."""
    if t <= keys[0][0]:
        return keys[0][1]
    if t >= keys[-1][0]:
        return keys[-1][1]
    for i in range(len(keys) - 1):
        t0, p0 = keys[i]
        t1, p1 = keys[i + 1]
        if t0 <= t <= t1:
            u = (t - t0) / max(1e-9, t1 - t0)
            return blend_pose(p0, p1, easing(u))
    return keys[-1][1]


# ---- neutral stance ------------------------------------------------------------------------------
def base_stance():
    return {
        "Root": (0, 0, 0, (0, 0, 0)),
        "Hips": (0, 0, 0), "Spine": (0, 0, 0), "Chest": (0, 0, 0),
        "Neck": (0, 0, 0), "Neck2": (0, 0, 0), "Head": (0, 0, 0), "Jaw": (0, 0, 0),
        "UpperArm.L": (-4, 0, 0), "Forearm.L": (-8, 0, 0), "Hand.L": (0, 0, 0),
        "UpperArm.R": (-4, 0, 0), "Forearm.R": (-8, 0, 0), "Hand.R": (0, 0, 0),
        "Thigh.L": (0, 0, 0), "Shin.L": (0, 0, 0), "Metatarsus.L": (0, 0, 0), "Foot.L": (0, 0, 0), "Toe.L": (0, 0, 0),
        "Thigh.R": (0, 0, 0), "Shin.R": (0, 0, 0), "Metatarsus.R": (0, 0, 0), "Foot.R": (0, 0, 0), "Toe.R": (0, 0, 0),
        "Tail1": (-1, 0, 0), "Tail2": (-1, 0, 0), "Tail3": (0, 0, 0), "Tail4": (0, 0, 0), "Tail5": (0, 0, 0), "Tail6": (0, 0, 0),
    }


# ---- 1. Idle (loop, 3.0 s = 90 f) ----------------------------------------------------------------
def pose_idle(t):
    b = math.sin(2 * math.pi * 2 * t)
    s = math.sin(2 * math.pi * t)
    s2 = math.sin(2 * math.pi * t + 0.6)
    return T(base_stance(), {
        "Root": (0, 0, 0, (0.07 * s, 0, 0)),
        "Hips": (0.9 * b, 1.2 * s, 1.6 * s),
        "Spine": (-1.2 * b, -0.6 * s, -0.9 * s),
        "Chest": (1.9 * b, 0, -0.8 * s),
        "Neck": (-1.5 * b, 0, 1.8 * math.sin(2 * math.pi * t + 0.35)),
        "Neck2": (-1.3 * b, 0, 3.4 * math.sin(2 * math.pi * t + 0.65)),
        "Head": (-2.0 - 1.4 * b, 0, 4.6 * math.sin(2 * math.pi * t + 0.95)),
        "Jaw": (4.0 + 2.6 * math.sin(2 * math.pi * 3 * t), 0, 0),
        "UpperArm.L": (-5 + 1.6 * b, 0, 2.0 * s), "Forearm.L": (-9 + 2.2 * b, 0, 0), "Hand.L": (3 * b, 0, 0),
        "UpperArm.R": (-4 + 1.6 * math.sin(2 * math.pi * 2 * t + 0.4), 0, -2.0 * s2), "Forearm.R": (-9 + 2.2 * math.sin(2 * math.pi * 2 * t + 0.4), 0, 0), "Hand.R": (3 * math.sin(2 * math.pi * 2 * t + 0.4), 0, 0),
        "Thigh.L": (0.7 * b, 0, 0), "Shin.L": (-1.0 * b, 0, 0), "Metatarsus.L": (0.5 * b, 0, 0),
        "Thigh.R": (0.7 * b, 0, 0), "Shin.R": (-1.0 * b, 0, 0), "Metatarsus.R": (0.5 * b, 0, 0),
    }, tail_sway(t, amp=4.2, grow=1.11, cycles=1.0, lag=0.5, lift=-1.2, wx=1.6, phase=0.3))


# ---- 2. Walk (loop, 1.2 s = 36 f) ----------------------------------------------------------------
def pose_walk(t):
    s = math.sin(2 * math.pi * t)
    c = math.cos(2 * math.pi * t)
    bob = math.cos(4 * math.pi * t)
    return T(base_stance(),
             leg_cycle("L", t, stride=23, fold=32, bias_thigh=-6, bias_shin=8, stance_bend=5, hock=0.85, foot=0.35, toe_amt=10),
             leg_cycle("R", t + 0.5, stride=23, fold=32, bias_thigh=-6, bias_shin=8, stance_bend=5, hock=0.85, foot=0.35, toe_amt=10), {
        "Root": (0, 0, 0, (0.10 * s, 0, 0)),
        "Hips": (2.5, 2.6 * s, 5.0 * s),
        "Spine": (1.0, -1.2 * s, -3.5 * s),
        "Chest": (-1.0, -1.0 * s, -5.0 * s),
        "Neck": (-1.5, 0, 3.0 * s),
        "Neck2": (-2.0, 0, 4.0 * s),
        "Head": (-4.0 + 1.5 * math.cos(4 * math.pi * t), 0, 4.5 * math.sin(2 * math.pi * t - 0.3)),
        "Jaw": (2.0, 0, 0),
        "UpperArm.L": (14 * c - 6, 0, 3.0), "Forearm.L": (-16 - 9 * math.cos(2 * math.pi * t + 0.5), 0, 0), "Hand.L": (-4, 0, 0),
        "UpperArm.R": (-14 * c - 6, 0, -3.0), "Forearm.R": (-16 + 9 * math.cos(2 * math.pi * t + 0.5), 0, 0), "Hand.R": (-4, 0, 0),
    }, tail_sway(t, amp=4.5, grow=1.13, cycles=1.0, lag=0.5, lift=1.0, wx=2.0, phase=0.15))


# ---- 3. Run (loop, 0.667 s = 20 f) ---------------------------------------------------------------
def pose_run(t):
    s = math.sin(2 * math.pi * t)
    c = math.cos(2 * math.pi * t)
    bounce = 0.5 - 0.5 * math.cos(4 * math.pi * t)
    return T(base_stance(),
             leg_cycle("L", t, stride=40, fold=72, bias_thigh=-10, bias_shin=16, stance_bend=10, hock=0.92, foot=0.30, toe_amt=18),
             leg_cycle("R", t + 0.5, stride=40, fold=72, bias_thigh=-10, bias_shin=16, stance_bend=10, hock=0.92, foot=0.30, toe_amt=18), {
        "Root": (0, 0, 0, (0.10 * s, 0, 0.16 * bounce)),
        "Hips": (9.0 + 2.0 * math.sin(4 * math.pi * t), 3.0 * s, 7.0 * s),
        "Spine": (5.0, -1.5 * s, -5.0 * s),
        "Chest": (4.0, -1.5 * s, -8.0 * s),
        "Neck": (-9.0, 0, 4.0 * s),
        "Neck2": (-9.0 + 1.5 * math.sin(4 * math.pi * t), 0, 5.0 * s),
        "Head": (-4.0 + 2.5 * math.sin(4 * math.pi * t + 0.5), 0, 4.0 * math.sin(2 * math.pi * t - 0.4)),
        "Jaw": (9.0 + 3.5 * math.sin(4 * math.pi * t), 0, 0),
        "UpperArm.L": (-22 + 20 * c, 0, 5.0), "Forearm.L": (-42 - 12 * c, 0, 0), "Hand.L": (-10, 0, 0),
        "UpperArm.R": (-22 - 20 * c, 0, -5.0), "Forearm.R": (-42 + 12 * c, 0, 0), "Hand.R": (-10, 0, 0),
    }, tail_sway(t, amp=3.6, grow=1.10, cycles=1.0, lag=0.45, lift=3.0, wx=3.0, phase=0.1))


# ---- 4. Attack (generic lunge bite, 0.8 s = 24 f) ------------------------------------------------
def pose_attack_keys():
    base = base_stance()
    windup = T(base, {
        "Root": (0, 0, 0, (0, 0.45, 0)),
        "Hips": (-5, 0, -6), "Spine": (-5, 0, -5), "Chest": (-6, 0, -8),
        "Neck": (-9, 0, -5), "Neck2": (-11, 0, -5), "Head": (-8, 0, -3), "Jaw": (34, 0, 0),
        "UpperArm.L": (-42, 0, -10), "Forearm.L": (-58, 0, 0), "Hand.L": (10, 0, 0),
        "UpperArm.R": (-34, 0, 10), "Forearm.R": (-52, 0, 0), "Hand.R": (10, 0, 0),
        "Thigh.L": (-4, 0, 0), "Shin.L": (10, 0, 0), "Metatarsus.L": (-6, 0, 0),
        "Thigh.R": (6, 0, 0), "Shin.R": (8, 0, 0), "Metatarsus.R": (-4, 0, 0),
    }, tail_sway(0.0, amp=0, lift=5))
    strike = T(base, {
        "Root": (0, 0, 0, (0, -3.0, 0.35)),
        "Hips": (5, 0, 5), "Spine": (6, 0, 4), "Chest": (5, 0, 6),
        "Neck": (5, 0, 4), "Neck2": (7, 0, 4), "Head": (5, 0, 3), "Jaw": (-2, 0, 0),
        "UpperArm.L": (-46, 0, 6), "Forearm.L": (-22, 0, 0), "Hand.L": (-14, 0, 0),
        "UpperArm.R": (-36, 0, -6), "Forearm.R": (-26, 0, 0), "Hand.R": (-12, 0, 0),
        "Thigh.L": (-30, 0, 0), "Shin.L": (26, 0, 0), "Metatarsus.L": (-14, 0, 0), "Foot.L": (4, 0, 0),
        "Thigh.R": (30, 0, 0), "Shin.R": (16, 0, 0), "Metatarsus.R": (-10, 0, 0), "Toe.R": (-14, 0, 0),
    }, tail_sway(0.0, amp=0, lift=-4, wx=0))
    tail_strike = T(strike, {"Tail1": (-6, 0, 4), "Tail2": (-5, 0, 3), "Tail3": (-3, 0, 2)})
    hold = T(tail_strike, {"Head": (7, 0, -6), "Jaw": (6, 0, 0), "Root": (0, 0, 0, (0, -3.05, 0.30))})
    return [(0.0, base), (0.30, windup), (0.44, tail_strike), (0.56, hold), (1.0, base)]


def pose_attack(t):
    return keys_eval(pose_attack_keys(), t)


# ---- 5. Bite (Serrated Bite, 1.0 s = 30 f) -------------------------------------------------------
def pose_bite_keys():
    base = base_stance()
    rear = T(base, {
        "Root": (0, 0, 0, (0, 0.75, 0)),
        "Hips": (-4, 0, 3), "Spine": (-5, 0, 3), "Chest": (-7, 0, 4),
        "Neck": (-14, 0, 4), "Neck2": (-17, 0, 4), "Head": (-14, 0, 2), "Jaw": (44, 0, 0),
        "UpperArm.L": (-22, 0, -14), "Forearm.L": (-44, 0, 0), "Hand.L": (12, 0, 0),
        "UpperArm.R": (-22, 0, 14), "Forearm.R": (-44, 0, 0), "Hand.R": (12, 0, 0),
        "Thigh.L": (6, 0, 0), "Shin.L": (10, 0, 0), "Metatarsus.L": (-8, 0, 0),
        "Thigh.R": (6, 0, 0), "Shin.R": (10, 0, 0), "Metatarsus.R": (-8, 0, 0),
    }, tail_sway(0.0, amp=0, lift=7))
    snap = T(base, {
        "Root": (0, 0, 0, (0, -2.2, 0.15)),
        "Hips": (5, 0, -3), "Spine": (5, 0, -3), "Chest": (6, 0, -4),
        "Neck": (8, 0, -3), "Neck2": (10, 0, -3), "Head": (8, 0, -2), "Jaw": (2, 0, 0),
        "UpperArm.L": (-34, 0, -8), "Forearm.L": (-30, 0, 0), "Hand.L": (-10, 0, 0),
        "UpperArm.R": (-34, 0, 8), "Forearm.R": (-30, 0, 0), "Hand.R": (-10, 0, 0),
        "Thigh.L": (-24, 0, 0), "Shin.L": (26, 0, 0), "Metatarsus.L": (-14, 0, 0),
        "Thigh.R": (22, 0, 0), "Shin.R": (16, 0, 0), "Metatarsus.R": (-8, 0, 0), "Toe.R": (-12, 0, 0),
    }, tail_sway(0.0, amp=0, lift=-7))
    shake_a = T(snap, {"Root": (0, 0, 0, (0, -2.35, 0.15)), "Head": (10, 0, 13), "Neck2": (11, 0, 8), "Jaw": (7, 0, 0)})
    shake_b = T(snap, {"Root": (0, 0, 0, (0, -2.15, 0.18)), "Head": (9, 0, -13), "Neck2": (10, 0, -8), "Jaw": (9, 0, 0)})
    release = T(snap, {"Root": (0, 0, 0, (0, -1.6, 0.05)), "Head": (4, 0, 0), "Neck2": (5, 0, 0), "Jaw": (5, 0, 0)})
    return [(0.0, base), (0.34, rear), (0.47, snap), (0.55, shake_a), (0.63, shake_b), (0.71, shake_a), (0.79, release), (1.0, base)]


def pose_bite(t):
    return keys_eval(pose_bite_keys(), t, easing=ease_out if t < 0.47 else ease)


# ---- 6. ClawSlash (Raptor Slash, 0.933 s = 28 f) -------------------------------------------------
def pose_claw_keys():
    base = base_stance()
    # windup: torso coils toward +X side (rz positive), L arm (+X side) raised high & back
    wind = T(base, {
        "Root": (0, 0, 0, (0.3, 0.35, 0)),
        "Hips": (-2, 3, 14), "Spine": (-4, 4, 14), "Chest": (-6, 5, 16),
        "Neck": (-4, -2, -10), "Neck2": (-4, -2, -12), "Head": (-4, 0, -14), "Jaw": (26, 0, 0),
        "UpperArm.L": (-118, 0, -28), "Forearm.L": (-58, 0, 10), "Hand.L": (22, 0, 0),
        "UpperArm.R": (-18, 0, 16), "Forearm.R": (-52, 0, 0), "Hand.R": (10, 0, 0),
        "Thigh.L": (-12, 0, -6), "Shin.L": (20, 0, 0), "Metatarsus.L": (-12, 0, 0),
        "Thigh.R": (2, 0, 4), "Shin.R": (16, 0, 0), "Metatarsus.R": (-10, 0, 0),
        "Tail1": (3, 0, -16), "Tail2": (3, 0, -18), "Tail3": (2, 0, -16), "Tail4": (0, 0, -12), "Tail5": (-2, 0, -8), "Tail6": (-2, 0, -4),
    })
    # slash: torso whips toward -X (rz negative), L arm sweeps down and across
    slash = T(base, {
        "Root": (0, 0, 0, (-0.35, -1.15, 0)),
        "Hips": (4, -3, -16), "Spine": (5, -4, -16), "Chest": (6, -5, -18),
        "Neck": (2, 2, 10), "Neck2": (2, 2, 12), "Head": (2, 0, 14), "Jaw": (12, 0, 0),
        "UpperArm.L": (-28, 0, 42), "Forearm.L": (-12, 0, 10), "Hand.L": (-18, 0, 0),
        "UpperArm.R": (22, 0, -12), "Forearm.R": (-30, 0, 0), "Hand.R": (-8, 0, 0),
        "Thigh.L": (-26, 0, 4), "Shin.L": (24, 0, 0), "Metatarsus.L": (-14, 0, 0),
        "Thigh.R": (28, 0, -4), "Shin.R": (18, 0, 0), "Metatarsus.R": (-8, 0, 0), "Toe.R": (-14, 0, 0),
        "Tail1": (4, 0, 18), "Tail2": (4, 0, 20), "Tail3": (3, 0, 18), "Tail4": (1, 0, 14), "Tail5": (-1, 0, 10), "Tail6": (-1, 0, 6),
    })
    follow = T(slash, {
        "Root": (0, 0, 0, (-0.25, -1.2, 0)),
        "UpperArm.L": (-4, 0, 58), "Forearm.L": (-22, 0, 12), "Hand.L": (-12, 0, 0),
        "Chest": (7, -5, -20), "Head": (5, 0, 10),
    })
    return [(0.0, base), (0.36, wind), (0.52, slash), (0.62, follow), (1.0, base)]


def pose_claw(t):
    return keys_eval(pose_claw_keys(), t, easing=ease_out if t < 0.52 else ease)


# ---- 7. TailWhip (360 spin, 1.2 s = 36 f) --------------------------------------------------------
def pose_tailwhip(t):
    base = base_stance()
    coil = T(base, {
        "Root": (0, 0, -38, (0, 0.3, 0)),
        "Hips": (4, 4, -10), "Spine": (4, 3, -10), "Chest": (5, 2, -12),
        "Neck": (-6, 0, 14), "Neck2": (-6, 0, 16), "Head": (-4, 0, 18), "Jaw": (16, 0, 0),
        "UpperArm.L": (-30, 0, 22), "Forearm.L": (-44, 0, 0), "UpperArm.R": (-34, 0, -18), "Forearm.R": (-40, 0, 0),
        "Thigh.L": (-10, 0, 0), "Shin.L": (20, 0, 0), "Metatarsus.L": (-14, 0, 0),
        "Thigh.R": (-6, 0, 0), "Shin.R": (20, 0, 0), "Metatarsus.R": (-14, 0, 0),
        "Tail1": (2, 0, 26), "Tail2": (2, 0, 26), "Tail3": (2, 0, 24), "Tail4": (0, 0, 20), "Tail5": (0, 0, 14), "Tail6": (0, 0, 8),
    })
    if t < 0.26:
        return blend_pose(base, coil, ease(t / 0.26))
    if t < 0.80:
        u = (t - 0.26) / 0.54
        ang = -38 + 398 * u  # -38 -> 360 (spins toward +Z, i.e. +X side leads)
        # tail streams out and lags behind the spin
        lag = 22 * (1.0 - 0.6 * u)
        spin = T(base, {
            "Root": (0, -4, ang, (0, 0.15, 0)),
            "Hips": (4, 5, 8), "Spine": (3, 3, 8), "Chest": (2, 2, 10),
            "Neck": (-5, 0, -8), "Neck2": (-5, 0, -8), "Head": (-3, 0, -10), "Jaw": (18, 0, 0),
            "UpperArm.L": (-24, 0, 34), "Forearm.L": (-30, 0, 0), "UpperArm.R": (-26, 0, -30), "Forearm.R": (-30, 0, 0),
            "Thigh.L": (-8, 0, 0), "Shin.L": (18, 0, 0), "Metatarsus.L": (-12, 0, 0),
            "Thigh.R": (-8, 0, 0), "Shin.R": (18, 0, 0), "Metatarsus.R": (-12, 0, 0),
            "Tail1": (5, 0, lag), "Tail2": (4, 0, lag * 1.05), "Tail3": (3, 0, lag * 1.05), "Tail4": (1, 0, lag * 0.95),
            "Tail5": (0, 0, lag * 0.8), "Tail6": (0, 0, lag * 0.6),
        })
        return spin
    u = (t - 0.80) / 0.20
    settle = T(base, {
        "Root": (0, 0, 360, (0, 0, 0)),
        "Jaw": (10, 0, 0),
        "Tail1": (0, 0, -10), "Tail2": (0, 0, -12), "Tail3": (0, 0, -12), "Tail4": (0, 0, -10), "Tail5": (0, 0, -8), "Tail6": (0, 0, -5),
        "Thigh.L": (-4, 0, 0), "Shin.L": (8, 0, 0), "Metatarsus.L": (-6, 0, 0),
        "Thigh.R": (-4, 0, 0), "Shin.R": (8, 0, 0), "Metatarsus.R": (-6, 0, 0),
    })
    end = base_stance()
    end["Root"] = (0, 0, 360, (0, 0, 0))
    return blend_pose(settle, end, ease(u))


# ---- 8. Roar (Screech, 1.667 s = 50 f) -----------------------------------------------------------
def pose_roar(t):
    base = base_stance()
    rear = T(base, {
        "Root": (0, 0, 0, (0, 0.55, 0.35)),
        "Hips": (-10, 0, 0), "Spine": (-7, 0, 0), "Chest": (-6, 0, 0),
        "Neck": (-12, 0, 0), "Neck2": (-12, 0, 0), "Head": (-14, 0, 0), "Jaw": (46, 0, 0),
        "UpperArm.L": (-48, 0, 36), "Forearm.L": (-48, 0, 0), "Hand.L": (18, 0, 0),
        "UpperArm.R": (-48, 0, -36), "Forearm.R": (-48, 0, 0), "Hand.R": (18, 0, 0),
        "Thigh.L": (-22, 0, -8), "Shin.L": (30, 0, 0), "Metatarsus.L": (-16, 0, 0), "Foot.L": (6, 0, 0),
        "Thigh.R": (-22, 0, 8), "Shin.R": (30, 0, 0), "Metatarsus.R": (-16, 0, 0), "Foot.R": (6, 0, 0),
        "Tail1": (10, 0, 0), "Tail2": (8, 0, 0), "Tail3": (4, 0, 0), "Tail4": (-2, 0, 0), "Tail5": (-4, 0, 0), "Tail6": (-4, 0, 0),
    })
    if t < 0.24:
        return blend_pose(base, rear, ease(t / 0.24))
    if t < 0.78:
        u = (t - 0.24) / 0.54
        shake = math.sin(2 * math.pi * 9 * u) * (0.4 + 0.6 * math.sin(math.pi * u))
        roar = T(rear, {
            "Root": (0, 0, 0, (0.08 * shake, 0.55 + 0.12 * shake, 0.35 + 0.10 * math.sin(math.pi * u))),
            "Head": (-15 + 4 * shake, 0, 9 * shake), "Neck2": (-13, 0, 4 * shake), "Neck": (-12, 0, 2 * shake),
            "Jaw": (50 + 3 * shake, 0, 0),
            "UpperArm.L": (-52 + 5 * shake, 0, 40), "UpperArm.R": (-52 - 5 * shake, 0, -40),
            "Forearm.L": (-44 - 6 * shake, 0, 0), "Forearm.R": (-44 + 6 * shake, 0, 0),
            "Chest": (-8 + 1.5 * math.sin(2 * math.pi * 9 * u), 0, 0), "Spine": (-8, 0, 0),
        })
        return roar
    u = (t - 0.78) / 0.22
    end = base_stance()
    hold = T(rear, {"Jaw": (20, 0, 0), "Root": (0, 0, 0, (0, 0.3, 0.1))})
    return blend_pose(hold, end, ease(u))


# ---- 9. Charge (Primal Charge, 1.6 s = 48 f) -----------------------------------------------------
def pose_charge(t):
    base = base_stance()
    stomp = T(base, {
        "Root": (0, 0, 0, (0, 0.45, 0)),
        "Hips": (8, 2, -6), "Spine": (6, 0, -4), "Chest": (5, 0, -6),
        "Neck": (-10, 0, 6), "Neck2": (-10, 0, 6), "Head": (-8, 0, 6), "Jaw": (30, 0, 0),
        "UpperArm.L": (-16, 0, 14), "Forearm.L": (-50, 0, 0), "UpperArm.R": (-16, 0, -14), "Forearm.R": (-50, 0, 0),
        "Thigh.L": (-34, 0, -4), "Shin.L": (52, 0, 0), "Metatarsus.L": (-30, 0, 0), "Foot.L": (8, 0, 0),
        "Thigh.R": (6, 0, 4), "Shin.R": (24, 0, 0), "Metatarsus.R": (-16, 0, 0),
        "Tail1": (8, 0, -8), "Tail2": (6, 0, -10), "Tail3": (4, 0, -8), "Tail4": (2, 0, -6), "Tail5": (0, 0, -4), "Tail6": (0, 0, -2),
    })
    if t < 0.22:
        # paw / lower head threatening
        return blend_pose(base, stomp, ease(t / 0.22))
    if t < 0.84:
        u = (t - 0.22) / 0.62
        # sprint burst in place: two fast strides
        cyc = u * 2.0
        bounce = 0.5 - 0.5 * math.cos(4 * math.pi * cyc)
        s = math.sin(2 * math.pi * cyc)
        c = math.cos(2 * math.pi * cyc)
        st = {"Root": (0, 0, 0, (0.1 * s, 0.2 - 0.4 * math.sin(math.pi * u), 0.35 * bounce)),
              "Hips": (13, 3 * s, 8 * s), "Spine": (8, 0, -6 * s), "Chest": (7, 0, -9 * s),
              "Neck": (-13, 0, 4 * s), "Neck2": (-12 + 2 * math.sin(4 * math.pi * cyc), 0, 5 * s),
              "Head": (-6 + 3 * math.sin(4 * math.pi * cyc), 0, 3 * s), "Jaw": (26 + 5 * math.sin(4 * math.pi * cyc), 0, 0),
              "UpperArm.L": (-26 + 26 * c, 0, 8), "Forearm.L": (-48 - 10 * c, 0, 0), "Hand.L": (-10, 0, 0),
              "UpperArm.R": (-26 - 26 * c, 0, -8), "Forearm.R": (-48 + 10 * c, 0, 0), "Hand.R": (-10, 0, 0)}
        st = merge_pose(st,
                        leg_cycle("L", cyc, stride=46, fold=82, bias_thigh=-12, bias_shin=20, stance_bend=12, hock=0.92, foot=0.3, toe_amt=20),
                        leg_cycle("R", cyc + 0.5, stride=46, fold=82, bias_thigh=-12, bias_shin=20, stance_bend=12, hock=0.92, foot=0.3, toe_amt=20))
        st = merge_pose(st, tail_sway(cyc, amp=5.0, grow=1.1, cycles=1.0, lag=0.4, lift=2.0, wx=4.0, phase=0.1))
        return st
    u = (t - 0.84) / 0.16
    skid = T(base, {
        "Root": (0, 0, 0, (0, -0.35, 0)),
        "Hips": (-4, 0, 0), "Spine": (-3, 0, 0), "Chest": (-2, 0, 0), "Neck": (-3, 0, 0), "Head": (-2, 0, 0), "Jaw": (14, 0, 0),
        "Thigh.L": (-14, 0, 0), "Shin.L": (26, 0, 0), "Metatarsus.L": (-16, 0, 0), "Toe.L": (-6, 0, 0),
        "Thigh.R": (10, 0, 0), "Shin.R": (24, 0, 0), "Metatarsus.R": (-16, 0, 0), "Toe.R": (-10, 0, 0),
        "Tail1": (4, 0, 6), "Tail2": (3, 0, 8), "Tail3": (2, 0, 6), "Tail4": (0, 0, 4), "Tail5": (0, 0, 2), "Tail6": (0, 0, 0),
    })
    return blend_pose(skid, base, ease(u))


# ---- 10. Leap (Leaping Slash, 1.2 s = 36 f) ------------------------------------------------------
def pose_leap_keys():
    base = base_stance()
    crouch = T(base, {
        "Root": (0, 0, 0, (0, 0.35, 0)),
        "Hips": (12, 0, 0), "Spine": (8, 0, 0), "Chest": (6, 0, 0),
        "Neck": (-12, 0, 0), "Neck2": (-12, 0, 0), "Head": (-8, 0, 0), "Jaw": (24, 0, 0),
        "UpperArm.L": (26, 0, 16), "Forearm.L": (-46, 0, 0), "UpperArm.R": (26, 0, -16), "Forearm.R": (-46, 0, 0),
        "Thigh.L": (-38, 0, -4), "Shin.L": (62, 0, 0), "Metatarsus.L": (-42, 0, 0), "Foot.L": (12, 0, 0),
        "Thigh.R": (-38, 0, 4), "Shin.R": (62, 0, 0), "Metatarsus.R": (-42, 0, 0), "Foot.R": (12, 0, 0),
        "Tail1": (9, 0, 0), "Tail2": (6, 0, 0), "Tail3": (3, 0, 0), "Tail4": (0, 0, 0), "Tail5": (-3, 0, 0), "Tail6": (-3, 0, 0),
    })
    airborne = T(base, {
        "Root": (0, 0, 0, (0, -1.0, 2.35)),
        "Hips": (10, 0, 0), "Spine": (6, 0, 0), "Chest": (4, 0, 0),
        "Neck": (-8, 0, 0), "Neck2": (-8, 0, 0), "Head": (-6, 0, 0), "Jaw": (40, 0, 0),
        "UpperArm.L": (-92, 0, 22), "Forearm.L": (-40, 0, 0), "Hand.L": (22, 0, 0),
        "UpperArm.R": (-92, 0, -22), "Forearm.R": (-40, 0, 0), "Hand.R": (22, 0, 0),
        "Thigh.L": (34, 0, -6), "Shin.L": (44, 0, 0), "Metatarsus.L": (-30, 0, 0), "Foot.L": (-16, 0, 0),
        "Thigh.R": (22, 0, 6), "Shin.R": (50, 0, 0), "Metatarsus.R": (-34, 0, 0), "Foot.R": (-14, 0, 0),
        "Tail1": (12, 0, 0), "Tail2": (8, 0, 0), "Tail3": (4, 0, 0), "Tail4": (0, 0, 0), "Tail5": (-4, 0, 0), "Tail6": (-5, 0, 0),
    })
    slash = T(airborne, {
        "Root": (0, 0, 0, (0, -1.45, 1.55)),
        "Hips": (17, 0, 0), "Spine": (10, 0, 0), "Chest": (9, 0, 0),
        "Neck": (5, 0, 0), "Neck2": (7, 0, 0), "Head": (9, 0, 0), "Jaw": (8, 0, 0),
        "UpperArm.L": (-24, 0, 34), "Forearm.L": (-12, 0, 0), "Hand.L": (-20, 0, 0),
        "UpperArm.R": (-24, 0, -34), "Forearm.R": (-12, 0, 0), "Hand.R": (-20, 0, 0),
        "Thigh.L": (-6, 0, -6), "Shin.L": (50, 0, 0), "Metatarsus.L": (-30, 0, 0), "Foot.L": (6, 0, 0),
        "Thigh.R": (-2, 0, 6), "Shin.R": (46, 0, 0), "Metatarsus.R": (-28, 0, 0), "Foot.R": (6, 0, 0),
        "Tail1": (4, 0, 0), "Tail2": (2, 0, 0), "Tail3": (0, 0, 0), "Tail4": (-4, 0, 0), "Tail5": (-6, 0, 0), "Tail6": (-6, 0, 0),
    })
    land = T(base, {
        "Root": (0, 0, 0, (0, -1.55, 0)),
        "Hips": (14, 0, 0), "Spine": (9, 0, 0), "Chest": (7, 0, 0),
        "Neck": (-10, 0, 0), "Neck2": (-10, 0, 0), "Head": (-8, 0, 0), "Jaw": (16, 0, 0),
        "UpperArm.L": (-34, 0, 26), "Forearm.L": (-34, 0, 0), "Hand.L": (-8, 0, 0),
        "UpperArm.R": (-34, 0, -26), "Forearm.R": (-34, 0, 0), "Hand.R": (-8, 0, 0),
        "Thigh.L": (-42, 0, -6), "Shin.L": (66, 0, 0), "Metatarsus.L": (-42, 0, 0), "Foot.L": (12, 0, 0),
        "Thigh.R": (-42, 0, 6), "Shin.R": (66, 0, 0), "Metatarsus.R": (-42, 0, 0), "Foot.R": (12, 0, 0),
        "Tail1": (10, 0, 0), "Tail2": (7, 0, 0), "Tail3": (4, 0, 0), "Tail4": (0, 0, 0), "Tail5": (-3, 0, 0), "Tail6": (-3, 0, 0),
    })
    return [(0.0, base), (0.24, crouch), (0.40, airborne), (0.54, slash), (0.70, land), (0.80, land), (1.0, base)]


def pose_leap(t):
    keys = pose_leap_keys()
    p = keys_eval(keys, t, easing=ease if t < 0.4 or t > 0.7 else ease_out)
    return p


# ---- 11. Hurt (0.6 s = 18 f) ---------------------------------------------------------------------
def pose_hurt_keys():
    base = base_stance()
    hit = T(base, {
        "Root": (0, 0, 0, (0.35, 0.75, 0)),
        "Hips": (-9, 4, 8), "Spine": (-8, 3, 9), "Chest": (-9, 3, 11),
        "Neck": (10, 0, -8), "Neck2": (12, 0, -10), "Head": (13, 0, -16), "Jaw": (30, 0, 0),
        "UpperArm.L": (-36, 0, 24), "Forearm.L": (-56, 0, 0), "Hand.L": (16, 0, 0),
        "UpperArm.R": (-28, 0, -16), "Forearm.R": (-48, 0, 0), "Hand.R": (12, 0, 0),
        "Thigh.L": (-16, 0, 0), "Shin.L": (26, 0, 0), "Metatarsus.L": (-16, 0, 0),
        "Thigh.R": (8, 0, 0), "Shin.R": (18, 0, 0), "Metatarsus.R": (-10, 0, 0),
        "Tail1": (6, 0, -12), "Tail2": (5, 0, -14), "Tail3": (3, 0, -12), "Tail4": (0, 0, -8), "Tail5": (-2, 0, -5), "Tail6": (-2, 0, -3),
    })
    rebound = blend_pose(base, hit, 0.25)
    rebound = T(rebound, {"Root": (0, 0, 0, (0.05, 0.2, 0)), "Jaw": (10, 0, 0)})
    return [(0.0, base), (0.28, hit), (0.62, rebound), (1.0, base)]


def pose_hurt(t):
    return keys_eval(pose_hurt_keys(), t, easing=ease_out)


# ---- 12. Death (1.4 s = 42 f, stays down) --------------------------------------------------------
def pose_death_keys():
    base = base_stance()
    hit = T(base, {
        "Root": (0, 0, 0, (0.25, 0.55, 0)),
        "Hips": (-8, 0, 6), "Spine": (-8, 0, 6), "Chest": (-10, 0, 8),
        "Neck": (-12, 0, -8), "Neck2": (-14, 0, -10), "Head": (-14, 0, -14), "Jaw": (38, 0, 0),
        "UpperArm.L": (-52, 0, 30), "Forearm.L": (-40, 0, 0), "Hand.L": (18, 0, 0),
        "UpperArm.R": (-44, 0, -30), "Forearm.R": (-40, 0, 0), "Hand.R": (18, 0, 0),
        "Thigh.L": (4, 0, 6), "Shin.L": (16, 0, 0), "Metatarsus.L": (-10, 0, 0),
        "Thigh.R": (8, 0, -6), "Shin.R": (18, 0, 0), "Metatarsus.R": (-10, 0, 0),
        "Tail1": (8, 0, 8), "Tail2": (6, 0, 10), "Tail3": (3, 0, 8), "Tail4": (0, 0, 6), "Tail5": (-2, 0, 4), "Tail6": (-2, 0, 2),
    })
    stagger = T(base, {
        "Root": (0, -34, 0, (0, 0.6, 0)),
        "Hips": (-4, 6, 10), "Spine": (-4, 6, 8), "Chest": (-6, 5, 8),
        "Neck": (-4, 0, 8), "Neck2": (-2, 0, 10), "Head": (-6, 0, 8), "Jaw": (34, 0, 0),
        "UpperArm.L": (-44, 0, 40), "Forearm.L": (-36, 0, 0), "Hand.L": (14, 0, 0),
        "UpperArm.R": (-20, 0, -24), "Forearm.R": (-30, 0, 0), "Hand.R": (10, 0, 0),
        "Thigh.L": (-18, 0, 6), "Shin.L": (34, 0, 0), "Metatarsus.L": (-20, 0, 0),
        "Thigh.R": (10, 0, -4), "Shin.R": (28, 0, 0), "Metatarsus.R": (-18, 0, 0),
        "Tail1": (8, 0, 12), "Tail2": (6, 0, 14), "Tail3": (4, 0, 12), "Tail4": (2, 0, 10), "Tail5": (0, 0, 8), "Tail6": (0, 0, 6),
    })
    down = T(base, {
        "Root": (0, -79, 0, (0, 0.85, 0)),
        "Hips": (2, 4, 6), "Spine": (2, 3, 4), "Chest": (2, 2, 4),
        "Neck": (6, -14, 10), "Neck2": (8, -18, 12), "Head": (10, -14, 8), "Jaw": (26, 0, 0),
        "UpperArm.L": (-34, 0, 46), "Forearm.L": (-22, 0, 0), "Hand.L": (6, 0, 0),
        "UpperArm.R": (-14, -20, -30), "Forearm.R": (-24, 0, 0), "Hand.R": (6, 0, 0),
        "Thigh.L": (-26, 0, 8), "Shin.L": (52, 0, 0), "Metatarsus.L": (-34, 0, 0), "Foot.L": (8, 0, 0),
        "Thigh.R": (-18, 0, -4), "Shin.R": (46, 0, 0), "Metatarsus.R": (-30, 0, 0), "Foot.R": (6, 0, 0),
        "Tail1": (4, 0, 14), "Tail2": (2, 0, 16), "Tail3": (0, 0, 14), "Tail4": (0, 0, 12), "Tail5": (0, 0, 8), "Tail6": (0, 0, 4),
    })
    rest = T(down, {
        "Root": (0, -84, 0, (0.2, 0.9, 0)),
        "Neck": (4, -24, 8), "Neck2": (4, -26, 8), "Head": (6, -18, 6), "Jaw": (20, 0, 0),
        "UpperArm.L": (-26, 0, 40), "Forearm.L": (-16, 0, 0),
        "UpperArm.R": (16, 0, -24), "Forearm.R": (-16, 0, 0),
        "Thigh.L": (-22, 0, 8), "Shin.L": (46, 0, 0), "Metatarsus.L": (-30, 0, 0),
        "Thigh.R": (-14, 0, -4), "Shin.R": (40, 0, 0), "Metatarsus.R": (-26, 0, 0),
        "Tail1": (2, 0, 10), "Tail2": (0, 0, 12), "Tail3": (0, 0, 10), "Tail4": (0, 0, 8), "Tail5": (0, 0, 6), "Tail6": (0, 0, 3),
    })
    settle = T(rest, {"Root": (0, -86, 0, (0.2, 0.9, 0)), "Jaw": (14, 0, 0), "Head": (10, 0, 4)})
    return [(0.0, base), (0.14, hit), (0.38, stagger), (0.62, down), (0.78, rest), (0.9, settle), (1.0, settle)]


def pose_death(t):
    return keys_eval(pose_death_keys(), t, easing=ease if t > 0.14 else ease_out)


CLIPS = [
    # name, frames, loop, pose_fn, key step
    ("Idle", 90, True, pose_idle, 3),
    ("Walk", 36, True, pose_walk, 2),
    ("Run", 20, True, pose_run, 1),
    ("Attack", 24, False, pose_attack, 1),
    ("Bite", 30, False, pose_bite, 1),
    ("ClawSlash", 28, False, pose_claw, 1),
    ("TailWhip", 36, False, pose_tailwhip, 1),
    ("Roar", 50, False, pose_roar, 1),
    ("Charge", 48, False, pose_charge, 1),
    ("Leap", 36, False, pose_leap, 1),
    ("Hurt", 18, False, pose_hurt, 1),
    ("Death", 42, False, pose_death, 1),
]


def build_all_actions(arm, mesh=None):
    built = []
    for name, frames, loop, fn, step in CLIPS:
        act = new_action(arm, name)
        n_keys = 0
        f = 0
        fr = []
        while f <= frames:
            fr.append(f)
            f += step
        if fr[-1] != frames:
            fr.append(frames)
        for f in fr:
            t = f / float(frames)
            if loop and f == frames:
                t = 0.0
            pose = fn(t)
            key_all_bones(arm, f, pose, ground=mesh)
            n_keys += 1
        act.frame_start = 0
        act.frame_end = frames
        # linear keys (dense sampling) so loops are clean
        try:
            for layer in act.layers:
                for strip in layer.strips:
                    for cb in strip.channelbags:
                        for fc in cb.fcurves:
                            for kp in fc.keyframe_points:
                                kp.interpolation = "LINEAR"
        except Exception as e:
            log("fcurve linearize skipped:", e)
        push_nla(arm, act, name, 0)
        built.append((name, frames, loop, n_keys))
        log("clip", name, "frames", frames, "keys/bone", n_keys)
    arm.animation_data.action = None
    return built


# ================================================================================================
# MAIN PIPELINE
# ================================================================================================
def bounds(obj, depsgraph=None):
    if depsgraph is not None:
        ev = obj.evaluated_get(depsgraph)
        me = ev.to_mesh()
        co = [ev.matrix_world @ v.co for v in me.vertices]
        ev.to_mesh_clear()
    else:
        co = [obj.matrix_world @ v.co for v in obj.data.vertices]
    mn = Vector((min(c.x for c in co), min(c.y for c in co), min(c.z for c in co)))
    mx = Vector((max(c.x for c in co), max(c.y for c in co), max(c.z for c in co)))
    return mn, mx


def setup_studio_lights():
    sc = bpy.context.scene
    for ob in list(sc.objects):
        if ob.type == "LIGHT":
            bpy.data.objects.remove(ob, do_unlink=True)
    rig = []
    for loc, energy, col, size in (((28, -32, 26), 32000, (1.0, 0.93, 0.84), 22.0),
                                   ((-30, -8, 16), 15000, (0.55, 0.68, 1.0), 24.0),
                                   ((4, 36, 24), 22000, (1.0, 0.78, 0.62), 22.0),
                                   ((-24, -30, 6), 6000, (0.7, 0.8, 1.0), 14.0)):
        ld = bpy.data.lights.new("StudioLight", "AREA")
        ld.energy = energy
        ld.size = size
        ld.color = col
        lo = bpy.data.objects.new("StudioLight", ld)
        lo.location = loc
        lo.rotation_euler = (Vector((0, 0, 7.5)) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        sc.collection.objects.link(lo)
        rig.append(lo)
    return rig


def render_studio(outdir, views, prefix="", res=(1280, 960), samples=32):
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.device = "CPU"
    sc.cycles.samples = samples
    try:
        sc.cycles.use_denoising = True
    except Exception:
        pass
    sc.render.resolution_x, sc.render.resolution_y = res
    sc.render.image_settings.file_format = "PNG"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    if sc.world is None:
        sc.world = bpy.data.worlds.new("RaptorWorld")
    w = sc.world
    w.use_nodes = True
    bg = w.node_tree.nodes.get("Background")
    bg.inputs[0].default_value = (0.045, 0.055, 0.085, 1.0)
    bg.inputs[1].default_value = 0.5
    camd = bpy.data.cameras.new("StudioCam")
    cam = bpy.data.objects.new("StudioCam", camd)
    sc.collection.objects.link(cam)
    sc.camera = cam
    camd.lens = 58
    os.makedirs(outdir, exist_ok=True)
    for name, (loc, tgt) in views.items():
        cam.location = Vector(loc)
        cam.rotation_euler = (Vector(tgt) - Vector(loc)).to_track_quat("-Z", "Y").to_euler()
        sc.render.filepath = os.path.join(outdir, f"{prefix}{name}.png")
        t = time.time()
        bpy.ops.render.render(write_still=True)
        log("render", prefix + name, round(time.time() - t, 1), "s")
    bpy.data.objects.remove(cam, do_unlink=True)
    bpy.data.cameras.remove(camd)


def export_fbx(obj, arm, path):
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = arm
    # FBX: one take per NLA track (muted tracks are skipped by the exporter, so unmute for export)
    tracks = list(arm.animation_data.nla_tracks) if arm.animation_data else []
    for tr in tracks:
        tr.mute = False
    bpy.ops.export_scene.fbx(
        filepath=path,
        use_selection=True,
        object_types={"ARMATURE", "MESH"},
        apply_scale_options="FBX_SCALE_NONE",
        axis_forward="-Z",
        axis_up="Y",
        global_scale=1.0,
        apply_unit_scale=True,
        mesh_smooth_type="FACE",
        use_mesh_modifiers=False,
        add_leaf_bones=False,
        use_armature_deform_only=False,
        primary_bone_axis="Y",
        secondary_bone_axis="X",
        armature_nodetype="NULL",
        bake_anim=True,
        bake_anim_use_all_bones=True,
        bake_anim_use_nla_strips=True,
        bake_anim_use_all_actions=False,
        bake_anim_force_startend_keying=True,
        bake_anim_step=1.0,
        bake_anim_simplify_factor=0.0,
        path_mode="STRIP",
        embed_textures=False,
    )
    for tr in tracks:
        tr.mute = True


def export_glb(obj, arm, path):
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_apply=False,
        export_yup=True,
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
        export_image_format="AUTO",
        export_skins=True,
        export_all_influences=False,
        export_def_bones=True,
        export_animations=True,
        export_animation_mode="NLA_TRACKS",
        export_nla_strips=True,
        export_anim_slide_to_zero=True,
        export_bake_animation=True,
        export_force_sampling=True,
        export_frame_range=False,
        export_optimize_animation_size=False,
    )


def run_main():
    reset_scene()
    body = build_body_base()
    arm = build_armature()
    auto_weight_body(body, arm)
    details = []
    make_teeth(details)
    make_eyes(details)
    make_mouth(details)
    make_blades(details)
    make_hands(details)
    make_feet(details)
    jv, jf, jc, jr = handle_color_surface([c for c, _ in JAW_CENTERS], [r for _, r in JAW_CENTERS], 14, 0.82, jaw_colors)
    details.append(new_obj("jaw", jv, jf, cols=jc, roughs=jr, group="Jaw"))
    body_polys = len(body.data.polygons)
    mesh = join_details(body, details)
    bpy.ops.object.select_all(action="DESELECT")
    mesh.select_set(True)
    bpy.context.view_layer.objects.active = mesh
    bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4)
    bpy.ops.object.vertex_group_normalize_all(group_select_mode="ALL", lock_active=False)
    log("build done", round(time.time() - T0, 1), "s")
    # --- animations
    built = []
    if not NO_ANIM:
        built = build_all_actions(arm, mesh)
        log("animations done", round(time.time() - T0, 1), "s")
    # leave the armature in rest pose for renders + export
    if arm.animation_data is not None:
        arm.animation_data.action = None
    apply_pose(arm, {})
    bpy.context.scene.frame_set(0)
    bpy.context.view_layer.update()
    # --- textures
    cs = int(arg_value("--cs", "2048" if not FAST else "1024"))
    ns = int(arg_value("--ns", "2048" if not FAST else "1024"))
    if NO_BAKE:
        color_path = os.path.join(ASSETS, "RaptorLizard_Color.png")
        normal_path = os.path.join(ASSETS, "RaptorLizard_Normal.png")
        rough_path = os.path.join(ASSETS, "RaptorLizard_Rough.png")
    else:
        color_path, normal_path, rough_path = bake_textures(mesh, body_polys, cs, cs, ns)
    mat = build_final_material(color_path, normal_path, rough_path)
    mesh.data.materials.clear()
    mesh.data.materials.append(mat)
    for nm in ("Col", "Rgh", "Bump"):
        a = mesh.data.color_attributes.get(nm)
        if a:
            mesh.data.color_attributes.remove(a)
    # keep Gltf-compatible single UV name
    for uv in mesh.data.uv_layers:
        uv.name = "UVMap"
    log("textures/material done", round(time.time() - T0, 1), "s")
    # --- metrics
    bpy.context.view_layer.update()
    mn, mx = bounds(mesh)
    me = mesh.data
    me.calc_loop_triangles()
    metrics = {
        "name": "RaptorLizard",
        "tris": len(me.loop_triangles),
        "verts": len(me.vertices),
        "bones": len(arm.data.bones),
        "materials": 1,
        "bboxMin": [round(x, 3) for x in mn],
        "bboxMax": [round(x, 3) for x in mx],
        "size": [round(mx[i] - mn[i], 3) for i in range(3)],
        "textures": {"color": f"{cs}px", "normal": f"{ns}px", "rough": f"{cs}px"},
        "clips": [
            {"name": n, "frames": f, "seconds": round(f / 30.0, 3), "loop": lp}
            for n, f, lp, _keys in built
        ],
    }
    log("METRICS", json.dumps({k: metrics[k] for k in ("tris", "verts", "bones", "size")}))
    # --- preview renders
    if PREVIEW_DIR or not NO_EXPORT:
        setup_studio_lights()
        outdir = PREVIEW_DIR or PREVIEWS
        views = {
            "RaptorLizard_hero": ((27, -31, 13.5), (0, -1.0, 7.6)),
            "RaptorLizard_side": ((47, -0.6, 9.0), (0, 1.0, 7.6)),
            "RaptorLizard_rear34": ((-26, 32, 14), (0, 1.0, 7.4)),
            "RaptorLizard_front": ((0, -42, 10), (0, 0.5, 7.6)),
        }
        render_studio(outdir, views, res=(1280, 960) if not FAST else (960, 720), samples=24 if FAST else 40)
    # --- exports
    if not NO_EXPORT:
        try:
            export_fbx(mesh, arm, os.path.join(ASSETS, "RaptorLizard.fbx"))
            log("fbx exported")
        except Exception as e:
            log("FBX EXPORT FAILED", repr(e))
        try:
            export_glb(mesh, arm, os.path.join(ASSETS, "RaptorLizard.glb"))
            log("glb exported")
        except Exception as e:
            log("GLB EXPORT FAILED", repr(e))
        with open(os.path.join(ASSETS, "RaptorLizard.json"), "w") as f:
            json.dump(metrics, f, indent=2)
        # save the .blend (packed textures) next to the blender build script
        blend_path = os.path.join(HERE, "RaptorLizard_source.blend")
        try:
            bpy.ops.wm.save_as_mainfile(filepath=blend_path)
            log("blend saved", blend_path)
        except Exception as e:
            log("BLEND SAVE FAILED", repr(e))
    log("ALL DONE", round(time.time() - T0, 1), "s")


if __name__ == "__main__" and "--run" in CLI:
    run_main()


if __name__ == "__main__" and "--anim-test" in CLI:
    reset_scene()
    body = build_body_base()
    arm = build_armature()
    auto_weight_body(body, arm)
    details = []
    make_teeth(details); make_eyes(details); make_mouth(details); make_blades(details); make_hands(details); make_feet(details)
    jv, jf, jc, jr = handle_color_surface([c for c, _ in JAW_CENTERS], [r for _, r in JAW_CENTERS], 14, 0.82, jaw_colors)
    details.append(new_obj("jaw", jv, jf, cols=jc, roughs=jr, group="Jaw"))
    body_polys = len(body.data.polygons)
    body = join_details(body, details)
    cp, npth, rp = bake_textures(body, body_polys, 512, 512, 512)
    mat = build_final_material(cp, npth, rp)
    body.data.materials.clear(); body.data.materials.append(mat)
    for nm in ("Col", "Rgh", "Bump"):
        a = body.data.color_attributes.get(nm)
        if a: body.data.color_attributes.remove(a)
    built = build_all_actions(arm, body)
    want = (arg_value("--clips", "Idle,Walk,Run,Attack,Bite,ClawSlash,TailWhip,Roar,Charge,Leap,Hurt,Death")).split(",")
    out = PREVIEW_DIR or "/tmp/opencode/raptor/anim"
    os.makedirs(out, exist_ok=True)
    sc = bpy.context.scene
    gm = bpy.data.meshes.new("Ground")
    gm.from_pydata([(-60, -60, 0.0), (60, -60, 0.0), (60, 60, 0.0), (-60, 60, 0.0)], [], [(0, 1, 2, 3)])
    gob = bpy.data.objects.new("Ground", gm)
    sc.collection.objects.link(gob)
    gmat = bpy.data.materials.new("GroundMat")
    gmat.diffuse_color = (0.13, 0.14, 0.17, 1.0)
    gm.materials.append(gmat)
    for name, frames, loop, fn, step in CLIPS:
        if name not in want:
            continue
        act = bpy.data.actions[name]
        arm.animation_data.action = act
        nshots = 6
        for i in range(nshots):
            f = round(frames * i / (nshots - 1)) if not loop else round(frames * i / nshots)
            sc.frame_set(int(f))
            bpy.context.view_layer.update()
            preview_workbench_tex(out, {"f": ((52, -2.5, 10.5), (0, -0.5, 8.0))}, prefix=f"{name}_{i}_")
        arm.animation_data.action = None
    log("ANIM TEST DONE")
