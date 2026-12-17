# NIGHTFALL — GDD Phase 3

**Stabilisasi gameplay, kualitas produk, retensi, dan kesiapan rilis**

Versi 0.1 (draf untuk playtest) · 16 Desember 2026
Dokumen induk: [NIGHTFALL_GDD_v1.md](./NIGHTFALL_GDD_v1.md) dan
[NIGHTFALL_GDD_Phase2.md](./NIGHTFALL_GDD_Phase2.md)

## 1. Tujuan dan batas Phase 3

Phase 1 membangun survival loop dan mode permainan; Phase 2 menambahkan
progresi akun, misi, shop, class, moderasi, serta live-ops. Phase 3 tidak
berarti menambah sebanyak mungkin sistem. Tujuannya adalah membuktikan bahwa
Nightfall:

1. dapat dimainkan dari lobby sampai wipe tanpa blocker atau kehilangan state;
2. mudah dipahami dan terasa adil bagi pemain baru maupun pemain lama;
3. menyenangkan untuk dimainkan berulang, baik solo maupun bersama teman;
4. nyaman dimainkan di ponsel dan dengan controller, bukan hanya di PC;
5. punya identitas visual, UI, animasi, dan audio yang konsisten serta layak
   dipromosikan; dan
6. dapat dirilis dan dikelola tanpa menjanjikan fitur yang belum terverifikasi.

**Aturan fase:** stabilisasi dan playtest didahulukan daripada pulau baru,
season, atau sistem baru yang tidak menjawab masalah pemain. Keputusan
developer pada 16 Desember 2026 menetapkan bahwa unlock dan upgrade class
boleh dibeli dengan Robux maupun didapat lewat grinding; ini adalah pengecualian
yang disengaja terhadap prinsip monetisasi lama di GDD v1 Bab 17. Angka,
drop table, harga, stok, dan balancing tetap **[PROPOSED]** sampai diuji.

## 2. Diagnosis: apa yang sudah diketahui

Status di bawah merujuk pada catatan implementasi dan dokumen proyek. “Sudah
ditulis/diuji dengan Lune” bukan bukti bahwa fitur sudah benar di Roblox
Studio atau terasa baik saat dimainkan.

### 2.1 Temuan yang tercatat dan perlu ditangani

| Prioritas | Temuan dan status | Dampak terhadap pemain/produk | Arah perbaikan Phase 3 |
|---|---|---|---|
| P0 | **Awal permainan berpotensi buntu.** Desain menyebut bare hands hanya efektif untuk Fiber/Water, sementara Stone Axe membutuhkan Wood dan Stone. Starter tools yang diberikan di Studio menutupi masalah ini. Belum ada jalur awal yang sudah dipastikan untuk pemain nyata. | Pemain baru mungkin tidak dapat membuat alat pertama tanpa bantuan/dev grant; sesi pertama berhenti sebelum loop survival dimulai. | Tetapkan satu jalur tier-0 yang dapat diselesaikan tanpa bantuan: alat awal terbatas, gathering tangan yang cukup untuk resep awal, atau pickup terarah. Pilih setelah uji sesi pemain baru; jangan biarkan grant Studio menjadi syarat tersembunyi. |
| P0 | **Start berlaku untuk seluruh server, bukan hanya pemain yang berada di kotak.** Keputusan alur: pemain di kotak dapat memilih mulai langsung (10 detik), atau menunggu sampai 4 pemain benar-benar berada di kotak (lalu countdown 30 detik). | Pemain lain tetap ikut sesi, sehingga perlu tahu lebih awal dan jelas kapan sesi akan dimulai. | Broadcast ajakan masuk kotak saat ada pemain berkumpul; tampilkan hitungan dan countdown. Hitung posisi di server. Uji pembatalan countdown jika pemain keluar dari kotak sebelum ambang mode itu terpenuhi. |
| P0 | **Extraction berpotensi memasukkan/mengevakuasi sekutu tanpa persetujuan mereka.** Ini tercatat sebagai keputusan terbuka di release checklist. | Pemain yang hanya sedang beraliansi bisa kehilangan pilihan untuk melanjutkan sesi atau mengejar objective lain. | Manifest harus menunjukkan siapa yang ikut; tiap pemain memberi opt-in yang jelas sebelum dihitung sebagai peserta/di-Flee-kan. Uji perubahan aliansi, disconnect, dan peserta yang keluar dari zona. |
| P0 | **Offline raid protection belum ada.** Implementasi M11 tertahan karena base dilepas saat tidak ada anggota original yang online; GDD v1 mengusulkan grace dan perlindungan offline. | Grup yang disconnect dapat kehilangan base dengan cara yang terasa tidak adil, atau aturan Release membuat perlindungan yang dijanjikan tidak mungkin berlaku. | Tentukan dan implementasikan aturan tunggal untuk disconnect, grace period, base ownership, damage, flag, dan reconnect. Jangan mengklaim offline protection sebelum skenario multi-server/rejoin benar-benar diuji. |
| P0 | **Class berbayar memberi modifier gameplay.** Ini sebelumnya berbenturan dengan prinsip monetisasi GDD v1; developer kini secara eksplisit menerima model pay-to-win untuk class. | Keputusan desain sudah dibuat, tetapi tetap ada risiko pemain menganggap kelas berbayar wajib untuk bersaing atau progresi gratis terlalu lambat. | Class dan upgrade boleh dibeli dengan Robux atau diperoleh dengan grinding. Tidak ada class/level eksklusif Robux; syarat rank dan urutan upgrade tetap berlaku. Tampilkan dengan jelas bahwa class mengubah gameplay, lalu ukur waktu grind, pemakaian, win rate, dan dampaknya terhadap pemain tanpa pembelian. |
| P1 | **Peringatan ancaman base belum mencakup semua situasi dengan jelas.** `BuildingService` sudah mengirim event `Damaged` kepada grup saat struktur terkena damage, tetapi UI perlu memastikan pesan itu terlihat dan menjelaskan ancaman monster; belum ada alert khusus saat pemain hostile masuk radius base. | Pemilik/grup bisa terlambat menyadari monster merusak struktur atau musuh menyusup, sementara alert generik dapat sulit dibedakan dari informasi building biasa. | P3.2 perlu menguji/memperjelas alert monster menyerang base dan menambahkan alert saat Hostile melintasi radius claim base aktif. Kirim hanya kepada grup pemilik yang online, gunakan pemeriksaan server, filter Team/Alliance, dan batasi spam. |
| P1 | **Belum ada peti loot umum atau pedagang keliling untuk suplai.** Bandage sudah menjadi item healing untuk Medic, tetapi sumber dunia yang konsisten belum ditetapkan. | Pemain mungkin bergantung pada recipe atau hasil loot yang tidak merata; peta kehilangan titik eksplorasi dan peluang bertemu pemain. | Sebarkan peti dengan isi acak—Bandage hanya salah satu kemungkinan, tidak dijamin—dan pedagang keliling yang menjual Bandage dengan mata uang dalam game. Harga, stok, frekuensi, dan lokasi pedagang perlu diuji. |
| P1 | **Bandage tidak me-revive; aturan revive dan gangguan revive belum ditentukan.** Bandage tetap untuk heal. Gagasan mengangkat/menyeret tubuh musuh agar timnya sulit revive membutuhkan state Downed dan jendela revive yang belum ada. | Tanpa state dan batas waktu yang jelas, pemain bisa bingung apakah masih dapat diselamatkan, atau tubuhnya dapat ditahan/dibawa tanpa counterplay. | Tentukan revive sebagai mekanik terpisah dari Bandage. Jika disetujui, body carry hanya berlaku untuk pemain dalam state Downed yang masih eligible untuk revive, dengan batas jarak/waktu, cara menjatuhkan/menyelamatkan, dan aturan anti-grief yang diuji. |
| P1 | **Tutorial L9 berbeda dari tutorial yang dibayangkan di GDD.** GDD mengusulkan latihan 5–7 menit tanpa PvP; implementasi adalah checklist di sesi nyata dan progres checklist hilang saat rejoin. L9 Studio test juga menandai desain ini untuk dikonfirmasi. | Tutorial dapat mengajari gather/build ketika pemain sedang diserang; pemain yang terputus kehilangan langkah, dan pemain bisa salah mengira checklist sebagai sesi aman. | Uji first-session flow dengan pemain yang belum mengenal game. Tegaskan bahwa sesi aktif berbahaya; pertimbangkan pengantar aman/latihan terpisah setelah prototipe layak. Jangan membangun server tutorial privat sebelum kebutuhan dan biaya session-lock handoff dibuktikan. |
| P1 | **Campfire/Workbench dapat diletakkan di dalam base lawan dan menghalangi fondasi.** Dicatat sebagai open item di release checklist; StationService belum mengikuti batas BaseService/BuildingService. | Placement terasa seperti griefing dan bisa merusak rencana bangunan pemain lain tanpa counterplay yang jelas. | Tetapkan aturan izin dan zona placement untuk station; cegah overlap yang memblokir fondasi; sediakan aturan penghancuran/cleanup yang konsisten. |
| P1 | **Offline raid, storage raid loot, repair, dan beberapa bagian M11 belum lengkap.** Catatan M11 menyebut storage piece/raid loot dan repair remote belum dikerjakan. | Pemain dapat merusak base tanpa sasaran loot yang jelas, sementara pemilik tidak memiliki cara pemulihan yang cukup. | Lengkapi hanya jika playtest menunjukkan raid sebagai loop utama yang dipahami dan menyenangkan. Prioritaskan aturan damage, perlindungan, repair, dan pemulihan sebelum menambah jenis senjata raid. |
| P1 | **Panel lama belum diaudit penuh untuk ponsel, dan dukungan controller belum dibangun.** Catatan M17 hanya menerapkan scaling pada sebagian panel M14–M17; keyboard masih menjadi asumsi di banyak alur. | Pemain mobile atau gamepad dapat kesulitan membaca UI, menavigasi menu, atau menjalankan aksi penting. | Jadikan P3.3 milestone lintas perangkat: audit touch, safe area, fokus/navigasi gamepad, pemetaan input bersama, dan performa pada perangkat mobile. Target area sentuh minimal 44 px. |
| P1 | **Implementasi belum diverifikasi menyeluruh di Studio.** Banyak milestone M dan L sudah ditulis serta beberapa diuji dengan Lune/luau-lsp, tetapi belum diuji end-to-end di Studio. Beberapa lint/type-check juga belum dijalankan untuk bagian tertentu. | Perilaku replikasi, fisika, prompt, DataStore, respawn, streaming, dan UI nyata masih bisa berbeda dari test simulasi. | Bekukan fitur baru sementara; lakukan checklist end-to-end multi-client, dua sesi berturut-turut, rejoin, DataStore, mobile, dan Output bersih. Catat bukti tiap tes, jangan menyebut fitur “terverifikasi” hanya dari unit test. |
| P1 | **Empat pemeriksaan rotasi Featured Shop tercatat gagal** pada `tests/shop_service` (catatan status proyek; perlu direproduksi pada revisi terkini). | Rotasi pilihan shop mungkin tidak konsisten atau test tidak sesuai aturan yang dimaksud; kepercayaan pada toko dan regresi ikut terdampak. | Reproduksi kegagalan, putuskan perilaku rotasi yang diharapkan, perbaiki implementasi atau ekspektasi test dengan bukti, lalu jalankan ulang test terkait sebelum menyalakan shop publik. |
| P2 | **Aset dan isi produk masih berupa placeholder.** Catatan L7/L8 menyebut AnimationId emote perlu diverifikasi; badge dan Developer Product menunggu konfigurasi Creator Hub; branding/icon/thumbnail masih manual. | Fitur terlihat belum selesai dan sebagian tombol/animasi/produk belum memberi hasil nyata. | Buat daftar aset rilis, verifikasi setiap ID di place uji, hapus/sembunyikan konten placeholder yang tidak siap, dan siapkan identitas visual serta capture gameplay asli. |
| P2 | **Beberapa biaya performa diketahui, tetapi belum terbukti sebagai bottleneck di playtest.** Contoh: spawn resource satu frame, scan `GetTagged`, billboard Alliance dibangun ulang, dan rebuild penuh Crafting UI. | Dapat menyebabkan stutter atau beban server saat populasi/objek meningkat, tetapi optimasi tanpa profil berisiko membuang waktu. | Ukur Heartbeat, memori, jumlah Instance, dan perilaku UI pada sesi realistis; optimasi item yang melampaui target, lalu ukur ulang. |

