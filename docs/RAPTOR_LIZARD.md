# Raptor Lizard (RAX) — model, rig & 12 animasi

> Belum dipakai di game: angka dan suaranya ada di `archive/raptor_lizard/README.md`.

Monster **Raptor Lizard** dari character sheet RAX (Uncommon · Melee / Charge), dibuat 100% dari
script Blender di repo ini dan siap diimpor ke Roblox Studio. Ukurannya **~3× monster yang sudah
ada**: ±24,9 stud ujung hidung ke ujung ekor dan ±14,9 stud tinggi (WildBoar 8,33 panjang,
NightStalker 8,22 panjang).

**Status:** model, rig, tekstur, ekspor, dan 12 klip sudah jadi dan lolos cek headless Blender
(re-import FBX & parse GLB). **Belum pernah dibuka/diimpor di Roblox Studio** — langkah impor,
upload animasi, dan playtest di bawah masih manual.

## 1. File

| File | Isi |
|---|---|
| `assets/monsters/RaptorLizard.fbx` | Rig + mesh skinned + **12 take animasi** (satu NLA track per klip). Ini yang diimpor ke Studio. |
| `assets/monsters/RaptorLizard.glb` | Backup glTF (mesh + tekstur tertanam + 12 animasi); untuk viewer/inspeksi. |
| `assets/monsters/RaptorLizard_Color.png` | Base color 2048×2048 (kulit slate-abu, perut tan, war-paint crimson, mata amber, gigi ivory, cakar gelap). |
| `assets/monsters/RaptorLizard_Normal.png` | Normal map 2048×2048 (sisik, kerutan, garis war-paint). |
| `assets/monsters/RaptorLizard_Rough.png` | Roughness 2048×2048 (dibaca Roblox sebagai metalness map; non-logam). |
| `assets/monsters/RaptorLizard.json` | Manifest: tris, verts, bones, bbox, ukuran, daftar klip. |
| `assets/monsters/previews/RaptorLizard_{hero,side,rear34,front}.png` | Render Cycles 1280×960, view transform Standard. |
| `art/blender/raptor_lizard/build_raptor.py` | Generator lengkap: model, rig, bobot, UV, bake tekstur, klip animasi, preview, ekspor. |
| `art/blender/raptor_lizard/RaptorLizard_source.blend` | Scene sumber (tekstur ter-pack), untuk diedit manual di Blender. |

## 2. Spesifikasi

- **Tris:** 18.300 (di bawah batas aman Roblox ±20.000; WildBoar/NightStalker ±17.700).
- **Verts:** 9.346; 1 material (`RaptorLizard_Baked`); UV tunggal `UVMap`; maks 4 pengaruh tulang per vertex.
- **Ukuran (stud, 1 unit Blender = 1 stud):** X 7,44 (lebar) × Y 24,87 (panjang) × Z 14,94 (tinggi).
  Bbox: `(-3.72, -10.89, 0.18)` → `(3.72, 13.97, 15.12)`. Depan = -Y Blender (= -Z Roblox), atas = +Z, origin di tengah dasar.
- **Tulang:** 30 (29 deform + `Root` non-deform di origin).

```
Root (origin, ground)
└─ Hips
   ├─ Spine ─ Chest
   │          ├─ Neck ─ Neck2 ─ Head ─ Jaw
   │          ├─ Tail1 ─ Tail2 ─ Tail3 ─ Tail4 ─ Tail5 ─ Tail6
   │          ├─ UpperArm.L ─ Forearm.L ─ Hand.L
   │          └─ UpperArm.R ─ Forearm.R ─ Hand.R
   ├─ Thigh.L ─ Shin.L ─ Metatarsus.L ─ Foot.L ─ Toe.L
   └─ Thigh.R ─ Shin.R ─ Metatarsus.R ─ Foot.R ─ Toe.R
```

