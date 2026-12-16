# Audit Keamanan Nightfall (Read-Only)

- **Tanggal audit:** 16 Desember 2026
- **Commit yang diaudit:** `b6e9253` (branch `main`)
- **Ruang lingkup:** `src/server` (37 service, 7 system, bootstrap) dan `src/shared` (konfigurasi, remote, modul data bersama)
- **Fokus:** remote/event handler, DataStore, dan ekonomi (Coins/XP)
- **Sifat:** statis, read-only. Tidak ada file sumber yang diubah, tidak ada commit dibuat; hanya dokumen ini yang dibuat.
- **Catatan metode:** agen `roblox-dev:roblox-reviewer` tidak tersedia di lingkungan ini, sehingga audit dilakukan manual dengan membaca kode aktual. Semua nomor baris mengacu ke file pada commit di atas. Tidak ada uji runtime di Studio; temuan race disimpulkan dari alur kode dan perlu direproduksi dengan DataStore lambat/gagal (lihat saran pengujian).

---

## Ringkasan Eksekutif

| Severity | Jumlah |
| --- | ---: |
| Kritis | 0 |
| Tinggi | 5 |
| Sedang | 2 |
| Rendah | 0 |

**Tidak ditemukan jalur remote langsung yang memberi Coins/XP, menembus pemeriksaan admin, atau memalsukan argumen harga/jumlah.** Validasi remote, idempotensi reward, dan pemisahan DataStore sudah dirancang baik di lapisan logika.

Namun, **orkestrasi save/load DataStore di service meta memiliki celah race pada batas tunggu (`FlushTimeoutSeconds = 25`)**. Celah ini bisa membuat:

1. Snapshot lama menimpa snapshot baru → rollback Coins/XP/progresi.
2. Item kosmetik yang sudah tersimpan (DataStore terpisah) tetap dimiliki sementara debit Coins di-rollback → kosmetik gratis.
3. Item berbayar Robux yang sudah dijawab `PurchaseGranted` hilang karena snapshot lama menimpa snapshot yang memuat item + receipt.
4. Data kunjungan pemain hilang permanen ketika save terakhir gagal saat `PlayerRemoving` atau saat pemain rejoins di tengah save lambat.

Semua temuan Tinggi membutuhkan **satu save melewati batas 25 detik** (DataStore lambat, throttling, atau percobaan gagal + backoff). Kondisi ini tidak membutuhkan akses klien khusus dan bisa terjadi saat layanan DataStore terganggu.

| ID | Temuan | Severity | Lokasi utama |
| --- | --- | --- | --- |
| SEC-01 | Overlap save `ProgressionService` setelah batas tunggu 25 dtk → rollback Coins/XP/progresi | Tinggi | `src/server/Services/ProgressionService.luau:214-305` |
| SEC-02 | Rollback Coins lintas DataStore setelah pembelian kosmetik → kosmetik gratis berulang | Tinggi | `src/server/Services/ShopService.luau:239-270` + `ProgressionService.luau:214-305` |
| SEC-03 | `ProgressionService.onPlayerRemoving` membuang data tanpa memeriksa hasil save | Tinggi | `src/server/Services/ProgressionService.luau:334-347` |
| SEC-04 | Overlap save `CosmeticService` → item/receipt hilang atau loadout ter-rollback (termasuk item Robux) | Tinggi | `src/server/Services/CosmeticService.luau:236-322` |
| SEC-05 | `CosmeticService.onPlayerRemoving` membuang entry tanpa memeriksa hasil save | Sedang | `src/server/Services/CosmeticService.luau:440-455` |
| SEC-06 | `onPlayerAdded` tidak menunggu save lama selesai → `LockLost` dan progres kunjungan baru hilang | Tinggi | `ProgressionService.luau:307-332`; `CosmeticService.luau:409-438` |
| SEC-07 | `PlayerStatsService`: save overlap tanpa lock (delta dihitung ganda) dan removal membuang delta | Sedang | `src/server/Services/PlayerStatsService.luau:96-221` |

---

## Definisi Severity

- **Kritis:** dapat dieksploitasi langsung dari klien untuk mengubah saldo/data penting tanpa syarat, atau mengambil alih akun/admin.
- **Tinggi:** kerusakan integritas ekonomi/data permanen atau kehilangan item berbayar, walau memerlukan kondisi waktu tertentu.
- **Sedang:** gangguan integritas/keandalan dengan dampak terbatas atau dapat dipulihkan sebagian.
- **Rendah:** dampak minor.

---

## Temuan

### SEC-01 — Overlap save `ProgressionService.save` → rollback Coins/XP/progresi

