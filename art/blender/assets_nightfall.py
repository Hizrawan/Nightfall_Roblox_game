"""Nightfall asset catalog (realistic-fantasy RPG look, 1 Blender unit = 1 stud).

Conventions (match the game code):
- Origin at the ground centre of the prop; Blender front is -Y, up is +Z.
- Held tools/weapons: origin at the GRIP, tool extends towards -Y (as CombatAnim welds them).
- Building pieces: origin at the slot frame used by BuildingService (Foundation: bottom
  centre, 3 studs below its top surface; Wall/Door: foundation-top line, skirt hangs 2 below).
- Sizes follow GameConfig/BuildingConfig exactly: 8-stud grid, WallHeight 8, Door 4x7,
  FoundationThickness 3, RoofThickness 0.8.
- Parts named *Glow*/*Flame*/*Screen*/*Water* are solid (Neon/Glass) in Roblox.
"""

import math
import random

import bpy

from mhg import (
    asset, assign, ball, box, chip, cut, cut_below, cyl, from_profile, ico, join, paint,
    solid, taper, torus, tube, wobble,
)

BEV = 0.04


def wood(grain="Z", tint=None):
    return paint("wood", grain=grain, tint=tint)


def darkwood(grain="Z"):
    return paint("wood", grain=grain, tint=("#33241A", "#58402A", "#82644A"))


def stone(moss=0.0, speckle=0.0):
    return paint("stone", moss=moss, speckle=speckle)


def iron(rust=0.0):
    return paint("iron", rust=rust)


def steel():
    return paint("iron", rust=0.08, tint=("#4A5058", "#8B95A1", "#C3CCD6"))


def rope():
    return paint("rope")


def leaf(moss=0.0):
    return paint("leaf", moss=moss)


def wedge(name, sx, sy, height, loc=(0, 0, 0), mat=None):
    """A solid wedge: low edge at -Y (z=0), high back edge at +Y (z=height)."""
    x, y = sx / 2, sy / 2
    verts = [(-x, -y, 0), (x, -y, 0), (x, y, 0), (-x, y, 0), (-x, y, height), (x, y, height)]
    faces = [(0, 3, 2, 1), (2, 3, 4, 5), (1, 5, 4, 0), (0, 4, 3), (1, 2, 5)]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = loc
    bpy.context.view_layer.update()
    if mat:
        assign(obj, mat)
    return obj


def planks(n, w, total_w, thick, height, loc_z, mat, gap=0.06, axis="X", depth_at=0.0):
    """Vertical planks side by side along X, centred on the origin."""
    out = []
    step = total_w / n
    for i in range(n):
        x = -total_w / 2 + step * (i + 0.5)
        out.append(box((step - gap, thick, height), loc=(x, depth_at, loc_z), mat=mat))
    return out


# --------------------------------------------------------------------- tools (held)

@asset("WoodAxe", texture=256, collide="None", category="Tool")
def wood_axe():
    # Lv1 tool: a rough wooden head lashed to the handle (no metal, no stone).
    parts = [
        cyl(0.11, 3.2, loc=(0, -1.05, 0), rot=(90, 0, 0), verts=10, mat=wood("Y")),
        cyl(0.16, 0.55, loc=(0, -2.3, 0), rot=(90, 0, 0), verts=10, mat=rope()),
        box((0.5, 0.85, 0.95), loc=(0.12, -2.75, 0.1), rot=(0, 0, -5), mat=wood("Z")),
        box((0.34, 0.55, 1.5), loc=(0.12, -3.25, 0.02), rot=(0, 0, -5), mat=darkwood("Z")),
    ]
    return join(parts, "Main")


@asset("WoodPickaxe", texture=256, collide="None", category="Tool")
def wood_pickaxe():
    arc = [(-1.8, -2.68, -1.25), (-1.5, -2.75, -0.7), (-1.0, -2.85, -0.1), (0, -2.9, 0.3),
           (1.0, -2.85, -0.1), (1.5, -2.75, -0.7), (1.8, -2.68, -1.25)]
    parts = [
        cyl(0.11, 3.2, loc=(0, -1.05, 0), rot=(90, 0, 0), verts=10, mat=wood("Y")),
        cyl(0.17, 0.5, loc=(0, -2.5, 0.1), rot=(90, 0, 0), verts=10, mat=rope()),
        tube(arc, 0.18, verts=8, mat=wood("X"), taper=0.5),
    ]
    return join(parts, "Main")


@asset("StoneAxe", texture=256, collide="None", category="Tool")
def stone_axe():
    parts = [
        cyl(0.11, 3.2, loc=(0, -1.05, 0), rot=(90, 0, 0), verts=10, mat=wood("Y")),
        cyl(0.15, 0.55, loc=(0, -2.3, 0), rot=(90, 0, 0), verts=10, mat=rope()),
        box((0.44, 0.9, 1.0), loc=(0.1, -2.75, 0.08), mat=stone(speckle=0.6)),
        box((0.3, 0.6, 1.6), loc=(0.1, -3.3, 0.02), rot=(0, 0, -4), mat=stone(speckle=0.6)),
        box((0.16, 0.42, 1.5), loc=(0.1, -3.68, 0.0), rot=(0, 0, -4),
            mat=paint("stone", tint=("#7C7E84", "#A9ABB1", "#CCCDD1"), speckle=0.5)),
    ]
    return join(parts, "Main")


@asset("StonePickaxe", texture=256, collide="None", category="Tool")
def stone_pickaxe():
    arc = [(-1.95, -2.68, -1.3), (-1.65, -2.75, -0.75), (-1.1, -2.85, -0.1), (0, -2.9, 0.3),
           (1.1, -2.85, -0.1), (1.65, -2.75, -0.75), (1.95, -2.68, -1.3)]
    parts = [
        cyl(0.11, 3.2, loc=(0, -1.05, 0), rot=(90, 0, 0), verts=10, mat=wood("Y")),
        cyl(0.16, 0.5, loc=(0, -2.5, 0.1), rot=(90, 0, 0), verts=10, mat=rope()),
        tube(arc, 0.17, verts=8, mat=stone(speckle=0.6), taper=0.45),
    ]
    return join(parts, "Main")


@asset("IronAxe", texture=256, collide="None", category="Tool")
def iron_axe():
    parts = [
        cyl(0.11, 3.2, loc=(0, -1.05, 0), rot=(90, 0, 0), verts=10, mat=darkwood("Y")),
        cyl(0.15, 0.5, loc=(0, -2.3, 0), rot=(90, 0, 0), verts=10, mat=iron(rust=0.25)),
        box((0.34, 1.0, 1.05), loc=(0.1, -2.8, 0.08), mat=iron(rust=0.2)),
        box((0.18, 0.6, 1.65), loc=(0.1, -3.3, 0.02), rot=(0, 0, -4), mat=steel()),
        box((0.09, 0.42, 1.55), loc=(0.1, -3.66, 0.0), rot=(0, 0, -4),
            mat=paint("iron", tint=("#6A727C", "#A7B0BB", "#D5DBE2"))),
    ]
    return join(parts, "Main")


@asset("IronPickaxe", texture=256, collide="None", category="Tool")
def iron_pickaxe():
    arc = [(-1.95, -2.68, -1.35), (-1.65, -2.75, -0.75), (-1.1, -2.85, -0.1), (0, -2.9, 0.3),
           (1.1, -2.85, -0.1), (1.65, -2.75, -0.75), (1.95, -2.68, -1.35)]
    parts = [
        cyl(0.11, 3.2, loc=(0, -1.05, 0), rot=(90, 0, 0), verts=10, mat=darkwood("Y")),
        cyl(0.16, 0.5, loc=(0, -2.5, 0.1), rot=(90, 0, 0), verts=10, mat=iron(rust=0.25)),
        tube(arc, 0.15, verts=8, mat=iron(rust=0.15), taper=0.4),
    ]
    return join(parts, "Main")


