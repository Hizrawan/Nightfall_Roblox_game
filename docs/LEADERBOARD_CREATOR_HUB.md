# Leaderboard: Creator Hub dan game

Ada dua tampilan yang membaca data yang sama (OrderedDataStore):

1. **Papan di dalam game** (Papan Legenda). Tidak perlu diatur di Creator Hub. Daftarnya di `src/shared/LeaderboardConfig.luau`.
2. **Leaderboard bawaan Roblox** (daftar pemain, tab Friends dan Global). Didaftarkan di Creator Hub; hanya satu yang bisa aktif.

## Mendaftarkan papan di Creator Hub

1. Publish game, lalu pastikan sudah ada skor dari server asli. Studio menulis ke store lain (`Studio_...`), jadi tes di Studio tidak dihitung.
2. Buka create.roblox.com, pilih game, lalu Configure > Leaderboard > Create.
3. Isi formulir:

| Kolom | Top Spender | Total XP |
|---|---|---|
| Name | Top Spender | Total XP |
| Ordered data store | `Leaderboard_TopSpender_v1` | `Leaderboard_RankXP_v1` |
| Ordered data store key template | `{UserId}` | `{UserId}` |
| Unit | Robux | XP |

4. Nyalakan Active leaderboard, lalu Save.
5. Masuk ke game dari aplikasi Roblox, buka daftar pemain, lalu pilih tab Global.

Papan lain yang cocok: `Leaderboard_NightsSurvived_v1`, `Leaderboard_SuccessfulEscapes_v1`, `Leaderboard_CtfVictories_v1`. Papan mingguan dan
papan rekor per pertandingan memakai scope sendiri, dan formulirnya tidak punya kolom scope, jadi jangan didaftarkan.

## Cara kerja Top Spender

- `ShopService` menambah `PlayerProgression.robuxSpent` setelah Roblox menyatakan pembelian sah (`CurrencySpent` pada receipt), sekali per receipt.
- `LeaderboardService` menulisnya ke OrderedDataStore paling lambat sekitar 5 menit kemudian. Papan dibaca ulang tiap 2 menit.
- Yang dihitung hanya pembelian sejak versi ini di-publish. Pembelian dengan Coins tidak dihitung.
- Akun yang tidak boleh tampil: `GameConfig.Leaderboard.ExcludedUserIds` atau panel admin.
