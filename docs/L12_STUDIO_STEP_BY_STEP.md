# Panduan Langkah demi Langkah: Verifikasi L12 di Roblox Studio

Dokumen ini adalah panduan pelaksanaan untuk menguji sistem class L12. Checklist ringkas tetap ada di
[`L12_STUDIO_TEST.md`](./L12_STUDIO_TEST.md). L12 baru dapat dinyatakan terverifikasi setelah pengujian Studio
dan test otomatis yang tersedia berhasil.

## Cakupan

L12 menambahkan lima class: Forager, Builder, Hunter, Medic, dan Scout. Class pertama gratis; class berikutnya
dibeli dengan Coins atau, setelah Developer Product disiapkan, Robux. Class aktif dipilih di lobby lalu
dikunci saat sesi dimulai.

## A. Persiapan

1. Buka place project di Roblox Studio dan sinkronkan source dengan Rojo.
2. Dari **Game Settings → Security**, aktifkan **Enable Studio Access to API Services**. Progression memakai
   DataStore; tanpa akses ini data dapat tidak tersedia.
3. Di `src/shared/GameConfig.luau`, pastikan konfigurasi development berikut cocok untuk test:
   - `Dev.MinPlayers = 1`, agar sesi bisa dimulai sendiri.
   - `Dev.StudioAdmin = true`, agar panel Admin tersedia di Studio.
   - `Dev.ProgressionMemoryOnly = false` jika ingin benar-benar menguji penyimpanan progression.
4. Jalankan test otomatis dari root repository sebelum membuka Studio:

   ```sh
   lune run tests/class_service
   ```

   Jika `lune` belum tersedia, catat sebagai belum dijalankan; jangan menganggap test lulus.
5. Tekan **Play** di Studio. Periksa Output. Berhenti dan catat error bila ada `BOOT INCOMPLETE`, error
   `ClassService`, atau kegagalan membuat remote.
6. Untuk pengujian Medic, gunakan **Test → Clients and Servers** dengan dua client. Untuk pengujian class
   lainnya, satu client cukup.
7. Catat UserId akun test, waktu, hasil, dan pesan Output. Gunakan akun/place test, bukan data pemain live.

## B. Siapkan progression dan Coins untuk test

1. Di lobby, buka panel **Admin**.
2. Gunakan aksi admin untuk memberi Coins atau XP/rank pada akun test.
3. Jika panel Admin tidak muncul, periksa `Dev.StudioAdmin` dan Output. Jangan mengubah sistem akses admin
   produksi untuk menyiasati test.
4. Sisakan Coins yang cukup untuk pembelian yang akan diuji. Harga level ada di
   [`ClassConfig.luau`](../src/shared/ClassConfig.luau):
   - Level 1: 800 Coins untuk class berbayar setelah class gratis pertama.
   - Level 2: 1200 Coins.
   - Level 3: 2000 Coins.
5. Rank yang diperlukan: level 1 = rank 1, level 2 = rank 10, level 3 = rank 25.

## C. Tes panel lobby dan aturan pembelian

1. Buka panel lewat tombol **Class**.
2. Tutup panel, lalu buka lagi lewat prompt di station Class. Pastikan kedua cara membuka panel berfungsi.
3. Pastikan daftar lima class, rank, Coins, kepemilikan, dan class aktif terlihat.
4. Dengan akun yang belum memiliki class, ambil level 1 satu class secara gratis.
5. Pastikan class itu menjadi class aktif.
6. Coba membuka level 1 class kedua. Pastikan pembelian meminta Coins dan memerlukan konfirmasi kedua.
7. Beri cukup Coins, konfirmasi pembelian, lalu pastikan jumlah Coins berkurang tepat sebesar harga.
8. Pilih class lain yang sudah dimiliki dengan tombol **Pakai**. Pastikan pilihan aktif berubah.
9. Beli level 2 saat rank masih di bawah 10. Harus ditolak dan Coins tidak berubah.
10. Naikkan rank ke 10 dan coba lagi. Pastikan level 2 dapat dibeli jika Coins cukup.
11. Coba level 3 sebelum level 2. Level 3 tidak boleh dibeli atau dilewati.
12. Naikkan rank ke 25, selesaikan level 2, lalu beli level 3.
13. Coba mengulang pembelian level yang sudah dimiliki. Kepemilikan dan Coins tidak boleh berubah.