@asset("Machete", texture=256, collide="None", category="Tool")
def machete():
    parts = [
        box((0.2, 1.05, 0.34), loc=(0, -0.35, 0), mat=darkwood("Y")),
        box((0.3, 0.18, 0.5), loc=(0, -0.95, 0.02), mat=steel()),
        box((0.09, 2.4, 0.52), loc=(0, -2.25, 0.03), mat=steel()),
        box((0.07, 0.75, 0.4), loc=(0, -3.65, -0.08), rot=(0, 0, 28), mat=steel()),
        box((0.14, 1.8, 0.14), loc=(0, -2.2, 0.28), mat=iron(rust=0.3)),
    ]
    return join(parts, "Main")


@asset("WoodenSpear", texture=256, collide="None", category="Tool")
def wooden_spear():
    parts = [
        cyl(0.09, 6.2, loc=(0, -2.85, 0), rot=(90, 0, 0), verts=10, mat=wood("Y")),
        cyl(0.13, 0.5, loc=(0, -5.75, 0), rot=(90, 0, 0), verts=10, mat=rope()),
        cyl(0.17, 1.0, loc=(0, -6.35, 0), rot=(90, 0, 0), verts=10, mat=stone(speckle=0.6), r2=0.03),
    ]
    return join(parts, "Main")


@asset("HuntingBow", texture=256, collide="None", category="Tool")
def hunting_bow():
    stave = [(0, -0.18, -1.8), (0, 0.16, -0.95), (0, 0.26, 0), (0, 0.16, 0.95), (0, -0.18, 1.8)]
    parts = [
        tube(stave, 0.095, verts=8, mat=darkwood("Z")),
        cyl(0.14, 0.75, loc=(0, 0.24, 0), verts=10, mat=rope()),
        tube([(0, -0.18, -1.8), (0, -0.18, 1.8)], 0.022, verts=6,
             mat=paint("cloth", tint=("#CFC6B2", "#E4DAC4", "#F4EDDC"))),
    ]
    return join(parts, "Main")


@asset("Arrow", texture=256, collide="None", category="Tool")
def arrow():
    parts = [
        cyl(0.05, 2.4, loc=(0, 0, 0), rot=(90, 0, 0), verts=8, mat=wood("Y")),
        cyl(0.09, 0.45, loc=(0, -1.35, 0), rot=(90, 0, 0), verts=8, mat=iron(rust=0.15), r2=0.02),
        box((0.03, 0.55, 0.3), loc=(0, 1.15, 0.12), rot=(35, 0, 0), mat=paint("redcloth")),
        box((0.03, 0.55, 0.3), loc=(0, 1.15, -0.12), rot=(-35, 0, 0), mat=paint("redcloth")),
    ]
    return join(parts, "Main")


# --------------------------------------------------------------------- small items

@asset("WoodLog", texture=256, collide="None", category="Item")
def wood_log():
    bark = paint("bark", grain="X")
    end = paint("wood", grain="X", tint=("#8F6B42", "#B08B5C", "#CCA67A"))
    parts = [
        cyl(0.45, 2.4, loc=(0, 0, 0.46), rot=(0, 90, 0), verts=12, mat=bark),
        cyl(0.46, 0.08, loc=(-1.22, 0, 0.46), rot=(0, 90, 0), verts=12, mat=end),
        cyl(0.46, 0.08, loc=(1.22, 0, 0.46), rot=(0, 90, 0), verts=12, mat=end),
    ]
    log = join(parts, "Main")
    wobble(log, 0.02, 2.0, seed=4)
    return log


@asset("StoneChunk", texture=256, collide="None", category="Item")
def stone_chunk():
    rock = ico(0.72, loc=(0, 0, 0.52), scale=(1.25, 1.0, 0.8), level=2, mat=stone(speckle=0.7))
    wobble(rock, 0.09, 3.0, seed=7)
    cut_below(rock, 0.02)
    return rock


@asset("FiberBundle", texture=256, collide="None", category="Item")
def fiber_bundle():
    rng = random.Random(11)
    straw = paint("straw")
    parts = []
    for i in range(9):
        a = i * 2.4
        lean = rng.uniform(0.04, 0.16)
        parts.append(cyl(0.045, rng.uniform(1.5, 1.9), loc=(math.cos(a) * 0.14, math.sin(a) * 0.14, 0.9),
                         rot=(math.degrees(lean * math.sin(a)), math.degrees(-lean * math.cos(a)), 0),
                         verts=6, mat=straw))
    parts.append(torus(0.3, 0.09, loc=(0, 0, 0.5), mat=rope()))
    parts.append(torus(0.26, 0.08, loc=(0, 0, 1.05), mat=rope()))
    return join(parts, "Main")


@asset("FoodMeat", texture=256, collide="None", category="Item")
def food_meat():
    meat = paint("leather", tint=("#7E352C", "#AC5240", "#CE8A6E"))
    bone = paint("bone")
    meatball = ball(0.62, loc=(0, 0, 0.72), scale=(0.95, 1.25, 0.95), segs=18, rings=12, mat=meat)
    wobble(meatball, 0.05, 3.0, seed=3)
    parts = [
        meatball,
        ball(0.4, loc=(0.1, -0.45, 0.45), scale=(1, 1, 1), segs=14, rings=10, mat=meat),
        cyl(0.13, 0.95, loc=(0.25, 0.55, 1.35), rot=(38, 0, -18), verts=10, mat=bone),
        ball(0.2, loc=(0.42, 0.82, 1.68), segs=10, rings=8, mat=bone),
        ball(0.17, loc=(0.3, 0.45, 1.62), segs=10, rings=8, mat=bone),
    ]
    return join(parts, "Main")


@asset("BerryCluster", texture=256, collide="None", category="Item")
def berry_cluster():
    berry = paint("cloth", tint=("#6E1620", "#A42334", "#D3545E"), speckle=0.4)
    pts = [(0, 0, 0.75), (0.35, 0.1, 0.5), (-0.33, 0.12, 0.52), (0.15, -0.3, 0.45),
           (-0.18, -0.28, 0.7), (0.28, 0.28, 0.85), (-0.3, -0.05, 0.3), (0.05, 0.35, 0.4)]
    parts = [ball(0.24, loc=p, segs=12, rings=9, mat=berry) for p in pts]
    parts.append(ball(0.3, loc=(0, 0.1, 0.95), scale=(1.4, 1.0, 0.25), segs=12, rings=8, mat=leaf()))
    parts.append(cyl(0.05, 0.5, loc=(0, 0.15, 1.1), rot=(0, 0, 20), verts=6, mat=paint("stem")))
    return join(parts, "Main")


@asset("WaterFlask", texture=256, collide="None", category="Item")
def water_flask():
    leather = paint("leather")
    parts = [
        ball(0.62, loc=(0, 0, 0.78), scale=(0.85, 0.55, 1.05), segs=18, rings=12, mat=leather),
        cyl(0.2, 0.45, loc=(0, 0, 1.55), verts=10, mat=leather),
        cyl(0.16, 0.25, loc=(0, 0, 1.82), verts=10, mat=wood("Z")),
        torus(0.3, 0.07, loc=(0, 0, 1.45), rot=(15, 0, 0), mat=rope()),
        box((0.5, 0.06, 0.18), loc=(0, -0.34, 0.85), mat=paint("cloth")),
    ]
    return join(parts, "Main")


@asset("ScrapChunk", texture=256, collide="None", category="Item")
def scrap_chunk():
    rusty = iron(rust=0.65)
    parts = [
        box((1.7, 1.2, 0.16), loc=(0, 0, 0.35), rot=(8, 0, 12), mat=rusty),
        box((1.3, 0.9, 0.14), loc=(0.25, 0.1, 0.85), rot=(-14, 6, -20), mat=rusty),
        tube([(0.7, 0.4, 0.3), (0.95, 0.2, 1.0), (0.6, -0.2, 1.45)], 0.13, verts=8, mat=rusty),
        ball(0.18, loc=(-0.6, -0.3, 0.75), segs=10, rings=8, mat=iron(rust=0.4)),
        ball(0.14, loc=(-0.2, 0.45, 1.05), segs=10, rings=8, mat=iron(rust=0.4)),
    ]
    return join(parts, "Main")


