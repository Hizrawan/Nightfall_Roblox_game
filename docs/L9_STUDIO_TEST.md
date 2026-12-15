# L9 Onboarding dan Tutorial: Studio test list

Belum dijalankan di Studio. Logika sudah dites di Lune (`lune run tests/tutorial_math`, `lune run tests/tutorial_service`).
Perlu: Game Settings > Security > "Enable Studio Access to API Services" (tanpa itu data progresi tidak tersedia, panduan tidak muncul).

## Design note (beda dari GDD Bab 10, mohon dikonfirmasi)
GDD menulis "sesi latihan 5-7 menit tanpa PvP dengan satu monster". `SessionService` hanya punya SATU sesi per server, jadi sesi latihan
privat per pemain tidak bisa hidup di server yang sama. L9 dibuat sebagai **panduan (checklist) di sesi nyata pertama**: kumpulkan 5 bahan,
buat satu benda, klaim base, pasang satu bagian bangunan, lalu bertahan satu malam ATAU kalahkan satu monster malam. Selesai = Coins +
starter kit (nametag "Pemula", skin "Pramuka Pulau"). Dilewati = tidak ada hadiah. Tutorial bisa dilewati, flag `tutorialDone` tersimpan di progresi.
Kalau ingin sesi latihan sungguhan: perlu `TeleportService:ReserveServer` + mode tutorial di server itu, dan serah-terima session lock
`PlayerProgression_v1` (lock server asal harus dilepas sebelum server latihan memuat). Itu pekerjaan terpisah (usul: L9b).

## Muncul dan hilang
- [ ] Pemain baru: tombol "Panduan" (kanan Shop) dan label di kanan atas "Panduan 0/5: Kumpulkan bahan".
- [ ] Buka panel: 5 langkah, `[ ]`, progres `0/5`; langkah aktif teksnya terang, sisanya redup.
- [ ] Pemain lama (tutorialDone = true): tidak ada tombol maupun label. Stasiun lobby "Tutorial" tetap membuka panel dengan pesan penutup.
- [ ] `GameConfig.Tutorial.Enabled = false`: pemain baru tidak mendapat panduan; stasiun menampilkan "Panduan sedang tidak tersedia".

## Langkah
- [ ] Lobby (di luar sesi): gather/craft tidak menambah progres. Di dalam sesi: Gather 5 bahan menandai `[x]`, label pindah ke langkah berikutnya.
- [ ] Urutan bebas: bangun sebelum craft tetap dihitung.
- [ ] Craft apa saja (kapak batu, api unggun) menyelesaikan langkah Craft.
- [ ] Klaim base: hanya pemain yang mengklaim (Owner) mendapat centang, rekan setim tidak.
- [ ] Pasang satu bagian bangunan (Foundation) menyelesaikan langkah Build.
- [ ] Malam: bertahan sampai fajar ATAU bunuh NightStalker. Membunuh WildBoar (siang) TIDAK dihitung.
- [ ] Keluar lalu masuk lagi di tengah panduan: progres mulai dari nol (progres hanya di memori server, hanya `tutorialDone` yang disimpan).

## Hadiah
- [ ] Langkah terakhir selesai: panel berubah "Panduan selesai", Coins +100 (RankHUD / Shop), Locker berisi "Pemula" dan "Pramuka Pulau".
- [ ] Keluar-masuk server: Coins tidak bertambah lagi, panduan tidak muncul, kit tetap ada.
- [ ] Lewati: tap pertama "Yakin? Tidak ada hadiah", tap kedua melewati. Tidak ada Coins/kit. Menyelesaikan langkah sesudahnya tidak membayar.
- [ ] Log Output: `[Telemetry]` baris `tutorial_step` (5x), `tutorial_done` atau `tutorial_skip`.

## Hint pertama kali (hanya saat panduan aktif, sekali per kunjungan)
- [ ] Tekan B: hint Tas. C: hint Craft. V: hint Build. N: hint Base. Tombol kedua kali tidak memunculkan hint lagi.
- [ ] Mengetik di chat (tombol huruf) tidak memunculkan hint.
- [ ] Setelah selesai / dilewati: tidak ada hint.
- [ ] Layar HP (device emulator): tombol dan tombol Lewati >= 44 px, panel tidak keluar layar. Hint berbasis tombol keyboard tidak muncul di HP; panel Panduan tetap ada (hint sentuh = pekerjaan lanjutan).

## Yang perlu diverifikasi
- Posisi tombol "Panduan" (652,100) dan label (kanan atas, y=64) tidak menimpa HUD lain di resolusi kecil.
- `ProximityPrompt` stasiun "Tutorial" membuka panel (butuh lobby dibangun ulang bila place file lama: hapus Workspace/World/Lobby/Stations/TutorialPortal supaya prompt dibuat).
