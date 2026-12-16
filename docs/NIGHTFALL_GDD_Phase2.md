# NIGHTFALL — GDD Phase 2

**Meta-Game dan Live-Ops: Shop Lobby, Leaderboard, Daily Mission, Rank, dan Sistem Pendukung**

Versi 1.0 (draft) · 13 Desember 2026 · Platform: Roblox Studio, Luau · Tim: solo developer

Dokumen induk: NIGHTFALL_GDD_v1. Dokumen ini tidak mengubah GDD v1 atau milestone M0–M19; ia menambah lapisan meta-game di atasnya.

## 1. Tentang Dokumen

Dokumen ini mendefinisikan fitur meta-game NIGHTFALL yang berada di luar core survival loop: progresi pemain jangka panjang (rank, achievement), reward harian (daily mission), kompetisi (leaderboard), serta ekonomi kosmetik (shop di lobby). Semua fitur ini baru dikerjakan setelah core loop stabil (M0–M18 lulus), sesuai prinsip scope control di GDD v1 Bab 22–23.

### 1.1 Konvensi Status Keputusan

| Tanda        | Arti                               | Cara memperlakukannya                               |
|--------------|------------------------------------|-----------------------------------------------------|
| \[DECIDED\]  | Ditetapkan oleh developer di brief | Jangan diubah tanpa alasan tertulis                 |
| \[PROPOSED\] | Rekomendasi; belum final           | Boleh berubah setelah playtest; konsekuensi dicatat |
| Nilai awal   | Angka rancangan awal               | Wajib configurable lewat config, jangan dihardcode  |

### 1.2 Ringkasan Keputusan

| Area             | Keputusan                                                                                                                              |
|------------------|----------------------------------------------------------------------------------------------------------------------------------------|
| Lingkup fitur    | Shop di lobby, leaderboard, daily mission, rank \[DECIDED\]                                                                            |
| Waktu pengerjaan | Setelah core loop stabil; milestone terpisah dari M0–M19 \[PROPOSED\]                                                                  |
| Prinsip          | Class boleh memberi modifier gameplay yang dibeli dengan Robux atau diperoleh lewat grinding (keputusan 16 Des 2026); keputusan ini tidak otomatis berlaku pada produk lain. |
| Penyimpanan      | Data meta dipisah dari PlayerLifetimeStats agar satu kegagalan tidak merusak semuanya \[PROPOSED\]                                     |
| Pemisahan data   | Kosmetik dan item premium tidak pernah masuk inventory sesi dan tidak jatuh saat mati \[DECIDED di GDD v1 Bab 7\]                      |
| Class            | Class dengan keuntungan berbeda, level maksimal 3, unlock dan upgrade lewat Coins atau Robux \[DECIDED\]; bonus dan harga \[PROPOSED\] |

## 2. Prinsip Desain Meta-Game

- **Monetisasi gameplay dibatasi pada Class.** Developer memutuskan pada 16 Desember 2026 bahwa unlock dan upgrade Class boleh dibeli dengan Robux maupun diperoleh lewat grinding Coins. Class memang memberi modifier gameplay; model ini menerima risiko pay-to-win. Class/level yang sama harus tetap bisa diperoleh tanpa Robux, tidak ada konten Class eksklusif Robux, dan modifier, harga, serta syarat rank harus terlihat sebelum pembelian. Keputusan ini tidak otomatis mengizinkan penjualan resource, senjata, revive, atau keunggulan gameplay lain.

- **Reward mengikuti perilaku yang diinginkan.** XP dan misi mendorong bertahan, membangun, kerja sama, dan menang, bukan farming pemula atau boosting.

- **Server-authoritative.** Semua progres, reward, dan pembelian dihitung server. Client hanya menampilkan dan meminta aksi.

- **Data-driven.** Misi, hadiah rank, item shop, dan tabel XP disimpan sebagai config, bukan logika di kode.

- **Mobile-first.** Semua UI lobby memakai tombol besar (area sentuh ≥ 44 px) dan layak di layar kecil.

- **Dapat dikerjakan solo dev.** Setiap fitur punya versi minimal yang berdiri sendiri dan bisa dirilis tanpa fitur lain.

## 3. Mata Uang dan Reward

Semua fitur meta bergantung pada satu sistem reward yang konsisten, jadi sistem ini dirancang lebih dulu.

### 3.1 Jenis Mata Uang

| Mata uang             | Cara didapat                                    | Kegunaan                                                   | Status       |
|-----------------------|-------------------------------------------------|------------------------------------------------------------|--------------|
| Coins (soft currency) | Misi, rank-up, achievement, akhir sesi          | Membeli kosmetik biasa di shop, unlock dan upgrade class   | \[PROPOSED\] |
| Robux                 | Pembelian Roblox (Game Pass, Developer Product) | Kosmetik premium, supporter pack, unlock dan upgrade class (modifier gameplay; lihat Bab 4.5–4.8) | Class \[DECIDED\]; kosmetik \[PROPOSED\] |
| XP                    | Aksi di sesi                                    | Menaikkan rank; bukan mata uang yang bisa dibelanjakan     | \[PROPOSED\] |

Coins tidak bisa dibeli dengan Robux, supaya ekonomi tidak terkesan pay-to-progress. Nama mata uang boleh diganti saat polish.