Ulangi dengan class berbeda bila perlu. Untuk mengisolasi hasil, catat class dan level sebelum setiap sesi.

## D. Tes class dikunci selama sesi

1. Di lobby, pilih class yang sudah dimiliki dan catat class aktifnya.
2. Mulai sesi menggunakan tombol **Start**.
3. Setelah sesi dimulai, coba membuka atau memilih class lain. Permintaan perubahan harus ditolak.
4. Selama sesi, periksa bahwa bonus sesuai class yang dipilih sebelum sesi dimulai.
5. Akhiri sesi/wipe dan kembali ke lobby.
6. Pastikan class dapat dipilih lagi di lobby.
7. Pilih class lain, mulai sesi baru, lalu pastikan hanya bonus class baru yang aktif.

Class di-snapshot saat status sesi berubah ke `Starting`; perubahan pilihan di tengah sesi tidak boleh mengubah
bonus sesi tersebut.

## E. Tes Forager

### Level 1: hasil gathering

1. Siapkan akun pembanding tanpa Forager, atau catat hasil gathering dasar sebelum membeli Forager.
2. Aktifkan Forager level 1 dan mulai sesi baru.
3. Kumpulkan Wood, Stone, dan Fiber berkali-kali dengan node/tool/kondisi yang sama.
4. Bandingkan total hasil. Bonus +10% memakai pembulatan probabilistik, jadi satu kali gathering tidak cukup
   untuk menyimpulkan hasilnya gagal.
5. Pastikan bonus hanya berlaku untuk Wood, Stone, dan Fiber.

### Level 2: kapasitas tas

1. Aktifkan Forager level 2 dan mulai sesi.
2. Periksa kapasitas bag menjadi 22 slot (base 20 + 2).
3. Isi slot-slot bag dan pastikan isi yang sudah ada tidak dihapus atau dipindah paksa ketika kapasitas berubah.
4. Bandingkan dengan kapasitas tanpa Forager.

### Level 3: yield dan kecepatan

1. Aktifkan Forager level 3 dan mulai sesi baru.
2. Ulangi pengumpulan Wood, Stone, dan Fiber dalam kondisi sama.
3. Hasil level 3 harus memakai yield 15%, bukan menambahkan 10% level 1 menjadi 25%.
4. Ukur jeda antar-gathering; cooldown harus berkurang 10%.

## F. Tes Builder

### Level 1: biaya bangunan

1. Aktifkan Builder level 1 dan mulai sesi.
2. Buka Build UI dan catat biaya piece yang akan dibuat.
3. Catat inventory sebelum menempatkan piece.
4. Bangun piece, lalu bandingkan inventory sesudahnya dengan biaya di UI.
5. Pastikan pengurangan biaya 10% konsisten antara tampilan client dan keputusan server.

### Level 2: HP piece

1. Aktifkan Builder level 2.
2. Bangun sebuah piece dan catat HP/max HP yang tampil atau tersimpan pada atribut model.
3. Bandingkan dengan piece sejenis yang dibuat player tanpa bonus Builder.
4. Pastikan bonus hanya diterapkan ke piece yang dibuat oleh Builder tersebut, bukan piece player lain.

### Demolish/refund

1. Catat jumlah bahan sebelum membangun.
2. Bangun piece, lalu demolish sesuai aturan permainan.
3. Pastikan refund tidak melebihi bahan yang dipakai untuk piece tersebut.

### Level 3: biaya dan Claim Flag