@asset("FuelCan", texture=256, collide="None", category="Item")
def fuel_can():
    red = paint("iron", rust=0.5, tint=("#6E2418", "#9C3A26", "#BE5A3E"))
    parts = [
        box((1.05, 0.55, 1.35), loc=(0, 0, 0.68), mat=red),
        box((1.1, 0.6, 0.14), loc=(0, 0, 1.42), mat=red),
        box((0.7, 0.12, 0.22), loc=(0, -0.1, 1.62), mat=iron(rust=0.4)),
        cyl(0.14, 0.22, loc=(0.38, 0, 1.56), verts=10, mat=iron(rust=0.3)),
        box((0.8, 0.05, 0.5), loc=(0, -0.3, 0.75), mat=paint("paper")),
    ]
    return join(parts, "Main")


@asset("RadioPart", texture=256, collide="None", category="Item")
def radio_part():
    body = iron(rust=0.45)
    brass = paint("brass", rust=0.2)
    parts = [
        box((1.9, 0.95, 1.25), loc=(0, 0, 0.63), mat=body),
        box((1.7, 0.1, 1.0), loc=(0, -0.5, 0.63), mat=paint("iron", tint=("#3A3E45", "#5C626B", "#8B939E"))),
        cyl(0.2, 0.18, loc=(-0.45, -0.58, 0.85), rot=(90, 0, 0), verts=12, mat=brass),
        cyl(0.14, 0.18, loc=(0.05, -0.58, 0.85), rot=(90, 0, 0), verts=12, mat=brass),
        cyl(0.11, 0.16, loc=(0.45, -0.58, 0.85), rot=(90, 0, 0), verts=12, mat=iron(rust=0.3)),
        tube([(0.75, 0.3, 1.2), (0.95, 0.45, 2.0), (1.15, 0.5, 2.6)], 0.035, verts=6, mat=steel()),
        ball(0.09, loc=(1.15, 0.5, 2.6), segs=8, rings=6, mat=brass),
        box((1.3, 0.06, 0.3), loc=(0, -0.55, 0.35), mat=iron(rust=0.6)),
    ]
    return join(parts, "Main")


@asset("MedKit", texture=256, collide="None", category="Item")
def med_kit():
    body = paint("cloth", tint=("#B9B4A4", "#D8D2C0", "#F0EADC"))
    red = paint("redcloth")
    parts = [
        box((1.8, 0.95, 1.05), loc=(0, 0, 0.53), mat=body),
        box((1.85, 1.0, 0.28), loc=(0, 0, 1.18), mat=body),
        box((0.55, 0.06, 0.2), loc=(0, -0.51, 0.62), mat=red),
        box((0.2, 0.06, 0.55), loc=(0, -0.51, 0.62), mat=red),
        tube([(-0.5, 0, 1.3), (-0.35, 0, 1.62), (0.35, 0, 1.62), (0.5, 0, 1.3)], 0.06, verts=8, mat=iron(rust=0.3)),
    ]
    return join(parts, "Main")


@asset("Bandage", texture=256, collide="None", category="Item")
def bandage():
    cloth = paint("cloth", tint=("#C9BFA8", "#E2D8BE", "#F4EDDA"))
    # A standing roll (axis Z) with the loose end unrolling on the ground -- reads as bandage,
    # not as a toilet-paper roll seen from the side.
    parts = [
        cyl(0.44, 0.8, loc=(0, 0, 0.4), verts=18, mat=cloth),
        cyl(0.17, 0.84, loc=(0, 0, 0.42), verts=12, mat=paint("dirt")),
        torus(0.45, 0.05, loc=(0, 0, 0.62), mat=cloth),
        box((0.9, 0.5, 0.06), loc=(0.65, 0.15, 0.05), rot=(0, 0, -6), mat=cloth),
        box((0.52, 0.05, 0.9), loc=(0.18, -0.46, 0.48), rot=(14, 0, 0), mat=cloth),
        box((0.3, 0.06, 0.11), loc=(0.18, -0.52, 0.55), rot=(14, 0, 0), mat=paint("redcloth")),
        box((0.11, 0.06, 0.3), loc=(0.18, -0.52, 0.55), rot=(14, 0, 0), mat=paint("redcloth")),
    ]
    return join(parts, "Main")


@asset("SignalFlare", texture=256, collide="None", category="Item")
def signal_flare():
    main = join([
        cyl(0.09, 1.7, loc=(0, 0, 0.95), rot=(18, 0, 0), verts=10, mat=paint("redcloth")),
        cyl(0.13, 0.3, loc=(0, -0.14, 0.35), rot=(18, 0, 0), verts=10, mat=iron(rust=0.4)),
    ], "Main")
    glow = cyl(0.16, 0.45, loc=(0, -0.3, 1.85), rot=(18, 0, 0), verts=10, mat=solid("#FF5A2A", kind="Neon"))
    return {"Main": main, "Glow": glow}


@asset("Phone", texture=256, collide="None", category="Item")
def phone():
    frame = iron(rust=0.2)
    body = join([
        box((0.92, 0.2, 1.78), loc=(0, 0.03, 0.95), mat=frame),
        box((0.98, 0.12, 1.84), loc=(0, 0.14, 0.95), mat=paint("leather")),
        box((0.7, 0.06, 1.4), loc=(0, -0.1, 1.0), mat=iron(rust=0.3)),
        cyl(0.09, 0.22, loc=(0.3, 0, 1.95), verts=8, mat=iron(rust=0.2)),
        box((0.08, 0.1, 0.4), loc=(0.5, 0, 1.2), mat=paint("brass")),
        box((0.34, 0.07, 0.34), loc=(-0.2, -0.12, 0.35), mat=paint("iron", tint=("#2E3138", "#484E57", "#767E89"))),
    ], "Main")
    screen = box((0.62, 0.05, 1.28), loc=(0, -0.14, 1.02), bevel=0.02, mat=solid("#63E8C8", kind="Neon"))
    return {"Main": body, "Screen": screen}


# --------------------------------------------------------------------- stations & flag

@asset("Campfire", texture=512, collide="Hull", category="Station")
def campfire():
    rng = random.Random(5)
    parts = [cyl(1.25, 0.18, loc=(0, 0, 0.09), verts=18, mat=paint("dirt"))]
    for i in range(10):
        a = i / 10 * math.tau + rng.uniform(-0.1, 0.1)
        s = ico(rng.uniform(0.38, 0.52), loc=(math.cos(a) * 1.45, math.sin(a) * 1.45, 0.32),
                scale=(1.15, 0.9, 0.75), level=1, rot=(0, 0, math.degrees(a)), mat=stone(moss=0.25))
        wobble(s, 0.05, 3.0, seed=i)
        parts.append(s)
    for i in range(6):
        a = i / 6 * math.tau + 0.4
        parts.append(cyl(0.11, 1.9, loc=(math.cos(a) * 0.55, math.sin(a) * 0.55, 0.55),
                         rot=(math.degrees(0.9 * math.sin(a)), math.degrees(-0.9 * math.cos(a)), 0),
                         verts=8, mat=paint("bark", grain="Z")))
    main = join(parts, "Main")
    flame = join([
        ico(0.52, loc=(0, 0, 1.35), scale=(1.0, 1.0, 1.9), level=2, mat=solid("#FF8A30", kind="Neon")),
        ico(0.3, loc=(0.12, 0.05, 1.15), scale=(1.0, 1.0, 1.8), level=2, mat=solid("#FFC94D", kind="Neon")),
        ball(0.16, loc=(-0.45, 0.3, 0.35), segs=10, rings=8, mat=solid("#FF6A26", kind="Neon")),
        ball(0.14, loc=(0.4, -0.25, 0.35), segs=10, rings=8, mat=solid("#FF6A26", kind="Neon")),
    ], "Glow")
    cut_below(flame, 0.03)
    return {"Main": main, "Glow": flame}


