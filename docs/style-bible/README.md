# Nightfall Style Bible

Folder kerja untuk menyusun referensi visual yang menjadi acuan konsisten bagi
desain 2D, UI, model 3D, dan animasi Nightfall. Folder ini masih berupa
scaffold: belum ada gambar referensi atau style final yang disetujui.

## Struktur referensi

Masukkan gambar ke kategori yang paling sesuai. Satu gambar boleh dipakai
untuk lebih dari satu kategori bila relevan.

- `references/environments/` — pulau, lobby, biome, komposisi, dan arsitektur
  lingkungan.
- `references/characters/` — pemain, class, pakaian, proporsi, dan siluet.
- `references/creatures/` — monster, hewan, anatomi, dan bahasa bentuk.
- `references/buildings/` — base, struktur, tangga, watchtower, dan turret.
- `references/props-items/` — resource, senjata, loot, station, dan benda kecil.
- `references/ui/` — HUD, menu, ikon, tipografi, panel, dan layout 2D.
- `references/materials-lighting/` — palet, material, tekstur, pencahayaan,
  kontras, dan suasana warna.
- `references/animation-poses/` — pose, siluet gerakan, storyboard, dan timing.

## Pencatatan dan hak penggunaan

Untuk setiap gambar, tambahkan satu baris ke tabel berikut. Catat sumber dan
hak penggunaan sebelum gambar dipakai untuk konsep atau produksi. Tandai
referensi sebagai **Candidate** sampai dipilih; hanya **Approved** yang
menjadi acuan style resmi.

| ID | File relatif | Kategori | Sumber/hak penggunaan | Elemen yang dijadikan acuan | Hal yang tidak boleh disalin | Status |
|---|---|---|---|---|---|---|
| REF-001 | — | — | — | — | — | Candidate |

Gunakan nama file yang mudah dicari, misalnya
`creature-night-stalker-silhouette-ref-001.png`. Jangan memasukkan gambar
tanpa sumber yang diketahui atau hak penggunaan yang sesuai. Jangan
menganggap hasil AI, gambar internet, atau aset game lain bebas digunakan.

## Instruksi untuk AI pembuat aset

Saat meminta AI menghasilkan konsep 2D, model 3D, atau animasi:

1. Lampirkan hanya referensi yang relevan dan sebutkan ID `REF-*`-nya.
2. Jelaskan atribut yang boleh dijadikan inspirasi—misalnya siluet, palet,
   material, proporsi, mood, atau pose—dan elemen yang harus berbeda.
3. Minta desain Nightfall yang orisinal. Jangan menyalin karakter, logo,
   komposisi khas, atau detail unik dari satu referensi secara persis.
4. Sertakan konteks gameplay, skala terhadap karakter Roblox, kebutuhan
   keterbacaan dari jarak kamera permainan, perangkat target, dan batas
   teknis yang sudah diputuskan di P3.3/P3.8.
5. Untuk model 3D, minta tampak depan/samping/belakang, siluet yang jelas,
   skala, material/warna, serta file/source yang dapat diedit selain render
   presentasi. Format dan batas teknis final ditetapkan per aset.
6. Untuk animasi, sebutkan rig target, pose awal/akhir, aksi, durasi/timing
   yang diinginkan, dan apakah gerakan hanya visual. Animasi tidak boleh
   menentukan hit, damage, cooldown, atau hasil gameplay.
7. Catat prompt, output, ID referensi yang dipakai, dan hasil review pada
   manifest aset P3.8. Verifikasi lisensi/ketentuan penggunaan output dan
   lakukan pemeriksaan di Roblox Studio sebelum menganggap aset siap.

## Brief prompt yang dapat disalin

```text
Project: Nightfall, Roblox survival game.
Asset type: [2D concept / UI / 3D model / animation]
Asset and gameplay purpose: [describe]
Reference IDs: [REF-...]
Use as inspiration: [specific visual attributes]
Do not copy: [specific protected or distinctive elements]
Nightfall-specific design: [original silhouette, colors, materials, mood]
Scale/camera/readability constraints: [describe]
Rig or technical constraints: [if applicable; otherwise request proposals]
Required outputs: [views, editable source, image/model files, animation notes]
Review checks: original design, readable in gameplay, correct rig/scale,
                asset rights documented, Roblox Studio validation
```

## Status

Style, palet final, proporsi karakter, material, dan animasi belum ditetapkan
oleh gambar placeholder di folder ini. Setelah referensi dipilih, perbarui
statusnya menjadi **Approved** dan rangkum aturan visual yang dihasilkan pada
visual direction guide P3.8.