### 2.2 Risiko desain yang belum terbukti oleh data pemain

Ini adalah hipotesis yang masuk akal dari desain, bukan klaim bahwa pemain sudah
melaporkan masalah:

- **Terlalu banyak sistem untuk dipahami sejak awal.** Pemain menghadapi
  survival, full loot, base, PvP, monster, tiga objective, class, misi, shop,
  leaderboard, dan tutorial. Perlu onboarding bertahap dan prioritas UI yang
  jelas.
- **Kualitas permainan bergantung pada kepadatan server.** PvP, CTF, raid, dan
  Surrender bisa kurang bermakna pada server sepi; sebaliknya banyak pemain
  meningkatkan konflik spawn dan tekanan bagi pemain baru.
- **Sesi 90–120 menit mungkin terlalu panjang untuk percobaan pertama.**
  Durasi dan siklus fase di GDD adalah rancangan, belum hasil uji retensi.
- **Full loot dan snowball dapat memperbesar frustrasi.** Starter kit dan
  respawn protection harus membantu pemain kembali bermain, bukan sekadar
  mengurangi konsekuensi hingga PvP kehilangan makna.
- **Progression dan misi bisa menggeser fokus dari pengalaman survival.**
  Reward harus mendorong perilaku sehat, bukan membuat pemain melakukan grind
  atau mengejar panel UI alih-alih bermain.
- **Log saja belum cukup untuk keputusan produk.** L11 mencetak analytics ke
  log sederhana; perlu proses pengumpulan dan pembacaan kohort yang konsisten
  sebelum menyimpulkan retensi, funnel, atau konversi.

## 3. Prinsip produk Phase 3

1. **Pemain baru harus dapat mulai bermain, bukan membaca manual.** Tujuan,
   ancaman, kontrol, dan langkah pertama harus terlihat dalam permainan.
2. **Kekalahan harus menyakitkan tetapi memberi jalan kembali.** Pemain harus
   paham apa yang hilang, mengapa ia kalah, dan apa yang bisa dilakukan
   setelah respawn.
3. **Pilihan pemain jelas.** Start server-wide memiliki pilihan mode,
   notifikasi, dan countdown yang terlihat; extraction, pembelian, class,
   surrender, dan perubahan sosial harus memberi informasi serta persetujuan
   yang cukup sesuai dampaknya.
4. **Monetisasi class transparan.** Unlock/upgrade class boleh dibeli dengan
   Robux atau dicapai lewat grinding; kelas memang dapat memengaruhi gameplay.
   Tidak ada class atau level eksklusif Robux, dan pemain harus diberi tahu
   tentang keuntungan serta jalur progresi sebelum membeli.
5. **Kontrol setara fungsinya.** Tidak ada aksi penting yang hanya bisa
   dijalankan melalui tombol keyboard; touch dan controller harus didukung.
6. **Keterbacaan mendahului kompleksitas.** Objective, jarak, ancaman, status
   fase, grup/sekutu/lawan, dan alasan penolakan harus dapat dibedakan tanpa
   mengandalkan warna saja.
7. **Ukur sebelum memperluas.** Tambah konten hanya jika playtest menunjukkan
   loop inti sudah dipahami dan ada alasan pemain kembali.

## 4. Rencana kerja dan urutan prioritas

Milestone berikut adalah urutan kerja, bukan janji jadwal. Satu orang
mengerjakan proyek; tiap milestone harus punya hasil yang dapat diuji dan
tidak membuka scope baru sebelum gate sebelumnya lulus. Setiap milestone
memiliki deliverable yang dapat diperiksa dan bukti pengujian; ide atau kode
yang belum memenuhi gate tidak dihitung sebagai selesai.

