# Monster: populasi & animasi (M10 / post-L13)

Catatan kerja 18 Des 2026 untuk dua masalah yang dilaporkan setelah update: **monster terlihat
sangat sedikit** dan **monster tidak beranimasi**.

Contoh rig skeleton lengkap + 12 klip dari script Blender: `docs/RAPTOR_LIZARD.md` (Raptor Lizard).

## 1. Kenapa monster jadi sedikit

Dua hal menumpuk:

1. `trySpawnWild()` memunculkan monster di mana saja di pulau (radius 430 studs), sementara
   `Despawn.FarDistance` = 300 dan `Despawn.FarSeconds` = 1: monster yang jauh dari pemain mana pun
   langsung dibuang begitu dicek, tapi **tetap dihitung** terhadap target populasi. Akibatnya
   `populate` mengira target sudah terpenuhi dan berhenti, lalu loop tick men-spawn (lalu membuang)
   monster yang sama berulang kali.
2. `validSpawn` hanya mencoba 8 titik dan menolak titik yang terlihat oleh pemain. Di map yang
   terbuka, hampir semua titik lolos, jadi spawn sering gagal.

Perubahan (semua angka ada di `GameConfig.Monsters`):

| Nilai | Sebelum | Sesudah |
| --- | --- | --- |
| `Budget.Animals` | 12 | 16 |
| `Budget.PerPlayerNearby` | 4 | 6 |
| `Budget.StalkersPerPlayer` | 2 | 3 |
| `BoarsBase` / `BoarsPerPlayer` | 4 / 2 | 6 / 3 |
| `Spawn.Attempts` | 8 | 24 |
| `Spawn.WildMinDistance` / `WildMaxDistance` | (baru) | 180 / 280 |

`trySpawnWild` sekarang memilih pemain acak lalu titik dalam cincin 180-280 studs di sekelilingnya
(jarak yang sama dipakai monster lain, tapi lebih dekat ke pemain), dan `populate` tidak lagi
menghitung monster yang lebih jauh dari `Despawn.FarDistance`.

## 2. Kenapa monster tidak beranimasi

Dua penyebab, dua perbaikan:

- **Graybox** (`MonsterService.buildModel`) cuma satu part tanpa sendi.
- **Mesh Blender** (`assets/monsters/*.fbx`) di-*weld* ke root oleh `MonsterRigInstaller`: tanpa
  Motor6D tidak ada yang bisa dianimasikan, jadi tubuhnya kaku selamanya.

### Mode 1 — prosedural (otomatis, tanpa aset)

Client baru `src/client/Controllers/MonsterAnim.luau` membuat **clone visual lokal** per monster,
menyembunyikan tubuh asli dengan `LocalTransparencyModifier` (hanya lokal: server, pemain lain dan
hitbox tidak berubah), lalu menggerakkannya tiap frame: langkah (bob/roll/pitch dari kecepatan),
napas saat diam, lunge saat serangan, flinch saat kena, dan jatuh saat mati. FX kilat/slash dari
`CombatAnim` juga dipindah ke module ini.

Kenapa clone? Monster dimiliki server (`SetNetworkOwner(nil)`), jadi `PivotTo` pada tubuh asli
ditimpa oleh replikasi tiap tick.

### Mode 2 — rig skeleton + animasi asli

Kalau model punya **Motor6D** dan `MonsterConfig.Defs[<Id>].Animations` berisi AnimationId yang
benar, `MonsterAnim` memainkan `AnimationTrack` langsung di tubuh asli (tidak ada clone, tidak ada
yang disembunyikan). Id semua 0 = belum ada animasi = mode prosedural, jadi monster tidak pernah
kaku atau hilang hanya karena animasinya belum dibuat.

## 3. Cara membuat rig + animasi asli

Urutan yang terbukti (dikerjakan di Blender + Studio):

