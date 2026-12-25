"""Original, fully synthesised dragon sounds (no samples). Run: blender -b -P make_sfx.py   -> sfx/*.ogg
Lengths match the clips (30 fps), so every sound starts on frame 0 of its animation."""
import numpy as np, os, aud
SR = 44100; D = os.path.dirname(os.path.abspath(__file__))+"/sfx"; os.makedirs(D, exist_ok=True); R = np.random.default_rng(11)
T = lambda s: np.arange(int(s*SR))/SR
def env(s, pts): t = T(s); return np.interp(t, [p[0] for p in pts], [p[1] for p in pts])
def noise(n): return R.standard_normal(n)
def band(x, lo, hi, soft=.35):
    f = np.fft.rfftfreq(len(x), 1/SR)+1e-6; g = 1/(1+(lo/f)**(2/soft))/(1+(f/hi)**(2/soft)); return np.fft.irfft(np.fft.rfft(x)*g, len(x))
def norm(x, p=1.0): return x/(np.max(np.abs(x))+1e-9)*p
def reverb(x, sec=1.2, mix=.25, hi=3500):
    n = int(sec*SR); ir = band(noise(n)*np.exp(-np.arange(n)/SR*5.5/sec), 90, hi); ir /= np.sqrt(np.sum(ir**2)); L = len(x)+n
    return np.concatenate([x, np.zeros(n)])*(1-mix)+np.fft.irfft(np.fft.rfft(x, L)*np.fft.rfft(ir, L), L)*mix
def add(a, b, at=0.0, g=1.0):
    i = int(at*SR); n = max(len(a), i+len(b)); o = np.zeros(n); o[:len(a)] = a; o[i:i+len(b)] += b*g; return o
def slow(n, hz): m = max(4, int(n/SR*hz)+3); return np.interp(np.linspace(0, m-1, n), np.arange(m), R.uniform(-1, 1, m))
def voice(sec, pitch, amp, forms, rough=.5, breath=.35, bright=1.0):
    """Growl: detuned saws + sub octave, throat flutter, moving formants, breath noise."""
    n = int(sec*SR); f0 = env(sec, pitch)*(1+.035*slow(n, 22)+.02*slow(n, 70)); s = np.zeros(n)
    for k, g in ((.5, .8), (1, 1), (1.007, .7), (1.5, .35), (.252, .5)): ph = np.cumsum(f0*k)/SR; s += g*(2*(ph % 1)-1)
    fl = env(sec, [(p[0], p[1]*.42) for p in pitch])*(1+.25*slow(n, 9)); s *= 1-rough*(.5+.5*np.sin(2*np.pi*np.cumsum(fl)/SR)); s += breath*3*band(noise(n), 300, 5200)*(1+.5*slow(n, 30)); o = np.zeros(n); t = np.linspace(0, 1, n)
    for a, b, bw, g in forms:  # formant glides from a to b
        for j in range(5): c = a+(b-a)*j/4; o += band(s, c*(1-bw), c*(1+bw))*np.clip(1-np.abs(t*4-j), 0, 1)*g
    return norm(np.tanh(2.6*norm(o+.35*band(s, 40, 170)+.12*bright*band(s, 2200, 6500))))*env(sec, amp)
def boom(sec=1.2, f=70, end=28, crack=.5):
    t = T(sec); fr = end+(f-end)*np.exp(-t*9); return norm(np.sin(2*np.pi*np.cumsum(fr)/SR)*np.exp(-t*4.2/sec)+crack*band(noise(len(t)), 60, 1400)*np.exp(-t*16)+.35*crack*band(noise(len(t)), 40, 260)*np.exp(-t*5))
def whoosh(sec, lo, hi, peak=.45, sharp=2.2):
    t = np.linspace(0, 1, int(sec*SR)); e = np.exp(-((t-peak)/.2)**2*sharp); x = noise(len(t)); o = np.zeros(len(t))
    for j in range(7): c = lo*(hi/lo)**(j/6); o += band(x, c*.7, c*1.4)*np.exp(-((e-j/6)*3.2)**2)
    return norm(o*e*np.minimum(1, (1-t)*12)*np.minimum(1, t*12))
def rumble(sec, lo=28, hi=140): n = int(sec*SR); return norm(band(noise(n), lo, hi)*(1+.6*slow(n, 7)))
def clicks(sec, rate, lo, hi, dec=.012):
    n = int(sec*SR); x = np.zeros(n)
    for i in R.integers(0, n, int(rate*sec)): L = min(n-i, int(dec*SR*6)); x[i:i+L] += R.uniform(.2, 1)**2*noise(L)*np.exp(-np.arange(L)/(dec*SR*R.uniform(.4, 1.6)))
    return norm(band(x, lo, hi))