### P3.0 — Audit dan keputusan rilis

- Jalankan ulang `python3 scripts/release_check.py`, seluruh test Lune, format,
  lint, dan type-check yang tersedia; rekam kegagalan tanpa menutupinya.
- Reproduksi empat kegagalan test rotasi shop dan klasifikasikan sebagai bug
  atau test expectation yang usang.
- Catat keputusan Q-14 class/Robux dan alur lobby/Start yang sudah ditetapkan;
  tetapkan mode tutorial, consent extraction, serta aturan offline raid/reconnect.
- Verifikasi daftar API, konfigurasi, dan produk Roblox di Creator Hub sebelum
  publish; jangan mengasumsikan produk Creator Hub sudah dibuat.

#### Deliverables

1. **Audit status proyek:** hasil release check, test, formatter, lint, dan
   type-check dengan versi tool serta daftar error/warning yang belum selesai.
2. **Register keputusan terbaru:** keputusan P0, keputusan monetisasi, dan
   asumsi yang masih **[PROPOSED]**, masing-masing dengan pemilik/aksi lanjut.
3. **Shop regression report:** reproduksi empat kegagalan rotasi, bukti
   perbaikan atau alasan terverifikasi bahwa test expectation yang usang.
4. **Studio test plan dan Creator Hub preflight:** skenario, konfigurasi test
   place, produk/aset yang perlu diverifikasi, dan kriteria lulus/gagal.

**Gate:** tidak ada keputusan P0 yang ambigu dan ada test plan Studio yang
dapat dijalankan oleh developer lain atau pemain penguji.

### P3.1 — Gameplay inti tanpa jalan buntu

- Uji pemain baru dari lobby hingga alat pertama, base pertama, malam pertama,
  kematian/respawn, lalu wipe.
- Perbaiki jalur tier-0, onboarding alur Start baru, placement station, aturan
  disconnect dan base, serta peserta extraction.
- Periksa biaya, hasil recipe, inventory penuh, respawn, dan recovery setelah
  kalah. Tampilkan alasan kegagalan/penolakan dengan bahasa yang jelas.
- Prototipe peti berisi loot acak (Bandage tidak dijamin) dan pedagang keliling
  yang menjual Bandage dengan currency dalam game; pastikan item dapat dipakai
  untuk heal dan tidak ditampilkan sebagai item revive.
- Revive tetap keputusan terpisah dari Bandage. Jika revive masuk scope,
  tentukan state Downed dan jendela revive sebelum body carry dibuat; jangan
  mengubah kematian/respawn yang ada secara diam-diam.
- Sebarkan peti pada lokasi eksplorasi yang masuk akal; server menentukan loot
  dari pool/config, sementara lokasi, isi, dan stok pedagang diumumkan dengan
  cukup jelas agar pemain bisa memilih untuk mencarinya tanpa jaminan loot.
- Jalankan dua sesi berurutan untuk mencari state/Instance yang tertinggal.

#### Deliverables

1. **Core-loop test record** dari pemain tanpa dev grant: lobby, gather, craft,
   base/build, malam, death/respawn, dan wipe.
2. **Keputusan jalur awal dan aturan server** untuk tier-0, Start, station,
   base saat disconnect, dan peserta extraction; sertakan alasan serta skenario
   uji yang membuktikannya.
3. **Playable prototype** peti loot dan pedagang Bandage beserta pool/config,
   aturan server, lokasi awal, dan UX informasinya.
4. **Two-session cleanup report** berisi state, Instance, atau data yang
   tertinggal beserta hasil perbaikannya.

**Gate:** pemain baru dapat menyelesaikan langkah awal tanpa dev grant atau
arahan lisan; tidak ada kehilangan item/data yang tak dijelaskan; aturan Start
server-wide dan countdown dipahami, sementara extraction tetap mengikuti
persetujuan peserta yang diumumkan.

### P3.2 — Fairness multiplayer dan onboarding

- Jalankan sesi 2, 4, lalu kelompok lebih besar; uji solo vs team, pemain baru
  vs berpengalaman, late join, rejoin, disconnect, full loot, base release,
  recruitment, dan kondisi server sepi.
- Tentukan perlindungan pemain baru yang terbatas dan dapat berakhir; hindari
  invulnerability atau perlindungan yang bisa dieksploitasi.
- Buat first-session onboarding singkat dengan kontrol yang tersedia di
  keyboard, touch, dan controller. Sampaikan kapan pemain berada dalam sesi
  berbahaya dan apa arti kehilangan inventory.
- Tambahkan/perjelas alert layar untuk ancaman terhadap base grup:
  **monster menyerang base** saat monster memberi damage pada piece milik base,
  dan **musuh masuk radius base** saat pemain dengan relation `Hostile`
  melintasi claim radius base aktif. Pakai radius yang sudah dipakai
  `BaseService`; jangan membuat radius balance kedua yang berbeda.
- Gunakan event kerusakan struktur yang sudah ada sebagai dasar alert monster,
  tetapi bedakan sebab `Monster` dan `Player` pada data alert; jangan menebak
  penyebab hanya dari attacker/player yang tidak tersedia.
- Validasi kedua kondisi di server. Pemilik dan anggota grup base yang online
  menerima alert; `Self`, `Team`, dan `Alliance` tidak dianggap musuh. Alert
  masuk hanya saat crossing dari luar ke dalam, bukan setiap frame selama
  musuh berada di radius. Cooldown/aggregation untuk kejadian berulang
  ditentukan lewat config. Jangan tampilkan posisi/nama musuh secara persis
  sebelum informasi itu diputuskan sebagai bagian gameplay.
- Jika mekanik revive disetujui, tambahkan **body carry/culik tubuh pemain
  Downed**: pemain Hostile dapat mengangkat atau menyeret tubuh dalam jendela
  revive agar anggota timnya perlu mengejar/menolong lebih dulu. Tim korban
  tetap dapat menyelamatkan tubuh setelah dijatuhkan selama jendela revive
  belum habis; jendela revive tetap berjalan saat tubuh dibawa **[PROPOSED]**.
  Body carry tidak menghapus respawn normal setelah batas waktu dan tidak
  mengubah aturan loot bag.
- Body carry harus server-authoritative: server memeriksa status Downed,
  relasi, jarak, pembawa, lokasi drop, dan durasi. Sambil membawa tubuh,
  pembawa tidak dapat menyerang, membangun, loot, atau memakai objective;
  kecepatan/batas jarak dibatasi dan tubuh tidak boleh dibawa ke safe zone,
  void, atau keluar dari area permainan. Nilai/counterplay masih **[PROPOSED]**.
- Tinjau pacing fase, jumlah resource, waktu sampai craft/claim pertama,
  kematian pertama, serta apakah pemain yang kalah masih punya tujuan.

#### Deliverables

1. **Multiplayer scenario matrix** untuk Solo, 2 pemain, 4 pemain, populasi
   lebih besar, late join, rejoin, disconnect, full loot, base release,
   recruitment, dan server sepi.
2. **Base threat alert matrix** untuk monster merusak struktur, hostile masuk
   radius, pemain Team/Alliance, crossing berulang, beberapa kejadian bersamaan,
   dan grup pemilik yang offline. Catat penerima, alasan alert, cooldown, dan
   hasilnya.
3. **Onboarding flow** satu sesi pertama dengan teks dan tujuan yang diuji
   pemain baru; jelaskan kontrol, risiko PvP, kehilangan inventory, dan
   langkah berikutnya setelah kalah.
4. **Fairness decisions** untuk perlindungan pemain baru, respawn/recovery,
   pacing fase, dan kondisi populasi rendah; catat nilai yang masih
   **[PROPOSED]**.
5. **Playtest findings** berisi titik kebingungan, kasus griefing/dominasi,
   tindakan perbaikan, dan hasil tes ulang.
6. Jika revive disetujui, **Downed/revive/body-carry spec dan playable
   prototype** dengan aturan state, jendela revive, batas carry, pelepasan,
   counterplay, serta hasil tes tim korban menyelamatkan kembali tubuh.

