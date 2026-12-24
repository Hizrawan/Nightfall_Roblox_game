# Boss monster (Alpha Beast dan seterusnya)

## Jadwal

`GameConfig.Monsters.Boss`:

- `NightInterval = 4`: boss muncul di malam 4, 8, 12, ...
- `Roster = { "AlphaBeast" }`: id dari `MonsterConfig`, dipakai bergiliran (malam 4 = pertama, malam 8 = kedua, lalu berputar).
- `TestNights = { [2] = "AlphaBeast" }`: **khusus tes**, malam tambahan. Kosongkan (`{}`) sebelum rilis;
  `scripts/release_check.py` memberi peringatan selama masih terisi.

Boss muncul `SpawnDelay` detik setelah Raid Active mulai, 90-180 stud dari seorang pemain acak, di luar safe zone dan
base. Satu boss per malam boss, di luar kuota monster biasa. HP = `MaxHealth` x (1 + 50% per pemain tambahan). Kalau
belum mati saat Night Ending, boss pergi. Banner muncul / kalah / pergi lewat remote `BossAlert` (`RaidUI`).

## Menambah boss baru

1. Rig di `ServerStorage.MonsterModels.<Id>` (Humanoid + HumanoidRootPart, depan = -Z, tidak di-anchor).
2. Entri `<Id>` di `MonsterConfig` dengan `Boss = true` (contoh: `AlphaBeast`) dan AnimationId-nya.
3. `monster.<Id>` di kedua tabel `Locale`.
4. Tambahkan `<Id>` ke `Boss.Roster`; opsional `Raid.BreachDamage.<Id>` supaya bisa mendobrak tembok.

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
- HP: 2500 for one player, +75% per extra player (`Boss.HealthPerExtraPlayer`).