`.L` = sisi +X (kiri bila menghadap -Y). Detail keras (gigi, cakar, pita crest, spike punggung/ekor,
mata, lidah, langit-langit mulut, rahang bawah) menempel 1,0 ke tulangnya masing-masing; badan
di-weight otomatis lalu dirapikan (maks 4 pengaruh, dinormalisasi).

## 3. Daftar klip (30 fps)

| Klip | Frame | Detik | Loop | Isi |
|---|---|---|---|---|
| `Idle` | 90 | 3.000 | ya | Napas, ekor bergoyang pelan, kepala melihat sekeliling, rahang sedikit menganga. |
| `Walk` | 36 | 1.200 | ya | Langkah pelan mengendap, bipedal. |
| `Run` | 20 | 0,667 | ya | Sprint cepat membungkuk ke depan, ekor lurus ke belakang. |
| `Attack` | 24 | 0,800 | tidak | Cakaran kanan cepat dengan teriakan. |
| `Bite` | 30 | 1.000 | tidak | Serangan gigit: angkat kepala, hap lalu gigit dan menggoyang. |
| `ClawSlash` | 28 | 0,933 | tidak | Sapuan cakar kiri–kanan bergantian. |
| `TailWhip` | 36 | 1.200 | tidak | Putaran badan 360° dengan sambaran ekor. |
| `Roar` | 50 | 1,667 | tidak | Pose intimidasi: kepala terangkat, rahang terbuka lebar, dada membusung. |
| `Charge` | 48 | 1.600 | tidak | Awalan membungkuk lalu menerjang ke depan. |
| `Leap` | 36 | 1.200 | tidak | Lompatan ke depan dengan cakar terangkat lalu mendarat. |
| `Hurt` | 18 | 0,600 | tidak | Flinch tersentak ke belakang. |
| `Death` | 42 | 1.400 | tidak | Roboh ke samping, kaki terlipat, kepala jatuh, rahang ternganga. |

Semua klip memakai pivot `Root`, jadi karakter tetap di tempat (kecuali geser badan kecil di dalam
klip seperti lunge/leap/putaran `TailWhip`); gerak dunia tetap diatur server (`MonsterService`).

### Mapping ke kode game

`MonsterAnim` saat ini hanya memainkan 5 slot (`MonsterConfig.MonsterAnimations`):

| Slot `Animations` | Klip disarankan |
|---|---|
| `Idle` | `Idle` |
| `Walk` | `Walk` (atau `Run` bila WalkSpeed tinggi) |
| `Attack` | `Attack` (alternatif: `Bite` / `ClawSlash`) |
| `Hurt` | `Hurt` |
| `Death` | `Death` |

Klip `Run`, `Bite`, `ClawSlash`, `TailWhip`, `Roar`, `Charge`, `Leap` ikut terupload/terekspor
dan siap dipakai kalau nanti AI atau `MonsterAnim` diberi state tambahan (charge, roar, dll.).

## 4. Yang sudah di-wire di repo

- `src/tools/MonsterRigInstaller.luau` — `SPECS.RaptorLizard` (`TargetLen = 24.87`,
  `RootSize = (4.2, 6, 10.5)`, `WalkSpeed = 24`). Karena sumbernya rig ber-joint, installer tidak
  me-rescale atau me-weld; ia hanya membungkus `Humanoid` + `HumanoidRootPart` (`skeleton kept`).
- `src/shared/MonsterConfig.luau` — def `RaptorLizard` (Kind `Monster`, Hostile, MaxHealth 240,
  Damage 26, Speed 24, AttackRange 10, HitRadius 4, dll.; semuanya **[PROPOSED]**). `Animations`
  masih 0 semua sampai asset animasi diupload. **Belum masuk `populate()`**: spawn alami tetap
  hanya WildBoar (siang) dan NightStalker (malam). Untuk tes pakai debug spawn (bagian 6).