**Gate:** playtester dapat menjelaskan objective dan konsekuensi utama tanpa
bantuan developer; alert base yang dipicu monster atau musuh sampai ke grup
yang benar, tidak muncul untuk Team/Alliance, tidak spam saat target menetap
di radius, dan tidak menampilkan ancaman palsu; tidak ada pola
dominasi/griefing yang membuat sesi tidak dapat dimainkan. Jika body carry
disetujui, ia hanya menunda/mempersulit revive secara terbatas: tidak dapat
mengunci korban tanpa batas, dan tim lawan tetap punya counterplay yang teruji.

### P3.3 — Optimasi mobile, controller, dan UI lintas perangkat

- Audit HUD dan setiap panel yang dipakai dalam core loop pada beberapa rasio
  layar ponsel; uji touch, virtual keyboard, safe area, orientasi yang
  didukung, dan UI saat banyak notifikasi. Target area sentuh minimal 44 px.
- Tambahkan dukungan controller/gamepad untuk seluruh aksi penting: navigasi
  fokus UI, konfirmasi/kembali, combat, movement, inventory, dan objective.
  Jangan menyisakan alur yang hanya dapat diselesaikan dengan keyboard.
- Rapikan pemetaan input agar aksi yang sama tersedia lewat keyboard, touch,
  dan controller tanpa input ganda atau konflik saat UI terbuka.
- Profilkan build pada perangkat mobile kelas rendah/menengah; optimasi
  alokasi UI, update per-frame, jumlah Instance, dan efek visual berdasarkan
  baseline sebelum dan sesudah. Tetapkan target performa dari hasil baseline,
  bukan angka tebakan.
- Pastikan semua aksi dan state penting memiliki feedback UI yang terbaca:
  gather, craft selesai, damage, ancaman malam, placement gagal/berhasil,
  objective dimulai/selesai, hasil kematian, dan dua alert ancaman base
  (monster merusak base serta Hostile masuk radius). Gaya visual final, ikon,
  VFX, dan animasi diproduksi pada P3.8.
- P3.3 mengatur perilaku, ukuran, layout, navigasi, dan input UI. Arah visual,
  komponen UI final, aset seni, serta animasi menjadi deliverable P3.8 agar
  kompatibilitas lintas perangkat tidak tercampur dengan produksi aset.

#### Deliverables

1. **Input mapping** keyboard, touch, dan controller untuk semua aksi penting,
   termasuk aturan prioritas saat UI terbuka.
2. **Device UI audit** per panel dan rasio layar: safe area, ukuran sentuh,
   fokus gamepad, notifikasi, state UI, dan hasil perbaikannya.
3. **Performance baseline/report** pada perangkat uji yang dipilih, target
   yang ditetapkan dari baseline, serta hasil profiling sebelum/sesudah
   optimasi.
4. **Feedback coverage matrix** yang menunjukkan setiap aksi/state penting,
   termasuk kedua alert ancaman base, memiliki feedback yang terbaca pada
   semua kontrol yang didukung.

**Gate:** core loop dapat diselesaikan dengan touch, keyboard, maupun
controller; UI tidak terpotong safe area, fokus gamepad tidak hilang, dan
aksi penting tidak bergantung pada keyboard. Perangkat mobile uji memenuhi
target performa yang ditetapkan dari baseline.

### P3.4 — Retensi, ekonomi, dan trust

- Mulai cohort playtest yang konsisten; catat titik keluar onboarding, waktu ke
  aksi penting, durasi sesi, alasan kalah/keluar, kemenangan, dan kunjungan
  ulang.
- Bandingkan XP/Coins yang diterima dan dibelanjakan, waktu unlock class
  melalui grinding vs Robux, tingkat misi selesai, serta pemakaian/win rate
  tiap class. Tuning melalui config dan satu perubahan terukur per putaran.
- Pastikan shop menampilkan harga/currency/hasil yang jelas, preview tidak
  mengubah karakter asli, dan produk yang belum dikonfigurasi tidak terlihat
  seolah bisa dibeli.
- Perluas analytics hanya untuk pertanyaan yang akan dijawab. Hindari
  mengumpulkan data pribadi yang tidak diperlukan; log server bukan pengganti
  dashboard/cohort analysis.

#### P3-14 — Daily Login Reward

- Saat pemain pertama kali masuk pada suatu hari dan progression berhasil
  dimuat, tampilkan UI Daily Reward otomatis jika hadiah hari itu belum
  diklaim. Batas hari mengikuti 00.00 WIB, sama seperti daily mission dan
  rotasi shop; waktu dihitung server, bukan jam client.
- UI menampilkan hadiah yang tersedia dan tombol Klaim. Membuka atau menutup
  UI tidak membayar hadiah dan tidak menghanguskannya. Jika pemain menutup UI
  tanpa klaim, sediakan tombol untuk membukanya lagi; pada login berikutnya
  hari yang sama UI boleh muncul lagi selama hadiah belum diklaim.
- Klaim divalidasi server dan dibayar melalui `RewardService`; client tidak
  menentukan jumlah atau jenis hadiah. Gunakan ID idempotensi per hari seperti
  `Daily:<dayKey>` agar retry atau klik ganda tidak menggandakan pembayaran.
- Simpan hari klaim terakhir pada `PlayerProgression` dan migrasikan data lama.
  Jangan membuat DataStore baru khusus daily reward. Jika progression tidak
  tersedia, jangan tampilkan klaim yang seolah berhasil dan jangan menyimpan
  status klaim.
- Hadiah dapat berupa Coins/XP atau kosmetik meta-game. Jangan memasukkan item
  langsung ke inventory sesi dari sistem meta-game; inventory sesi tetap
  terpisah dan dihapus pada akhir sesi.
- Jadwal hadiah, nilai reward, sumber reward, apakah ada streak, dan akibat
  melewatkan hari masih **[PROPOSED]**. Tetapkan sebelum balancing; jangan
  mengasumsikan streak yang hilang atau hadiah otomatis tanpa keputusan.

**Status implementasi L13 (belum diuji di Studio; keputusan desain masih
[PROPOSED]):**

- **Track 7 hari.** Klaim berurutan menaikkan Hari 1 sampai Hari 7; klaim
  berikutnya setelah Hari 7 memulai siklus baru di Hari 1. Melewatkan satu
  hari WIB mereset streak ke Hari 1. Tidak ada klaim otomatis dan menutup UI
  tidak menghanguskan hadiah. Item di `DailyRewardConfig.Track` (Gold Pouch,
  Moon Shard, Relic Key, Greater Health Potion, Iron Ore Bundle, Royal
  Banner, Mythic Chest) hanyalah label/tampilan mock; tidak pernah masuk
  inventory sesi. Yang dibayar hanya Coins/XP.
- **Data.** `PlayerProgression.dailyReward = { lastClaimDay, streak,
  lastClaimAt }` di `PlayerProgression_v1` yang sama (schemaVersion tetap 1;
  data lama dimigrasikan ke 0). Tidak ada DataStore baru. Tunable di
  `GameConfig.DailyReward` (Enabled, CycleLength, UtcOffsetHours=7,
  RolloverCheckSeconds, RewardSource="Daily", RewardIdPrefix="Daily:",
  RateLimit, RequestRateLimit, LogSize); sumber `Rewards.Sources.Daily`
  tidak kena soft cap.
- **Server-authoritative.** Batas hari 00.00 WIB dihitung server
  (`DailyRewardMath.DayKey`), client tidak mengirim hari, jumlah, atau jenis
  hadiah. Klaim memakai `RewardService.Grant` dengan id idempoten
  `Daily:<dayKey>`, lalu menyimpan streak di `ProgressionService.Mutate`.
  Klik ganda / retry menjawab `AlreadyClaimed` atau `Duplicate` tanpa bayar
  dua kali; bila penyimpanan streak gagal, klaim berikutnya menyelesaikan
  state lewat `Duplicate` (`SaveFailed` -> `Claimed`, `duplicate=true`).
  Progression belum termuat: payload `available=false`, klaim ditolak
  `Unavailable`, tidak ada pembayaran/penyimpanan. `Enabled=false` menolak
  klaim `Disabled`.