def save(name, x, peak=.89, dry=False):
    x = np.asarray(x); f = int(.004*SR); x = x-np.mean(x); x[:f] *= np.linspace(0, 1, f); e = min(int(.08*SR), len(x)); x[-e:] *= np.linspace(1, 0, e); x = norm(x, peak).astype(np.float32)
    aud.Sound.buffer(x.reshape(-1, 1), SR).write(f"{D}/{name}.ogg", SR, 1, aud.FORMAT_S16, aud.CONTAINER_OGG, aud.CODEC_VORBIS, 160000); print("SFX", name, round(len(x)/SR, 2), "s rms", round(20*np.log10(np.sqrt(np.mean(x**2))), 1), "dB")
VO = {"Fire": (1.0, 1.0), "Earth": (.74, .7), "Wind": (1.42, 1.35), "Water": (1.12, .95)}
def F(k): return [(330*k, 560*k, .3, 1), (820*k, 1150*k, .22, .7), (1900*k, 2300*k, .2, .38)]
for el, (p, br) in VO.items():
    k = p**.6; roar = voice(2.0, [(0, 62*p), (.22, 128*p), (.9, 112*p), (1.5, 84*p), (2, 48*p)], [(0, 0), (.1, .75), (.25, 1), (1.2, .9), (1.65, .4), (2, 0)], F(k), .55, .4, br); pre = voice(.62, [(0, 45*p), (.62, 58*p)], [(0, 0), (.3, .35), (.62, .15)], F(k*.75), .7, .6, .5)
    x = add(add(pre, roar, .62), rumble(2.2)*env(2.2, [(0, 0), (.2, .5), (1.5, .3), (2.2, 0)]), .66)
    if el == "Wind": x = add(x, whoosh(1.9, 500, 2600, .4), .7, .35)
    if el == "Water": x = add(x, clicks(1.8, 60, 500, 2400, .02)*env(1.8, [(0, 0), (.3, 1), (1.8, 0)]), .75, .3)
    if el == "Earth": x = add(x, clicks(1.8, 45, 80, 900, .03)*env(1.8, [(0, 0), (.3, 1), (1.8, 0)]), .75, .45)
    if el == "Fire": x = add(x, clicks(1.8, 90, 900, 6000, .006)*env(1.8, [(0, 0), (.3, 1), (1.8, 0)]), .75, .3)
    save("Roar_"+el, reverb(x, 1.5, .28)); save("Hurt_"+el, reverb(voice(.6, [(0, 150*p), (.12, 190*p), (.6, 88*p)], [(0, 0), (.03, 1), (.25, .7), (.6, 0)], F(k*1.15), .45, .45, br), .6, .18))
    die = voice(2.3, [(0, 135*p), (.25, 150*p), (1.1, 92*p), (2.3, 34*p)], [(0, 0), (.06, 1), (.7, .75), (1.6, .35), (2.3, 0)], F(k*.95)[:2]+[(2100*k, 1200*k, .2, .3)], .65, .5, br); die = add(die, boom(1.4, 78, 26, .6), 1.6, 1.0); die = add(die, boom(.9, 60, 28, .4), 1.95, .5); save("Death_"+el, reverb(die, 1.4, .25))