- **File:baris:** `src/server/Services/ProgressionService.luau:214-305` (terutama `215-219`, `238-242`, `247-270`, `281-285`)
- **Severity:** Tinggi
- **Konfigurasi terkait:** `GameConfig.Progression.FlushTimeoutSeconds = 25`, `Retries = 3`, `BackoffSeconds = 1`, `LockStaleSeconds = 360` (`src/shared/GameConfig.luau:352-364`)

**Akar masalah**

`save()` menunggu `entry.loading or entry.saving` maksimal `CONFIG.FlushTimeoutSeconds` (25 dtk), lalu **tetap melanjutkan** meskipun save lain masih berjalan (`215-219`). Pemanggil kedua menandai `entry.saving = true` lagi, mengambil snapshot data yang lebih baru, dan menjalankan `UpdateAsync` kedua secara paralel (`238-270`).

Callback `UpdateAsync` hanya memvalidasi kepemilikan lock lewat `ProgressionData.CheckLock(old.lock, serverId, ...)` (`259-265`). `CheckLock` mengembalikan `"Own"` hanya berdasarkan kesamaan `serverId` (`src/shared/ProgressionData.luau:274-293`), tanpa nomor revisi/versi. Akibatnya save lama yang tertunda (misalnya percobaan pertama gagal, lalu retry setelah backoff) tetap dianggap berhak menulis dan menimpa snapshot yang lebih baru. Selain itu, save yang selesai lebih dulu menyetel `entry.saving = false` (`285`) padahal save lain masih in-flight, sehingga membuka peluang save ketiga.

**Skenario exploit langkah demi langkah**

1. Pemain memiliki 500 Coins. Sebuah save A dimulai (dipicu autosave 2 menit, pembelian, upgrade kelas, atau `FlushAll` di akhir sesi) dengan snapshot v1: 500 Coins. Save A tertunda >25 dtk karena DataStore lambat/throttling, atau percobaan pertamanya gagal lalu retry setelah backoff (`281-283`).
2. Selagi A masih in-flight, pemain memperoleh Coins/XP (reward misi, klaim tutorial, atau pembelian). Data di memori menjadi v2, misalnya 800 Coins, dengan `version` bertambah (`396-397`).
3. Aksi sah pemain memicu save B (mis. pembelian lain — `ShopService.luau:269` memanggil `ProgressionService.Flush`; upgrade kelas — `ClassService.luau:210`; atau autosave berikutnya). Save B menunggu A selama 25 dtk (`215-219`), lalu menyerah menunggu dan menjalankan `UpdateAsync` B dengan snapshot v2 secara bersamaan dengan A.
4. Kedua callback memeriksa lock dan sama-sama mendapat `"Own"` karena `serverId` sama. Jika commit/retry save A terjadi setelah save B (urutan tidak dijamin ketika ada retry/antrean), snapshot v1 menimpa v2 di DataStore: **Coins kembali 500, XP/misi/kelas/`appliedRewardIds` kembali ke keadaan v1.**
5. Karena `entry.saving` disetel `false` oleh save yang lebih dulu selesai (`285`), save ketiga dapat dimulai saat save lain masih berjalan, memperlebar jendela race.

**Dampak**

Rollback Coins, XP, progres misi, level kelas, dan `appliedRewardIds` (kunci idempotensi reward) ke snapshot lama. Pemain dapat memanfaatkannya untuk item gratis (lihat SEC-02) atau kehilangan progres yang sudah tampil di layar.

**Saran perbaikan**

1. **Single-flight writer per entry:** jangan pernah menjalankan dua `UpdateAsync` untuk entry yang sama. Jika `entry.saving` masih true setelah batas tunggu, kembalikan `false` dan biarkan autosave/pemanggil berikutnya mencoba lagi; jangan jatuh ke blok tulis. Sebagai alternatif, satu loop penulis memproses antrean "latest snapshot" sampai tidak ada perubahan.
2. **Nomor revisi monotonik di record** (`ProgressionData.Encode`, `src/shared/ProgressionData.luau:297-311`): simpan `revision`; di callback `UpdateAsync`, tolak (cancel) bila `old.revision >= snapshotRevision`. Ini melindungi dari retry lama yang commit belakangan meskipun `serverId` sama.
3. Setel `entry.saving = false` hanya oleh penulis yang memegang flag; `release` dikelola oleh penulis tunggal setelah semua snapshot selesai tersimpan.
4. Tambah tes skenario dengan DataStore palsu yang menunda `UpdateAsync` > `FlushTimeoutSeconds` atau menggagalkan percobaan pertama.

---

### SEC-02 — Rollback Coins setelah pembelian kosmetik lintas DataStore → kosmetik gratis

- **File:baris:** `src/server/Services/ShopService.luau:229-281` (khususnya `239-270`), `src/server/Services/ProgressionService.luau:214-305`, `src/server/Services/CosmeticService.luau:236-322`
- **Severity:** Tinggi (dampak ekonomi langsung dari SEC-01; perbaikan SEC-01 menutup ini)