- **Remote.** `RequestDailyReward` / `DailyRewardClaim` (C->S, tanpa
  argumen), `DailyRewardUpdated` (payload state), `DailyRewardResult`
  (jawaban klaim). Pengecekan rollover mengirim payload baru saat hari WIB
  berganti.
- **UI.** Panel bergaya referensi "DAILY REWARDS": panel slate-gelap berbingkai
  emas, 7 kartu hari dengan pil rarity, bar streak, hitungan mundur reset, dan
  tombol emas "KLAIM SEKARANG". Muncul otomatis sekali per hari WIB saat
  hadiah bisa diklaim; tombol "Hadiah" di kanan atas dengan titik emas
  membuka ulang panel. Panel hanya tampilan dan permintaan; klaim selalu
  diputuskan server.
- **Verifikasi.** `lune run tests/daily_reward_math` (118) dan
  `lune run tests/daily_reward_service` (67) lulus; cek migrasi
  `dailyReward` ditambahkan ke `tests/run.luau`; `python3
  scripts/release_check.py` lulus. Belum dijalankan di Studio; daftar uji
  ada di [`L13_STUDIO_TEST.md`](./L13_STUDIO_TEST.md).

#### Deliverables

1. **Retention/cohort report** dengan definisi metrik, cohort, periode, dan
   temuan dari playtest; pisahkan data terukur dari dugaan.
2. **Economy tuning record** untuk perubahan XP/Coins, class grind vs Robux,
   shop disclosure, serta perbandingan hasil sebelum/sesudah.
3. **Daily Login Reward specification and implementation** jika disetujui:
   tabel hadiah/config, UI states, reset WIB, server-side eligibility/claim,
   persistence migration, idempotency, dan test results. Jika streak atau
   hadiah belum diputuskan, deliverable-nya adalah keputusan tertulis—bukan
   asumsi yang dikodekan.
4. **Shop trust checklist** untuk harga, currency, hasil pembelian, receipt,
   preview, produk yang belum siap, dan pemulihan setelah rejoin.

**Gate:** pembelian class/upgrade Robux dan jalur grinding memberi level yang
sama, syarat rank/urutan tidak dapat dilewati, dan receipt konsisten setelah
rejoin; ada baseline ekonomi dan class-impact sebelum event/live-ops
dijadwalkan. Daily reward hanya muncul untuk data yang berhasil dimuat, tidak
membayar lebih dari sekali per hari, dan tetap dapat diklaim setelah UI ditutup.

### P3.5 — Advanced Building System

Advanced building masuk scope Phase 3. M7 saat ini hanya mendukung Foundation,
Wall, Door, dan Roof pada grid XZ satu tingkat; belum ada lantai atas, tangga,
watchtower, atau turret. Karena itu sistem vertikal dan dukungan struktur harus
dibangun sebelum menambahkan banyak jenis piece.

#### Scope implementasi awal

| Fitur | Rancangan Phase 3 | Batas/validasi awal |
|---|---|---|
| Bangunan bertingkat | Tambahkan piece lantai atas dan koordinat layer/elevasi ke grid, sehingga posisi satu tile di lantai berbeda tidak memakai slot yang sama. | Lantai atas harus mendapat dukungan dari struktur di bawah/sisi sesuai aturan support; ada batas jumlah lantai dan tinggi yang configurable; piece tidak boleh melayang atau menembus terrain. |
| Tangga | Piece Stairs menyambungkan dua level yang valid dan dapat dilalui karakter dari kedua arah. | Harus snap ke lantai bawah/atas yang cocok; placement gagal bila tidak ada endpoint atau jalur terhalang; uji collision dan character traversal di Studio. |
| Watchtower | Menara pengintai yang dapat dibangun dari fondasi/platform bertingkat, lantai dan akses tangga. | Menggunakan aturan claim, izin, biaya, HP, batas piece, support, damage, dan demolish yang sama dengan struktur lain. |
| Turret | Piece pertahanan otomatis dengan akuisisi target dan serangan server-authoritative. | Rekomendasi prototipe pertama: target hanya monster hostile saat Raid Active; tidak menembak pemain; memakai ammo yang dibayar dari inventory. Target PvP, jenis ammo, jarak, damage, cooldown, biaya, dan batas jumlah wajib diputuskan setelah uji balance. |
| Piece lanjutan | Window, Fence, Trap, Storage, dan Repair berasal dari daftar GDD v1/M7. | Jangan masukkan semuanya dalam rilis pertama; Storage memerlukan aturan akses/isi/raid, Trap perlu aturan damage dan anti-grief, Repair perlu biaya dan fase yang jelas. Prioritaskan berdasarkan hasil playtest. |

#### Deliverables

1. **Building rules/config spec** untuk grid vertikal, support, collapse,
   batas lantai, biaya, izin, HP, dan interaksi antar-piece.
2. **Playable implementation** untuk lantai bertingkat, tangga, Watchtower,
   dan turret sesuai target/phase/ammo yang sudah diputuskan; UI menunjukkan
   biaya dan alasan placement ditolak.
3. **Server validation and cleanup tests** untuk placement, demolish,
   collapse, izin, simultaneous placement, dan struktur yang dihancurkan.
4. **Studio test/performance report** dari base bertingkat multi-client,
   termasuk traversal, collision, Instance/Heartbeat, dan pengecualian
   gameplay yang belum disetujui.

#### Urutan dan kriteria selesai

1. Rancang key/slot bangunan dengan layer vertikal; jaga kompatibilitas struktur
   M7 yang tersimpan di memori selama sesi.
2. Implementasikan lantai atas, aturan support/collapse, demolish, dan batas
   lantai; uji penempatan bersamaan dan dependensi saat fondasi dihancurkan.
3. Implementasikan tangga dan jalur traversal; uji beberapa avatar serta
   perangkat mobile, bukan hanya build ghost.
4. Buat blueprint Watchtower dari piece yang sudah didukung; jangan membuat
   jalur placement yang melewati validasi normal.
5. Tambahkan turret setelah sistem struktur stabil; semua target, damage,
   ammo, cooldown, dan permission diputuskan server.

**Gate:** pemain dapat membangun dan menaiki sedikitnya dua tingkat; setiap
lantai/tangga mempunyai dukungan yang sah; collapse/demolish tidak meninggalkan
piece atau collision yatim; turret tidak menyerang target yang dilarang dan
tidak menembak tanpa ammo; biaya, izin, HP, dan batas piece konsisten antara UI
dan server. Uji base padat di sesi multi-client dan ukur dampak Instance serta
Heartbeat sebelum menaikkan batas piece.

### P3.6 — Movement: sprint, dash, dan traversal

Movement tambahan harus membuat eksplorasi dan pertarungan lebih aktif tanpa
menghapus risiko survival, membuat senjata jarak dekat/PvP tidak relevan, atau
menjadi keuntungan tak terbatas dari pembelian class. Semua nilai balancing
masuk `GameConfig`; stamina adalah state sesi dan tidak disimpan ke DataStore.

| Mekanik | Rancangan awal **[PROPOSED]** | Batas/validasi |
|---|---|---|
| Sprint/lari cepat | Input tahan atau toggle yang konsisten antar-device; kecepatan meningkat selama stamina tersedia. | Drain dan regenerasi stamina, jeda regenerasi, serta interaksi dengan Hunger/Thirst ditentukan lewat playtest. Tidak boleh memberi kecepatan tanpa batas. |
| Dash/dodge | Burst gerak pendek ke arah yang dipilih pemain, memakai stamina dan cooldown. Tersedia untuk menghindari ancaman atau mengubah posisi saat combat. | Server memvalidasi cooldown, stamina, jarak, dan keadaan karakter. Dash tidak memberi invulnerability, tidak menembus collision/base, dan tidak menghapus penalti gerak flag carrier tanpa aturan eksplisit. |
| Slide/vault | Prototipe traversal situasional—misalnya slide setelah sprint atau vault melewati penghalang rendah—hanya jika sprint/dash sudah stabil. | Bukan syarat rilis awal; uji collision, kamera, animasi, aksesibilitas input, dan exploit sebelum diputuskan masuk scope. |

