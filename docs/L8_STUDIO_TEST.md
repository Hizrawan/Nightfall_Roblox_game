# L8 Lobby Shop dan Monetisasi: Studio test list

Belum dijalankan di Studio. Logika sudah dites di Lune (`lune run tests/shop_math`, `lune run tests/shop_service`).
Perlu: Game Settings > Security > "Enable Studio Access to API Services".

## Persiapan Robux (sekali)
1. Creator Hub > Monetization > Developer Products: buat satu produk per offer Robux di `ShopConfig` (TrailMoon 99 R$, SkinNightwalker 149 R$).
2. Tempel Product Id ke `ProductId` di `src/shared/ShopConfig.luau`. Harga R$ di config hanya tampilan; harga asli = harga produk.
3. `python3 scripts/release_check.py` tidak lagi memberi WARN ProductId 0.

## Coins
- [ ] Lobby: stasiun "Shop" punya prompt "Buka shop"; tombol "Shop" (kanan Locker) membuka panel.
- [ ] Panel menampilkan Coins, hitung mundur, tab Pilihan/Skin/Gelar/Efek/Emote; 2 item Pilihan bertanda `*` dan lebih murah 20%.
- [ ] Beli item Coins: tap pertama "Yakin?", tap kedua membeli; Coins berkurang; item muncul di Locker.
- [ ] Coins kurang: pesan "Coins kamu belum cukup", saldo tetap.
- [ ] Beli item yang sudah dimiliki: tidak bisa. Keluar-masuk server: item tetap ada, Coins tidak berkurang dua kali.
- [ ] Saat sesi berjalan: pembelian ditolak ("hanya bisa di lobby"); spectator di lobby boleh.
## Preview
- [ ] Coba Skin: model berputar dengan warna baru; Gelar: teks; Efek: batang warna; Emote: animasi jalan (AnimationId placeholder, verifikasi).
- [ ] Pratinjau tidak mengubah karakter asli dan tidak terlihat pemain lain.
## Robux (setelah produk dibuat)
- [ ] Beli: jendela Roblox muncul; setelah bayar item masuk dan pesan "Pembelian berhasil".
- [ ] Keluar sebelum item muncul lalu masuk lagi: item diberikan (ProcessReceipt dikirim ulang), tidak ganda.
- [ ] Item yang sudah dimiliki tidak memunculkan prompt.
## Rotasi
- [ ] Ubah jam sistem/`FeaturedRotation`: daftar Pilihan berganti pukul 00:00 WIB.
