import bpy, sys, math, os
sys.path.insert(0, '/home/claude/skins')
from mathutils import Vector, Matrix
import models2, render
def shoot(model, path, res=400, samples=12, yaw=14, pitch=10, fit=.92):
    s = render.setup(res, samples); o = render.build(model, render.mats()); hat = model.name.startswith('Hat')
    # front: -Y for emblems, +Y for hats. Turn it to +X, where the camera is.
    R = Matrix.Rotation(math.radians(pitch), 4, 'Y') @ Matrix.Rotation(math.radians((-90 if hat else 90) + (yaw + 14 if hat else yaw)), 4, 'Z'); o.matrix_world = R; bpy.context.view_layer.update()
    pts = [R @ Vector(p) for P, _, _ in model.tris for p in P]; lo = [min(p[i] for p in pts) for i in (1, 2)]; hi = [max(p[i] for p in pts) for i in (1, 2)]; cy, cz = (lo[0] + hi[0]) / 2, (lo[1] + hi[1]) / 2
    rad = max(hi[0] - lo[0], hi[1] - lo[1]) / 2; cam = bpy.data.cameras.new('c'); cam.type = 'ORTHO'; cam.ortho_scale = 2 * rad / fit; co = bpy.data.objects.new('c', cam); co.location = (20, cy, cz); co.rotation_euler = (math.radians(90), 0, math.radians(90)); s.collection.objects.link(co); s.camera = co
    for loc, e, sz, col in (((7, -4, 7), 1500, 4, (1, .95, .86)), ((8, 6, -1), 520, 5, (.7, .8, 1)), ((-6, 5, 6), 1500, 3, (.75, .85, 1)), ((-5, -6, 2), 700, 3, (1, .75, .6))): render.light(o, loc, e, sz, col)
    s.render.filepath = path; bpy.ops.render.render(write_still=True)
if __name__ == '__main__':
    os.makedirs('/home/claude/skins/out2', exist_ok=True)
    for f in models2.ALL:
        if len(sys.argv) > 1 and f.__name__ not in sys.argv[1:]: continue
        m = f(); m.bake(24); print('##', m.name, len(m.tris), flush=True); shoot(m, f'/home/claude/skins/out2/{m.name}.png')