#### Deliverables

1. **Movement rules/config spec** untuk input, stamina, cooldown, drain/regen,
   dan interaksi dengan Hunger/Thirst, combat, class, serta flag carrier.
   Semua nilai yang belum diuji tetap **[PROPOSED]**.
2. **Playable movement implementation** untuk mekanik yang disetujui,
   terhubung ke kontrol keyboard/touch/controller dan UI stamina.
3. **Server validation and regression tests** untuk speed, cooldown, stamina,
   status karakter, collision, respawn, dan kemampuan client mengirim intent.
4. **Movement playtest report** dengan baseline traversal, feedback pemain,
   counterplay, penggunaan per-device, serta hasil profiling dan tuning.

#### Urutan dan kriteria selesai

1. Uji movement dasar tanpa ability; ukur kecepatan jalan, jarak antar-objective,
   waktu kehabisan stamina, serta perilaku monster dan PvP.
2. Implementasikan sprint dan stamina terlebih dahulu, termasuk UI yang tetap
   ringkas dan kontrol keyboard/touch/controller.
3. Tambahkan dash/dodge setelah drain, cooldown, dan combat interaction diuji;
   gunakan intent client dengan validasi server, bukan posisi/jarak tepercaya
   dari client.
4. Uji interaksi dengan death/respawn, safe zone, serangan, carry flag,
   body carry bila P3-17 disetujui, building, dan class modifiers. Ability
   tidak aktif untuk pemain mati, fled, atau spectator; sprint/dash saat
   membawa tubuh mengikuti aturan carry yang diputuskan.
5. Pertimbangkan slide/vault hanya dari hasil playtest dan setelah lolos
   profil performa mobile/controller.

**Gate:** sprint/dash tidak menghasilkan speed, stamina, cooldown, atau
invulnerability yang dapat dieksploitasi; movement tetap terbaca dan dapat
dikendalikan di semua platform; stamina pulih sesuai aturan; monster, combat,
flag/body-carry penalty, dan objective tetap punya counterplay. Semua angka
masih **[PROPOSED]** sampai diuji.

### P3.7 — Ekspansi terbatas setelah bukti

Baru dipertimbangkan setelah P3.1–P3.6 lulus:

- Storage/repair dan pendalaman raid jika pemain memahami tujuan raid dan
  perlindungan offline sudah benar.
- Satu zona, monster, recipe, atau objective baru jika data menunjukkan
  pengulangan peta/strategi sebagai penyebab pemain berhenti.
- Party/queue improvement jika kesulitan bermain dengan teman atau server
  kosong terbukti menjadi hambatan.
- Bahasa, event, dan kosmetik tambahan berdasarkan kebutuhan pemain aktif.

Pulau banyak, season/battle pass, kendaraan, mode baru, turret PvP, serta
piece lanjutan yang belum diputuskan tidak otomatis masuk rilis Phase 3.
Masing-masing harus punya hipotesis pemain, estimasi pemeliharaan, dan alasan
bisnis yang terukur.

#### Deliverables

1. **Expansion decision brief** untuk setiap kandidat: masalah pemain yang
   ingin diatasi, bukti playtest/analytics, biaya implementasi/pemeliharaan,
   risiko, dan kriteria sukses.
2. **Go/no-go register** yang menyatakan fitur mana yang dipilih, ditunda, atau
   ditolak beserta alasannya.
3. Untuk fitur yang lolos: **satu scope spec dan playable vertical slice**
   dengan test plan; jangan mulai produksi luas sebelum slice lolos gate.
4. Jika tidak ada kandidat yang didukung bukti, deliverable-nya adalah
   keputusan eksplisit untuk tidak memperluas scope dan daftar prioritas
   stabilisasi berikutnya.

**Gate:** setiap kandidat memiliki keputusan go/no-go berbasis bukti. Fitur
yang dipilih lolos uji vertical slice sebelum produksi luas; keputusan untuk
tidak memperluas scope juga memenuhi gate jika tidak ada kandidat yang layak.

### P3.8 — Art Direction, UI Visual, dan Animasi

Milestone ini khusus untuk menyatukan identitas visual Nightfall dan
menghasilkan aset final untuk core loop. P3.3 tetap bertanggung jawab atas
perilaku dan kompatibilitas UI di touch/controller; P3.8 bertanggung jawab
atas gaya visual, aset, dan animasi yang digunakan UI serta gameplay.
Kerjakan satu vertical slice lebih dahulu sebelum memproduksi seluruh aset.

#### Deliverables

1. **Visual direction guide:** disusun di [style bible](./style-bible/README.md)
   dengan palet warna, bentuk/siluet, material, pencahayaan, aturan kontras
   dan keterbacaan, serta contoh penerapan pada lobby, pulau, monster,
   struktur, dan UI. Guide harus membuat faksi/status penting tetap mudah
   dibedakan tanpa mengandalkan warna saja. Gambar acuan disimpan pada
   `docs/style-bible/references/` dan dicatat sumber/hak penggunaannya.
2. **UI visual kit:** token warna dan tipografi, ikon, tombol, panel, tab,
   progress bar, notifikasi, serta state normal/fokus/disabled/loading/error.
   Terapkan pada HUD dan panel core loop, termasuk lobby, inventory, crafting,
   building, objective, combat/death, state Downed/revive bila disetujui,
   Daily Reward, dan alert ancaman base. Layout responsif dan dukungan input
   tetap mengikuti gate P3.3.
3. **Prioritized art asset pack:** daftar aset dengan prioritas dan status;
   model final untuk area yang paling terlihat dalam sesi pertama—lobby,
   karakter/monster utama, resource, loot, station, objective, dan struktur
   dasar. Aset graybox yang belum diganti dicatat sebagai pengecualian, bukan
   dianggap final.
4. **Animation pack:** animasi karakter yang dibutuhkan core loop (idle,
   locomotion, gather, combat, hit/death, carry flag, dan carry/drag tubuh
   Downed bila P3-17 disetujui) serta animasi monster utama (locomotion,
   attack, hit, dan death). Sprint/dash hanya dibuat jika mekaniknya lolos
   P3.6. Daftar akhir mengikuti rig dan aksi yang benar-benar dipakai game.
5. **Asset manifest:** nama aset, lokasi/source, ID Roblox bila dipakai,
   pemilik/hak penggunaan, status verifikasi, dan fallback jika aset gagal
   dimuat. Hapus atau sembunyikan placeholder yang tidak siap untuk rilis.
6. **Studio validation pass:** bukti bahwa UI, model, animasi, dan efek tampil
   benar pada rig serta perangkat yang didukung; tidak menutupi informasi
   gameplay, tidak mengganti keputusan server, dan tidak melampaui target
   performa yang ditetapkan pada P3.3.

#### Urutan dan kriteria selesai

1. Pilih referensi yang relevan di `docs/style-bible/references/`, catat sumber
   dan atribut yang dijadikan acuan, lalu tandai yang disetujui sebagai
   **Approved**. Buat visual direction guide di style bible dan satu vertical
   slice lengkap (satu alur UI, satu area gameplay, satu karakter/monster,
   dan animasi yang terkait).
2. Uji slice dengan pemain yang belum mengenal game; revisi siluet, hierarchy
   UI, kontras, dan keterbacaan feedback sebelum memperluas produksi.
3. Produksi UI kit dan aset sesuai prioritas core loop; cek layout final pada
   touch, keyboard, dan controller bersama P3.3.
4. Integrasikan animasi menggunakan rig yang dipakai game. Animasi hanya
   presentasi: hit, damage, cooldown, dan hasil combat tetap diputuskan server.
5. Audit manifest dan hak penggunaan semua aset; validasi ID dan fallback
   sebelum rilis.

**Gate:** aset dan UI core loop konsisten dengan guide; pemain uji dapat
mengenali aksi, ancaman, objective, dan state UI; animasi dapat dimainkan
tanpa error pada rig target dan tidak memengaruhi otoritas combat; seluruh
placeholder kritis diganti atau memiliki pengecualian tertulis; lisensi serta
performa lulus pemeriksaan Studio.

