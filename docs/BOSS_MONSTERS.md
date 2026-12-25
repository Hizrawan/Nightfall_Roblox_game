# Boss monster (Alpha Beast dan seterusnya)

## Aturan (24 Des 2026)

Semua angka di `GameConfig.Monsters.Boss`.

1. **Kapan:** malam 5, 10, 15, dan seterusnya. Saat malam mulai ada pengumuman "datang malam ini"; boss muncul 7 detik setelah raid mulai.
2. **Di mana:** selalu di Arena, tengah pulau. Jaraknya sama dari ke-12 district (575 stud). Kompas menunjukkan boss dengan tanda `!`.
3. **Menyerang base bergiliran:** setelah 15 detik (`ArenaSeconds`) ia selalu menyerbu sebuah base, dilawan atau tidak. Pilihannya tim yang paling
   sedikit didatangi di match ini, lalu yang terdekat (`MonsterMath.NextBossBase`), jadi tidak ada base yang kena dua kali sebelum semua kebagian.
   Ia tinggal 35 detik (`BaseSeconds`), lalu ke base berikutnya. Nama tim diumumkan.
4. **Target di base:** pemain TERDEKAT dalam 160 stud dari bendera (`Leash`). Tembok atau pintu hanya diserang kalau menghalangi (`tryBreach`); tanpa
   pemain di sekitar, ia menyerang bangunan terdekat (`siege`). Ayunan dan hentakannya juga merusak bangunan yang ada di dalam jangkauannya.
5. **Aliansi:** hanya tim yang bergabung yang bisa melukai boss. Sesama tim aliansi tidak bisa saling menyerang atau merusak base.
6. **Hadiah:** tidak ada kantong loot. Setiap pemain aliansi dapat satu barang langsung ke tas (`MonsterDef.Reward`, `LootMath.SplitReward`): setengahnya
   senjata, sisanya (dan yang ganjil) trofi. 2 = 1+1, 4 = 2+2, 5 = 2 pedang + 3 taring, 12 = 6+6, 24 = 12+12, 1 = trofi dulu lalu senjata. Yang dulu dapat
   trofi didahulukan untuk senjata; lalu dibagi rata antar tim; sisanya undian. Tas penuh = tergeletak di dekat pemain, terkunci untuk timnya.
   Tampilan "Kamu dapat ini!": client `RewardUI`, gerakan dari Blender (`art/blender/items/RAX_Reward.glb` -> `reward_to_roblox.py`).
7. **HP:** 1500, lalu +50% setiap kali boss dikalahkan (2250, 3000, ...). Tidak tergantung jumlah pemain. Belum mati saat pagi = kembali di malam
   boss berikutnya dengan sisa HP. Solo Mode menaikkan damage boss per malam, bukan HP.
8. **Barang unik:** tiap boss punya senjata (tidak bisa dibuat) dan trofi sendiri. Alpha Beast: `AlphaBlade`, dan `AlphaFang` untuk resep `AlphaArmor`
   (1 taring + 12 besi bekas + 8 serat + 8 kulit; model `art/blender/armor/RAX_AlphaArmor.glb`).

## Menambah boss baru

1. Rig di `ServerStorage.MonsterModels.<Id>` (Humanoid + HumanoidRootPart, depan = -Z, tidak di-anchor).
2. Entri `<Id>` di `MonsterConfig` dengan `Boss = true` (contoh: `AlphaBeast`) dan AnimationId-nya.
3. `monster.<Id>` di kedua tabel `Locale`.
4. Hadiah: `Reward = { Weapon, Trophy }` di entri itu; dua item di `ItemConfig`, resep armor dari trofinya, teks `item.*` dan `reward.<Id>`, model lewat `PropMeshBuilder`.
5. Tambahkan `<Id>` ke `Boss.Roster`; opsional `Raid.BreachDamage.<Id>` supaya bisa mendobrak tembok.

## Animasi Alpha Beast

Sumber di `ServerStorage.AlphaBeast_Animations` (attribute `AssetId` = asset yang diunggah).

| Slot | Klip | Asset |
| --- | --- | --- |
| Run (juga dipakai untuk jalan) | `AlphaBeast_Run` | 117353288508427 |
| Attack | `AlphaBeast_AttackSwipe` | 109193600919468 |
| Idle | `AlphaBeast_Idle` | 71961530845435 |
| Hurt | `AlphaBeast_Hurt` | 140164854122020 |
| Death | `AlphaBeast_Death` | 75685433766941 |

Idle, Hurt dan Death dibuat di Blender (`docs/MONSTER_RIGS.md`). Untuk boss lain: tanpa Idle, rig diam di pose dasar; tanpa Death, badan roboh secara prosedural (`MonsterAnim`).

Klip `*_Scene` di `RBX_ANIMSAVES` adalah impor mentah: rotasi rest bone masih ikut di dalam pose, jadi tidak bisa
langsung diunggah. Konversi per pose: `pose.CFrame = bone.CFrame.Rotation:Inverse() * pose.CFrame`, dan `Root` = identity.

## Size, cleave and slam

- `MonsterDef.Scale` resizes the template (Alpha Beast 1.5); melee hits on it are measured to its body box (the root part).
- `CleaveDegrees`: a normal swing hits every player in that cone. `Slam`: telegraphed area attack (`Radius`, `Windup` = impact time of the
  `Slam` animation, `SoloCooldown` when only one player is in reach). It needs line of sight; the push is applied by each client to itself.
- HP: see the schedule above. Solo Mode raises the damage of a boss per night, not its HP.

## Naga (Api, Tanah, Udara, Air)

Status 25 Des 2026: model, 14 animasi, 22 suara, dan tekstur menyala sudah diunggah dan terpasang. Serangan, muncul dari
langit, mati, dan hadiah diuji di Studio (1 pemain). Belum diuji: terbang antar base, dua pemain atau lebih, HP asli.

| Naga | Serangan area (`Slam`) | Mengenai |
|---|---|---|
| FireDragon | Semburan api, 3 pukulan | kerucut depan 48 stud, 60 derajat |
| EarthDragon | Gempa + duri batu, 1 pukulan | lingkaran 26 stud + jalur depan 46 stud |
| WindDragon | Tornado, 3 pukulan | lingkaran 28 stud |
| WaterDragon | Semburan air lalu ombak, 2 pukulan | kerucut depan 56 stud, 44 derajat |

Angka ada di `MonsterConfig` (fungsi `dragon`), semuanya PROPOSED. Hadiah sementara sama dengan AlphaBeast.

Berkas: `art/blender/monsters/dragons/export_roblox.py` membuat `assets/monsters/<Id>.glb`, `src/shared/DragonFx` (jalur
VFX) dan `src/tools/DragonMeshes` (mesh VFX). `src/tools/MonsterClips/Dragon.json` = klip, satu set untuk keempat naga.
Klien: `DragonFx` (VFX) dan `MonsterAnim` (klip, suara, mendarat + mengaum saat muncul, terbang antar base).

Asset model: Fire 133433556396712, Water 70826577785833, Earth 133826939386836, Wind 124514584147961. ID animasi ada di
`MonsterConfig` (`DRAGON_CLIPS`), suara di `SoundConfig`. Importer merusak peta emissive (`rbxassetid://3`): pasang ulang ke
`SurfaceAppearance.EmissiveMaskContent` (Fire 85076079435668, Water 122532718746713, Earth 116981023867128, Wind 96216802751462).
Folder proyek harus di luar `Documents/Roblox`; Studio menolak berbagi folder di sana.
