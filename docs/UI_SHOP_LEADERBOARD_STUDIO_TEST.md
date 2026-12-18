# UI Shop + Leaderboard — Studio test list

Shop panel kanan bergaya mock referensi (slide/fade dari tepi kanan, kartu stagger,
pratinjau karakter di kiri) dan leaderboard sebagai relik batu "Papan Legenda" di
pocket timur-laut bekas stall leaderboard lama (bukan lagi di lawn barat), dengan
jalan setapak radial dari market disc. Belum semua item di bawah dicentang — sisa
yang belum terverifikasi dicatat di bagian Status.

## Penempatan akhir

- `WorldConfig.Lobby.LeaderboardMonument`: `Offset = Vector3.new(31, 0, -12)`,
  `LookAt = Vector3.new(0, 0, 20)` (menghadap fountain/market), `Scale = 0.68`,
  `BoardWidth 11`, `BoardHeight 13.5`, `BoardGap 1.6`. Pusat dinding di local (31, -12),
  papan di world/local sekitar x 21.6..40, z -20.7..-2.8.
- `LobbyBuilder.ensureLeaderboardMonument` memutar + men-scale seluruh build terhadap
  anchor, men-scale `PixelsPerStud` papan dan signboard, serta `hideClashingProps`
  menyembunyikan prop kecil `Map_guild-plaza` di footprint relik (runtime saja).
- Map `guild-plaza` (skill make-map, `build.luau`): stall "Hall of Champions" dan
  station `LeaderboardWall` sudah dihapus (5 station tersisa), diganti `PathLeaderboard`
  dari tepi market disc sepanjang sumbu bekas stall; 3 pohon NE ((31,-19), (17,-22),
  (31,0)) dan lampu NE (17,3) yang menutupi sightline dihapus (11 lampu). Map sudah
  di-rebuild dan disimpan ke place (place version 186).
- Signboard `PAPAN LEGENDA` di `TitleSign`, local y 16.75 di atas balok/pilaster caps,
  SurfaceGui Face Right = local +X menghadap fountain.

## Keputusan papan (bisa diubah 1 baris)

`GameConfig.Leaderboard.MonumentBoards = { "RankXp", "NightsSurvived", "WeeklyXp", "FastestGroupFlee" }`
→ 4 papan, urutan utara→selatan:

1. **Total XP** (`RankXp`) — peringkat jangka panjang, paling dikenal pemain.
2. **Malam Bertahan** (`NightsSurvived`) — identitas survival game.
3. **XP Mingguan** (`WeeklyXp`) — reset tiap Senin, semua orang masih bisa mengejar.
4. **Kabur Tercepat (Tim)** (`FastestGroupFlee`) — objektif khas Flee Victory, papan sesi + nama tim.

Kategori lain (`SuccessfulEscapes`, `CtfVictories`, `LongestSurvival`, `FastestSoloFlee`)
tetap dicatat server; menampilkannya cukup menambah id-nya ke `MonumentBoards` (3–5 papan).

## Yang harus dicek saat Play (2–4 pemain)

### Leaderboard relic

- [ ] Tidak ada stall/gedung "LEADERBOARD" lama di sisi timur-laut plaza dan tidak ada
      prompt "Kunjungi papan legenda" di mana pun; station lain (Mission Board, Locker,
      Shop, Tutorial, Class) tetap utuh beserta prompt-nya.
- [ ] Relik batu terlihat jelas di pocket timur-laut, menghadap fountain; 4 papan
      berurutan utara→selatan: Total XP, Malam Bertahan, XP Mingguan, Kabur Tercepat
      (Tim) (dari sudut pandang pemain di depan relik, kiri→kanan).
- [ ] Jalan setapak (`PathLeaderboard`) menyambung dari tepi market disc ke depan relik,
      tidak tertutup bangunan/prop.
- [ ] Signboard "PAPAN LEGENDA" terbaca (SurfaceGui Face Right = menghadap fountain/plaza).
- [ ] Teks tiap papan terbaca dari forecourt (±15–20 stud di depan papan); baris kosong
      menampilkan "Belum ada data" / footer "Diperbarui … menit lalu" (butuh Enable
      Studio Access to API Services agar DataStore terisi; tanpa itu semua papan
      menampilkan "Papan belum tersedia" — perilaku yang benar).
- [ ] Urutan peringkat benar (tercepat = waktu terkecil di papan Asc), warna rank
      1 emas / 2 perak / 3 perunggu, nama tim + anggota di papan FastestGroupFlee.
