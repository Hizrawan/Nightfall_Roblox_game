# L12 Class System: tes di Studio (belum dijalankan)

Panduan pelaksanaan terperinci: [`L12_STUDIO_STEP_BY_STEP.md`](./L12_STUDIO_STEP_BY_STEP.md).

Persiapan: aktifkan "Enable Studio Access to API Services". Untuk Coins dan rank, pakai panel Admin (`GameConfig.Dev.StudioAdmin`).

1. Lobby: buka panel lewat tombol "Class" dan prompt Class station. Class pertama gratis, class kedua 800 Coins.
2. Upgrade ke level 2 pada rank < 10 ditolak. Level 3 tidak muncul sebelum level 2.
3. Ganti class aktif di lobby, mulai sesi: bonus hanya dari class itu. Setelah wipe, bonus hilang.
4. Forager: hasil Wood/Stone/Fiber naik rata-rata; level 2 tas 22 slot (cek tampilan tas di HP).
5. Builder: biaya di Build UI dan yang terpotong sama; HP piece naik di level 2; demolish tidak menghasilkan lebih dari yang dibayar; Claim Flag lebih murah di level 3.
6. Hunter: drop Food dari boar, lapar lebih lambat, Stalker mendeteksi lebih dekat.
7. Medic (2 pemain): craft Bandage (3 Fiber + 1 Water), J pakai sendiri, K ke rekan tim dalam 10 stud; lawan tidak bisa diobati.
8. Scout: tanda node, peringatan monster (arah relatif kamera), tanda Loot Bag.
9. Rejoin di tengah sesi: class dan bonus tetap sama.

## Robux (setelah Developer Product dibuat)
Buat 15 Developer Product (5 class x 3 level), isi `ProductId` di `src/shared/ClassConfig.luau`. Tombol Robux tersembunyi selama ProductId 0.
Tes: beli, rejoin (tidak ganda), dan beli level yang syarat rank-nya belum cukup (tidak diberikan).