## 5. Rencana pengukuran

Tidak ada baseline produk yang cukup dalam catatan proyek saat dokumen ini
ditulis. Karena itu nilai target numerik final ditetapkan **setelah**
playtest baseline, bukan direkayasa sebagai fakta.

| Pertanyaan | Ukuran yang dikumpulkan | Cara menggunakan hasil |
|---|---|---|
| Apakah pemain paham apa yang harus dilakukan? | Persentase pemain baru yang mencapai gather pertama, craft pertama, claim/build pertama, dan malam pertama; waktu sampai tiap langkah; permintaan bantuan. | Perbaiki onboarding dan titik kebingungan sebelum menambah tutorial/panel. |
| Apakah sesi terasa adil dan membuat ingin lanjut? | Penyebab kematian, kehilangan inventory, respawn, pemain yang keluar setelah kalah, rejoin, base raid, Join/Reject, extraction opt-in. | Tuning full loot, perlindungan, recovery, dan consent. |
| Apakah revive/body carry adil? | Frekuensi Downed, waktu rescue, revive sukses/gagal, tubuh dibawa/dijatuhkan, respons tim, respawn setelah batas waktu, dan keluhan pemain. | Pastikan body carry menciptakan rescue gameplay tanpa mengunci pemain, memberi griefing tanpa counterplay, atau membuat revive mustahil. |
| Apakah pemain kembali? | Retensi D1/D7 per cohort, sesi per pemain, durasi, pemain kembali setelah wipe, dan alasan berhenti dari survei singkat. | Identifikasi satu friksi terbesar; jangan menambah reward sebagai solusi otomatis. |
| Apakah permainan cukup ramai? | Jumlah pemain saat mulai, waktu menunggu, jumlah interaksi PvP/objective, proporsi sesi tanpa kontestasi. | Tuning aturan start, distribusi server, atau desain tujuan untuk server kecil. |
| Apakah ekonomi sehat? | Coins/XP per source, cap yang terkena, reward yang diklaim (termasuk Daily Login), spend per kategori, waktu unlock class via grind vs Robux, class dipakai vs dimiliki. | Pastikan grinding tetap masuk akal dan ukur dampak modifier class berbayar pada hasil permainan. |
| Apakah Daily Login membantu pemain kembali? | UI ditampilkan, klaim berhasil, reward per source, pemain kembali pada hari berikutnya, dan pemain yang menutup UI tanpa klaim. | Evaluasi apakah reward meningkatkan kunjungan tanpa membuat ekonomi terlalu inflatif atau menghukum pemain yang melewatkan hari. |
| Apakah advanced building berfungsi sebagai strategi? | Jumlah base bertingkat, penggunaan tangga/watchtower/turret, struktur yang runtuh, ammo terpakai, kemenangan/defense dengan turret. | Tuning batas lantai, biaya, dukungan, target turret, dan apakah pertahanan otomatis mengurangi interaksi pemain. |
| Apakah movement menambah keseruan tanpa merusak fairness? | Pemakaian sprint/dash, stamina kosong, penggunaan per-device, kematian setelah dash, hit rate, waktu traversal, laporan input gagal. | Tuning biaya/cooldown dan counterplay; buang ability yang menghapus risiko atau tidak berguna di mobile/controller. |
| Apakah alert base berguna dan akurat? | Waktu dari monster damage/hostile crossing ke alert, grup penerima, alert palsu/terlewat, respons pemain, dan jumlah alert per periode. | Tuning cooldown/aggregation dan keterbacaan; jangan memberi pelacakan musuh persis tanpa keputusan gameplay. |
| Apakah art, UI, dan animasi terbaca? | Pemain uji mengenali ancaman/objective/state UI, feedback yang salah dipahami, animasi/aset gagal dimuat, serta performa pada perangkat target. | Perbaiki siluet, hierarchy UI, kontras, atau aset yang menyebabkan salah tafsir; jangan menambah detail visual yang menurunkan keterbacaan/performa. |
| Apakah perangkat dan server stabil? | Heartbeat, ping, memori, Instance, errors/warnings, UI input failures, hasil emulator ponsel dan gamepad, beban saat base bertingkat/turret aktif. | Optimasi berdasarkan profil; blokir rilis jika ada crash, duplikasi, atau UI/core gameplay yang tidak dapat dipakai. |

**Metode:** mulai dari 4–8 playtester yang belum menghafal sistem; lanjutkan
ke private beta lebih besar hanya setelah blocker P0 hilang. Catat build/version,
jumlah pemain, platform, durasi, kejadian utama, dan hasil. Untuk metrik
retensi, bandingkan cohort dengan definisi yang sama; jangan menyimpulkan dari
satu sesi atau satu pemain.

## 6. Kriteria rilis Phase 3

Phase 3 siap menuju public alpha hanya jika seluruh syarat berikut terpenuhi:

- [ ] `release_check.py`, semua test yang dijadikan gate, formatter, linter,
  dan type-check yang tersedia lulus atau memiliki pengecualian tertulis.
- [ ] Deliverable dan bukti gate untuk setiap milestone yang masuk rilis
  tercatat dengan build/version yang diuji; pengecualian dan risiko terbuka
  didokumentasikan.
- [ ] Checklist Studio core loop lulus di server-client multi-pemain; dua sesi
  berturut-turut bersih; rejoin, disconnect, wipe, dan DataStore sudah diuji.
- [ ] Alert ancaman base lulus gate P3.2: damage monster dan hostile crossing
  memberi alert pada grup yang tepat tanpa false positive atau spam.
- [ ] Jika revive/body carry masuk rilis, state Downed, rescue, carry/drop,
  batas waktu, counterplay, dan respawn lulus gate P3.2 tanpa softlock atau
  griefing yang tidak dapat dilawan.
- [ ] Semua isu P0 di Bab 2 ditutup atau punya keputusan yang diterapkan dan
  diuji; tidak ada fitur yang diklaim selesai hanya berdasarkan Lune.
- [ ] Tidak ada error server yang belum dipahami, duplikasi item/reward/receipt,
  atau kehilangan data yang tidak tertangani.
- [ ] Inventory, crafting, building, combat, objective, dan lobby dapat
  digunakan dengan touch maupun controller; tidak ada aksi penting yang
  hanya tersedia lewat keyboard.
- [ ] Sprint/dash lulus gate P3.6 dan tidak melewati batas movement,
  stamina, flag carrier, atau combat.
- [ ] Art Direction, UI visual, animasi, dan asset manifest lulus gate P3.8;
  placeholder kritis sudah diganti atau dicatat sebagai pengecualian.
- [ ] Building bertingkat, tangga, Watchtower, dan turret lulus gate P3.5;
  turret mematuhi target, ammo, fase, permission, dan batas performa yang
  diputuskan.
- [ ] Produk class Robux yang dirilis sudah disiapkan dan diverifikasi; shop
  menjelaskan bahwa class memberi modifier gameplay dan menyediakan jalur
  grinding untuk class/level yang sama.
- [ ] Nama/deskripsi, ikon, thumbnail, rating konten, pengaturan privasi,
  lisensi aset, laporan/moderasi, dan prosedur rollback sudah disiapkan.
- [ ] Playtest mencatat baseline pengalaman pemain dan satu daftar prioritas
  perbaikan pascarilis. Tidak perlu menunggu angka retensi “sempurna” untuk
  private beta, tetapi jangan menyebut alpha sebagai produk tervalidasi tanpa
  data.

## 7. Register keputusan Phase 3

Baris berstatus **[PROPOSED]** masih menunggu persetujuan; keputusan yang sudah disetujui ditandai **[DECIDED]**.