### 3.2 Aturan Reward

- Coins dan XP hanya diberikan oleh **RewardService** di server dari event tervalidasi (kematian, kemenangan, misi). Tidak ada Remote yang meminta reward.

- Setiap reward punya **sumber** (source id) dan dicatat di log, sehingga bisa diaudit bila ada duplikasi.

- **Soft cap per sesi:** Coins dan XP dari satu sesi dibatasi (nilai awal: 600 Coins, 1.500 XP) untuk mencegah farming ekstrem.

- Reward dari **farm kill** (aturan GDD v1 Bab 8.4 dan 12.2) tidak dihitung.

- Reward diberikan dengan UpdateAsync dan **idempotency key** (rewardId) agar save ganda tidak menggandakan saldo.

## 4. Rank, XP, dan Class

### 4.1 Sumber XP

| Aksi                                    | XP awal | Batas             | Catatan                                           |
|-----------------------------------------|---------|-------------------|---------------------------------------------------|
| Bertahan sampai Night Ending            | 50      | per malam         | Tidak berlaku jika sudah Flee atau mati malam itu |
| Flee Victory                            | 300     | per kemenangan    | Per peserta                                       |
| CTF Victory                             | 250     | per kemenangan    | Per anggota penyerang                             |
| Surrender Victory                       | 250     | per kemenangan    | Per anggota pemenang                              |
| Players Defeated (PvP valid)            | 40      | maks 5 per sesi   | Farm kill tidak dihitung                          |
| Monster kill                            | 5       | maks 20 per malam | Mencegah grinding monster                         |
| Crafting item pertama kali per sesi     | 10      | per jenis item    | Mendorong eksplorasi recipe                       |
| Klaim base pertama di sesi              | 30      | sekali per sesi   | Mendorong keterlibatan base                       |
| Menyelesaikan sesi (hadir sampai akhir) | 100     | sekali per sesi   | Mengurangi kebiasaan keluar cepat                 |

Semua nilai masuk **ProgressionConfig** dan di-tuning lewat playtest.

### 4.2 Kurva Level

- Level 1–50 \[PROPOSED\]. XP untuk naik dari level n ke n+1: 100 + 25 × (n − 1).

- Total XP menuju level 50 sekitar 34.000. Dengan rata-rata 600 XP per sesi, butuh sekitar 55–60 sesi: cukup panjang untuk retensi, tetapi level awal cepat tercapai.

- Level di atas 50 tidak ada pada rilis awal. Prestige/level lanjutan ditunda.

### 4.3 Tier Rank

Level dikelompokkan menjadi tier dengan nama dan ikon, ditampilkan di lobby dan di atas nama pemain.

| Tier      | Level | Hadiah utama \[PROPOSED\] |
|-----------|-------|---------------------------|
| Castaway  | 1–9   | Coins kecil per level     |
| Scavenger | 10–19 | Nametag dasar             |
| Forager   | 20–29 | Efek kosmetik umum        |
| Raider    | 30–39 | Skin tier pertama         |
| Warden    | 40–49 | Emote eksklusif           |
| Apex      | 50    | Judul dan nametag langka  |

Hadiah rank hanya **kosmetik dan Coins**, tidak pernah gameplay.

### 4.4 Tampilan dan Privasi

- Rank tampil di Gathering Point, leaderboard, dan nametag. Di dalam sesi, rank tidak ditampilkan pada pemain Hostile untuk menghindari target yang dipilih berdasarkan rank \[PROPOSED\].

- Pemain bisa menyembunyikan rank dari pengaturan.

- Rank tidak dipakai untuk matchmaking pada rilis awal, karena jumlah pemain per server masih kecil \[PROPOSED\].

### 4.5 Gambaran Class

Class adalah peran pilihan pemain dengan keuntungan khusus. Tiap class punya **level 1–3** dengan bonus berbeda di tiap level, dan dapat di-unlock serta di-upgrade dengan **Coins atau Robux** \[DECIDED\]. Detail di bawah ini \[PROPOSED\].

**Revisi keputusan 16 Desember 2026:** developer menerima model pay-to-win untuk Class. Unlock dan upgrade Class dapat dibeli dengan Robux atau diperoleh lewat grinding. Keputusan ini menggantikan larangan umum pay-to-win yang sebelumnya tertulis di GDD v1 Bab 17 dan menyelesaikan Q-14. Pagar di Bab 4.8 tetap berlaku untuk menjaga transparansi dan mencegah class/level eksklusif Robux; pagar tersebut tidak menghapus keunggulan gameplay dari Class.

- Satu class aktif per sesi, dipilih di lobby sebelum sesi mulai dan terkunci selama sesi.

- Class berlaku per pemain, bukan per tim: anggota satu tim boleh memakai class berbeda.

- Kepemilikan dan level class bersifat permanen di akun, tidak jatuh saat mati, dan tidak ikut Wipe.

- Bonus tiap level bersifat kumulatif: level 3 mencakup bonus level 1 dan 2.

- Pemain memilih satu class gratis (level 1) saat pertama kali bermain atau menyelesaikan tutorial.

### 4.6 Daftar Class

Lima class untuk rilis awal. Semua bonus berupa ekonomi, utilitas, atau informasi; belum ada class tempur.