# special attacks: same length as the clip
n = 3.5; g = env(n, [(1.02, 0), (1.12, 1), (2.45, .9), (2.75, 0)]); N = int(n*SR); fire = band(noise(N), 60, 900)*(1+.55*slow(N, 14))+.5*band(noise(N), 900, 5000)*(1+.7*slow(N, 26))+1.4*rumble(n, 35, 160)
x = whoosh(1.05, 180, 1500, .75, 1.4)*.45; x = add(x, voice(1.0, [(0, 48), (1, 66)], [(0, 0), (.8, .4), (1, 0)], F(.8), .7, .7)); x = add(x, norm(fire)*g); x = add(x, clicks(n, 160, 900, 7000, .005)*env(n, [(1.05, 0), (1.3, 1), (2.6, .9), (3.4, 0)]), 0, .5); x = add(x, boom(.8, 95, 38, .7), 1.03, .7); x = add(x, voice(1.6, [(0, 92), (1.6, 78)], [(0, 0), (.1, .5), (1.3, .4), (1.6, 0)], F(1), .6, .3), 1.05, .45); save("Attack2_FireBreath", reverb(x, 1.1, .18))
n = 3.0; x = voice(.95, [(0, 40), (.6, 82), (.95, 70)], [(0, 0), (.5, .8), (.95, .1)], F(.72), .6, .4, .7)*.6; hit = add(add(boom(2.0, 88, 22, 1.0), boom(1.2, 140, 45, .9), .02, .7), rumble(1.9, 25, 120)*env(1.9, [(0, 1), (.8, .7), (1.9, 0)]), .02, .9); x = add(x, hit, 1.08, 1.25); x = add(x, clicks(1.7, 85, 70, 1900, .035)*env(1.7, [(0, .7), (.15, 1), (.7, .8), (1.7, 0)]), 1.12, 1.0)
for i in range(8): x = add(x, boom(.45, 170-9*i, 60, 1.0), 1.14+i*.057, .42)
save("Attack2_EarthQuake", reverb(x, 1.5, .22))
n = 3.33; N = int(n*SR); sw = np.zeros(N); w = band(noise(N), 150, 4200); t = T(n); m = .5+.5*np.sin(2*np.pi*np.cumsum(env(n, [(0, .8), (1.2, 2.4), (2.4, 2.6), (3.33, 1)]))/SR)
for j in range(6): c = 260*1.55**j; sw += band(w, c*.8, c*1.25)*np.exp(-((m-j/5)*2.6)**2)*(1.0-.09*j)
x = norm(sw)*env(n, [(.5, 0), (1.1, .85), (2.3, 1), (2.9, .3), (3.33, 0)]); h = np.sin(2*np.pi*np.cumsum(420+170*m+35*slow(N, 6))/SR)*env(n, [(.8, 0), (1.5, .12), (2.4, .14), (3, 0)]); x = x+h+.8*rumble(n, 35, 130)*env(n, [(.6, 0), (1.2, .8), (2.4, .7), (3.2, 0)])
for f in (.75, 1.35, 1.95): x = add(x, whoosh(.5, 110, 900, .45), f-.2, .8)
x = add(x, voice(1.3, [(0, 90), (.3, 175), (1.3, 120)], [(0, 0), (.15, .7), (1, .5), (1.3, 0)], F(1.25), .5, .5, 1.3), .8, .42); save("Attack2_Tornado", reverb(x, 1.3, .22))
n = 3.5; N = int(n*SR); wat = band(noise(N), 180, 2600)*(1+.4*slow(N, 18))+.45*band(noise(N), 2600, 8000)*(1+.5*slow(N, 34)); x = voice(1.1, [(0, 55), (.8, 105), (1.1, 80)], [(0, 0), (.6, .6), (1.1, .1)], F(1.0), .6, .4)*.55; x = add(x, whoosh(1.0, 160, 900, .7), .1, .4); x = add(x, norm(wat)*env(n, [(1.15, 0), (1.28, .85), (2.4, .8), (2.8, .25), (3.5, 0)])); x = add(x, boom(1.0, 85, 34, .9), 1.2, .8)
for at, gg in ((1.35, 1.0), (1.85, .8)): L = 1.35; x = add(x, norm(band(noise(int(L*SR)), 60, 1500))*env(L, [(0, 0), (.55, .8), (.75, 1), (1.35, 0)]), at, gg)
N2 = int(2.0*SR); bub = np.zeros(N2)
for i in R.integers(0, N2-4000, 70): t = np.arange(4000)/SR; f = R.uniform(350, 1300); bub[i:i+4000] += np.sin(2*np.pi*(f*t+f*3*t*t))*np.exp(-t*55)*R.uniform(.2, 1)
x = add(x, norm(bub), 1.4, .32); save("Attack2_TidalWave", reverb(x, 1.2, .2))
# shared
x = whoosh(.42, 350, 3800, .55, 2.6); x = add(x, whoosh(.36, 600, 5200, .5, 3), .05, .5); x = add(np.zeros(int(.33*SR)), x); x = add(x, boom(.6, 115, 42, .9), .6, .85); x = add(x, clicks(.35, 70, 300, 3500, .012)*env(.35, [(0, 1), (.35, 0)]), .61, .5); x = add(x, voice(.75, [(0, 70), (.3, 128), (.75, 76)], [(0, 0), (.25, .7), (.75, 0)], F(1.05), .55, .4), .22, .5); save("Attack1_Claw", reverb(x, .6, .15))
b1 = band(noise(int(1.9*SR)), 160, 1300)*env(1.9, [(0, 0), (.7, .5), (1.0, .15), (1.9, 0)]); b2 = voice(1.8, [(0, 38), (.7, 44), (1.8, 33)], [(0, 0), (.5, .5), (1.8, 0)], F(.75), .85, .9, .4); save("Idle_Breath", reverb(add(add(np.zeros(int(3.9*SR)), norm(b1), .1, .5), b2, 1.95, .8), .7, .15), .6)
save("Footstep", reverb(add(boom(.5, 92, 34, .7), clicks(.25, 60, 200, 2200, .01)*env(.25, [(0, 1), (.25, 0)]), .015, .3), .4, .12), .8)
save("WingFlap", reverb(add(whoosh(.75, 70, 700, .4, 1.8), boom(.4, 65, 34, .3), .24, .35), .5, .12), .8)
x = voice(.55, [(0, 55), (.55, 88)], [(0, 0), (.4, .4), (.55, 0)], F(.9), .6, .5)*.5; x = add(x, whoosh(.9, 80, 1100, .42, 1.5), .4); x = add(x, boom(.5, 75, 36, .7), .5, .5); save("TakeOff", reverb(x, .8, .18))
x = add(whoosh(.9, 80, 900, .5, 1.5)*.6, boom(1.2, 90, 27, .9), .75, 1.1); x = add(x, clicks(.6, 60, 100, 1800, .02)*env(.6, [(0, 1), (.6, 0)]), .78, .45); save("Land", reverb(x, .9, .18))