1. **Rig di Blender.** Model sekarang statis (tanpa armature). Tambahkan armature, rig ulang
   (rigging manual atau addon seperti Auto-Rig Pro / Rigify), lalu *skin* mesh-nya (vertex
   weights). Skala: panjang badan ≈ `MonsterConfig.Size.Z` stud.
   - `WildBoar`: 4 kaki + badan + kepala. Tulang: `spine`, `neck`, `head`, `leg_*.{upper,lower}`,
     `tail`.
   - `NightStalker`: 2 kaki + badan + 2 lengan panjang + kepala.
2. **Export FBX** dari Blender dengan armature terpilih (exporter FBX: Armature > Primary Bone
   Axis sesuai convention, *Add Leaf Bones* matikan, *Bake Animation* untuk mesh).
3. **Import 3D** di Studio pada `assets/monsters/<Id>.fbx` → pindahkan hasilnya ke
   `ServerStorage/MonsterMeshes/<Id>`. Impor yang sukses menghasilkan part-part yang terhubung
   Motor6D.
4. **Installer.** `require(game.ServerStorage.Tools.MonsterRigInstaller).install("<Id>")`.
   Installer sekarang punya dua jalur: kalau sumbernya ber-joint, **tidak ada yang di-weld atau
   digeser** — cukup dibungkus `Humanoid` + `HumanoidRootPart` tak terlihat yang diikat ke ujung
   rantai sendi (print: `skeleton kept`). Kalau sumbernya statis, jalur lama dipakai (weld).
   Simpan place (Ctrl+S).
5. **Rekam animasi di Studio.** Buka `Animation Editor` (Avatar tab), pilih model di
   `ServerStorage/MonsterModels/<Id>` sebagai rig, rekam `Idle`, `Walk`, `Attack`, `Hurt`,
   `Death`. Upload (nama bebas, mis. `WildBoar_Walk`), salin asset id-nya.
   - Kalau track tidak jalan: ulangi upload dengan rig type lain (R6/R15) yang ditawarkan editor.
   - Asset harus dimiliki oleh creator yang sama dengan place-nya.
6. **Isi id di config.** `src/shared/MonsterConfig.luau` → `Animations = { Idle = ..., Walk = ...,
   Attack = ..., Hurt = ..., Death = ... }` (angka murni, tanpa `rbxassetid://`).

Untuk animasi prosedural/klip sederhana bisa dipakai skill `make-anim` (R6/R15). Untuk rig
kustom seperti ini, Animation Editor Studio adalah jalurnya.

## 4. Verifikasi di Studio

1. Play solo (`GameConfig.Dev.MinPlayers` 1, countdown 15 dtk).
2. Saat siang: `GameConfig.Dev.MonsterScale` bisa dinaikkan untuk melihat lebih cepat, atau jalan
   ke arah hutan/bukit — populasi sekarang terisi 16 hewan di cincin 180-280 studs.
3. Cek **Output**: `[MonsterRigInstaller]` di command bar, `[RAX]` warning kalau animasi gagal
   dimuat (`cannot load monster animation ...`) atau visual gagal dibuat.
4. Malam: `DebugSpawn("NightStalker")` dari command bar saat session berjalan; stalker harus jalan
   dengan langkah yang berdenyut (mode prosedural) dan mati dengan jatuh.
5. Dengan rig diinstal + id terisi: monster bergerak dengan animasi asli, serangan memainkan klip
   serangan, kena damage memainkan klip hurt, mati memainkan klip death (tubuh asli, bukan clone).

## 5. Batas yang diketahui

- Mode prosedural tidak mengubah bentuk badan (tidak ada sendi): hanya seluruh badan yang digoyang.
- `Hurt`/`Attack`/`Death` di mode asli dimainkan sekali (one-shot), jadi klipnya harus loop-nya
  di-*stop* sendiri; `Death` tidak pernah di-stop supaya tubuh tidak melompat kembali ke pose
  sebelum dihapus server 0,75 dtk kemudian.
- Kalau id salah (bukan asset yang sama), `LoadAnimation` gagal dan `MonsterAnim` memperingatkan di
  Output — monster tetap jalan dengan mode prosedural.
- `MonsterService` tetap memakai `def.Size` (graybox) untuk keperluan hitbox/spawn; rig desainer
  memakai bounding box-nya sendiri saat spawn.