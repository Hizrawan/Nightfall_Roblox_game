# RAX asset pack — model Blender realistic-fantasy

54 model di-generate dari kode di Blender (bukan file buatan tangan):

- **Sumber**: `art/blender/assets_nightfall.py` (katalog) + `art/blender/mhg.py` (engine,
  diadaptasi dari pipeline fwjelaa — lihat headernya) + `art/blender/build_nightfall.py`.
- **Output**: `art/out/glb/<Id>.glb` (mesh + baked texture, 1 file), `art/out/textures/<Id>_<Part>.png`
  (texture yang sama, untuk perbaikan SurfaceAppearance bila perlu), `art/out/manifest.json`
  (ukuran Roblox, tris, daftar part, konvensi origin per asset), `art/previews/` + `art/sheet.png`.
- **Style**: realistic fantasy RPG — palet natural (kayu/coklat, batu abu, besi baja), detail dari
  geometri (plank, rivet, bevel, wobble/chip) + tekstur prosedural yang di-bake (grain kayu, karat,
  lumut, AO). Tris per model 400–2.400, kecuali SpikeTrap (9.900) dan Watchtower (6.900).

Rebuild semuanya:
```bash
blender -b --factory-startup -P art/blender/build_nightfall.py -- "*" --sheet
```
Satu asset: ganti `"*"` dengan namanya, mis. `-- StoneAxe`. Bake memakai Cycles; texture yang
hasilnya hitam (error GPU Metal intermiten) otomatis di-retry oleh builder.

## Cara pakai di Studio (wajib verifikasi — lihat checklist)

1. **Import**: File > Import 3D → pilih `art/out/glb/<Id>.glb`, lalu buat/pindah modelnya ke
   `ServerStorage > PropMeshes > <Id>`. Import 3D bisa datang dengan skala/yaw yang berbeda;
   itu normal dan ditangani installer.
2. **Install template**: di command bar (mode Edit):
   ```lua
   require(game.ServerStorage.Tools.PropModelInstaller).install("<Id>")
   -- atau semuanya:
   require(game.ServerStorage.Tools.PropModelInstaller).installAll()
   ```
   Installer menormalkan skala ke ukuran target (`TargetLen` per asset, mengikuti kode game:
   grid 8 stud, tembok tinggi 8, pintu 4×7, dll), mengatur pivot (dasar-tengah untuk prop/node;
   authored origin untuk building & grip tools), part `*Glow*`/`*Screen*` jadi Neon, `*Water*`
   jadi Glass, dan atribut `Solid` untuk node resource.
3. **Verifikasi visual** (penting, langkah ini belum bisa dilakukan dari sini):
   - Cek 1 building piece di playtest: Foundation rata di tanah, Wall menyambung tanpa celah,
     Door panelnya pas di frame dan berayun membuka ke arah yang benar, Roof menutup tembok.
   - Cek 1 tool di tangan (equip StoneAxe): grip pas di tangan, mata kapak di depan.
   - Cek orientasi: depan model adalah -Z Roblox. Bila hasil import miring 90°, set `Yaw` pada
     spek asset itu di `src/tools/PropModelInstaller.luau` (derajat, sekitar Y) lalu install ulang.
   - Bila mesh datang abu-abu polos: tambahkan SurfaceAppearance dari PNG di `art/out/textures/`
     (ColorMap), atau upload ulang GLB — teksturnya sudah embedded di GLB.
4. **Save** (Ctrl+S). Template tersimpan di place file seperti `MonsterModels`.

Tanpa template terinstall, game tetap jalan persis seperti sekarang (semua service punya
fallback graybox) — jadi aman diinstall per-asset, tidak harus sekaligus.

**Status install (17 Des 2026, sudah diverifikasi di Studio):** semua 54 GLB sudah di-upload
sebagai Model (ID di `art/out/uploads.json`), di-insert ke `ServerStorage/PropMeshes/<Id>`, dan
di-install dengan `installAll()`: BuildingModels 14, ResourceModels 10, StationModels 3,
ItemModels 17, PropModels 2, WeaponModels 8. Playtest Studio mengonfirmasi BuildingService
(Foundation/Wall/Door/Roof, Door berpart Frame+Panel), BaseService (ClaimFlag Pole+Cloth),
StationService (Campfire + Glow Neon + PointLight), ResourceService (node memakai template
dengan atribut `Solid` dan WaterSpring Glass), serta StarterKit. `RockBoulder` di-install
sebagai template bernama `Rock` (`SPECS.RockBoulder.TemplateName`) karena
`ResourceConfig.NodeType` memakai `"Rock"`.
Catatan: `PivotTo` di Studio menempatkan template tanpa `PrimaryPart` berdasarkan WorldPivot
(yang di-set ke origin oleh installer), sedangkan `Model:ScaleTo` berskala sekitar origin itu;
`PropModelInstaller` sudah dibetulkan untuk impor GLB yang berputar 90° + skala.

