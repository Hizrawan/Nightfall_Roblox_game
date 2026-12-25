import bpy, sys, math, os, pickle
import numpy as np
from mathutils import Vector, Matrix
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import models
def lin(c): return np.where(c <= .04045, c / 12.92, ((c + .055) / 1.055) ** 2.4)
def setup(res, samples):
    bpy.ops.wm.read_factory_settings(use_empty=True); s = bpy.context.scene
    s.render.engine = 'CYCLES'; s.cycles.samples = samples; s.cycles.use_denoising = True; s.render.film_transparent = True
    s.render.resolution_x = s.render.resolution_y = res; s.view_settings.view_transform = 'Standard'; s.cycles.max_bounces = 4
    w = bpy.data.worlds.new('w'); s.world = w; w.use_nodes = True; w.node_tree.nodes['Background'].inputs[0].default_value = (.55, .65, .9, 1); w.node_tree.nodes['Background'].inputs[1].default_value = .8
    return s
def mats():
    out = {}
    for k in ('main', 'metal', 'glow'):
        m = bpy.data.materials.new(k); m.use_nodes = True; nt = m.node_tree; b = nt.nodes['Principled BSDF']; a = nt.nodes.new('ShaderNodeVertexColor'); a.layer_name = 'Col'
        nt.links.new(a.outputs[0], b.inputs['Base Color'])
        if k == 'main': b.inputs['Roughness'].default_value = .55
        if k == 'metal': b.inputs['Roughness'].default_value = .32; b.inputs['Metallic'].default_value = .22
        if k == 'glow': nt.links.new(a.outputs[0], b.inputs['Emission Color']); b.inputs['Emission Strength'].default_value = 1.0
        out[k] = m
    return out
def build(model, ms, glow=True):
    kinds = ['main', 'metal', 'glow']; vs, fs, cs, mi = [], [], [], []
    for P, c, k in model.tris:
        fs.append((len(vs), len(vs) + 1, len(vs) + 2)); vs += [tuple(p) for p in P]; cs.append(c); mi.append(kinds.index(k))
    me = bpy.data.meshes.new(model.name); me.from_pydata(vs, [], fs); [me.materials.append(ms[k]) for k in kinds]
    me.polygons.foreach_set('material_index', mi); lay = me.color_attributes.new('Col', 'FLOAT_COLOR', 'CORNER')
    a = np.ones((len(cs) * 3, 4), np.float32); a[:, :3] = np.repeat(lin(np.array(cs)), 3, 0); lay.data.foreach_set('color', a.ravel())
    o = bpy.data.objects.new(model.name, me); bpy.context.scene.collection.objects.link(o); return o
def light(rig, loc, e, size, col):
    l = bpy.data.lights.new('l', 'AREA'); l.energy = e; l.size = size; l.color = col; o = bpy.data.objects.new('l', l); o.location = loc; bpy.context.scene.collection.objects.link(o)
    o.rotation_euler = (Vector((0, 0, 0)) - Vector(loc)).to_track_quat('-Z', 'Y').to_euler()
# weapon -> (angle in the picture, yaw, y range to frame or None)
VIEW = {'Axe': (48, 24, None), 'Pickaxe': (48, 24, None), 'Machete': (45, 26, None), 'Spear': (45, 26, (1.5, 5.4)), 'Bow': (-28, 24, None)}
def shoot(model, path, res=512, samples=24, rng=None, fit=.86):
    s = setup(res, samples); o = build(model, mats()); base = [k for k in VIEW if model.name.startswith(k)][0]; ang, yaw, rr = VIEW[base]; rr = rng or rr
    # camera looks along -X from +X: picture right = +Y, up = +Z ; axe edges hang down, so flip Z up in the picture
    R = Matrix.Rotation(math.radians(yaw), 4, 'Z') @ Matrix.Rotation(math.radians(12), 4, 'Y') @ Matrix.Rotation(math.radians(ang), 4, 'X')
    o.matrix_world = R; bpy.context.view_layer.update()
    pts = [R @ Vector(p) for P, _, _ in model.tris for p in P if rr is None or rr[0] <= p[1] <= rr[1]]
    lo = [min(p[i] for p in pts) for i in (1, 2)]; hi = [max(p[i] for p in pts) for i in (1, 2)]; cy, cz = (lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2
    rad = max(math.hypot(p[1] - cy, p[2] - cz) for p in pts)
    cam = bpy.data.cameras.new('c'); cam.type = 'ORTHO'; cam.ortho_scale = 2 * rad / fit; co = bpy.data.objects.new('c', cam); co.location = (20, cy, cz); co.rotation_euler = (math.radians(90), 0, math.radians(90)); s.collection.objects.link(co); s.camera = co
    for loc, e, sz, col in (((7, -5, 7), 1700, 4, (1, .95, .86)), ((6, 7, -2), 620, 5, (.65, .78, 1)), ((-6, 5, 6), 1900, 3, (.75, .85, 1)), ((-5, -6, -3), 600, 3, (1, .7, .55))): light(o, loc, e, sz, col)
    s.render.filepath = path; bpy.ops.render.render(write_still=True)
if __name__ == '__main__':
    names = sys.argv[2:]; mode = sys.argv[1]
    for f in models.ALL:
        if names and f.__name__ not in names: continue
        m = f(); n = len(m.tris); m.bake(24 if mode == 'draft' else 64)
        ys = [p[1] for t in m.tris for p in t[0]]; zs = [p[2] for t in m.tris for p in t[0]]
        print('##', f.__name__, n, 'y %.2f %.2f z %.2f %.2f' % (min(ys), max(ys), min(zs), max(zs)), flush=True)
        shoot(m, f'/home/claude/skins/out/{f.__name__}.png', 512 if mode == 'draft' else 1024, 12 if mode == 'draft' else 64)