**Akar masalah**

Coins disimpan di `PlayerProgression_v1`, sedangkan kepemilikan item disimpan di DataStore terpisah `PlayerCosmetics_v1` (`GameConfig.luau:354`, `370`). `purchaseWithCoins` melakukan debit Coins + menulis kunci `Shop:<itemId>` dalam `ProgressionService.Mutate` (`239-251`), memberi item lewat `CosmeticService.Grant` (`256`), lalu menyimpan **item dulu** (`268`) dan **Coins belakangan** (`269`). Karena save Coins dapat overlap dan ditimpa snapshot lama (SEC-01), debit Coins dan kunci idempotensinya bisa hilang sementara item di store lain tetap tersimpan.

**Skenario exploit langkah demi langkah**

1. Pemain berada di lobby dengan 100 Coins, membuka Shop dan membeli item kosmetik seharga 100 Coins (remote `ShopPurchase(itemId)`; handler `ShopService.luau:284-354`).
2. `purchaseWithCoins` mengurangi Coins menjadi 0 dan menulis `appliedRewardIds["Shop:<itemId>"]` di memori (v2) (`239-251`).
3. `CosmeticService.Grant` menambahkan item ke memori cosmetics (`256`); `CosmeticService.Flush` menyimpan item ke `PlayerCosmetics_v1` (`268`) dan berhasil. `ProgressionService.Flush` (`269`) memulai save snapshot v2 (Coins 0 + kunci `Shop:<itemId>`).
4. Sebuah save progresi lama A dengan snapshot v1 (Coins 100, tanpa kunci) masih in-flight/retry >25 dtk (dari autosave, pembelian sebelumnya, atau klaim). Save v2 menunggu 25 dtk lalu berjalan paralel (SEC-01). Jika save lama A commit terakhir, record progresi kembali ke v1: **Coins kembali 100 dan kunci `Shop:<itemId>` hilang**, sedangkan item tetap dimiliki di `PlayerCosmetics_v1`.
5. Pemain mengulangi untuk item Shop lain yang belum dimiliki → koleksi kosmetik diperoleh tanpa Coins berkurang. Jika pemain sempat memakai Coins hasil rollback untuk upgrade kelas (tersimpan di progresi yang sama) sebelum save berikutnya, keduanya dapat diperoleh dengan biaya satu kali atau nol.

**Dampak**

Kerugian ekonomi (item Shop Coins gratis), rusaknya idempotensi pembayaran, dan tidak konsistennya dua DataStore.

**Saran perbaikan**

- Perbaiki serialisasi + revisi pada `ProgressionService.save` (SEC-01). Tambahan pengaman: setelah `ProgressionService.Flush` sukses, verifikasi di store bahwa kunci `Shop:<itemId>` ada; bila tidak, jangan anggap pembayaran selesai.
- Pertimbangkan menaruh status kepemilikan item Shop Coins dalam record yang sama dengan debit, atau mekanisme kompensasi (refund/rollback item) bila save Coins gagal.
- Uji: DataStore palsu menunda save Coins pertama >25 dtk sementara item tersimpan; pastikan tidak mungkin ada item tersimpan + Coins utuh.

---

### SEC-03 — `ProgressionService.onPlayerRemoving` membuang data tanpa memeriksa hasil save

- **File:baris:** `src/server/Services/ProgressionService.luau:334-347`
- **Severity:** Tinggi

**Akar masalah**

Saat pemain keluar, `onPlayerRemoving` menjalankan `task.spawn(save(..., true, true))` lalu langsung menghapus `entries[userId]` (`341-345`). Nilai kembali `save` diabaikan. Jika save gagal total (`Failed` setelah 3 percobaan, `244-285`, `304`) atau `LockLost`, delta sejak save sukses terakhir hilang dari memori, dan lock di record tetap milik server ini dengan cap waktu terakhir save sukses (bukan waktu sekarang).

**Skenario exploit langkah demi langkah**

