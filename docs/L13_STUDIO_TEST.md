# L13 Daily Login Reward + restyle UI: tes di Studio (belum dijalankan)

Tes otomatis yang sudah lulus di luar Studio: `lune run tests/daily_reward_math` (118),
`lune run tests/daily_reward_service` (67), `lune run tests/run` (cek migrasi `dailyReward` di
`ProgressionData`; 1 kegagalan "animals only by day" sudah ada sebelumnya di luar L13), dan
`python3 scripts/release_check.py`. Daftar ini menguji hal yang tidak bisa diuji Lune: DataStore
asli, remote, dan panel di layar.

## Persiapan
1. Game Settings > Security > **Enable Studio Access to API Services** (untuk menyimpan streak).
2. Rojo sync, Play (1 pemain cukup). Pastikan tidak ada warning `[DailyRewardService]` atau
   `[ProgressionService]` di Output.
3. Buka panel lewat tombol **Hadiah** di kanan atas (ada titik emas saat hadiah bisa diklaim).

## Alur dasar (hari pertama)
1. Saat masuk pertama kali, panel **HADIAH HARIAN** terbuka otomatis: lambang "7", judul emas,
   subjudul "LOGIN TIAP HARI UNTUK HADIAH", 7 kartu, bar `STREAK: 0 / 7 HARI`, hitungan mundur
   `Reset dalam hh:mm:ss`, tombol emas **KLAIM SEKARANG**. Kartu Hari 1 disorot emas dengan
   status `SIAP`; kartu lain `TERKUNCI` (Hari 7 memakai kartu grand prize lebih tinggi).
2. Tutup panel dengan X. Tidak ada Coins/XP yang berubah, kartu tetap bisa diklaim, tombol
   Hadiah tetap bertitik emas. Tekan Hadiah lagi: panel terbuka dan Hari 1 masih `SIAP`.
3. Tekan **KLAIM SEKARANG**: footer emas `Klaim berhasil: +200 Coins!`; kartu Hari 1 menjadi hijau
   `DIKLAIM`, bar menjadi `1 / 7`; tombol diganti kotak `SUDAH DIKLAIM HARI INI`; hitungan mundur
   berganti `Hadiah berikutnya dalam hh:mm:ss`.
4. Cek saldo Coins/XP naik 200/0 (mis. lewat `ProgressionService.Get(player)` di Server command
   bar / panel Admin / file data). Cek Output berisi `[Telemetry] {"event":"daily_reward",...}` dan
   `[Telemetry] {"event":"reward",...,"source":"Daily",...}`.
5. Klik ganda cepat atau tekan lagi lewat prompt: tidak ada pembayaran kedua. Server menjawab
   `AlreadyClaimed` (UI menampilkan pesan "Hadiah hari ini sudah diklaim.") dan
   `DailyRewardService.GetLog(userId)` hanya berisi satu entri.
6. Tutup panel dan tekan Play/Stop lalu Play lagi pada hari WIB yang sama: data Coins tetap, panel
   **tidak** terbuka otomatis karena sudah diklaim; buka lewat tombol Hadiah dan pastikan status
   `SUDAH DIKLAIM HARI INI` serta kartu Hari 1 `DIKLAIM`.

## Ganti hari WIB (opsional, tanpa mengubah jam OS)
Cara cepat di Studio: hentikan Play, ubah sementara `GameConfig.DailyReward.UtcOffsetHours` dari
`7` ke `31` (selisih 24 jam = dayKey +1), Play lagi, lalu **kembalikan ke 7** setelah selesai.
Dengan offset 31:
1. Setelah klaim kemarin: panel sudah bisa diklaim lagi untuk hari baru, Hari 2 disorot, streak 1/7.
2. Klaim Hari 2: dibayar XP Hari 2 (tanpa Coins), streak menjadi 2/7. Untuk Hari 7, set state lewat
   Server command bar **sebelum** mengklaim hari itu:
   ```lua
   local P = require(game.ServerScriptService.Services.ProgressionService)
   local D = require(game.ServerScriptService.Services.DailyRewardService)
   local M = require(game.ReplicatedStorage.Shared.DailyRewardMath)
   local C = require(game.ReplicatedStorage.Shared.GameConfig).DailyReward
   local player = game.Players:GetPlayers()[1]
   local key = M.DayKey(os.time(), C.UtcOffsetHours)
   print(P.Mutate(player, function(data)
       data.dailyReward = { lastClaimDay = key - 1, streak = 6, lastClaimAt = os.time() - 86400 }
       return true
   end))
   D.PushAll()
   ```
   Panel langsung menampilkan Hari 7 disorot `HARI 7 - HARI INI` / `SIAP`; klaim membayar
   **1000 Coins + 750 XP**. Hari berikutnya (`UtcOffsetHours` dinaikkan lagi 24 jam) kembali ke
   Hari 1.