| Class   | Peran                | Level 1                                            | Level 2                                                       | Level 3                                               |
|---------|----------------------|----------------------------------------------------|---------------------------------------------------------------|-------------------------------------------------------|
| Forager | Ekonomi              | Yield Wood, Stone, Fiber +10%                      | Tas +2 slot                                                   | Yield +15% dan gathering 10% lebih cepat              |
| Builder | Base                 | Bahan building −10%                                | HP piece buatan sendiri +10%                                  | Bahan building −20% dan bahan Claim Flag −25%         |
| Hunter  | Berburu dan survival | Drop Food dari hewan +25%                          | Hunger turun 15% lebih lambat                                 | Jarak deteksi Night Stalker terhadap pemain −20%      |
| Medic   | Pemulihan            | Efek Bandage +25%                                  | Craft Bandage 30% lebih cepat, bisa dipakai ke rekan satu tim | Regen Health dasar +20%                               |
| Scout   | Informasi            | Kompas menandai resource node dalam radius 60 stud | Peringatan arah monster dalam radius 70 stud                  | Marker Loot Bag dan loot langka dalam radius 100 stud |

### 4.7 Unlock dan Upgrade

| Tahap                  | Coins (nilai awal) | Robux                       | Syarat rank   |
|------------------------|--------------------|-----------------------------|---------------|
| Unlock class (level 1) | 800                | Developer Product per class | Rank level 1  |
| Upgrade ke level 2     | 1.200              | Developer Product per class | Rank level 10 |
| Upgrade ke level 3     | 2.000              | Developer Product per class | Rank level 25 |

- Satu class penuh (level 3) butuh sekitar 4.000 Coins, sekitar 7 sesi pada soft cap reward, belum termasuk misi harian.

- Level dibuka berurutan; tidak ada lompat level.

- Jalur Coins dan Robux memberi hasil yang persis sama.

- Harga Robux ada di ShopConfig dan ditetapkan setelah ekonomi Coins di-playtest, supaya Robux hanya menjadi jalan pintas waktu.

- Pembelian divalidasi server dan idempotent (ProcessReceipt dengan pencatatan receiptId).

### 4.8 Pagar Keseimbangan

1.  Semua class dan level bisa didapat dengan Coins saja; tidak ada yang eksklusif Robux.

2.  Bonus tidak menyentuh damage, HP, armor, atau kecepatan terhadap pemain lain.

3.  Satu class aktif per sesi, sehingga keuntungan satu class berarti melepas yang lain.

4.  Syarat rank berlaku juga untuk jalur Robux; level 3 tidak bisa dibeli di hari pertama.

5.  ClassConfig membatasi total modifier per stat (nilai awal: maksimal +25%).

6.  Class aktif tampil di lobby; di dalam sesi tidak ditampilkan pada pemain Hostile.

7.  Dipantau lewat analytics: nights survived, win rate, dan tingkat Flee per class dan per jalur beli. Class yang dominan di-nerf lewat config.

Keputusan Q-14:

| Opsi                       | Isi                                                        | Risiko                                                      |
|----------------------------|------------------------------------------------------------|-------------------------------------------------------------|
| **Diputuskan 16 Des 2026** | Unlock/upgrade Class melalui Robux atau grinding; jalur Robux memberi modifier gameplay yang sama; tidak ada Class eksklusif Robux. | Risiko persepsi pay-to-win dan ketimpangan; ukur dampak class serta pastikan harga/syaratnya transparan. |

### 4.9 Implementasi Class

- **ClassService** (server) memegang ClassConfig, kepemilikan, class aktif, dan menjawab query modifier, mis. ClassService:GetModifier(player, "GatherYield"). Service lain (Resource, Crafting, Building, Survival, Monster) membaca modifier dan tidak menyalin logika class. ClassService tidak memanggil service tingkat atas.

- **Remote:** ClassSelect, ClassUnlock, ClassUpgrade (C→S) dan ClassUpdated (S→C). Validasi: state lobby, class valid, level berurutan, syarat rank, Coins cukup, rate limit. Jalur Robux lewat ProcessReceipt.

- **Config:** ClassConfig per class berisi id, displayName, dan tabel levels (biaya, syarat rank, modifier). Semua angka bisa di-tuning tanpa menyentuh kode.

- **Data:** disimpan di PlayerProgression_v1.

```lua
export type ClassProgress = {
classes: { [string]: number }, -- classId -> level 1..3 (tidak ada = terkunci)
activeClass: string?,
}
```

**Acceptance criteria L12:** class terkunci tidak bisa dipilih; pembelian Coins dan Robux memberi hasil sama dan tidak ganda saat rejoin; level tidak bisa dilompati; modifier hanya berlaku pada class aktif; total modifier tidak melebihi batas ClassConfig.

## 5. Achievement dan Badge

Achievement memakai statistik yang sudah dikumpulkan di GDD v1 Bab 15, sehingga biayanya rendah.