1. Pemain aktif. Save sukses terakhir terjadi pada autosave terakhir (bisa sampai 120 dtk lalu, `AutosaveSeconds = 2 * MINUTE`). Setelah itu pemain menyelesaikan misi, naik kelas, mendapat Coins/XP, atau membeli item; semua perubahan ini baru ada di memori (`entry.data`).
2. Pemain keluar. `PlayerRemoving` memanggil `onPlayerRemoving`; `task.spawn` memulai `save(userId, entry, true, true)` (`341-342`). Begitu save menunggu `UpdateAsync`, `entries[userId]` langsung di-nil (`343-345`).
3. DataStore gagal/tidak tersedia untuk ketiga percobaan (gangguan sementara, throttling, atau lock bermasalah), sehingga `save` mengembalikan `false`. Entry sudah dibuang; tidak ada retry berikutnya walau `BindToClose` kemudian memanggil `FlushAll` (`447-449`) karena entry tidak ada lagi di `entries`.
4. Pemain segera join kembali ke server yang sama: `onPlayerAdded` tidak melihat entry sebelumnya (sudah nil), `load` membaca snapshot sukses terakhir (`121-162`, `164-209`) → **seluruh perubahan pada langkah 1 hilang permanen.**
5. Jika pemain join ke server lain dalam `LockStaleSeconds` (360 dtk) sejak save sukses terakhir, `CheckLock` mengembalikan `"Held"` (`142-150`, `274-293`) → pemain menunggu `LockWaitSeconds` (20 dtk), lalu main tanpa progresi (`available = false`, `181-188`); baru pulih setelah autosave berikutnya saat lock dianggap stale.

**Dampak**

Kehilangan permanen reward, Coins, XP, progres misi, atau pembelian yang belum sempat tersimpan (hingga ±2 menit aktivitas, ditambah hadiah yang baru diklaim).

**Saran perbaikan**

1. Jangan menghapus entry sebelum `save(..., release = true)` mengembalikan status sukses.
2. Jika gagal, pertahankan entry di daftar "pending release" dan coba lagi lewat loop autosave/backoff, serta di `BindToClose`.
3. Jika pemain rejoins server yang sama saat entry masih pending release, jangan membuat entry kedua: tunggu/gunakan kembali entry tersebut sampai release selesai.
4. Jadikan `save` mengembalikan `SaveOutcome` terstruktur (bukan boolean) agar pemanggil dapat membedakan `Saved`, `Failed`, `LockLost`, dan `NewerSchema`.

---

### SEC-04 — Overlap save `CosmeticService` → item/receipt hilang atau loadout ter-rollback

- **File:baris:** `src/server/Services/CosmeticService.luau:236-322` (terutama `237-241`, `259-261`, `278-284`, `302`), `524-527`; pemanggil: `src/server/Services/ShopService.luau:400-428`, `src/server/Services/TutorialService.luau:131-152`, `CosmeticService.luau:351-387`
- **Severity:** Tinggi

**Akar masalah**

`CosmeticService.save` adalah salinan pola `ProgressionService.save`: setelah batas tunggu 25 dtk (`237-241`) ia tetap menjalankan `UpdateAsync` kedua secara paralel dengan snapshot database kosmetik (`259-261`), dan callback hanya memverifikasi lock dengan `serverId` (`278-284`). Karena `PlayerCosmetics_v1` menyimpan item yang dibeli dengan Robux, item hadiah tutorial, receipt, dan loadout, rollback di sini berdampak pada barang berbayar.

**Skenario exploit langkah demi langkah**

**A. Item Robux hilang setelah `PurchaseGranted`:**
1. Pemain membeli item Robux. `MarketplaceService` memanggil `ProcessReceipt`; `CosmeticService.Grant(player, itemId, "ShopRobux", receiptId)` menambahkan item dan receipt ke memori (`ShopService.luau:400`; `CosmeticService.luau:482-522`), lalu `CosmeticService.Flush` dipanggil (`ShopService.luau:408`).
2. Save B (snapshot berisi item + receipt) dimulai. Sebuah save A lama (autosave sebelumnya, sinkronisasi entitlement, atau hadiah tutorial) masih in-flight/retry tanpa item tersebut.
3. Save B melewati batas tunggu 25 dtk lalu berjalan paralel dengan A (`237-241`, `259-264`). Bila save B berhasil lebih dulu, `Flush` mengembalikan `true` → `ProcessReceipt` menjawab `Enum.ProductPurchaseDecision.PurchaseGranted` (`428`). Roblox tidak akan mengirim receipt itu lagi.
4. Retry save A yang tertunda kemudian commit setelah B; callback A melihat lock `serverId` sama = `"Own"` (`278-284`), lalu menulis snapshot lamanya — **tanpa item dan tanpa receipt** — ke `PlayerCosmetics_v1`.
5. Pemain kehilangan item yang sudah dibayar. Karena receipt ikut hilang, Roblox tidak mengulang pemrosesan. Item entitlement Rank/Achievement dapat pulih sendiri lewat `syncEntitlements` (`351-387`), tetapi item Shop Robux dan item tutorial dengan receipt tidak otomatis pulih.

**B. Item hadiah tutorial hilang permanen:**
1. `TutorialService.payAndSave` memberi item tutorial dengan receipt `Tutorial:<itemId>`, lalu menyimpan item (`CosmeticService.Flush`, `150`) dan menyimpan `tutorialDone = true` di store progresi (`151`; `TutorialService.luau:120-153`).
2. Jika save kosmetik lama menimpa snapshot yang memuat item + receipt setelah save baru dinyatakan sukses, tetapi `tutorialDone` di store progresi sudah tersimpan `true`, pemain kehilangan item tutorial dan receipt-nya; saat rejoins guide dianggap selesai sehingga hadiah tidak diberikan ulang.

