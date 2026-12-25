# Produk Robux: langkah demi langkah

Semua item Robux di game sudah siap, tetapi tombolnya "Segera hadir" sampai ID produknya diisi. Biarkan 0 selama playtest biasa.

## Yang harus dibuat

| Nama produk (contoh) | Harga | Tempat ID-nya |
|---|---|---|
| Medkit (Revive Now) | 10 | `src/shared/GameConfig.luau`, `Down.ReviveProductId` (sudah diisi: 3751357119) |
| Moonlight Trail | 99 | `src/shared/ShopConfig.luau`, baris `TrailMoon` (sudah diisi: 3751919333) |
| Ember Drake Axe | 199 | `src/shared/ShopConfig.luau`, baris `AxeEmberDrake` (sudah diisi: 3751915700) |
| Frostshard Axe | 99 | `src/shared/ShopConfig.luau`, baris `AxeFrostShard` (sudah diisi: 3751916072) |
| Nightraven Pickaxe | 149 | `src/shared/ShopConfig.luau`, baris `PickaxeRaven` (sudah diisi: 3751916495) |
| Mossgolem Pickaxe | 99 | `src/shared/ShopConfig.luau`, baris `PickaxeGolem` (sudah diisi: 3751916954) |
| Ninewave Keris | 199 | `src/shared/ShopConfig.luau`, baris `MacheteKeris` (sudah diisi: 3751917376) |
| Megajaw Machete | 129 | `src/shared/ShopConfig.luau`, baris `MacheteShark` (sudah diisi: 3751917594) |
| Coral Tide Trident | 149 | `src/shared/ShopConfig.luau`, baris `SpearTrident` (sudah diisi: 3751918135) |
| Crescent Star Spear | 129 | `src/shared/ShopConfig.luau`, baris `SpearMoon` (sudah diisi: 3751918491) |
| Dawnwing Bow | 199 | `src/shared/ShopConfig.luau`, baris `BowDawnwing` (sudah diisi: 3751918795) |
| Sakura Bow | 99 | `src/shared/ShopConfig.luau`, baris `BowSakura` (sudah diisi: 3751918953) |
| Nightwalker Skin | 149 | `src/shared/ShopConfig.luau`, baris `SkinNightwalker` |

Class juga bisa dijual dengan Robux (`src/shared/ClassConfig.luau`), tetapi itu opsional: selama ID-nya 0, tombol Robux-nya tersembunyi
dan class tetap bisa dibeli dengan Coins.

## Langkah

1. Publish game: di Studio, File > Publish to Roblox.
2. Buka https://create.roblox.com/dashboard/creations lalu pilih game RAX.
3. Pilih Monetization > Developer Products > Create developer product.
4. Isi gambar (paling besar 512x512), nama, deskripsi, kategori, dan harga sesuai tabel. Klik Save Changes.
5. Kembali ke daftar produk. Arahkan kursor ke gambar produk, klik tombol titik tiga, lalu Copy Asset ID.
6. Ulangi untuk produk lain. ID tiap produk harus berbeda.
7. Isi ID di file sesuai tabel (ganti angka 0), atau kirim ID-nya ke Claude.
8. Kalau harga di Creator Hub berbeda dari tabel, samakan juga angka harga di file: angka di file hanya untuk ditampilkan.
9. Publish lagi.

## Tes pembelian

1. Di Studio, tekan Play. Pembelian di Studio adalah simulasi dan tidak memotong Robux.
2. Shop > Medkit > R$ 10 > beli. Tulisan "punya 0" harus menjadi "punya 1".
3. Mulai match, biarkan karakter tumbang, pakai revive gratis dulu (Solo), lalu tumbang lagi dan tekan tombol bergambar Medkit. Medkit berkurang satu.
4. Beli skin atau jejak, keluar, lalu masuk lagi: itemnya harus masih ada, dan hanya satu kali.
5. Setelah publish, ulangi sekali di game asli. Pembelian di sana memakai Robux sungguhan.

Data hanya tersimpan di Studio kalau Game Settings > Security > "Enable Studio Access to API Services" menyala. Tanpa itu pembelian bisa ditolak.
