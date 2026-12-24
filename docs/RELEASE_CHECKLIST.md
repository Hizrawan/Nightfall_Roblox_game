# RAX: checklist rilis (M19)

Status: draf pertama, belum dijalankan. Ikuti urutan ini setiap kali publish. Centang di salinan lokal.

## A. Sebelum publish (di komputer)
- [ ] `python3 scripts/release_check.py` -> 0 error (strict, SERVICE_ORDER, remote, Dev flag, debug).
- [ ] `stylua --check src`, `selene src`, luau-lsp analyze bersih (lihat CLAUDE.md, belum pernah dijalankan).
- [ ] `lune run tests/run` -> semua lulus.
- [ ] Naikkan `GameConfig.Release.Version` dan atur `Channel` (private-beta / public-alpha / live).
- [ ] `rojo build -o build.rbxl` dari `main`, buka di Studio, jalankan graybox builder bila peta belum tersimpan.

## B. Uji di Studio (Definition of Done MVP, GDD 23.4)
- [ ] Test > Clients and Servers, 2-4 client: 12 langkah core loop selesai tanpa error di Output.
- [ ] Uji Start lobby: immediate solo 10 detik; wait-mode mulai countdown setelah 4 pemain di kotak; notifikasi terlihat di client lain; countdown wait batal jika hitungan turun.
- [ ] Dua sesi berturut-turut: sesi kedua bersih (tidak ada Instance sisa di `Workspace/Runtime`, cahaya, monster, bendera).
- [ ] Rejoin pemain dalam tim di tengah sesi: hanya dia yang dipindah, tim tidak ikut.
- [ ] Putuskan koneksi lalu masuk lagi saat malam: statistik tetap tersimpan.
- [ ] Uji perangkat: Test > Device (ponsel) untuk panel M14-M17; panel lama belum disesuaikan.
- [ ] Baca log `[Telemetry]`: Heartbeat rata-rata stabil, Instance tidak naik terus antar sesi.

## C. Pengaturan Creator Hub / Game Settings
- [ ] Max Players per server: 24 or more (lobby size; a match never gets more than 24), Min untuk start 1 (`GameConfig.Lobby.MinPlayers`).
- [ ] Security > "Enable Studio Access to API Services" hanya untuk uji Studio; di live DataStore otomatis aktif.
- [ ] StreamingEnabled aktif (GDD Bab 22).
- [ ] Privasi/akses: awal **Private** atau hanya teman/grup; buka bertahap.
- [ ] Kuesioner usia (maturity) diisi jujur: ada PvP, kekerasan fantasi, chat.
- [ ] Nama, deskripsi, ikon, thumbnail: boleh dummy untuk private beta (GDD Bab 18), final sebelum public alpha.
- [ ] Badge awal (mis. selamat dari Night 1, Flee, CTF) lewat Creator Hub, belum wajib.
- [ ] Monetisasi **ditunda** (GDD Bab 17, P-19); jangan aktifkan Game Pass sebelum core loop stabil.

## D. Tahap rilis (GDD 24.2)
1. Playtest teman 4-8 orang: keterbacaan dan titik frustrasi.
2. Private beta 10-24 orang: keseimbangan, performa, exploit.
3. Public alpha terbatas: retensi, durasi sesi, kemenangan per jenis.
Data yang dilihat per tahap: baris `[Telemetry]` (perf, phase, death), Night Report, waktu ke craft/klaim pertama.

## E. Setelah publish
- [ ] Pantau Output server (Creator Hub > Analytics/Output) untuk `tick error`, `step failed`, `BOOT INCOMPLETE`.
- [ ] Siapkan rollback: simpan `.rbxl` versi sebelumnya; DataStore bersifat aditif (aman dari rollback satu versi).
- [ ] Catat keputusan yang berubah di GDD Bab 25.2 (register PROPOSED).

## Belum dibereskan (keputusan Anda)
- Stasiun (Campfire/Workbench) bisa ditaruh di dalam base musuh dan menghalangi fondasi (StationService tidak cek BaseService).
- Satu pemain bisa menekan Start untuk semua (SessionService.RequestStart).
- Extraction mengumpulkan bahan dan mengevakuasi sekutu sementara tanpa persetujuan mereka.

## Moderation (L10)
- [ ] `src/server/Systems/AdminList.luau` has the UserIds of everybody who may kick / ban / grant (release_check warns while empty).
- [ ] Ran `docs/L10_STUDIO_TEST.md`, including a real ban and unban in a published place.
- [ ] Reviewed Roblox Community Standards and the monetization policies before public release (GDD Phase 2 Bab 12).
- [ ] Decided who watches the reports (Admin panel > Lihat: Reports) and how often.
