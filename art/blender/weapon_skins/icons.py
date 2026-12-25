from PIL import Image, ImageDraw, ImageFilter, ImageChops
import numpy as np, math, random, os
OUT='/mnt/user-data/outputs/skins'; os.makedirs(OUT+'/icons',exist_ok=True)
T={'AxeEmberDrake':('#ff8a2a','#7a1f1a','#1f0a16'),'AxeFrostShard':('#7fe0ff','#1f5a9a','#0a1636'),'PickaxeGolem':('#8cf07a','#1f6a4a','#0a2420'),'PickaxeRaven':('#c79aff','#5a2a90','#170b2e'),
'MacheteKeris':('#ffcf5a','#8a2a4a','#240a20'),'MacheteShark':('#6ff0ff','#14688a','#07203a'),'SpearTrident':('#6ff5e4','#107a80','#06262e'),'SpearMoon':('#ffe69a','#4a3aa0','#120e34'),'BowDawnwing':('#ffd66a','#c0502a','#34101e'),'BowSakura':('#ffb6d2','#8a3a6a','#220f2c')}
h=lambda s:np.array([int(s[i:i+2],16) for i in (1,3,5)],float)
S=1024
yy,xx=np.mgrid[0:S,0:S].astype(np.float32); cx=cy=S/2; R=np.hypot(xx-cx,yy-cy)/(S/2); A=np.arctan2(yy-cy,xx-cx)
sheet=Image.new('RGB',(5*512,2*512),(20,22,32))
for i,(n,(hi,mid,lo)) in enumerate(T.items()):
    t=np.clip(R/1.05,0,1)[...,None]; bg=h(mid)*(1-t)**1.0*1.15+h(lo)*(1-(1-t)**1.0)
    ray=(np.clip(np.cos(A*9+i),0,1)**3*np.clip(1-R/.95,0,1)*np.clip(R*4,0,1)*.30)[...,None]; bg=bg*(1-ray)+h(hi)*ray
    im=Image.fromarray(np.clip(bg,0,255).astype(np.uint8)).convert('RGB')
    w=Image.open(f'{OUT}/raw/{n}.png').convert('RGBA')
    if not n.startswith('Bow'):
        k=int(S*1.1); w=w.resize((k,k),Image.LANCZOS).crop(((k-S)//2,(k-S)//2,(k-S)//2+S,(k-S)//2+S))
    a=w.split()[3]
    circ=Image.new('L',(S,S),0); ImageDraw.Draw(circ).ellipse((34,34,S-34,S-34),fill=255); a=ImageChops.multiply(a,circ); w.putalpha(a)
    for rad,k in ((70,.55),(22,.75)):
        g=a.resize((256,256)).filter(ImageFilter.GaussianBlur(rad/4)).resize((S,S)).point(lambda p:int(p*k)); im.paste(Image.new('RGB',(S,S),tuple(int(x) for x in h(hi))),(0,0),g)
    d=a.resize((256,256)).filter(ImageFilter.GaussianBlur(3)).resize((S,S)).point(lambda p:int(p*.7)); im.paste(Image.new('RGB',(S,S),tuple(int(x*.5) for x in h(lo))),(10,16),d)
    dr=ImageDraw.Draw(im); r=random.Random(i)
    for _ in range(26):
        q=r.uniform(.45,.88); an=r.uniform(0,6.28); x,y=cx+math.cos(an)*q*S/2,cy+math.sin(an)*q*S/2; z=r.uniform(3,9); dr.polygon([(x,y-z*1.7),(x+z,y),(x,y+z*1.7),(x-z,y)],fill=tuple(int(c) for c in h(hi)*.55+255*.45))
    im.paste(w,(0,0),w)
    dr.ellipse((22,22,S-22,S-22),outline=(232,186,84),width=17); dr.ellipse((41,41,S-41,S-41),outline=(120,80,30),width=4)
    out=im.resize((512,512),Image.LANCZOS); out.save(f'{OUT}/icons/{n}_512.png'); sheet.paste(out,(i%5*512,i//5*512))
sheet.resize((2000,800),Image.LANCZOS).save(OUT+'/katalog_ikon.png')