**C. Loadout/owned ter-rollback:** perubahan loadout atau item baru dari `LoadoutSet`/emote dapat kembali ke keadaan lama jika save lama menimpa save baru.

**Dampak**

Kehilangan item berbayar (Robux) yang pembayarannya sudah dianggap selesai, item hadiah tutorial hilang permanen, loadout/owned ter-rollback, dan duplikasi nilai lintas store (item tersimpan tetapi receipt hilang).

**Saran perbaikan**

- Terapkan perbaikan yang sama seperti SEC-01 pada `CosmeticService.save`: single-flight writer, tolak fall-through setelah timeout, dan nomor revisi monotonik di `CosmeticData`/record `PlayerCosmetics_v1` yang dicek di callback `UpdateAsync`.
- Pastikan `ProcessReceipt` mengandalkan save yang terverifikasi (revisi tersimpan, bukan hanya `Flush == true` dari save yang bisa ditimpa).
- Uji dengan DataStore palsu yang menunda save A melewati batas 25 dtk dan memastikan snapshot lama tidak pernah menimpa snapshot baru.

---

### SEC-05 — `CosmeticService.onPlayerRemoving` membuang entry tanpa memeriksa hasil save

- **File:baris:** `src/server/Services/CosmeticService.luau:440-455`
- **Severity:** Sedang

**Akar masalah**

Sama seperti SEC-03: `onPlayerRemoving` memulai `save(..., true, true)` lalu langsung menghapus `entries[userId]` tanpa memeriksa hasil (`449-454`). Item yang baru diberikan di memori tetapi belum tersimpan bisa hilang, dan tidak ada retry setelah entry dibuang.

**Skenario exploit/kegagalan langkah demi langkah**

1. Pemain memperoleh item kosmetik (hadiah tutorial, item Shop dengan Coins/Robux, atau sinkronisasi entitlement) sehingga item ada di `entry.data` di memori.
2. Pemain keluar sebelum save berhasil, atau save saat keluar gagal setelah 3 percobaan DataStore. `onPlayerRemoving` membuang entry (`451-453`).
3. Untuk item entitlement Rank/Achievement, `syncEntitlements` dapat memulihkannya saat load berikutnya karena diturunkan dari data progresi. Untuk item dengan receipt (tutorial, Shop Robux), receipt dan item hilang bersama entry. Untuk pembelian Coins, urutan simpan item-dulu (`ShopService.luau:268-269`) membuat kemungkinan item gagal tersimpan sementara debit Coins tersimpan; pemain harus menekan beli lagi agar jalur `alreadyPaid` (`ShopService.luau:239-251`) menyelesaikan item tanpa biaya tambahan — tidak otomatis dan membingungkan pemain.
4. Untuk tutorial, bila `tutorialDone = true` di store progresi berhasil tersimpan tetapi item kosmetik gagal tersimpan saat keluar, item hadiah hilang permanen (lihat SEC-04 B).

**Dampak**

Kehilangan item kosmetik yang sudah diberikan, terutama hadiah tutorial dan item berbayar, serta ketidaksesuaian kepemilikan antar-store.

**Saran perbaikan**

- Seperti SEC-03: pertahankan entry sampai save release sukses, retry di autosave/`BindToClose`, dan jangan membuat entry baru untuk pemain yang rejoins saat entry lama masih pending.
- Untuk item tutorial, simpan kepemilikan item dan flag `tutorialDone` secara konsisten (atau jadikan item tutorial turunan dari flag) agar tidak ada kombinasi flag tersimpan tanpa item.

---

### SEC-06 — `onPlayerAdded` tidak menunggu save lama selesai → `LockLost` dan progres kunjungan baru hilang

- **File:baris:** `src/server/Services/ProgressionService.luau:307-332`; `src/server/Services/CosmeticService.luau:409-438`; terkait `ProgressionService.luau:164-209`, `259-302`
- **Severity:** Tinggi

**Akar masalah**

`onPlayerAdded` menunggu entry lama hilang dari `entries[userId]` maksimal `FlushTimeoutSeconds` (25 dtk) (`ProgressionService.luau:309-317`; `CosmeticService.luau:412-418`). Jika save lama masih berjalan setelah batas itu, entry baru tetap dibuat dan `load` dijalankan. Baik save lama maupun load baru memeriksa lock hanya dengan `serverId` yang sama, sehingga keduanya dianggap `"Own"`.

**Skenario exploit langkah demi langkah**