| Kategori   | Contoh                                                     | Tipe      |
|------------|------------------------------------------------------------|-----------|
| Bertahan   | Bertahan 3 malam dalam satu sesi                           | Sekali    |
| Kemenangan | Menang lewat Flee, CTF, dan Surrender masing-masing sekali | Kumulatif |
| Pembangun  | Menyelesaikan base dengan 50 piece                         | Sekali    |
| Penjelajah | Mengunjungi semua zona MVP                                 | Sekali    |
| Sosial     | Membentuk alliance dan menyelesaikan Group Extraction      | Sekali    |
| Veteran    | Total 100 malam bertahan                                   | Kumulatif |

- Achievement dicek oleh **AchievementService** setiap kali PlayerStatsService menaikkan stat.

- Beberapa achievement terhubung ke **Roblox Badges** (diberikan via BadgeService) untuk membantu discovery.

- Hadiah achievement: Coins dan kosmetik kecil. Tidak ada achievement yang mensyaratkan membunuh pemain berulang kali.

## 6. Daily Mission dan Weekly Mission

### 6.1 Aturan Dasar

- Setiap pemain mendapat **3 misi harian** dan **3 misi mingguan** \[PROPOSED\].

- Misi diambil dari pool di **MissionConfig**, dengan bobot dan tingkat kesulitan (Easy, Medium, Hard).

- Komposisi harian awal: 1 Easy, 1 Medium, 1 Hard. Maksimal 1 misi bertipe PvP per hari, dan pemain boleh menukarnya (reroll) sekali sehari.

- Progres dihitung di server dari event tervalidasi; client tidak mengirim progres.

- Progres hanya naik saat pemain berada dalam sesi aktif (bukan di lobby), kecuali misi bertipe lobby.

### 6.2 Reset Waktu

- Reset harian pada pukul 00:00 WIB (17:00 UTC) \[PROPOSED\], dihitung dari os.time() dengan offset, dan disimpan sebagai dayKey (angka hari). Reset mingguan pada Senin 00:00 WIB.

- Misi yang belum selesai diganti saat pemain login setelah reset. Hadiah yang sudah selesai tetapi belum diklaim tetap bisa diklaim.

### 6.3 Contoh Pool Misi

| Misi                           | Target  | Kesulitan | Hadiah awal |
|--------------------------------|---------|-----------|-------------|
| Kumpulkan Wood                 | 100     | Easy      | 30 Coins    |
| Craft 3 alat berbeda           | 3       | Easy      | 30 Coins    |
| Bertahan sampai Night Ending   | 1 malam | Medium    | 60 Coins    |
| Klaim base dan bangun 10 piece | 10      | Medium    | 60 Coins    |
| Kalahkan 5 Night Stalker       | 5       | Medium    | 70 Coins    |
| Menang lewat objective apa pun | 1       | Hard      | 120 Coins   |
| Bertahan 3 malam di satu sesi  | 3       | Hard      | 120 Coins   |
| Selesaikan 3 sesi (mingguan)   | 3       | Mingguan  | 250 Coins   |

### 6.4 Anti-Abuse Misi

- Misi tidak boleh mendorong perilaku merusak (spawn kill, menjebak pemula). Misi PvP memakai aturan valid-kill GDD v1 Bab 8.4.

- Setiap event progres punya batas per sesi sehingga tidak bisa diselesaikan dengan eksploit.

- Klaim hadiah lewat Remote ber-rate-limit; server memeriksa status misi sebelum memberi reward.

## 7. Leaderboard

### 7.1 Papan yang Tersedia

| Papan              | Metrik                                                 | Cakupan                |
|--------------------|--------------------------------------------------------|------------------------|
| Rank XP            | Total XP                                               | All-time               |
| Nights Survived    | nightsSurvived                                         | All-time               |
| Successful Escapes | successfulEscapes                                      | All-time               |
| CTF Victories      | ctfVictories                                           | All-time               |
| Weekly XP          | XP minggu ini                                          | Mingguan (reset Senin) |
| Longest Survival   | Waktu hidup terlama tanpa mati dalam satu sesi (detik) | Rekor terbaik per sesi |
| Fastest Group Flee | Waktu sesi sampai Flee Victory grup (tercepat di atas) | Rekor terbaik per sesi |
| Fastest Solo Flee  | Waktu sesi sampai Solo Extraction (tercepat di atas)   | Rekor terbaik per sesi |

Papan Players Defeated sengaja tidak ada pada rilis awal, supaya tidak mendorong farming dan griefing \[PROPOSED\].

**Papan berbasis sesi** \[PROPOSED\]: tiga papan terakhir di tabel mencatat hasil terbaik satu sesi, bukan total kumulatif.

- **Longest Survival:** hanya menghitung waktu di dalam sesi (bukan lobby) dan hanya jika pemain aktif (gather, craft, build, atau combat dalam 90 detik terakhir), supaya bersembunyi atau AFK tidak menang.

- **Fastest Flee:** memakai sessionTime dari VictoryRecord. Papan Group dan Solo dipisah karena syarat bahan dan waktunya berbeda. Entri tim menyimpan nama tim (sudah difilter) dan daftar anggota di DataStore biasa; peringkatnya di OrderedDataStore dengan urutan menaik.

- **Versi papan:** key papan menyertakan configVersion. Naikkan nilainya saat durasi fase atau syarat Flee diubah, supaya rekor lama dari pengaturan lain tidak membuat papan tidak adil.