| ID | Keputusan yang perlu dibuat | Rekomendasi awal | Bukti yang dibutuhkan |
|---|---|---|---|
| P3-01 | Cara pemain baru memperoleh alat pertama | Satu jalur tier-0 yang menjamin akses ke bahan Stone Axe tanpa dev grant. | Tes pemain baru tanpa item/admin grant. |
| P3-02 | Konsep lobby dan Start | **Diputuskan:** pre-game berpindah dari Gathering Point di pulau ke platform lobby terpisah; kotak Gathering Point di platform menjadi tempat formasi dan memilih Start. Opsi Start: langsung dengan countdown 10 detik (minimum 1), atau tunggu 4 pemain di kotak lalu countdown 30 detik. Pemain lain mendapat notifikasi; keputusan Start berlaku untuk seluruh server. | Uji flow masuk/formasi, Solo, dua opsi, hitungan server-side, notifikasi, pemain keluar sebelum ambang, dan countdown multi-client. |
| P3-03 | Keikutsertaan extraction | Pemain opt-in; daftar peserta terlihat sebelum aktivasi dan hasil. | Solo/team/alliance, disconnect, keluar zona, perubahan aliansi. |
| P3-04 | Base saat grup offline | Grace, damage, flag, storage, ownership, reconnect, dan release harus membentuk satu aturan. | Uji disconnect/rejoin dan skenario raid di server terpublikasi yang aman. |
| P3-05 | Class dan Robux | **Diputuskan:** unlock/upgrade class boleh dibeli dengan Robux atau lewat grinding; tidak ada konten class eksklusif Robux. | Uji purchase/rejoin, rank gate, waktu grinding, transparansi shop, dan win rate/pemakaian class. |
| P3-06 | Format tutorial | Checklist sesi nyata atau latihan aman; jangan memberi kesan aman pada sesi PvP. | Observasi pemain baru, termasuk pemain ponsel. |
| P3-07 | Minimum pemain untuk mulai | **Diputuskan:** minimum 1 pemain; Solo dapat memulai sesi melalui opsi mulai langsung. Opsi menunggu memakai ambang 4 pemain di kotak. | Uji sesi Solo dan populasi rendah; pantau apakah objective PvP tetap bisa dipahami/diikuti. |
| P3-08 | Pacing dan durasi | Uji durasi/fase pendek dan penuh sebelum mengubah nilai desain. | Drop-off, waktu ke milestone, pengalaman pemain dengan sesi pendek/panjang. |
| P3-09 | Monetisasi publik | Hanya produk yang berfungsi penuh, transparan, dan sesuai kebijakan Roblox. | Produk Creator Hub, receipt/rejoin, disclosure harga dan kebijakan terbaru. |
| P3-10 | Loot dan Bandage | **Diputuskan:** peti tersebar di map dan berisi loot acak (Bandage tidak dijamin); pedagang keliling menjual Bandage untuk currency dalam game; Bandage hanya heal. Revive terpisah dan belum diputuskan. | Uji sebaran loot, ketersediaan pedagang, biaya, healing, dan kejelasan deskripsi; putuskan revive sebelum membuat sistemnya. |
| P3-11 | Advanced Building | **Masuk scope Phase 3:** bangunan bertingkat, lantai atas, tangga, Watchtower, dan turret. Rekomendasi awal turret hanya melawan monster hostile saat Raid Active, memakai ammo, dan tidak menembak pemain. | Uji dukungan/collapse, traversal, placement, permission, konsumsi ammo, target turret, performa, dan batas ketinggian. Aturan turret selain batas awal masih **[PROPOSED]**. |
| P3-12 | Movement dan stamina | **[PROPOSED]:** sprint, dash/dodge berbiaya stamina; slide/vault opsional setelah playtest. Bukan sistem pay-to-win atau invulnerability. | Uji input keyboard/touch/controller, stamina, cooldown, counterplay, flag carrier, combat, dan performa. |
| P3-13 | Mobile dan controller | **Masuk scope Phase 3:** audit dan optimasi semua panel/aksi core loop untuk touch dan gamepad, termasuk navigasi fokus serta performa perangkat mobile. | Uji lintas-device dari lobby sampai wipe; catat baseline dan target performa, safe area, ukuran touch, input/fokus, dan kegagalan kontrol. |
| P3-14 | Daily Login Reward | **[PROPOSED]:** UI tampil otomatis saat login pertama pada hari WIB jika reward belum diklaim; klaim eksplisit, hadiah tidak hangus saat UI ditutup, klaim diproses server dan idempotent. Jadwal/streak/nilai reward belum diputuskan. Implementasi awal L13 tersedia (track 7 hari, state di `PlayerProgression.dailyReward`, lihat status di atas); belum diuji di Studio. | Uji reset 00.00 WIB, login ulang, tutup UI tanpa klaim, klik ganda/retry, data progression unavailable, dan dampak reward pada ekonomi/retensi. |
| P3-15 | Art Direction, UI visual, dan animasi | **Masuk scope Phase 3:** visual direction guide, UI visual kit, prioritized art asset pack, animation pack, asset manifest, dan validasi Studio. P3.3 menangani layout/input lintas perangkat; P3.8 menangani visual final dan aset. | Uji keterbacaan dengan pemain baru, konsistensi visual, pemuatan aset/animasi pada rig target, hak penggunaan aset, serta performa lintas perangkat. |
| P3-16 | Alert ancaman base | **Masuk scope Phase 3:** alert layar kepada grup pemilik saat monster merusak piece base dan saat Hostile melintasi claim radius base aktif. Pakai pemeriksaan server dan radius BaseService; Team/Alliance tidak memicu alarm. Cooldown/aggregation serta apakah alert menampilkan arah/nama musuh masih **[PROPOSED]**. | Uji sumber monster, crossing masuk/keluar radius, Team/Alliance, grup offline, spam, ketepatan penerima, dan keterbacaan di touch/controller. |
| P3-17 | Culik/angkat tubuh musuh | **Masuk scope Phase 3; bergantung pada keputusan sistem Downed/revive:** pemain Hostile dapat membawa tubuh target dalam state Downed untuk mempersulit revive tim korban. Downed/revive adalah prasyarat terpisah; Bandage tetap hanya untuk heal. Batas carry, cara counter, dan waktu masih **[PROPOSED]**. | Uji carry/drop/recovery, batas lokasi dan durasi, kondisi pembawa/korban, counterplay tim, respawn normal, serta anti-grief dan softlock di Studio. |

## 8. Hal yang sengaja tidak dikerjakan dulu

- Tidak menambah class/level eksklusif Robux; jalur grinding harus tetap ada.
  Keputusan membolehkan Robux untuk progression class tidak otomatis berarti
  resource, senjata, revive, atau keuntungan gameplay lain boleh dijual.
- Tidak menggunakan loot box berbayar. Peti di peta adalah loot gameplay acak;
  Bandage bukan drop terjamin.
- Tidak menambah pulau besar, kendaraan, battle pass, atau sistem guild sebelum
  peta dan sesi saat ini terbukti dimainkan berulang.
- Tidak mengoptimasi berdasarkan dugaan saja; lakukan profiling pada kondisi
  representatif lebih dahulu.
- Tidak menganggap jumlah milestone selesai, unit test lulus, atau fitur
  tercantum di UI sebagai bukti kualitas pengalaman pemain.

## 9. Dokumen rujukan

- [GDD Phase 1](./NIGHTFALL_GDD_v1.md): core loop, aturan PvP/survival,
  monetisasi, pengujian, risiko, dan keputusan awal.
- [GDD Phase 2](./NIGHTFALL_GDD_Phase2.md): meta-game, class, shop, tutorial,
  analytics, dan Q-14.
- [Release checklist](./RELEASE_CHECKLIST.md): gerbang publish dan open item
  Start, station placement, serta extraction.
- [L9 Studio test](./L9_STUDIO_TEST.md): perbedaan desain tutorial dan alur
  verifikasi.
- [L12 Studio test](./L12_STUDIO_TEST.md) dan
  [panduan langkah L12](./L12_STUDIO_STEP_BY_STEP.md): pengujian class dan
  pembelian.
- [L13 Studio test](./L13_STUDIO_TEST.md): pengujian Daily Login Reward dan
  pemeriksaan restyle UI.
- [README](../README.md): cara menjalankan proyek dan checklist Studio yang
  sudah tersedia.
