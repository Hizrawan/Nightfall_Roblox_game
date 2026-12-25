# Naga elemen (calon boss 3)

`RAX_Dragons.blend`: 4 naga (Fire, Earth, Wind, Water), satu rig yang sama, 14 animasi, VFX, dan SFX. Belum ada di Roblox.

- Scene `Fire Dragon`, `Earth Dragon`, `Wind Dragon`, `Water Dragon`: satu naga dengan timeline lengkap (klip, VFX, suara, kamera). Tekan Space.
- Scene `Dragons`: keempatnya bersama, tanpa suara.
- 1 unit = 1 stud, 30 fps, depan = +Y. Sekitar 10-11 ribu segitiga dan 57 tulang per naga (4 di antaranya kontrol IK kaki `IK_*`).

| Klip (`Dragon_<nama>`) | Frame | Kena / kejadian |
| --- | --- | --- |
| Idle, Walk, Run, Fly | 120, 40, 18, 36 | loop |
| Roar | 90 | mulut terbuka di frame 24 |
| Attack1_Claw | 42 | cakar mendarat di frame 18 (0,6 s) |
| Attack2_FireBreath | 105 | semburan frame 33-76 |
| Attack2_EarthQuake | 90 | hentakan frame 33 (1,1 s) |
| Attack2_Tornado | 100 | pusaran frame 18-80 |
| Attack2_TidalWave | 105 | semburan frame 37-76, ombak mulai frame 42 |
| TakeOff, Land | 44, 40 | lepas landas sekitar 18, mendarat sekitar 24 |
| Hurt, Death | 18, 80 | badan jatuh di frame 48 |

VFX: collection `<Elemen> VFX`, action `VFX_<Elemen>_*`. Suara: `sfx/*.ogg`, dibuat `make_sfx.py` (sintesis, tanpa sampel).
Model: `dragon_model.py` -> `export_models.py` -> `DragonModels.glb`. Pratinjau: `preview/*.mp4`.
Sebelum masuk Roblox: gerakan kaki memakai IK, jadi ekspor dengan animasi yang di-bake (glTF: sampling animations, deform bones only).