@asset("Workbench", texture=512, collide="Box", category="Station")
def workbench():
    top = wood("X")
    dark = darkwood("Z")
    parts = [
        box((5.2, 2.7, 0.5), loc=(0, 0, 2.95), mat=top),
        box((4.9, 2.4, 0.5), loc=(0, 0, 2.5), mat=dark),
    ]
    for x in (-2.25, 2.25):
        for y in (-1.05, 1.05):
            parts.append(box((0.55, 0.55, 2.5), loc=(x, y, 1.25), mat=dark))
    parts += [
        box((4.5, 0.35, 0.4), loc=(0, 1.05, 0.65), mat=dark),
        box((4.5, 0.35, 0.4), loc=(0, -1.05, 0.65), mat=dark),
        box((4.4, 2.0, 0.18), loc=(0, 0, 0.75), mat=wood("X")),
        box((1.3, 1.0, 0.8), loc=(-1.4, 0.2, 1.25), mat=paint("oldwood")),
        box((0.85, 0.55, 0.7), loc=(-2.0, -0.75, 3.58), mat=iron(rust=0.3)),
        box((0.5, 0.4, 0.35), loc=(-2.0, -0.75, 4.1), mat=steel()),
        box((2.2, 0.65, 0.22), loc=(0.4, 0.55, 3.32), rot=(0, 0, 4), mat=wood("X")),
        box((2.0, 0.6, 0.2), loc=(0.45, 0.5, 3.52), rot=(0, 0, -3), mat=wood("X")),
        cyl(0.07, 1.3, loc=(1.6, -0.7, 3.45), rot=(90, 0, 20), verts=8, mat=darkwood("Y")),
        box((0.55, 0.3, 0.3), loc=(1.95, -0.95, 3.5), rot=(0, 0, 20), mat=iron(rust=0.3)),
        box((0.9, 0.28, 0.35), loc=(-0.6, -0.85, 3.4), mat=paint("leather")),
    ]
    bench = join(parts, "Main")
    wobble(bench, 0.015, 2.0, seed=2)
    return bench


@asset("ClaimFlag", texture=512, collide="Box", category="Station")
def claim_flag():
    brass = paint("brass", rust=0.15)
    pole_parts = [
        cyl(0.3, 14, loc=(0, 0, 7), verts=12, mat=darkwood("Z")),
        cyl(0.34, 0.5, loc=(0, 0, 0.25), verts=12, mat=iron(rust=0.35)),
        cyl(0.3, 1.5, loc=(0, 0, 14.4), verts=8, mat=brass, r2=0.02),
        cyl(0.09, 6.2, loc=(3.05, 0, 13.1), rot=(0, 90, 0), verts=8, mat=darkwood("X")),
        ball(0.24, loc=(6.15, 0, 13.1), segs=10, rings=8, mat=brass),
    ]
    for i in range(4):
        a = i * 1.7 + 0.5
        s = ico(0.55, loc=(math.cos(a) * 0.75, math.sin(a) * 0.75, 0.35), scale=(1.1, 0.9, 0.7),
                level=1, mat=stone(moss=0.3))
        wobble(s, 0.05, 3.0, seed=i + 9)
        pole_parts.append(s)
    pole = join(pole_parts, "Pole")
    cloth_profile = [(0.35, 9.3), (6.0, 9.3), (6.0, 12.9), (0.35, 12.9)]
    cloth = from_profile(cloth_profile, 0.18, mat=paint("redcloth"))
    notch = box((1.6, 0.6, 1.6), loc=(6.0, 0, 11.1), rot=(0, 0, 45), bevel=0)
    cut(cloth, notch)
    emblem = cyl(0.85, 0.1, loc=(3.1, -0.16, 11.1), rot=(90, 0, 0), verts=20, mat=brass)
    inner = cyl(0.45, 0.12, loc=(3.1, -0.17, 11.1), rot=(90, 0, 0), verts=16, mat=paint("redcloth"))
    cloth = join([cloth, emblem, inner], "Cloth")
    return {"Pole": pole, "Cloth": cloth}


# --------------------------------------------------------------------- resource nodes

@asset("Tree", texture=512, collide="Hull", category="ResourceNode")
def tree():
    rng = random.Random(21)
    parts = [
        cyl(1.05, 11, loc=(0, 0, 5.5), verts=12, mat=paint("bark", grain="Z"), r2=0.5),
    ]
    for i in range(5):
        a = i * 1.26 + 0.4
        parts.append(cyl(0.16, 2.4, loc=(math.cos(a) * 1.0, math.sin(a) * 1.0, 0.9),
                         rot=(math.degrees(0.8 * math.sin(a)), math.degrees(-0.8 * math.cos(a)), 0),
                         verts=8, mat=paint("bark", grain="Z"), r2=0.05))
    for i in range(4):
        a = i * 1.9 + 0.7
        z = 8.6 + i * 1.15
        parts.append(tube([(0, 0, z - 1.2), (math.cos(a) * 1.6, math.sin(a) * 1.6, z),
                           (math.cos(a) * 2.6, math.sin(a) * 2.6, z + 0.9)], 0.32, verts=8,
                          mat=paint("bark", grain="Z")))
    canopy = []
    for (x, y, z, r) in [(0, 0, 13.2, 4.3), (-2.6, 0.8, 11.8, 3.3), (2.5, -0.6, 12.2, 3.5),
                         (0.4, 2.2, 14.6, 3.0), (-1.2, -2.4, 14.2, 2.8)]:
        c = ico(r, loc=(x, y, z), scale=(1.1, 1.0, 0.82), level=2, mat=leaf(moss=0.35))
        wobble(c, 0.38, 1.4, seed=int(r * 10))
        canopy.append(c)
    return {"Main": join(parts + canopy, "Main")}


@asset("PineTree", texture=512, collide="Hull", category="ResourceNode")
def pine_tree():
    parts = [cyl(0.75, 9, loc=(0, 0, 4.5), verts=12, mat=paint("bark", grain="Z"), r2=0.35)]
    dark = paint("leaf", moss=0.15, tint=("#243D1C", "#3F6030", "#648548"))
    for (r, z, h) in [(4.3, 7.5, 4.6), (3.4, 10.2, 4.2), (2.4, 12.6, 3.8), (1.3, 14.6, 3.2)]:
        c = cyl(r, h, loc=(0, 0, z), verts=14, mat=dark, r2=0.25)
        wobble(c, 0.16, 2.0, seed=int(z))
        parts.append(c)
    return join(parts, "Main")


@asset("RockBoulder", texture=512, collide="Hull", category="ResourceNode")
def rock_boulder():
    rock = ico(3.0, loc=(0, 0, 2.3), scale=(1.05, 0.95, 0.85), level=2, mat=stone(moss=0.35, speckle=0.5))
    wobble(rock, 0.42, 1.6, seed=6)
    chip(rock, 3, 0.8, seed=3)
    small = ico(1.25, loc=(2.9, 1.2, 0.8), scale=(1, 1, 0.8), level=2, mat=stone(moss=0.3))
    wobble(small, 0.2, 2.0, seed=8)
    out = join([rock, small], "Main")
    cut_below(out, 0.02)
    return out