- **Syarat rekor leaderboard sesi:** hanya dari sesi yang memenuhi `Leaderboard.MinSessionPlayers` (nilai awal 4), terpisah dari syarat memulai sesi (`Lobby.MinPlayers = 1`), untuk mengurangi rekor dari sesi kosong atau akun alt.

- **Papan lain yang diusulkan:** Boss Kills (kontribusi damage valid) setelah Night Boss ada, dan Fastest CTF Victory setelah CTF terbukti seimbang.

### 7.2 Implementasi

- Menggunakan **OrderedDataStore** terpisah per papan (mis. Leaderboard_RankXP_v1); jangan membaca DataStore utama untuk mengurutkan.

- Skor ditulis oleh LeaderboardService dari PlayerStatsService saat save (bukan tiap event), dengan throttling.

- Daftar teratas (50–100 entri) dibaca dengan GetSortedAsync setiap beberapa menit (nilai awal: 120 detik), di-cache di server, lalu dikirim ke client saat diminta. Nama pemain diambil lewat Players:GetNameFromUserIdAsync dan di-cache.

- Papan mingguan memakai key yang menyertakan weekId agar reset tidak perlu menghapus data.

- Tampilan: papan fisik di lobby (SurfaceGui) dan panel UI dengan tab per papan, serta baris 'posisi saya' bila pemain di luar top 100.

### 7.3 Anti-Boosting

- Skor yang bergantung pada PvP tidak dihitung dari farm kill (Bab 8.4 GDD v1).

- Akun dengan pelanggaran tercatat bisa dikeluarkan dari leaderboard lewat admin tool (Bab 12).

## 8. Kosmetik dan Shop Lobby

### 8.1 Kategori Kosmetik

| Kategori        | Contoh                                           | Sumber                          |
|-----------------|--------------------------------------------------|---------------------------------|
| Skin karakter   | Pakaian dan warna                                | Shop, rank, achievement         |
| Nametag / Title | Judul di bawah nama                              | Rank, achievement, shop         |
| Emote           | Gerakan sosial di lobby dan sesi                 | Shop, rank                      |
| Efek            | Jejak langkah, efek kemenangan (bukan efek gore) | Shop                            |
| Skin alat       | Tampilan Axe, Spear                              | Shop (tidak mengubah statistik) |

Semua kosmetik murni visual dan **tidak mengubah hitbox, damage, atau visibilitas** (mis. skin tidak boleh membuat pemain lebih sulit dilihat).

### 8.2 Aturan Shop \[PROPOSED\]

- Shop berada di **lobby (Gathering Point)**, zona aman. Akses lewat kios/NPC dengan ProximityPrompt atau tombol UI.

- Dua jalur beli: Coins untuk item biasa dan Robux untuk item premium. Setiap item punya price, currency, rarity, dan limited (opsional) di **ShopConfig**.

- Slot **Featured** berputar harian atau mingguan dari pool item untuk memberi alasan kembali.

- Tidak ada item acak berbayar (loot box) pada rilis awal; periksa kebijakan Roblox sebelum menambahkannya.

- Pembelian Robux: Game Pass atau Developer Product, divalidasi server lewat **MarketplaceService** (ProcessReceipt dengan pencatatan receiptId agar tidak diproses ganda).

- Pemain bisa mencoba (preview) kosmetik pada karakter sebelum membeli.

### 8.3 Loadout dan Locker

- Pemain memiliki **Locker** di lobby: daftar kosmetik yang dimiliki dan slot loadout (satu skin, satu nametag, satu efek, hingga tiga emote).

- Loadout dikirim ke server saat sesi dimulai dan diterapkan SpawnService. Perubahan loadout hanya diizinkan di lobby.

- Kosmetik hidup di layer terpisah dari inventory sesi (GDD v1 Bab 7 dan 17) dan tidak ikut Wipe.

## 9. Desain Lobby

Lobby berfungsi sebagai hub tempat pemain berkumpul sebelum sesi. Fungsi baru ditambahkan sebagai **stasiun** terpisah di sekitar area pembentukan grup, tanpa mengganggu alur Solo/Team di GDD v1 Bab 5.

| Stasiun          | Fungsi                                     | Prioritas |
|------------------|--------------------------------------------|-----------|
| Formation Panel  | Solo / Buat Tim / Gabung (GDD v1 Bab 5)    | Sudah ada |
| Mission Board    | Melihat dan mengklaim misi harian/mingguan | L5        |
| Leaderboard Wall | Papan fisik top pemain                     | L6        |
| Locker           | Atur loadout kosmetik                      | L7        |
| Shop Kiosk       | Membeli kosmetik                           | L8        |
| Tutorial Portal  | Masuk ke sesi latihan untuk pemula         | L9        |
| Class Station    | Pilih, unlock, dan upgrade class           | L12       |

Catatan implementasi: tempatkan **titik tempel** (Part penanda atau folder Lobby/Stations) sejak desain lobby sekarang, meski fiturnya belum dibuat, agar lobby tidak perlu dibongkar ulang. Semua stasiun boleh memakai tombol UI dan tidak harus fisik di mobile.

## 10. Onboarding dan Tutorial

- **Tutorial sesi latihan** \[PROPOSED\]: mode singkat (sekitar 5–7 menit) tanpa PvP, mengajarkan gather, craft, claim base, dan malam pertama dengan satu monster. Selesai tutorial memberi starter kit kosmetik dan sedikit Coins.