## Status per model

Sudah terhubung ke kode (template dicari otomatis, graybox bila tidak ada):

| Model | Dipakai oleh | Catatan |
|---|---|---|
| Foundation, Wall, Door, Roof | BuildingService | pivot authored sesuai frame slot; Door berpart `Frame` + `Panel` (panel berayun dari hinge) |
| Tree, PineTree, RockBoulder, Bush, BerryBush, ScrapPile, FuelDrum, RadioCrate, MedCrate, WaterSpring | ResourceService | part `Water` pada WaterSpring; `Solid` mengikuti graybox; Tree/Pine di-scale acak seperti graybox; `RockBoulder` di-install sebagai `ResourceModels.Rock` (nama NodeType) |
| Campfire, Workbench | StationService | Campfire tetap dapat PointLight dari kode |
| ClaimFlag | BaseService | part wajib bernama `Pole` + `Cloth` (prompt CaptureFlag di Pole, Cloth disembunyikan saat flag pergi) |
| LootBag | LootService | prompt di part utama |
| StoneAxe, StonePickaxe, Machete, WoodenSpear, HuntingBow | CombatAnim (held) | pivot di grip; bow juga dapat graybox baru bila template belum ada |

Item/material kecil (`WoodLog` … `Phone`, `IronIngot`, `IronOre`, `PlankStack`) dan prop
(`Barrel`, `Lantern`) sudah jadi model + template siap install (`ItemModels`/`PropModels`),
tapi belum di-wire ke UI/loot — InventoryUI sekarang masih label teks. `Phone` adalah model
untuk item `NavigationDevice` (device navigasi dengan layar menyala).

**Terhubung pada P3.5 (belum di-verifikasi visual di Studio)** — `Stairs`, `Ramp`, `Fence`,
`Window`, `Ladder`, `SpikeTrap`, `TorchPost`, `Watchtower`, `Turret` (ballista) di `BuildingModels`
sudah dipakai `BuildingService` (dicari otomatis lewat `BuildingConfig.Get(id).Id`); `Floor`
memakai template `Foundation` yang di-scale tipis. Catatan orientasi: `Stairs`/`Ramp` naik ke
+Z (sesuai arah `Dir 0`), `Turret` menghadap -Z di mesh lalu diputar 180° oleh kode agar laras
menghadap `Dir`; cek di Studio (checklist `docs/P3_5_STUDIO_TEST.md`). `StorageChest` masih
belum terhubung (menunggu StorageService). `IronAxe`/`IronPickaxe` juga future (resep Metal
Axe/Pickaxe belum ada di RecipeConfig) — template-nya sudah menunggu di `WeaponModels`.

## Konvensi untuk asset baru

- 1 unit Blender = 1 stud; origin di tengah dasar; depan -Y; atas +Z.
- Tools yang dipegang: origin di grip, alat menjulur ke -Y.
- Building piece: Tinggi tembok 8, grid 8×8 (lihat `GameConfig.Building`); Wall/Door memakai
  skirt 2 stud di bawah garis pondasi seperti graybox.
- Part bercahaya/warna-solid: pisahkan sebagai part bernama `*Glow*`/`*Screen*`/`*Water*`
  dengan material `solid(...)` di mhg — installer mengubahnya jadi Neon/Glass di Roblox.
- Tambahkan asset di `assets_nightfall.py` dengan `@asset(...)`, tambahkan spek di
  `PropModelInstaller.SPECS`, rebuild, lalu install.

## Monster beranimasi (rig skeleton)

Bukan bagian dari 54 prop di atas:

- **RaptorLizard (RAX)** — monster besar ±25×15 stud dengan rig 30 tulang + 12 animasi
  (`Idle`, `Walk`, `Run`, `Attack`, `Bite`, `ClawSlash`, `TailWhip`, `Roar`, `Charge`, `Leap`,
  `Hurt`, `Death`). Sumber: `art/blender/raptor_lizard/build_raptor.py`; output di
  `assets/monsters/RaptorLizard.*` + `assets/monsters/previews/`; langkah impor/upload dan
  pemetaan klip di `docs/RAPTOR_LIZARD.md`. **Belum diimpor ke Studio.**
- WildBoar, NightStalker, dan rig monster lain: lihat `docs/MONSTER_ANIMATIONS.md`.