def bush_parts(seed, berry=False):
    rng = random.Random(seed)
    parts = []
    for (x, y, z, r) in [(0, 0, 1.7, 2.0), (-1.3, 0.5, 1.35, 1.5), (1.35, -0.3, 1.4, 1.55),
                         (0.3, 1.1, 2.05, 1.4), (-0.5, -1.1, 1.9, 1.35)]:
        c = ico(r, loc=(x, y, z), scale=(1.1, 1.0, 0.85), level=2, mat=leaf(moss=0.3))
        wobble(c, 0.28, 2.2, seed=int(r * 13 + seed))
        parts.append(c)
    if berry:
        bm = paint("cloth", tint=("#7E1B28", "#B03040", "#D96A72"), speckle=0.3)
        # Berries sit ON the foliage surface (front hemisphere + top), half-embedded.
        for i in range(14):
            a = rng.uniform(-1.25, 1.25)  # around the front (-Y)
            el = rng.uniform(-0.25, 1.15)  # elevation above the bush centre
            r = rng.uniform(1.95, 2.2)
            parts.append(ball(rng.uniform(0.26, 0.34),
                              loc=(math.sin(a) * r * math.cos(el), -math.cos(a) * r * math.cos(el),
                                   1.7 + math.sin(el) * r * 0.8), segs=10, rings=8, mat=bm))
    return parts


@asset("Bush", texture=256, collide="Hull", category="ResourceNode")
def bush():
    return join(bush_parts(31), "Main")


@asset("BerryBush", texture=256, collide="Hull", category="ResourceNode")
def berry_bush():
    return join(bush_parts(37, berry=True), "Main")


@asset("ScrapPile", texture=512, collide="Hull", category="ResourceNode")
def scrap_pile():
    rusty = iron(rust=0.7)
    parts = [
        box((4.0, 3.2, 0.35), loc=(0, 0, 0.5), rot=(4, -3, 8), mat=rusty),
        box((2.6, 1.8, 0.3), loc=(-0.5, 0.4, 1.5), rot=(-18, 10, -25), mat=rusty),
        box((2.0, 1.4, 0.25), loc=(0.9, -0.6, 2.2), rot=(24, -8, 40), mat=iron(rust=0.5)),
        tube([(1.2, 1.0, 0.4), (1.7, 0.6, 1.8), (1.1, -0.2, 2.9)], 0.22, verts=10, mat=rusty),
        torus(0.95, 0.3, loc=(-1.5, -0.9, 1.5), rot=(70, 0, 15),
              mat=paint("iron", tint=("#1C1D20", "#2E2F33", "#4A4C50"))),
        cyl(0.5, 1.6, loc=(1.4, 1.1, 0.8), rot=(90, 0, 0), verts=12, mat=iron(rust=0.55)),
        ball(0.35, loc=(-1.2, 0.9, 2.3), segs=10, rings=8, mat=paint("brass", rust=0.4)),
    ]
    pile = join(parts, "Main")
    wobble(pile, 0.03, 2.5, seed=4)
    return pile


@asset("FuelDrum", texture=512, collide="Box", category="ResourceNode")
def fuel_drum():
    red = paint("iron", rust=0.6, tint=("#6E2418", "#9C3A26", "#BE5A3E"))
    parts = [
        cyl(1.15, 3.1, loc=(0, 0, 1.55), verts=20, mat=red),
        cyl(1.05, 0.18, loc=(0, 0, 3.18), verts=20, mat=iron(rust=0.45)),
        torus(1.18, 0.09, loc=(0, 0, 0.95), mat=red),
        torus(1.18, 0.09, loc=(0, 0, 2.2), mat=red),
        cyl(0.28, 0.22, loc=(0.55, 0.3, 3.3), verts=12, mat=iron(rust=0.4)),
        box((1.2, 0.08, 0.7), loc=(0, -1.16, 1.6), mat=paint("paper")),
    ]
    drum = join(parts, "Main")
    chip(drum, 2, 0.35, seed=5)
    return drum


@asset("RadioCrate", texture=512, collide="Box", category="ResourceNode")
def radio_crate():
    body = paint("oldwood", grain="Z")
    parts = [
        box((3.1, 3.1, 2.5), loc=(0, 0, 1.25), mat=body),
        box((3.35, 3.35, 0.45), loc=(0, 0, 2.72), mat=darkwood("X")),
        box((3.35, 3.35, 0.35), loc=(0, 0, 0.18), mat=darkwood("X")),
    ]
    for x in (-1.45, 1.45):
        for y in (-1.45, 1.45):
            parts.append(box((0.35, 0.35, 2.95), loc=(x, y, 1.48), mat=darkwood("Z")))
    parts += [
        box((1.5, 0.08, 0.8), loc=(0, -1.6, 1.5), mat=paint("iron", tint=("#3A3E45", "#5C626B", "#8B939E"))),
        cyl(0.13, 0.16, loc=(-0.35, -1.66, 1.5), rot=(90, 0, 0), verts=10, mat=paint("brass")),
        cyl(0.11, 0.16, loc=(0.15, -1.66, 1.5), rot=(90, 0, 0), verts=10, mat=iron(rust=0.3)),
        tube([(1.2, 1.2, 2.9), (1.45, 1.4, 4.0), (1.65, 1.5, 4.7)], 0.04, verts=6, mat=steel()),
        box((2.6, 0.5, 0.18), loc=(0, -1.58, 2.25), mat=darkwood("X")),
    ]
    return join(parts, "Main")


@asset("MedCrate", texture=512, collide="Box", category="ResourceNode")
def med_crate():
    body = paint("iron", rust=0.25, tint=("#9AA08F", "#BCC2B0", "#DDE2D2"))
    red = paint("redcloth")
    parts = [
        box((3.1, 3.1, 2.5), loc=(0, 0, 1.25), mat=body),
        box((3.35, 3.35, 0.45), loc=(0, 0, 2.72), mat=iron(rust=0.3)),
        box((3.35, 3.35, 0.35), loc=(0, 0, 0.18), mat=iron(rust=0.3)),
        box((1.1, 0.08, 0.38), loc=(0, -1.58, 1.45), mat=red),
        box((0.38, 0.08, 1.1), loc=(0, -1.58, 1.45), mat=red),
        box((0.38, 0.08, 1.1), loc=(0, 0, 1.58), mat=red),
        box((1.1, 0.08, 0.38), loc=(0, 0, 1.58), mat=red),
        box((0.4, 0.18, 0.55), loc=(-1.1, -1.6, 2.35), mat=paint("brass")),
        box((0.4, 0.18, 0.55), loc=(1.1, -1.6, 2.35), mat=paint("brass")),
        tube([(-0.7, 0, 2.95), (-0.5, 0, 3.3), (0.5, 0, 3.3), (0.7, 0, 2.95)], 0.08, verts=8, mat=iron(rust=0.3)),
    ]
    return join(parts, "Main")


@asset("WaterSpring", texture=512, collide="Hull", category="ResourceNode")
def water_spring():
    rng = random.Random(9)
    parts = [cyl(2.9, 0.5, loc=(0, 0, 0.25), verts=20, mat=paint("darkstone", moss=0.35))]
    for i in range(9):
        a = i / 9 * math.tau + rng.uniform(-0.08, 0.08)
        s = ico(rng.uniform(0.55, 0.8), loc=(math.cos(a) * 3.1, math.sin(a) * 3.1, 0.5),
                scale=(1.15, 0.95, 0.8), level=1, mat=stone(moss=0.4))
        wobble(s, 0.07, 3.0, seed=i + 3)
        parts.append(s)
    for i in range(6):
        a = 2.2 + i * 0.35
        parts.append(cyl(0.05, rng.uniform(1.6, 2.3), loc=(math.cos(a) * 2.9, math.sin(a) * 2.9, 1.2),
                         rot=(rng.uniform(-14, 14), rng.uniform(-14, 14), 0), verts=6, mat=leaf()))
    main = join(parts, "Main")
    water = cyl(2.45, 0.22, loc=(0, 0, 0.58), verts=24, mat=solid("#3E7FB8", kind="Glass", transparency=0.35))
    return {"Main": main, "Water": water}


# --------------------------------------------------------------------- building (active)