- **Hint kontekstual:** tooltip singkat saat pertama kali melakukan aksi (membuka inventory, crafting, building).

- **Starter kit kecil** untuk pemain yang kalah (GDD v1 Bab 13.2) dapat dipakai ulang di sini.

- Tutorial dapat dilewati; status tutorialDone disimpan di data progresi.

## 11. Sosial dan Kenyamanan

- **Party dari lobby:** mengundang teman Roblox untuk masuk server yang sama dan bergabung ke tim (memakai fitur join friend bawaan Roblox).

- **Spectate setelah Flee atau mati:** pemain yang sudah Flee dapat mengamati rekan atau tim lain, bukan sekadar menunggu di Gathering Point \[PROPOSED\].

- **Pengaturan pemain:** sensitivitas kamera, kontrol mobile, bahasa (Shared/Locale), volume, opsi aksesibilitas, dan sembunyikan rank.

- **Private server / custom match:** ditunda sampai komunitas terbentuk.

## 12. Moderasi dan Admin Tools

- **Report pemain:** tombol lapor dengan kategori (cheating, griefing, nama tidak pantas); disimpan sebagai log server dengan UserId, SessionId, dan waktu.

- **Panel admin sederhana** untuk developer: kick, ban, hapus dari leaderboard, beri/cabut reward, lihat log. Dibatasi lewat daftar UserId admin di server dan bukan lewat Remote publik.

- **Audit trail:** semua perubahan saldo Coins, pembelian, dan reward tercatat dengan sumber.

- **Filter teks** untuk semua teks bebas (nama tim, nametag kustom bila ada) memakai TextService:FilterStringAsync.

- Tinjau Community Standards dan kebijakan monetisasi Roblox sebelum rilis.

## 13. Analytics dan Live-Ops

- **Remote config:** angka yang sering di-tuning (reward misi, XP, harga shop, jadwal event) disimpan di modul config yang dibaca server saat start, dengan opsi override dari DataStore/MessagingService \[PROPOSED\].

- **Event berkala:** double XP akhir pekan, misi event, dan item shop terbatas. Dijadwalkan lewat config tanggal.

- **Metrik tambahan** (melengkapi GDD v1 Bab 24.3): retensi hari 1/7, rata-rata misi selesai per hari, konversi shop, distribusi level, dan sumber utama Coins.

- Mulai dari log server sederhana; evaluasi AnalyticsService Roblox bila perlu.

## 14. Season dan Battle Pass (Ditunda)

Season adalah fitur paling berisiko bagi solo developer, jadi **tidak dikerjakan** pada fase ini. Yang disiapkan hanya fondasinya:

- Field seasonId pada data progresi dan leaderboard (nilai awal 0).

- Struktur reward yang bisa dikelompokkan per season di config.

- Keputusan season ditinjau setelah ada bukti retensi dari misi dan rank.

## 15. Arsitektur Teknis

### 15.1 Service Baru

| Service            | Tanggung jawab                                     | Bergantung pada                                    |
|--------------------|----------------------------------------------------|----------------------------------------------------|
| ProgressionService | Level, XP, tier rank, hadiah rank                  | PlayerStatsService, RewardService                  |
| RewardService      | Pemberian Coins/XP/item dengan idempotency dan log | DataStore, Progression                             |
| AchievementService | Cek dan beri achievement dan Badge                 | PlayerStatsService                                 |
| MissionService     | Pilih, lacak, reset, dan klaim misi                | RewardService, event sesi                          |
| LeaderboardService | Tulis skor ke OrderedDataStore, cache top list     | PlayerStatsService, Progression                    |
| CosmeticService    | Kepemilikan, loadout, penerapan kosmetik           | DataStore, SpawnService                            |
| ShopService        | Katalog, pembelian, validasi receipt               | CosmeticService, RewardService, MarketplaceService |
| TutorialService    | Alur onboarding dan status tutorial                | SessionService                                     |
| ModerationService  | Report, log, tindakan admin                        | –                                                  |
| ClassService       | Kepemilikan, level, class aktif, dan modifier      | ProgressionService, RewardService, ShopService     |

Aturan dependensi GDD v1 Bab 19.1 tetap berlaku: service tingkat bawah tidak me-require service di atasnya; komunikasi ke atas memakai signal. Service meta **mendengarkan** event dari service inti (mis. PlayerKilled, VictoryRecorded, NightEnded) dan tidak dipanggil oleh service inti.

### 15.2 Pemisahan Data Persisten

| DataStore (key per pemain)             | Isi                                               | Catatan                          |
|----------------------------------------|---------------------------------------------------|----------------------------------|
| PlayerLifetimeStats_v1                 | Statistik permanen (GDD v1)                       | Tidak diubah                     |
| PlayerProgression_v1                   | Level, XP, Coins, tutorialDone, misi, achievement | Berisi data sering berubah       |
| PlayerCosmetics_v1                     | Kosmetik dimiliki, loadout                        | Pembelian Robux disimpan di sini |
| Leaderboard\_\*\_v1 (OrderedDataStore) | Skor per papan                                    | Hanya angka + UserId             |