1. Aktifkan Builder level 3.
2. Bandingkan biaya bangunan dengan nilai dasar: pengurangan biaya bangunan harus 20%.
3. Craft Claim Flag dan bandingkan bahan dengan kondisi tanpa bonus: biaya Claim Flag harus berkurang 25%.
4. Pastikan biaya yang terpotong sesuai biaya yang ditampilkan/dihitung server.

## G. Tes Hunter

1. Aktifkan Hunter dan mulai sesi baru.
2. Untuk level 1, kalahkan hewan/monster yang menjatuhkan Food dan bandingkan drop dengan kondisi tanpa bonus.
   Drop bersifat probabilistik, jadi lakukan beberapa percobaan. Bonus yang dituju adalah +25% Food drop.
3. Untuk level 2, amati Hunger dalam rentang waktu yang sama dengan player pembanding. Penurunan Hunger harus
   sekitar 15% lebih lambat.
4. Untuk level 3, amati jarak deteksi Night Stalker dibandingkan player pembanding pada kondisi yang sama.
   Jarak deteksi harus berkurang 20%.
5. Pastikan efek Hunter hanya memengaruhi stat yang ditentukan dan tidak menambah damage serangan player.

## H. Tes Medic

Gunakan dua client dalam group yang sama. Pastikan keduanya berada dalam sesi dan dapat saling melihat.

### Level 1: healing diri sendiri

1. Aktifkan Medic level 1.
2. Kurangi health sampai di bawah maksimum.
3. Pastikan memiliki Bandage. Resepnya 3 Fiber + 1 Water.
4. Tekan **J** untuk menggunakan Bandage pada diri sendiri.
5. Pastikan Bandage terpakai dan healing sekitar 25% lebih besar daripada nilai dasar.

### Level 2: craft dan healing teammate

1. Aktifkan Medic level 2.
2. Craft Bandage dan bandingkan waktu craft dengan player tanpa bonus. Waktu harus sekitar 30% lebih singkat.
3. Rusak health teammate yang berada dalam group yang sama.
4. Dekatkan Medic hingga jarak 10 stud atau kurang.
5. Tekan **K**. Bandage harus terpakai dan health teammate bertambah.
6. Coba lagi saat teammate lebih dari 10 stud. Aksi harus ditolak dan item tidak boleh terpakai.
7. Coba mengobati player dari group berbeda. Aksi harus ditolak dan item tidak boleh terpakai.
8. Coba pada teammate dengan health penuh. Tidak boleh ada healing atau konsumsi Bandage.
9. Coba tanpa Bandage. Aksi harus ditolak.

### Level 3: regenerasi

1. Aktifkan Medic level 3.
2. Pastikan kondisi regenerasi normal terpenuhi (health belum penuh dan hunger/thirst memenuhi ambang regen).
3. Amati regenerasi health bersama player pembanding tanpa Medic.
4. Regen Medic harus sekitar 20% lebih besar. Jika kondisi ambang survival tidak terpenuhi, regen tidak diharapkan aktif.

## I. Tes Scout

1. Aktifkan Scout level 1 dan mulai sesi. Pastikan resource node dalam radius 60 stud mendapat penanda dan node
   di luar radius tidak.
2. Aktifkan Scout level 2 dan mulai sesi. Pastikan peringatan monster muncul dalam radius 70 stud.
3. Putar kamera; indikator arah monster harus berubah sesuai arah relatif kamera.
4. Aktifkan Scout level 3 dan mulai sesi. Pastikan Loot Bag dan node yang dianggap langka ditandai dalam radius
   100 stud.
5. Bergerak keluar dari radius. Penanda terkait harus hilang.
6. Kembali ke lobby atau gunakan class lain. Penanda Scout tidak boleh tetap tampil tanpa modifier Scout.

## J. Tes rejoin