@asset("Foundation", texture=512, collide="Box", category="Building")
def foundation():
    parts = [
        box((7.3, 7.3, 1.9), loc=(0, 0, 0.95), mat=paint("darkstone", moss=0.2)),
        box((8.0, 8.0, 1.1), loc=(0, 0, 2.45), mat=stone()),
    ]
    for x in (-3.2, 3.2):
        for y in (-3.2, 3.2):
            parts.append(box((1.7, 1.7, 3.0), loc=(x, y, 1.5), mat=paint("darkstone", moss=0.15)))
    for x in (-1.95, 1.95):
        for y in (-1.95, 1.95):
            parts.append(box((3.75, 3.75, 0.22), loc=(x, y, 2.89), mat=stone(speckle=0.4)))
    parts.append(box((7.6, 0.7, 0.8), loc=(0, -3.4, 0.5), mat=darkwood("X")))
    parts.append(box((7.6, 0.7, 0.8), loc=(0, 3.4, 0.5), mat=darkwood("X")))
    slab = join(parts, "Main")
    wobble(slab, 0.02, 1.8, seed=3)
    return slab


@asset("Wall", texture=512, collide="Box", category="Building")
def wall():
    parts = planks(6, 0.8, 8.0, 0.75, 10.0, 3.0, wood("Z"))
    parts += [
        box((8.05, 0.95, 0.95), loc=(0, 0, 7.45), mat=darkwood("X")),
        box((8.05, 0.95, 0.95), loc=(0, 0, 0.45), mat=darkwood("X")),
        box((7.3, 0.85, 0.85), loc=(0, -0.18, 3.9), rot=(0, 38, 0), mat=darkwood("X")),
    ]
    return join(parts, "Main")


@asset("Door", texture=512, collide="Box", category="Building")
def door():
    frame_parts = [
        box((2.0, 0.8, 10.0), loc=(-3.0, 0, 3.0), mat=wood("Z")),
        box((2.0, 0.8, 10.0), loc=(3.0, 0, 3.0), mat=wood("Z")),
        box((8.05, 0.9, 1.15), loc=(0, 0, 7.45), mat=darkwood("X")),
        box((8.05, 0.9, 0.8), loc=(0, 0, -1.4), mat=darkwood("X")),
        box((0.5, 0.95, 10.0), loc=(-2.05, 0, 3.0), mat=darkwood("Z")),
        box((0.5, 0.95, 10.0), loc=(2.05, 0, 3.0), mat=darkwood("Z")),
    ]
    frame = join(frame_parts, "Frame")
    panel_parts = planks(3, 0.56, 3.9, 0.5, 7.0, 3.5, darkwood("Z"))
    panel_parts += [
        box((3.9, 0.62, 0.8), loc=(0, 0, 1.1), mat=wood("X")),
        box((3.9, 0.62, 0.8), loc=(0, 0, 5.9), mat=wood("X")),
        box((1.1, 0.68, 0.35), loc=(-1.45, 0, 1.1), mat=iron(rust=0.3)),
        box((1.1, 0.68, 0.35), loc=(-1.45, 0, 5.9), mat=iron(rust=0.3)),
        torus(0.32, 0.07, loc=(1.45, -0.45, 3.5), rot=(90, 0, 0), mat=steel()),
        box((0.35, 0.2, 0.35), loc=(1.45, -0.32, 3.85), mat=steel()),
    ]
    panel = join(panel_parts, "Panel")
    return {"Frame": frame, "Panel": panel}


@asset("Roof", texture=512, collide="Box", category="Building")
def roof():
    parts = [
        box((8.0, 8.0, 0.7), loc=(0, 0, 0.35), mat=darkwood("Z")),
        box((8.1, 0.9, 0.9), loc=(0, -3.6, 0.45), mat=darkwood("X")),
        box((8.1, 0.9, 0.9), loc=(0, 3.6, 0.45), mat=darkwood("X")),
    ]
    for i in range(4):
        y = -3.0 + i * 2.0
        parts.append(box((8.05, 1.7, 0.28), loc=(0, y, 0.82 + (0.12 if i % 2 else 0)), mat=wood("X")))
    return join(parts, "Main")


# --------------------------------------------------------------------- building (future pieces)

@asset("Stairs", texture=512, collide="Box", category="BuildingFuture")
def stairs():
    parts = []
    for i in range(8):
        parts.append(box((8.0, 1.05, 1.0), loc=(0, -3.5 + i, i + 0.5), mat=wood("X")))
    for x in (-3.75, 3.75):
        parts.append(box((0.45, 11.6, 0.9), loc=(x, 0, 3.6), rot=(45, 0, 0), mat=darkwood("Y")))
        for (y, z) in [(-3.2, 1.4), (-0.8, 3.9), (1.6, 6.4)]:
            parts.append(box((0.35, 0.35, 2.2), loc=(x, y, z), mat=darkwood("Z")))
        parts.append(cyl(0.11, 6.2, loc=(x, -1.2, 5.4), rot=(-45, 0, 0), verts=8, mat=wood("Y")))
    return join(parts, "Main")


@asset("Ramp", texture=512, collide="Box", category="BuildingFuture")
def ramp():
    parts = [wedge("wedge", 8.0, 8.0, 4.0, mat=wood("Y"))]
    angle = math.degrees(math.atan2(4.0, 8.0))
    for i in range(5):
        t = (i + 0.5) / 5
        parts.append(box((8.02, 1.15, 0.18), loc=(0, -4 + t * 8, t * 4 + 0.12),
                         rot=(angle, 0, 0), mat=darkwood("X")))
    for x in (-3.8, 3.8):
        parts.append(box((0.4, 9.0, 0.7), loc=(x, 0, 1.7), rot=(angle, 0, 0), mat=darkwood("Y")))
    return join(parts, "Main")


@asset("Fence", texture=512, collide="Box", category="BuildingFuture")
def fence():
    parts = []
    for i, x in enumerate((-3.6, -1.8, 0.0, 1.8, 3.6)):
        parts.append(box((0.65, 0.65, 4.3), loc=(x, 0, 2.15), rot=(0, (i % 3 - 1) * 2, 0), mat=darkwood("Z")))
        parts.append(cyl(0.46, 0.8, loc=(x, 0, 4.6), verts=4, mat=darkwood("Z"), r2=0.05))
    parts += [
        box((8.1, 0.28, 0.62), loc=(0, 0.42, 1.7), mat=wood("X")),
        box((8.1, 0.28, 0.62), loc=(0, 0.42, 3.35), mat=wood("X")),
        box((8.1, 0.28, 0.62), loc=(0, -0.42, 2.5), mat=wood("X")),
    ]
    return join(parts, "Main")


@asset("Window", texture=512, collide="Box", category="BuildingFuture")
def window():
    wm = wood("Z")
    parts = [
        box((8.0, 0.8, 4.5), loc=(0, 0, 0.25), mat=wm),
        box((8.0, 0.8, 2.2), loc=(0, 0, 6.9), mat=wm),
        box((2.1, 0.8, 3.6), loc=(-2.95, 0, 4.4), mat=wm),
        box((2.1, 0.8, 3.6), loc=(2.95, 0, 4.4), mat=wm),
        box((4.3, 1.0, 0.55), loc=(0, -0.1, 2.55), mat=darkwood("X")),
        box((4.3, 1.0, 0.55), loc=(0, -0.1, 6.25), mat=darkwood("X")),
        box((0.45, 0.9, 3.9), loc=(-2.0, 0, 4.4), mat=darkwood("Z")),
        box((0.45, 0.9, 3.9), loc=(2.0, 0, 4.4), mat=darkwood("Z")),
        box((0.3, 0.7, 3.6), loc=(0, 0, 4.4), mat=darkwood("Z")),
        box((3.9, 0.7, 0.3), loc=(0, 0, 4.4), mat=darkwood("X")),
        box((4.6, 0.35, 0.4), loc=(0, -0.55, 2.35), mat=darkwood("X")),
        box((1.9, 0.18, 3.6), loc=(-3.1, -0.55, 4.4), mat=wood("Z")),  # shutters opened flat
        box((1.9, 0.18, 3.6), loc=(3.1, -0.55, 4.4), mat=wood("Z")),
    ]
    return join(parts, "Main")