Pemisahan ini membatasi dampak jika satu store gagal: misalnya kegagalan load progresi tidak boleh menimpa kosmetik yang sudah dibeli. Semua store menyertakan schemaVersion.

### 15.3 Data Model

```lua
export type PlayerProgression = {
schemaVersion: number,
level: number,
xp: number,
coins: number,
seasonId: number,
tutorialDone: boolean,
achievements: { [string]: number }, -- id -> waktu diraih
missions: MissionState,
appliedRewardIds: { [string]: number }, -- idempotency, dipangkas berkala
}

export type MissionState = {
dayKey: number,
weekKey: number,
daily: { MissionProgress },
weekly: { MissionProgress },
rerollUsedDay: number?,
}

export type MissionProgress = {
missionId: string,
progress: number,
target: number,
claimed: boolean,
}

export type PlayerCosmetics = {
schemaVersion: number,
owned: { [string]: number }, -- itemId -> waktu didapat
loadout: {
skin: string?, nametag: string?, effect: string?, emotes: { string },
},
receipts: { [string]: boolean }, -- receiptId yang sudah diproses
}
```

### 15.4 Remote Baru

| Remote             | Arah | Validasi server                                        |
|--------------------|------|--------------------------------------------------------|
| MissionClaim       | C→S  | missionId valid, selesai, belum diklaim, rate limit    |
| MissionReroll      | C→S  | Jatah reroll hari ini                                  |
| ShopPurchase       | C→S  | Item ada, mata uang cukup, belum dimiliki, state lobby |
| LoadoutSet         | C→S  | Item dimiliki, slot valid, state lobby                 |
| LeaderboardRequest | C→S  | Rate limit, papan valid                                |
| ProgressionUpdated | S→C  | Hanya data pemain sendiri                              |

Urutan validasi tetap: tipe → rate limit → state → aturan → eksekusi atomik (GDD v1 Bab 21.1).

### 15.5 Keamanan

- Saldo Coins hanya berubah lewat RewardService atau ShopService dengan UpdateAsync; tidak ada Remote untuk menulis saldo.

- ProcessReceipt wajib idempotent: cek receiptId sebelum memberi item; kembalikan PurchaseGranted hanya setelah data tersimpan.

- Jangan percaya client untuk harga, kepemilikan, atau status misi.

- Jika load data gagal, pemain bermain tanpa meta (flag progressionAvailable=false) dan data lama tidak boleh ditimpa.

- Gunakan session locking atau UpdateAsync untuk mencegah dua server menulis data yang sama (lihat dokumentasi Data Stores di Creator Hub).

## 16. Milestone Phase 2

Penomoran memakai awalan **L** (Live/Meta) agar tidak bentrok dengan M0–M19. Estimasi memakai asumsi yang sama dengan GDD v1: solo developer, ≈15 jam per minggu, belum termasuk waktu aset seni, tambah buffer minimal 30%.

| Milestone | Nama                          | Kesulitan | Dependensi | Estimasi (minggu) |
|-----------|-------------------------------|-----------|------------|-------------------|
| L1        | Fondasi Progression Data      | Medium    | M16        | 2–3               |
| L2        | Currency dan Reward Service   | Medium    | L1         | 1–2               |
| L3        | Rank dan XP                   | Medium    | L1, L2     | 2–3               |
| L4        | Achievement dan Badge         | Easy      | L1         | 1–2               |
| L5        | Daily dan Weekly Mission      | Medium    | L2, M17    | 2–3               |
| L6        | Leaderboard                   | Medium    | L1, L3     | 2                 |
| L7        | Cosmetic Inventory dan Locker | Hard      | L1, M17    | 3–4               |
| L8        | Lobby Shop dan Monetisasi     | Hard      | L2, L7     | 3–4               |
| L9        | Onboarding dan Tutorial       | Medium    | M17        | 2–3               |
| L10       | Moderasi dan Admin Tools      | Medium    | M18        | 2–3               |
| L11       | Analytics dan Live-Ops Config | Medium    | L1         | 2                 |
| L12       | Class System                  | Hard      | L2, L3, L8 | 3–4               |

Total perkiraan: 25–35 minggu (sebelum buffer). Urutan pengerjaan yang disarankan: L1 → L2 → L3 → L4 → L5 → L6 → L7 → L8 → L12, lalu L9–L11 sesuai kebutuhan rilis. L10 sebaiknya selesai **sebelum rilis publik**, dan boleh digeser lebih awal dari urutan di atas.

### 16.1 Acceptance Criteria Ringkas

- **L1:** data progresi tersimpan dan dimuat tanpa menimpa saat load gagal; uji BindToClose dan PlayerRemoving.

- **L2:** reward yang sama tidak bisa diberikan dua kali; saldo konsisten setelah rejoin.

- **L3:** XP dari satu sesi tercatat benar, soft cap berfungsi, level naik dengan hadiah yang tepat.

- **L5:** misi reset tepat pada pukul 00:00 WIB; klaim ganda ditolak; progres tidak naik di luar sesi.

- **L6:** top list terisi, ter-cache, dan tidak melebihi budget request DataStore.

- **L8:** pembelian Coins dan Robux berhasil, tidak ganda saat rejoin, dan ProcessReceipt idempotent.

## 17. Risiko dan Mitigasi