1. Pemain keluar; `onPlayerRemoving` memulai save R dengan `release = true` (`ProgressionService.luau:342`). Save R tertunda >25 dtk (DataStore lambat atau retry).
2. Pemain segera join kembali ke server yang sama sebelum R selesai. `entries[userId]` sudah di-nil oleh `onPlayerRemoving`, sehingga `onPlayerAdded` tidak menunggu (`307-317`) dan membuat entry baru dengan `version = 0`, lalu memanggil `load` (`330-331`).
3. `load`/`tryLoad` menulis lock dengan `serverId` yang sama dan memuat snapshot lama (`121-162`). `CheckLock` mengembalikan `"Own"` karena `serverId` sama (`ProgressionData.luau:283-285`).
4. Save R akhirnya commit: callback R juga mendapat `"Own"` dan menulis snapshot lama dengan `lock = nil` karena `release = true` (`267`).
5. Entry baru menerima Coins/XP/reward di memori. Saat save berikutnya (autosave atau `Flush`), `CheckLock(nil, ...)` mengembalikan `"Free"` ≠ `"Own"` → `LockLost` (`262-265`, `295-302`): `entry.available = false`. Semua perubahan kunjungan baru tidak tersimpan; autosave berikutnya memuat ulang dari DataStore (`463-467`), menimpa data memori entry tersebut.
6. Jika sebelum save gagal pemain sempat membeli item Coins di Shop, item dapat tersimpan di store kosmetik sementara debit Coins di store progresi tidak tersimpan (Coins dianggap utuh saat load berikutnya) → item gratis.

**Dampak**

Kegagalan menyimpan seluruh progres kunjungan baru (reward, Coins, XP, pembelian), rollback diam-diam ke snapshot lama, dan potensi item gratis lintas store. Pola yang sama berlaku untuk `CosmeticService` (`409-438` bersama `236-322`).

**Saran perbaikan**

- Jika entry lama masih ada/sedang release saat `onPlayerAdded`, tunggu sampai release selesai tanpa membuat entry baru; atau lanjutkan memakai entry lama setelah release selesai.
- Tambahkan penanda generasi/revisi dan identitas sesi kunjungan pada lock/record, sehingga `Own` tidak cukup hanya berdasarkan `serverId`; tolak penulisan bila ada lock yang lebih baru.
- Pastikan `onPlayerRemoving` tidak memulai save kedua yang tumpang tindih dengan save yang sedang berjalan (gunakan penulis tunggal), dan jangan membuang entry sebelum release sukses.

---

### SEC-07 — `PlayerStatsService`: save overlap tanpa lock (delta dihitung ganda) dan removal membuang delta

- **File:baris:** `src/server/Services/PlayerStatsService.luau:96-119` (load), `122-194` (save), `196-207` (onPlayerAdded), `209-221` (onPlayerRemoving), `261-274` (FlushAll), `288-310` (autosave)
- **Severity:** Sedang (statistik non-ekonomi, tetapi memengaruhi papan peringkat dan achievement)

**Akar masalah**

1. **Save overlap tanpa guard:** `save` menunggu `entry.loading or entry.saving` maksimal 25 dtk (`123-127`) lalu tetap menjalankan `UpdateAsync` kedua secara paralel. `UpdateAsync` bersifat aditif (`counts[field] = (counts[field] or 0) + amount`, `167-169`) dan `entry.delta` baru dikurangi setelah save sukses (`189-192`). Dua save paralel memakai delta yang sama dua kali → nilai tersimpan bertambah dua kali lipat. Tidak ada session lock maupun nomor revisi.
2. **Removal membuang delta:** `onPlayerRemoving` memanggil `save` lalu menghapus `entries[userId]` tanpa memeriksa hasil (`215-220`); jika save gagal, delta hilang.
3. **Load tanpa serialisasi:** `load` hanya `GetAsync` (`100-102`) tanpa lock; `onPlayerAdded` tidak menunggu entry lama (`196-207`), sehingga pemain yang rejoins saat save lama in-flight dapat memiliki dua entry yang sama-sama menulis secara aditif.

**Skenario kegagalan/penyalahgunaan langkah demi langkah**

1. Selama sesi, pemain mengumpulkan statistik di `entry.delta` (kills, `nightsSurvived`, resource, `playersDefeated` — `NightRecordService.luau:110-245`).
2. Autosave atau `FlushAll` (akhir sesi, `NightRecordService.luau:288`) memanggil `save`; snapshot diambil (`131-138`), `entry.saving = true` (`147`), lalu `UpdateAsync` lambat >25 dtk.
3. Pemicu save kedua (autosave berikutnya, `FlushAll` lain, atau `Flush`) menunggu 25 dtk (`123-127`) lalu juga mengambil snapshot delta yang sama (delta belum dikurangi) dan mengirim penambahan aditif kedua. Jika keduanya sukses, DataStore berisi +2×delta.
4. Sebaliknya, jika save terakhir saat pemain keluar gagal, delta kunjungan tersebut hilang dari memori (`215-220`).