@asset("Ladder", texture=256, collide="None", category="BuildingFuture")
def ladder():
    parts = [
        cyl(0.12, 9.0, loc=(-0.95, 0, 4.5), verts=8, mat=wood("Z")),
        cyl(0.12, 9.0, loc=(0.95, 0, 4.5), verts=8, mat=wood("Z")),
    ]
    for i in range(8):
        parts.append(cyl(0.09, 1.9, loc=(0, 0, 0.9 + i * 1.05), rot=(0, 90, 0), verts=8, mat=darkwood("X")))
    parts.append(tube([(-0.95, 0, 8.8), (-0.95, -0.7, 9.3)], 0.11, verts=8, mat=wood("Z")))
    parts.append(tube([(0.95, 0, 8.8), (0.95, -0.7, 9.3)], 0.11, verts=8, mat=wood("Z")))
    return join(parts, "Main")


@asset("SpikeTrap", texture=512, collide="Box", category="BuildingFuture")
def spike_trap():
    parts = [
        box((7.6, 7.6, 0.5), loc=(0, 0, 0.25), mat=paint("oldwood")),
        box((7.9, 0.5, 0.75), loc=(0, -3.75, 0.4), mat=darkwood("X")),
        box((7.9, 0.5, 0.75), loc=(0, 3.75, 0.4), mat=darkwood("X")),
        box((0.5, 7.9, 0.75), loc=(-3.75, 0, 0.4), mat=wood("Y")),
        box((0.5, 7.9, 0.75), loc=(3.75, 0, 0.4), mat=wood("Y")),
        box((2.2, 2.2, 0.22), loc=(0, 0, 0.6), mat=iron(rust=0.45)),
    ]
    rng = random.Random(13)
    for ix in range(-2, 3):
        for iy in range(-2, 3):
            if ix == 0 and iy == 0:
                continue
            tilt = rng.uniform(-9, 9)
            parts.append(cyl(0.3, 2.3, loc=(ix * 1.45, iy * 1.45, 1.55),
                             rot=(tilt, rng.uniform(-9, 9), 0), verts=8, mat=wood("Z"), r2=0.04))
            parts.append(cyl(0.09, 0.5, loc=(ix * 1.45, iy * 1.45, 2.75), verts=6, mat=steel()))
    return join(parts, "Main")


@asset("TorchPost", texture=512, collide="Hull", category="BuildingFuture")
def torch_post():
    main_parts = [
        ico(0.85, loc=(0, 0, 0.45), scale=(1.1, 1.1, 0.65), level=2, mat=stone(moss=0.2)),
        cyl(0.24, 5.6, loc=(0.15, 0, 3.1), rot=(0, -3, 0), verts=10, mat=paint("bark", grain="Z")),
        torus(0.34, 0.13, loc=(0.02, 0, 5.35), mat=rope()),
        cyl(0.62, 0.9, loc=(0, 0, 6.1), verts=12, mat=iron(rust=0.45), r2=0.45),
        cyl(0.5, 0.35, loc=(0, 0, 5.55), verts=12, mat=iron(rust=0.5)),
    ]
    main = join(main_parts, "Main")
    flame = join([
        ico(0.55, loc=(0, 0, 7.15), scale=(1.0, 1.0, 2.0), level=2, mat=solid("#FF8A30", kind="Neon")),
        ico(0.3, loc=(0.08, 0.03, 6.85), scale=(1.0, 1.0, 1.9), level=2, mat=solid("#FFC94D", kind="Neon")),
    ], "Glow")
    return {"Main": main, "Glow": flame}


@asset("Watchtower", texture=512, collide="Box", category="BuildingFuture")
def watchtower():
    parts = []
    for x in (-2.7, 2.7):
        for y in (-2.7, 2.7):
            parts.append(box((0.85, 0.85, 12.4), loc=(x, y, 6.2), mat=darkwood("Z")))
    for z in (3.2, 7.6, 11.2):
        parts.append(box((6.3, 0.45, 0.6), loc=(0, -2.7, z), mat=wood("X")))
        parts.append(box((6.3, 0.45, 0.6), loc=(0, 2.7, z), mat=wood("X")))
        parts.append(box((0.45, 6.3, 0.6), loc=(-2.7, 0, z), mat=wood("Y")))
        parts.append(box((0.45, 6.3, 0.6), loc=(2.7, 0, z), mat=wood("Y")))
    parts.append(box((7.6, 0.4, 0.65), loc=(0, -2.7, 9.2), rot=(0, 40, 0), mat=wood("X")))
    parts.append(box((7.6, 0.4, 0.65), loc=(0, 2.7, 9.2), rot=(0, -40, 0), mat=wood("X")))
    parts.append(box((0.65, 7.6, 0.4), loc=(-2.7, 0, 9.2), rot=(-40, 0, 0), mat=wood("Y")))
    parts.append(box((0.65, 7.6, 0.4), loc=(2.7, 0, 9.2), rot=(40, 0, 0), mat=wood("Y")))
    parts.append(box((8.2, 8.2, 0.6), loc=(0, 0, 12.7), mat=wood("X")))
    for x in (-3.8, -1.3, 1.3, 3.8):
        parts.append(box((0.4, 0.4, 1.5), loc=(x, -3.85, 13.75), mat=darkwood("Z")))
        parts.append(box((0.4, 0.4, 1.5), loc=(x, 3.85, 13.75), mat=darkwood("Z")))
    for y in (-3.85, 3.85):
        parts.append(box((8.1, 0.35, 0.45), loc=(0, y, 14.45), mat=wood("X")))
        parts.append(box((0.35, 8.1, 0.45), loc=(-3.85, 0, 14.45), mat=wood("Y")))
    for (x, y) in [(-3.6, -3.6), (3.6, -3.6), (-3.6, 3.6), (3.6, 3.6)]:
        parts.append(box((0.55, 0.55, 3.2), loc=(x, y, 14.6), mat=darkwood("Z")))
    roof = cyl(5.6, 3.4, loc=(0, 0, 17.6), rot=(0, 0, 45), verts=4, mat=paint("redcloth"), r2=0.15)
    parts.append(roof)
    parts.append(box((0.45, 0.45, 1.1), loc=(0, 0, 19.5), mat=darkwood("Z")))
    lad = [
        cyl(0.13, 12.8, loc=(-0.95, -3.55, 6.4), rot=(8, 0, 0), verts=8, mat=wood("Z")),
        cyl(0.13, 12.8, loc=(0.95, -3.55, 6.4), rot=(8, 0, 0), verts=8, mat=wood("Z")),
    ]
    for i in range(10):
        lad.append(cyl(0.1, 1.9, loc=(0, -3.55 - (i - 4.5) * 0.14, 1.4 + i * 1.25), rot=(0, 90, 0), verts=8, mat=darkwood("X")))
    return join(parts + lad, "Main")