1. Pilih class di lobby, mulai sesi, lalu catat class/level yang terkunci.
2. Keluar dari server yang sedang berjalan.
3. Bergabung kembali ke **server yang sama** selama sesi itu masih berlangsung.
4. Pastikan snapshot class dan modifier sesi tetap sesuai pilihan saat sesi dimulai.
5. Pastikan player tidak dapat mengganti class sampai kembali ke lobby.

Jika server sudah wipe/berakhir atau player masuk server lain, itu bukan pengujian rejoin-ke-sesi-yang-sama.
Catat kondisi server saat menjalankan tes.

## K. Tes kegagalan dan validasi server

Lakukan dengan akun test. Gunakan Developer Console atau alat test yang tersedia; jangan mengubah source live
untuk membuat client dapat mengirim harga sendiri.

1. Saat progression unavailable, coba buka panel dan beli class. Pembelian harus ditolak tanpa mengubah Coins
   atau kepemilikan.
2. Dengan remote test, kirim classId yang tidak dikenal. Server tidak boleh memberikan class.
3. Kirim level yang tidak valid, level yang melompati urutan, atau currency selain `Coins`/`Robux`.
   Server harus menolak atau mengabaikan permintaan.
4. Coba membeli saat bukan di lobby. Server harus menolak.
5. Coba kirim request berulang cepat. Rate limit/busy guard harus mencegah pembelian ganda.
6. Uji Medic: kirim target userId musuh, target yang terlalu jauh, dan target yang tidak ada. Tidak boleh ada
   item yang terpakai atau health yang berubah.
7. Setelah setiap penolakan, periksa Coins, class, inventory, dan health untuk memastikan tidak berubah.

## L. Tes Robux (opsional, hanya setelah produk tersedia)

Setiap kombinasi class dan level memerlukan Developer Product sendiri: total 15 produk. Jangan melakukan tes
ini sebelum produk dibuat dan ProductId valid.

1. Buat produk di Creator Hub dan catat ID masing-masing.
2. Isi ProductId yang cocok pada level terkait di `src/shared/ClassConfig.luau`.
3. Publish/siapkan place test sesuai kebutuhan Developer Product Roblox; jangan menguji pembelian berbayar
   dengan akun atau konfigurasi produksi secara tidak sengaja.
4. Pastikan tombol Robux tersembunyi bila ProductId masih `0`, dan muncul untuk produk yang sudah dikonfigurasi.
5. Beli level yang syarat rank dan urutan levelnya penuhi. Pastikan level tersimpan.
6. Rejoin dan pastikan kepemilikan tidak digandakan.
7. Coba buka prompt ketika rank tidak cukup, lalu selesaikan pembelian bila Roblox masih mengizinkannya.
   Server tidak boleh memberikan level yang melanggar rank gate atau urutan level; catat hasil receipt untuk
   tindak lanjut.
8. Pastikan receipt hanya diberikan setelah data progression berhasil disimpan.

## M. Catat hasil dan kriteria selesai

Isi satu baris untuk tiap tes:

| Tes | Hasil (Lulus/Gagal/Belum) | Bukti / catatan |
| --- | --- | --- |
| Test otomatis `tests/class_service` |  |  |
| Panel lobby dan pembelian |  |  |
| Rank gate dan urutan level |  |  |
| Lock class saat sesi/wipe |  |  |
| Forager |  |  |
| Builder |  |  |
| Hunter |  |  |
| Medic |  |  |
| Scout |  |  |
| Rejoin di server yang sama |  |  |
| Validasi remote dan kegagalan |  |  |
| Robux (jika produk tersedia) |  |  |

L12 dapat dinyatakan terverifikasi setelah seluruh tes wajib lulus, tidak ada error server yang belum
ditindaklanjuti, dan hasil/bukti dicatat. Tes Robux hanya wajib bila Developer Product memang akan dirilis;
jika belum dibuat, tandai sebagai belum diuji dan jangan mengklaim jalur Robux sudah diverifikasi.