**Dampak**

Inflasi atau kehilangan statistik lifetime: Night Report (`NightRecordService.luau:133-134`), papan All-Time yang bersumber dari stats (`LeaderboardConfig.luau:48,58,68`: `nightsSurvived`, `successfulEscapes`, `ctfVictories`; `LeaderboardService.luau:451-454`), dan evaluasi achievement yang membaca statistik lifetime (`AchievementService.luau:87`). Tidak memengaruhi Coins/XP.

**Saran perbaikan**

- Terapkan single-flight writer per entry: jika save masih berjalan, jangan fall-through setelah 25 dtk; kembalikan `false` agar dicoba lagi, atau antrekan snapshot.
- Ambil snapshot delta dan nolkan/akui delta secara atomik sebelum yield; jika save gagal, kembalikan delta tersebut ke entry.
- Tambahkan session lock/revisi (atau minimal tolak save bila ada save lain in-flight) dan jangan buang entry saat removal sebelum save sukses.
- Pertahankan retry atas kegagalan load seperti yang sudah ada (`297-303`), tetapi serialkan dengan entry lama saat rejoin.

---

## Area yang Diperiksa dan Dinyatakan Terkendali

Bagian ini mencatat area yang sudah ditelusuri dan tidak memiliki jalur exploit jelas (temuan tanpa skenario konkret tidak dimasukkan sebagai finding).

### Remote & validasi input klien

- **Tidak ada `RemoteFunction`** di `src/shared/Remotes.luau`; semua remote adalah `RemoteEvent`. Tidak ada remote generik `DoAction`.
- Handler `OnServerEvent` di seluruh service memvalidasi tipe argumen dan memakai `RateLimiter` sebelum aksi, misalnya:
  - `GroupService` (`GroupService.luau:229-299`): validasi tipe, limiter, state formasi, filter nama via `TextService`.
  - `AllianceService` (`AllianceService.luau:98-195`): validasi tipe, limiter, state `open`, cooldown; argumen `UserID` non-finite hanya dipakai untuk lookup target dan tidak berbahaya.
  - `BaseService` (`BaseService.luau:42-43`, handler klaim/permission): validasi tipe, limiter, izin, aturan radius/slope.
  - `BuildingService` (`BuildingService.luau:90`, handler `PlacePieceRequest`/`DemolishPiece`): validasi tipe, limiter, izin Builder+, zona aman/no-build, aturan grid dan biaya item; `DamagePiece` hanya saat `RaidActive` dan bukan remote klien langsung.
  - `CraftingService` (`CraftingService.luau:202-215`), `StationService` (`StationService.luau:252`), `CombatService` (`CombatService.luau:489`), `SurvivalService` (`SurvivalService.luau:185-197`), `InventoryService` (`InventoryService.luau:145-152`), `ResourceService` (gather via server-side ProximityPrompt + pengecekan jarak/cooldown/tier/ruang tas), `LootService` (prompt server-side, pemindahan item atomik tanpa yield), `CaptureFlagService` (prompt server-side, pengecekan jarak dan state), `ExtractionService` (`ExtractionService.luau:164-187`: prompt server-side, validasi zona terbuka/cooldown/team), `RecruitmentService` (`RecruitmentService.luau:247`): validasi state dan keputusan server.
- Remote no-argument atau snapshot (`RequestInventory`, `RequestProgression`, `RequestShop`, `RequestTutorial`, `RequestClass`, `RequestCosmetics`, `RequestSessionState`, `LeaderboardRequest`, `AdminLogRequest`, dll.) hanya mengembalikan snapshot/read-only dengan limiter atau pemeriksaan akses.
- `ShopPurchase(itemId)`: klien hanya mengirim id item; harga, Featured, dan mata uang ditentukan server (`ShopService.luau:284-354`).

### Mekanisme ekonomi & idempotensi