@asset("Turret", texture=512, collide="Box", category="BuildingFuture")
def turret():
    base_parts = [
        box((4.4, 4.4, 0.8), loc=(0, 0, 0.4), mat=darkwood("X")),
        box((4.7, 4.7, 0.35), loc=(0, 0, 0.95), mat=wood("X")),
        cyl(1.7, 0.55, loc=(0, 0, 1.3), verts=16, mat=paint("oldwood")),
        torus(1.72, 0.1, loc=(0, 0, 1.58), mat=iron(rust=0.4)),
    ]
    for x in (-1.9, 1.9):
        for y in (-1.9, 1.9):
            base_parts.append(box((0.5, 0.5, 1.4), loc=(x, y, 0.7), mat=iron(rust=0.4)))
    base = join(base_parts, "Base")
    head_parts = [
        box((1.0, 4.6, 0.75), loc=(0, -0.4, 2.3), mat=wood("Y")),
        box((1.3, 0.8, 1.4), loc=(0, 1.3, 2.1), mat=darkwood("Z")),
        box((2.6, 0.7, 1.8), loc=(0, -2.15, 2.5), mat=iron(rust=0.35)),
        cyl(0.12, 2.2, loc=(0, -3.1, 2.75), rot=(90, 0, 0), verts=8, mat=wood("Y")),
        cyl(0.14, 0.7, loc=(0, -4.3, 2.75), rot=(90, 0, 0), verts=8, mat=steel(), r2=0.02),
        box((0.5, 0.6, 0.12), loc=(0, -3.75, 3.05), mat=paint("redcloth")),
        torus(0.4, 0.09, loc=(1.55, 0.9, 2.3), rot=(90, 0, 0), mat=iron(rust=0.35)),
        cyl(0.09, 1.1, loc=(1.55, 0.9, 2.3), rot=(0, 90, 0), verts=8, mat=darkwood("X")),
    ]
    arm_pts = [(-2.7, -2.1, 2.75), (-1.4, -2.75, 2.75), (0, -2.85, 2.75), (1.4, -2.75, 2.75), (2.7, -2.1, 2.75)]
    head_parts.append(tube(arm_pts, 0.14, verts=8, mat=darkwood("X")))
    head_parts.append(tube([(-2.7, -2.1, 2.75), (0, -2.35, 2.75), (2.7, -2.1, 2.75)], 0.035, verts=6,
                           mat=paint("cloth", tint=("#CFC6B2", "#E4DAC4", "#F4EDDC"))))
    head = join(head_parts, "Head")
    return {"Base": base, "Head": head}


@asset("StorageChest", texture=512, collide="Box", category="BuildingFuture")
def storage_chest():
    parts = [
        box((3.1, 1.9, 0.55), loc=(0, 0, 0.35), mat=wood("X")),
        box((3.1, 1.9, 0.55), loc=(0, 0, 0.95), mat=darkwood("X")),
        box((3.1, 1.9, 0.5), loc=(0, 0, 1.5), mat=wood("X")),
        box((3.3, 2.05, 0.55), loc=(0, 0, 2.0), mat=darkwood("X")),
        box((3.3, 2.05, 0.35), loc=(0, 0, 2.42), mat=wood("X")),
        box((0.4, 2.1, 2.5), loc=(-1.15, 0, 1.3), mat=iron(rust=0.3)),
        box((0.4, 2.1, 2.5), loc=(1.15, 0, 1.3), mat=iron(rust=0.3)),
        box((0.65, 0.18, 0.85), loc=(0, -1.02, 1.75), mat=paint("brass", rust=0.15)),
        box((0.3, 0.14, 0.4), loc=(0, -1.12, 1.25), mat=iron(rust=0.3)),
        torus(0.35, 0.08, loc=(-1.62, 0, 1.3), rot=(0, 90, 0), mat=iron(rust=0.35)),
        torus(0.35, 0.08, loc=(1.62, 0, 1.3), rot=(0, 90, 0), mat=iron(rust=0.35)),
    ]
    return join(parts, "Main")


# --------------------------------------------------------------------- extra materials & props

@asset("IronIngot", texture=256, collide="None", category="Item")
def iron_ingot():
    parts = []
    for (x, y, z, rz) in [(-0.75, 0, 0.3, 0), (0.8, 0.1, 0.3, 6), (0, 0, 0.88, -4)]:
        ing = box((1.6, 0.85, 0.55), loc=(x, y, z), rot=(0, 0, rz), mat=steel())
        taper(ing, 0.78)
        parts.append(ing)
    return join(parts, "Main")


@asset("IronOre", texture=256, collide="None", category="Item")
def iron_ore():
    main = ico(0.75, loc=(0, 0, 0.55), scale=(1.15, 1.0, 0.85), level=2,
               mat=paint("stone", rust=0.35, speckle=0.8))
    wobble(main, 0.09, 3.0, seed=15)
    ore = paint("ore", speckle=0.6)
    parts = [main]
    for (x, y, z) in [(0.45, -0.35, 0.9), (-0.4, -0.3, 0.65), (0.1, 0.45, 0.95), (-0.55, 0.25, 0.42)]:
        parts.append(ball(0.16, loc=(x, y, z), segs=10, rings=8, mat=ore))
    out = join(parts, "Main")
    cut_below(out, 0.02)
    return out


@asset("PlankStack", texture=256, collide="Box", category="Item")
def plank_stack():
    parts = []
    for i in range(5):
        parts.append(box((4.2, 1.15, 0.34), loc=((i % 2) * 0.12 - 0.06, (i % 3 - 1) * 0.08, 0.2 + i * 0.36),
                         rot=(0, 0, (i - 2) * 1.5), mat=wood("X")))
    return join(parts, "Main")


@asset("Barrel", texture=512, collide="Hull", category="Prop")
def barrel():
    parts = [
        cyl(1.25, 1.1, loc=(0, 0, 0.55), verts=18, mat=paint("oldwood", grain="Z"), r2=1.45),
        cyl(1.45, 1.15, loc=(0, 0, 1.65), verts=18, mat=paint("oldwood", grain="Z"), r2=1.45),
        cyl(1.45, 1.1, loc=(0, 0, 2.75), verts=18, mat=paint("oldwood", grain="Z"), r2=1.25),
        cyl(1.28, 0.15, loc=(0, 0, 3.32), verts=18, mat=darkwood("X")),
        torus(1.52, 0.09, loc=(0, 0, 0.75), mat=iron(rust=0.5)),
        torus(1.56, 0.09, loc=(0, 0, 1.65), mat=iron(rust=0.5)),
        torus(1.52, 0.09, loc=(0, 0, 2.6), mat=iron(rust=0.5)),
    ]
    return join(parts, "Main")


@asset("LootBag", texture=256, collide="None", category="Item")
def loot_bag():
    sack = paint("cloth", tint=("#8F7B5A", "#B49B78", "#D3BE9C"))
    parts = [
        ball(0.95, loc=(0, 0, 0.72), scale=(1.05, 1.0, 0.85), segs=16, rings=12, mat=sack),
        cyl(0.32, 0.5, loc=(0, 0, 1.45), verts=10, mat=sack, r2=0.45),
        torus(0.38, 0.09, loc=(0, 0, 1.32), mat=rope()),
        ball(0.3, loc=(0.08, 0, 1.72), scale=(1.0, 1.0, 0.7), segs=10, rings=8, mat=sack),
        box((0.55, 0.05, 0.45), loc=(0.3, -0.85, 0.7), rot=(12, 0, 8), mat=paint("leather")),
    ]
    bag = join(parts, "Main")
    wobble(bag, 0.03, 2.5, seed=6)
    return bag


@asset("Lantern", texture=256, collide="None", category="Prop")
def lantern():
    frame = iron(rust=0.35)
    parts = [
        cyl(0.55, 0.25, loc=(0, 0, 0.12), verts=6, mat=frame),
        cyl(0.16, 1.3, loc=(0, 0, 0.85), verts=6, mat=frame),
        cyl(0.62, 0.18, loc=(0, 0, 1.55), verts=6, mat=frame),
        cyl(0.5, 0.9, loc=(0, 0, 2.05), verts=6, mat=frame, r2=0.05),
        torus(0.28, 0.06, loc=(0, 0, 2.55), mat=frame),
    ]
    for a in range(6):
        t = a * math.tau / 6
        parts.append(box((0.1, 0.1, 1.15), loc=(math.cos(t) * 0.52, math.sin(t) * 0.52, 0.85), mat=frame))
    main = join(parts, "Main")
    glow = cyl(0.42, 1.05, loc=(0, 0, 0.85), verts=12, mat=solid("#FFB454", kind="Neon"))
    return {"Main": main, "Glow": glow}
