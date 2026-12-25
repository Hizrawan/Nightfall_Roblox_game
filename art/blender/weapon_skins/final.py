"""HQ icons (art/icons/shop) + game meshes (src/tools/PropMeshes) + .blend/.glb sources."""
import sys, json, os, math
import numpy as np, bpy
import models, render
from kit import v
OUT='/mnt/user-data/outputs/skins'; [os.makedirs(f'{OUT}/{d}',exist_ok=True) for d in ('meshes','raw','blender')]
MAT={'main':'leather','metal':'steel','glow':'glowwhite'}
def export(m):
    parts=[]
    for kind in ('main','metal','glow'):
        seen={};V=[];F=[];pal={};P=[];K=[]
        for tri,c,k in m.tris:
            if k!=kind: continue
            ids=[]
            for p in tri:
                q=(round(p[0]*1000),round(p[2]*1000),round(-p[1]*1000))
                if q not in seen: seen[q]=len(seen); V+=q
                ids.append(seen[q])
            if len(set(ids))<3: continue
            rgb=tuple(int(min(255,round(x*255/5)*5)) for x in c)
            if rgb not in pal: pal[rgb]=len(pal); P+=rgb
            F+=ids; K.append(pal[rgb])
        if F: parts.append({'Mat':MAT[kind],'V':V,'F':F,'P':P,'C':K,'S':1000})
    s=json.dumps(parts,separators=(',',':')); open(f'{OUT}/meshes/{m.name}.json','w').write(s+'\n'); return len(s)
names=[a for a in sys.argv[1:] if a!='--mesh']; allm=[]
for f in models.ALL:
    if names and f.__name__ not in names: continue
    m=f(); m.bake(96); n=export(m); print('##',m.name,len(m.tris),n,flush=True)
    if '--mesh' in sys.argv: allm.append(m); continue
    shot=models.Model(m.name); shot.tris=list(m.tris)
    if m.name.startswith('Bow'):
        for z in (1.98,-1.98): shot.tube([v(0,-.42,z),v(0,-.45,0)],.018,'#fff6dc','glow',n=5)
    render.shoot(shot,f'{OUT}/raw/{m.name}.png',1024,72); allm.append(m)
if not names:
    render.setup(64,1); ms=render.mats()
    for i,m in enumerate(allm):
        o=render.build(m,ms); o.location=((i%5)*4,0,-(i//5)*7)
    bpy.ops.wm.save_as_mainfile(filepath=f'{OUT}/blender/RAX_WeaponSkins.blend'); bpy.ops.export_scene.gltf(filepath=f'{OUT}/blender/RAX_WeaponSkins.glb',export_format='GLB')