- `RewardService` adalah satu-satunya jalur penambahan Coins/XP; `source` harus terdaftar, `rewardId` ≤64 karakter disimpan di `appliedRewardIds` dalam `Mutate` yang sama dengan saldo, ada batas sesi dan audit (`RewardService.luau:115-179`). `Revoke` (`186-259`) hanya mengurangi Coins, tidak di bawah 0, idempoten, tanpa sinyal `Granted`.
- `MissionService` (`217-352`): klaim dan reroll divalidasi, klaim memakai `RewardId` idempoten; auto-claim saat reset hanya memproses state lama deterministik; tidak ada argumen jumlah/uang dari klien.
- `ShopService`: pembayaran Coins memakai `Mutate` atomik (debit + kunci `Shop:<itemId>`), refund sinkron bila grant gagal (`ShopService.luau:207-226`, `256-263`); pembayaran Robux hanya lewat satu `ProcessReceipt` (`356-438`) dan `PurchaseGranted` hanya setelah `CosmeticService.Flush` sukses; `ProductId` divalidasi; `busy` dibersihkan.
- `ClassService` (`142-259`): langkah level, rank, dan mata uang divalidasi; pembayaran memakai `Mutate` atomik; receipt kelas idempoten (`classReceipts`); `busy` dibersihkan pada `PlayerRemoving` (`301-305`); `RegisterProductHandler` menjaga konflik product id.
- `TutorialService` (`TutorialService.luau:118-235`): hanya remote no-argumen (`RequestTutorial`, `TutorialSkip`); skip tidak membayar; pembayaran idempoten per langkah; hadiah hanya dibayar setelah semua langkah selesai; retry dibatasi.
- `ModerationService`: setiap remote admin melewati `begin` (rate limit → cek admin → state) sebelum aksi; admin tidak dapat menendang/memblokir admin lain atau diri sendiri; alasan dan durasi berupa kode tetap; semua aksi tercatat; `AdminList` hanya ada di server dan saat ini kosong; `StudioAdmin` hanya berlaku jika `RunService:IsStudio()`.
- `GameConfig.Dev.*` yang berbahaya (`ProgressionMemoryOnly`, `CosmeticsMemoryOnly`, `StudioAdmin`, scale dev) dibatasi `RunService:IsStudio()` atau hanya mengubah perilaku pengujian.

### DataStore — desain vs implementasi

- Desain dasar sudah benar: record membawa lock `{serverId, at}`, lock hanya diambil lewat `UpdateAsync` saat load, record bergambar/tidak valid/skema lebih baru tidak ditimpa, dan store progresi, kosmetik, statistik, moderasi, live ops, serta leaderboard dipisah.
- `ProgressionData.CheckLock`, `Encode`, `IsValid`, `Migrate`, dan `PruneRewardIds` (`src/shared/ProgressionData.luau`) berfungsi sesuai tujuannya; celahnya bukan pada fungsi lock itu, melainkan pada orkestrasi save/load di service (SEC-01 s/d SEC-07).
- `CosmeticData`/`CosmeticAppearance`: item tidak dapat mengubah transparansi/ukuran/material; hanya warna/efek tampilan.
- `LiveOpsService.Publish` hanya dapat dipanggil dari server/command bar, tidak diekspos lewat remote; override dibatasi whitelist dan rentang nilai; `AnalyticsService` hanya mencatat log dan cap `firstSeenAt`.
- `ExtractionService` dan `CaptureFlagService` sudah diproteksi `pcall` pada loop periodik (perbaikan M18), dan `MonsterService`/system pathfinding membersihkan state saat wipe.

---

## Rekomendasi Prioritas

1. **Segera (sebelum rilis bila memungkinkan): perbaiki serialisasi save pada `ProgressionService.save` dan `CosmeticService.save`** (single-flight + revisi monotonik + jangan fall-through setelah batas tunggu). Ini menutup SEC-01, SEC-02, dan SEC-04 sekaligus mengurangi permukaan SEC-06.
2. **Jangan buang entry data saat `PlayerRemoving` sebelum save release sukses** pada `ProgressionService`, `CosmeticService`, dan `PlayerStatsService` (SEC-03, SEC-05, SEC-07).
3. **Perbaiki penanganan rejoin di `onPlayerAdded`** agar tidak ada dua penulis/lock untuk pemain yang sama (SEC-06).
4. **Tambah tes skenario DataStore lambat/gagal** (Lune harness yang ada dapat meniru `UpdateAsync` tertunda > `FlushTimeoutSeconds`, retry gagal, `PlayerRemoving` gagal, dan rejoin di tengah save) untuk mencegah regresi.
5. Setelah perbaikan, verifikasi ulang di Studio dengan DataStore sungguhan untuk alur: pembelian Coins + Robux, tutorial, rank-up, reconnect, dan sesi berakhir saat DataStore lambat.

---

## Keterbatasan Audit

- Audit dilakukan secara statis dan read-only; tidak ada uji beban, injeksi runtime, atau reproduksi exploit di Studio.
- Skenario race memerlukan kondisi DataStore yang lambat/gagal melewati ambang 25 detik; besaran kemungkinan terjadinya di produksi tidak diukur di sini.
- Perilaku platform Roblox (antrean/urutan `UpdateAsync` untuk key yang sama, pengiriman ulang receipt) mengikuti dokumentasi dan pengamatan umum; verifikasi akhir tetap memerlukan pengujian di lingkungan Roblox.
- Laporan ini hanya mencakup `src/server` dan `src/shared`; skrip klien di `src/client` diperiksa sebatas interaksi remote yang relevan, tidak diaudit sebagai permukaan serangan utama.
