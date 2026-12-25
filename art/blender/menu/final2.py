import sys,os; sys.path.insert(0,'/home/claude/skins')
sys.argv=['x','__none__']; import final, models2, render2, bpy, render
O='/mnt/user-data/outputs/menu3d'; [os.makedirs(f'{O}/{d}',exist_ok=True) for d in ('meshes','raw','blender')]; final.OUT=O; A=[]
for f in models2.ALL:
    m=f(); m.bake(72); print('##',m.name,len(m.tris),final.export(m),flush=True); A.append(m)
    if 'Badge' in m.name: render2.shoot(m,f'{O}/raw/{m.name}.png',1024,64,yaw=8,pitch=5,fit=.80)
    elif m.name in ('IconTierForager','HatBuilder','IconClassScout','IconClassMedic'): render2.shoot(m,f'/home/claude/skins/out2/{m.name}.png')
render.setup(64,1); ms=render.mats()
for i,m in enumerate(A): o=render.build(m,ms); o.location=((i%6)*4,0,-(i//6)*4)
bpy.ops.wm.save_as_mainfile(filepath=O+'/blender/RAX_MenuArt.blend'); bpy.ops.export_scene.gltf(filepath=O+'/blender/RAX_MenuArt.glb',export_format='GLB')