| Risiko                                              | Kemungkinan / Dampak | Mitigasi                                                                                                         |
|-----------------------------------------------------|----------------------|------------------------------------------------------------------------------------------------------------------|
| Scope creep Phase 2                                 | Tinggi / Tinggi      | Milestone L terpisah; tiap fitur punya versi minimal; season ditunda                                             |
| Ekonomi tidak seimbang (Coins berlebih atau kurang) | Sedang / Sedang      | Semua angka di config; pantau sumber dan sink Coins                                                              |
| Duplikasi saldo atau pembelian                      | Rendah / Tinggi      | Idempotency key, receipt log, UpdateAsync, log audit                                                             |
| Kehilangan data progresi                            | Rendah / Tinggi      | Pemisahan store, schemaVersion, tidak menimpa saat load gagal                                                    |
| Farming XP dan misi                                 | Tinggi / Sedang      | Soft cap, batas per aksi, farm kill tidak dihitung                                                               |
| Leaderboard dimanipulasi                            | Sedang / Sedang      | Hanya tulis dari event server; admin dapat menyingkirkan akun                                                    |
| Class dianggap pay-to-win atau wajib dibeli         | Sedang / Tinggi      | Risiko diterima untuk Class; semua class/level tersedia lewat grinding, harga/modifier transparan, rank gate berlaku, pantau waktu grind dan dampak per class |
| Kebijakan Roblox (item acak, monetisasi anak)       | Sedang / Tinggi      | Tidak ada loot box; baca kebijakan sebelum rilis                                                                 |
| Kuota DataStore terlampaui                          | Sedang / Sedang      | Cache top list, tulis skor saat save, throttling                                                                 |
| Burnout solo dev                                    | Tinggi / Tinggi      | Rilis bertahap per milestone; tidak semua fitur harus ada saat launch                                            |

## 18. Register Keputusan

Keputusan yang belum final tetap berstatus **[PROPOSED]** dan ditinjau setelah
playtest. Q-14 telah diputuskan pada 16 Desember 2026.

| ID   | Keputusan                                                               | Bab     | Catatan                                                      |
|------|-------------------------------------------------------------------------|---------|--------------------------------------------------------------|
| Q-01 | Coins tidak bisa dibeli dengan Robux                                    | 3       | Mencegah pay-to-progress                                     |
| Q-02 | Soft cap reward per sesi (600 Coins, 1.500 XP)                          | 3       | Tuning lewat data                                            |
| Q-03 | Level 1–50, 6 tier rank                                                 | 4       | Prestige ditunda                                             |
| Q-04 | Rank disembunyikan dari Hostile di sesi                                 | 4       | Mencegah targeting berdasar rank                             |
| Q-05 | 3 misi harian + 3 mingguan, 1 reroll                                    | 6       | Maks 1 misi PvP per hari                                     |
| Q-06 | Reset harian pukul 00:00 WIB                                            | 6       | Sesuaikan jika audiens global                                |
| Q-07 | Tidak ada papan Players Defeated                                        | 7       | Menghindari mendorong griefing                               |
| Q-08 | Shop kosmetik saja, tanpa loot box                                      | 8       | Cek kebijakan Roblox                                         |
| Q-09 | Slot Featured berputar                                                  | 8       | Alasan kembali bermain                                       |
| Q-10 | Tutorial sesi latihan tanpa PvP                                         | 10      | Dapat dilewati                                               |
| Q-11 | Season ditunda; hanya field seasonId disiapkan                          | 14      | Tinjau setelah retensi terbukti                              |
| Q-12 | Data meta dipisah dari PlayerLifetimeStats                              | 15      | Mengurangi dampak kegagalan                                  |
| Q-13 | Lima class, level 1–3, satu class aktif per sesi                        | 4.5–4.7 | Bonus non-tempur; class tempur ditunda                       |
| Q-14 | **Diputuskan 16 Des 2026:** unlock dan upgrade class lewat Robux atau grinding; Robux memberi modifier gameplay Class yang sama. | 4.5–4.8 | Pengecualian pay-to-win yang disengaja; GDD v1 Bab 17 direvisi. Class/level sama tetap dapat diperoleh tanpa Robux; ukur dampak dan transparansi. |

## 19. Glosarium

| Istilah          | Arti                                                        |
|------------------|-------------------------------------------------------------|
| Coins            | Mata uang soft yang didapat dari gameplay                   |
| XP               | Poin pengalaman untuk menaikkan rank                        |
| Rank / Tier      | Tingkat progresi pemain berdasarkan level                   |
| Daily Mission    | Tugas harian dengan hadiah Coins                            |
| Leaderboard      | Papan peringkat pemain berdasarkan metrik tertentu          |
| OrderedDataStore | DataStore Roblox yang mendukung pengurutan nilai numerik    |
| Locker           | Tempat mengatur loadout kosmetik di lobby                   |
| Loadout          | Kosmetik yang sedang dipakai pemain                         |
| Idempotency key  | Penanda unik agar operasi yang sama tidak diproses dua kali |
| ProcessReceipt   | Callback Roblox untuk memproses pembelian Developer Product |
| Live-Ops         | Pengelolaan konten dan event setelah game dirilis           |
| Class            | Peran pilihan pemain dengan bonus khusus, level 1–3         |