- [ ] Tidak ada pohon/lampu/cart yang menutupi papan atau area berdiri di forecourt;
      prop kecil yang berada di footprint relik tersembunyi (`hideClashingProps`).
- [ ] Tidak ada sisa panel UI "Papan" (tombol Papan di menu kiri sudah hilang).

### Shop

- [ ] Tombol Shop / prompt ShopKiosk: panel slide masuk dari kanan (0,4 dtk) dengan
      fade, stage pratinjau (clone karakter berputar) slide masuk di kiri di atas
      lobby yang sedikit redup; latar dunia tetap terlihat. Panel berada di atas
      banner/menu lobby (DisplayOrder 12).
- [ ] Tab Pilihan: kartu pertama melebar 2 kolom dengan ribbon FEATURED emas; di layar
      lebar kartu selebihnya grid 3 kolom; tab Skin/Gelar/Efek/Emote grid seragam.
      Di layar sempit (lebar logis < 460) grid turun ke 2 kolom dan hero selebar penuh.
      Animasi stagger tidak patah saat ganti tab / setelah pembelian.
- [ ] Semua kartu terlihat (latar, judul, label rarity, harga) — `ZIndexBehavior.Sibling`
      sudah dipasang; tidak ada kartu yang hilang di belakang panel.
- [ ] Art kartu: skin = blok warna badan, gelar = teks judul berwarna, efek = jejak
      komet berwarna, emote = tulisan EMOTE. Warna kartu mengikuti rarity.
- [ ] COBA dan klik area gambar: pratinjau berubah di stage kiri (skin berubah warna,
      emote dimainkan pada clone, gelar sebagai caption). Nama + info di bawah stage
      ikut berubah.
- [ ] Pill harga: Coins emas (dua tap "YAKIN?"), diskon Featured menampilkan
      "dari {basePrice} Coins", Robux merah membuka prompt pembelian Roblox,
      DIMILIKI/SEGERA HADIR non-aktif. Saldo Coins di pill kanan atas berubah setelah
      membeli; item yang dibeli langsung berstatus DIMILIKI.
- [ ] Tombol ✕ / tombol Shop / membuka panel lain: panel slide keluar ke kanan lalu
      hilang; tidak ada panel yang tertinggal di tepi kanan.
- [ ] Layar ponsel portrait: panel melebar 94% × 92% (stage pratinjau disembunyikan),
      grid 2 kolom, bisa di-scroll, tombol COBA/pill cukup besar untuk disentuh;
      resize jendela saat shop terbuka me-layout ulang kartu tanpa error.

## Status verifikasi (18 Des 2026)

- Map `guild-plaza` di-rebuild di Studio Edit dan disimpan (place version 186):
  QA PASS — 2935 parts, 34 lights, 5 SurfaceGui, 12 rute jalan OK termasuk
  "leaderboard relic forecourt"; 4 board `LeaderboardBoard` ada di posisi baru;
  `PathLeaderboard` ada; lampu (17,3) sudah tidak ada (11 lampu); `Maptemp` sudah dihapus.
- Relik terlihat dari screenshot Studio (4 papan, trim emas, glow amber, signboard
  di atas beam, footpath di depan).
- Shop UI dicek di Studio Play pada viewport sempit 572×504: panel, judul SHOP, tabs,
  hero card FEATURED + kartu kedua, pill harga, tombol COBA/close, dan karakter
  pratinjau tampil; tidak ada error di console. Belum dicentang: interaksi klik
  COBA/pembelian dua tap, ganti tab, Robux prompt, resize saat terbuka, dan emulator
  ponsel portrait.

## Catatan / perbaikan

- Ditemukan saat Play: `ShopUI` belum memasang `ZIndexBehavior` (default Global);
  panel CanvasGroup ZIndex 2 membuat anak-anak ZIndex 1 (judul, tabs, kartu) tidak
  terlihat. Diperbaiki: `ZIndexBehavior = Sibling`, `DisplayOrder = 12`, plus layout
  kartu memakai lebar logis (dibagi `UIScale.Scale`) dan mode 2 kolom/portrait.
- Relik lama di lawn barat sudah tidak dibangun lagi; `CLAUDE.md`, `style.md`, dan
  `map.json` sudah diperbarui ke pocket timur-laut (11 lampu, 5 station, PathLeaderboard).