- `src/shared/GameConfig.luau` — `Raid.BreachDamage.RaptorLizard = 16` (bisa mendobrak tembok/pintu
  saat Raid Active).
- `src/shared/Locale.luau` — `monster.RaptorLizard` = "Kadal Raptor" (id) / "Raptor Lizard" (en).

## 5. Regenerasi dari kode

Dari root repo (butuh Blender 5.x + numpy):

```bash
# semua: model, 12 klip, bake 2048, 4 preview, FBX, GLB, .blend, json (±2 menit)
blender -b --factory-startup -P art/blender/raptor_lizard/build_raptor.py -- --run

# versi cepat: bake 1024, preview 960x720
blender -b --factory-startup -P art/blender/raptor_lizard/build_raptor.py -- --run --fast

# render contact sheet 6 frame satu/lebih klip ke folder preview
blender -b --factory-startup -P art/blender/raptor_lizard/build_raptor.py -- \
  --anim-test --clips Idle,Run,Charge --preview /tmp/anim
```

Flag lain: `--no-anim`, `--no-export`, `--no-bake`, `--cs N`, `--ns N`, `--preview DIR`.
Catatan Blender 5.3: action memakai slotted actions; FBX mengekspor satu take per NLA track dan
track harus di-unmute saat ekspor (sudah ditangani `export_fbx`).

## 6. Langkah manual di Roblox Studio (belum dijalankan)

Semua langkah ini perlu dilakukan sendiri di Studio; dari lingkungan build tidak ada akses ke
Studio/Open Cloud.

1. **Import model.** File > Import 3D → `assets/monsters/RaptorLizard.fbx`. Impor sebagai rig
   (Armature). Pindahkan hasilnya ke `ServerStorage/MonsterMeshes/RaptorLizard`.
   - Cek ukuran: panjang total harus **±24,9 stud**, tinggi **±14,9 stud**. Kalau Import 3D
     memberangkatkan skala (mis. jadi cm/meter), perbaiki **di opsi impor** (atau ulangi impor
     dengan skala yang benar) supaya hasil akhirnya ±25 stud. Kalau rig sudah terlanjur di-scale
     setelah impor, upload ulang animasi dari rig hasil-scale itu (lihat langkah 3) agar
     translasi tulang cocok.
   - Cek orientasi: depan harus menghadap -Z Roblox, kaki di lantai, origin di antara kedua kaki.
2. **Material.** Tambahkan `SurfaceAppearance` pada mesh import: `ColorMap` =
   `assets/monsters/RaptorLizard_Color.png`, `NormalMap` = `RaptorLizard_Normal.png`,
   `RoughnessMap` = `RaptorLizard_Rough.png` (pilih `SurfaceAppearance` lalu isi property-nya;
   pastikan `AlphaMode = Overlay` dan material mesh tidak abu-abu). FBX sengaja tidak menanam
   tekstur (`embed_textures=False`).
3. **Upload animasi.** Pilih rig di `ServerStorage/MonsterMeshes/RaptorLizard` →
   Avatar > Animation Editor → menu `...` > Import > `assets/monsters/RaptorLizard.fbx`. Editor
   menampilkan 12 take dengan nama klip (`Idle`, `Walk`, `Run`, `Attack`, `Bite`, `ClawSlash`,
   `TailWhip`, `Roar`, `Charge`, `Leap`, `Hurt`, `Death`). Preview tiap klip, lalu Publish/Upload
   (beri nama `RaptorLizard_Idle`, dst.). Opsional: set `Loop` untuk `Idle`/`Walk`/`Run` di
   Animation Editor. Aset harus milik creator yang sama dengan place.
4. **Install rig.** Jalankan di command bar (mode Edit, setelah Rojo sync supaya
   `MonsterRigInstaller` versi baru sudah ada):
   ```lua
   require(game.ServerStorage.Tools.MonsterRigInstaller).install("RaptorLizard")
   ```
   Output harus `[MonsterRigInstaller] RaptorLizard rig ready (skeleton kept, HipHeight 0.5)`.
   Lalu **Ctrl+S**.