3. Melewatkan hari: set `lastClaimDay = key - 2, streak = 4` lalu `D.PushAll()`; panel kembali ke
   Hari 1, `STREAK: 0 / 7 HARI`, masih bisa diklaim.
4. `D.GetLog(userId)` mencatat tiap klaim (day, dayKey, rewardId `Daily:<dayKey>`, coins, xp,
   duplicate) dan `RewardService.GetLog(userId)` mencatat sumber `Daily`.

## Mode nonaktif (opsional)
Ubah `GameConfig.DailyReward.Enabled = false` di sumber, Play, buka panel: tombol klaim hilang dan
kotak `HADIAH HARIAN DINONAKTIFKAN` tampil; `DailyRewardClaim` lewat remote menjawab `Disabled`
dan tidak membayar. Kembalikan ke `true` setelah selesai.

## Kasus gagal (terutama dicakup Lune)
- Progression belum termuat / DataStore gagal: payload `available=false`, panel tidak menampilkan
  klaim, klaim ditolak `Unavailable`, tidak ada pembayaran atau data tersimpan. Di Studio ini
  sulit dipicu tanpa mematikan API; verifikasi lewat `tests/daily_reward_service` bagian 5.
- Retry setelah penyimpanan streak gagal: verifikasi lewat `tests/daily_reward_service` bagian 7
  (`SaveFailed` lalu klaim ulang `Claimed` dengan `duplicate=true`, saldo tidak dobel).
- `SaveFailed` di UI menampilkan footer "Hadiah sudah dikirim, tapi penyimpanan tertunda. Tekan
  klaim lagi."; menekan klaim lagi menyelesaikan state tanpa membayar dua kali.

## Pemeriksaan restyle UI (referensi gambar)
Semua panel memakai `src/client/Controllers/UIKit.luau`: panel slate/navy-gelap, bingkai emas tipis
dengan ornamen sudut (`gilded`), judul serif emas uppercase, kartu gelap, pil rarity (Common abu,
Uncommon hijau, Rare biru, Epic ungu, Legendary emas), tombol utama gradien emas berteks coklat
gelap, tombol bahaya merah gelap dengan konfirmasi dua ketuk, teks error merah hangat, teks utama
parchment dan sekunder abu-biru.

1. Lobby: panel Lobby, Lobby menu, Shop (tab, kartu item, beli Coins/Robux), Locker (tab Skin/
   Nametag/Effect/Emote, tombol Pakai/Lepas), Class, Leaderboard (tab dinamis + papan di dinding).
2. Lobby/hud: Mission, Tutorial, Daily Rewards, Objective, Recruitment, Capture Flag, Night Report,
   Victory, Death Screen, tombol Hadiah di kanan atas.
3. Sesi: Inventory (bag + hotbar), Crafting, Build (ghost + katalog), Base, Combat HUD, Survival
   HUD, Phase HUD, Compass, Report, Admin (jika `StudioAdmin = true`).
4. Cek terbaca: label tombol terpilih memakai teks gelap di atas emas; tombol nonaktif tetap
   terbaca; toast error memakai warna error; tidak ada panel yang tertutup ornamen sudut.
5. Catatan: `applyScale`/`touchHeight` baru dipakai panel M14-M17 dan Daily Rewards; panel lama
   masih ukuran tetap dan belum diaudit untuk layar ponsel kecil. Beberapa warna lokal yang
   disengaja tetap ada (hijau owned di Shop/Locker, Robux hijau, bar Combat/Survival, ghost
   BuildController hijau/merah).