5. **Isi AnimationId.** Di `src/shared/MonsterConfig.luau` → `Defs.RaptorLizard.Animations`:
   ```lua
   Animations = { Idle = 0, Walk = 0, Attack = 0, Hurt = 0, Death = 0 },
   ```
   ganti 0 dengan angka asset id (tanpa `rbxassetid://`). Kalau satu id salah, `MonsterAnim`
   memberi warning `cannot load monster animation ...` dan monster kembali ke mode prosedural.
6. **Tes di Studio Play:**
   - Mulai sesi (lobby Start, minimal 1 pemain via `GameConfig.Dev.MinPlayers`).
   - Command bar server:
     `require(game.ServerScriptService.Services.MonsterService).DebugSpawn("RaptorLizard")`
     → monster muncul 25 stud di depan pemain dan tinggal sampai dibunuh.
   - Cek: ukuran ±25×15 stud, tekstur & normal map muncul, tidak ada bagian badan yang
     terlepas/tertarik aneh saat Idle/Walk/Attack/Hurt/Death, ekor dan rahang ikut bergerak,
     kaki menapak tanah (tidak tenggelam/melayang), pukulan pemain kena badan (HitRadius 4).
   - Tes khusus animasi: `Idle`, jalan (`Walk`), serangan (`Attack`), kena pukul (`Hurt`), mati
     (`Death` jangan sampai melompat balik ke pose berdiri sebelum server menghapus mayat ±0,75 dtk).
   - Cek performa: 1 monster 18,3k tris; beberapa ekor sekaligus masih aman, tapi kurangi
     `Budget.Hostile` bila perlu sebelum memasukkan RaptorLizard ke `populate()`.
7. **Opsional — spawn alami.** Kalau sudah yakin, tambahkan RaptorLizard ke populasi di
   `MonsterService.populate()` (mis. pengganti sebagian NightStalker malam atau monster siang
   langka), lalu sesuaikan `Zones` dan statistiknya.

## 7. Catatan & batasan

- **Preferensi desain yang diambil (bisa diubah di `build_raptor.py`):** badan slate-abu dengan
  perut lebih terang, pita war-paint crimson di punggung/sisi/paha/lengan/ekor, crest merah
  bergerigi di kepala + deretan duri di punggung sampai ekor, mata amber celah, gigi ivory,
  cakar gelap, cakar sabit di kaki belakang, ekor penyeimbang panjang. Warna-warna di-bake ke
  tekstur; tidak ada material emissive.
- **Belum ada di Studio:** verifikasi bahwa importer Roblox menerima 12 take FBX sekaligus
  (bisa saja editor hanya menampilkan take pertama — kalau begitu, ekspor per klip dengan
  menyembunyikan NLA track lain di `export_fbx` atau gunakan `RaptorLizard.glb` di Animation
  Editor). Skrip `export_fbx` sudah menyiapkan satu track per klip.
- **Skala animation:** semua klip dibuat di rig berukuran 24,9 stud. Animasi Roblox tidak
  me-rescale translasi tulang, jadi rig hasil impor harus sudah benar ukurannya saat animasi
  diupload.
- **Hitbox:** `MonsterService` memakai `def.Size` hanya untuk graybox; rig desainer memakai
  bounding box sendiri. `RootSize` HumanoidRootPart bisa disesuaikan di `SPECS` bila perlu.
- **Clipping ringan** mungkin terlihat di sudut ekstrem (`Death` saat badan menindih lengan,
  `TailWhip` saat ekor melewati kaki); dapat dirapikan di `RaptorLizard_source.blend` atau
  pose di `build_raptor.py` lalu regenerate.
- **Bahasa:** nama monster di Locale sudah id/en; dokumen ini berbahasa Indonesia.
