**NIGHTFALL**

**Game Design Document (GDD)**

Multiplayer survival, open-world PvP, base building, dan extraction di
Roblox

  ------------------ ----------------------------------------------------
  **Dokumen**        NIGHTFALL_GDD_v1

  **Versi**          1.0 (draft untuk implementasi)

  **Tanggal**        10 Desember 2026

  **Platform**       Roblox Studio, Luau

  **Tim**            Solo developer

  **Dokumen          NIGHTFALL_Development_Roadmap_v1.docx
  pendamping**       

  **Konvensi**       **\[DECIDED\]** = ditetapkan di brief;
                     **\[PROPOSED\]** = rekomendasi, belum final
  ------------------ ----------------------------------------------------

**Daftar Isi**

*Jika daftar isi kosong, klik kanan \> Update Field \> Update entire
table (atau tekan F9) di Microsoft Word.*

# 1. Tentang Dokumen

Dokumen ini adalah **Game Design Document (GDD)** untuk NIGHTFALL,
sebuah multiplayer survival game di Roblox yang dikembangkan oleh satu
orang (solo developer). GDD menjadi sumber kebenaran untuk mekanik,
sistem, aset, arsitektur teknis, dan batasan proyek. Dokumen pendamping,
**NIGHTFALL_Development_Roadmap_v1.docx**, menjabarkan urutan
implementasi langkah demi langkah.

## 1.1 Konvensi Status Keputusan

  -----------------------------------------------------------------------------
  **Tanda**          **Arti**                     **Cara memperlakukannya**
  ------------------ ---------------------------- -----------------------------
  **\[DECIDED\]**    Sudah ditetapkan dalam brief Jangan diubah tanpa alasan
                     awal proyek.                 tertulis dan dampak yang
                                                  jelas.

  **\[PROPOSED\]**   Rekomendasi desain; belum    Boleh diubah setelah
                     diputuskan.                  playtest. Konsekuensi
                                                  dijelaskan di tempatnya.

  **Nilai awal**     Angka rancangan awal yang    Tuning lewat playtest; jangan
                     harus configurable lewat     di-hardcode.
                     GameConfig.                  
  -----------------------------------------------------------------------------

## 1.2 Ringkasan Keputusan yang Sudah Ditetapkan

  -----------------------------------------------------------------------
  **Area**         **Keputusan \[DECIDED\]**
  ---------------- ------------------------------------------------------
  **Platform &     Roblox; multiplayer survival, open-world PvP, base
  genre**          building, crafting, exploration, extraction; solo dan
                   tim.

  **Struktur       Kepulauan (archipelago); MVP cukup satu pulau. Setiap
  dunia**          server instance punya dunia dan sesi sendiri.

  **Status         Tiga status: Solo, Permanent Team (target 1--4),
  pemain**         Temporary Alliance (target awal 2--4).

  **Hubungan**     Tiga relasi: Team, Alliance, Hostile.

  **Loot**         Full loot pada barang bawaan; data akun permanen, item
                   premium, dan kosmetik tidak dijatuhkan.

  **Kematian**     Kalah dari pemain: pilih Join the Enemy atau Reject &
                   Rebuild. Mati karena monster/lingkungan: respawn
                   normal tanpa pilihan rekrut.

  **Base**         Tidak otomatis; harus diklaim (Claim Flag/Beacon).
                   Satu base utama per Permanent Team; solo boleh punya
                   base sendiri.

  **Siklus**       Day → Night Preparation → Raid Active → Night Ending.
                   Nilai awal 1,5 / 0,5 / 2 / 0,5 menit, configurable.

  **Raid**         Raid base hanya aktif pada malam hari.

  **Kemenangan**   Flee the Island (grup & solo), Capture the Flag,
                   Surrender Victory. Flee tidak mengakhiri server.
                   Banyak kemenangan dalam satu sesi.

  **Sesi**         Sekitar 90--120 menit; wipe penuh di akhir sesi; data
                   permanen pemain tetap.

  **Teknis**       Server-authoritative; DataStoreService untuk statistik
                   permanen; arsitektur berbasis Services.

  **MVP**          Core survival loop dulu (12 langkah di Bab 23). Flee,
                   CTF, Alliance, Surrender menyusul setelah loop stabil,
                   tanpa dihambat arsitektur awal.
  -----------------------------------------------------------------------

# 2. Game Overview

  ----------------- -----------------------------------------------------
  **Judul**         NIGHTFALL

  **Platform**      Roblox (PC, mobile, console; Luau). Desain kontrol
                    dan UI harus layak di mobile.

  **Genre**         Multiplayer Survival, Open World PvP, Base Building,
                    Crafting, Exploration, Extraction, Team-based dan
                    Solo.

  **Premis**        Pemain terdampar di kepulauan berbahaya. Mereka
                    bertahan hidup, membangun base, berburu, melawan
                    monster, dan berhadapan dengan pemain lain untuk
                    lolos, merebut bendera, atau menaklukkan lawan.

  **Pemain per      **\[PROPOSED\]** 16--24 pemain untuk MVP. Alasan:
  server**          cukup ramai untuk interaksi sosial tanpa membebani
                    server dan AI. Naikkan setelah profiling (Bab 24).

  **Durasi sesi**   90--120 menit (rancangan awal) **\[DECIDED\]**.
                    Sekitar 20--27 malam per sesi bila Day 1,5 menit dan
                    malam 3 menit.

  **Target          **\[PROPOSED\]** Remaja dan dewasa muda penyuka
  audiens**         survival/PvP. Tetapkan rating lewat kuesioner
                    kematangan konten Roblox; hindari gore berlebih (efek
                    hit dan Loot Bag, bukan darah grafis).

  **Bahasa**        **\[PROPOSED\]** Indonesia dan Inggris (string UI di
                    Shared/Locale agar mudah ditambah).
  ----------------- -----------------------------------------------------

## 2.1 Pilar Desain

  ---------------------------------------------------------------------------
  **Pilar**        **Arti bagi desain**        **Contoh implikasi**
  ---------------- --------------------------- ------------------------------
  **Ketegangan**   Selalu ada risiko           Full loot, raid malam,
                   kehilangan sesuatu yang     extraction timer yang bisa
                   berharga.                   diintervensi.

  **Pilihan        Pemain memutuskan siapa     Alliance sementara,
  strategis**      dipercaya, kapan menyerang, recruitment, banyak jalur
                   dan kapan kabur.            menang.

  **Interaksi      Pengkhianatan dan kerja     Alliance tanpa
  sosial**         sama membuat cerita tiap    invulnerability, Join the
                   sesi unik.                  Enemy.

  **Banyak cara    Solo dan tim sama-sama      Solo Extraction, CTF solo,
  menang**         punya jalur layak.          Surrender per kelompok.

  **Dapat          Sistem modular,             Config tabel untuk
  dikerjakan solo  data-driven, dan bertahap.  item/recipe/monster;
  dev**                                        placeholder asset.
  ---------------------------------------------------------------------------

## 2.2 Core Gameplay Loop

Loop utama: kumpulkan resource saat siang, buat peralatan, klaim dan
perkuat base, bertahan dari monster serta pemain lain saat malam, lalu
ulangi sambil mengejar salah satu kondisi kemenangan sebelum sesi
berakhir.

![Core gameplay loop
NIGHTFALL](media/48c8b375ff46c67ff044a056547851e417f44220.png "Core gameplay loop NIGHTFALL"){width="6.25in"
height="3.46875in"}

*Gambar 1. Core gameplay loop NIGHTFALL*

## 2.3 Gambaran Pemain Siang vs Malam

  --------------------------------------------------------------------------
  **Fase**    **Fokus pemain**        **Ancaman**        **Sistem yang
                                                         menonjol**
  ----------- ----------------------- ------------------ -------------------
  **Siang**   Gather, berburu,        Hewan liar, pemain Resource node,
              eksplorasi, crafting,   lain (PvP terbuka, crafting, building,
              bangun base, cari       raid base tidak    claim.
              komponen objective,     aktif).            
              bentuk aliansi.                            

  **Malam**   Bertahan, raid,         Monster agresif,   MonsterService,
              objective PvP, kabur    raid pemain,       raid damage, Night
              atau mengaktifkan       kegelapan.         Report.
              extraction.                                
  --------------------------------------------------------------------------

# 3. Struktur Dunia

Dunia berbentuk archipelago. **MVP hanya satu pulau** **\[DECIDED\]**.
Pulau tambahan masuk Phase 3 dan tidak boleh menghambat desain: semua
data lokasi (spawn zone, resource zone, extraction point) harus diberi
IslandId sejak awal agar multi-pulau tinggal menambah data.

## 3.1 Aturan Server Instance

-   Setiap server instance Roblox memiliki dunia dan sesi sendiri
    **\[DECIDED\]**.

-   Dalam satu instance, pemain berbagi resource, monster, hewan liar,
    base, event, objective, dan PvP.

-   Tidak ada state dunia yang dibagi antar-server. Satu-satunya data
    lintas-server adalah statistik permanen di DataStore.

-   Server yang sama berputar: Lobby → InSession → Ending → Wipe → Lobby
    (lihat Bab 14).

## 3.2 Zona Pulau (MVP)

  -----------------------------------------------------------------------------------
  **Zona**        **Fungsi**           **Resource    **Risiko**       **Prioritas**
                                       dominan**                      
  --------------- -------------------- ------------- ---------------- ---------------
  **Gathering     Lobby dan            --            Tidak ada        MVP
  Point**         pembentukan grup.                                   
                  Zona aman (tanpa                                    
                  PvP/damage).                                        

  **Beach**       Titik spawn awal,    Water, Fiber, Rendah           MVP
                  air, scrap dari      Scrap                          
                  bangkai kapal.                                      

  **Forest**      Kayu dan buruan.     Wood, Food,   Sedang (Wild     MVP
                                       Fiber         Boar)            

  **Rocky         Batu dan logam,      Stone, Scrap  Sedang           MVP
  Highlands**     lokasi base yang                                    
                  defensif.                                           

  **Ruins**       Komponen objective   Radio Parts,  Tinggi (PvP hot  Phase 2
                  dan loot langka.     Medical       zone)            
                                       Supplies                       

  **Shipwreck**   Bahan bakar dan      Fuel, Scrap   Sedang--tinggi   Phase 2
                  scrap.                                              

  **Cave**        Resource langka,     Rare ore,     Tinggi (gelap,   Phase 3
                  tempat bersembunyi.  Medical       monster)         

  **Extraction    Titik aktivasi Flee. --            Titik konflik    Phase 2
  Point**         Satu di                            utama            
                  MVP-lanjutan.                                       
  -----------------------------------------------------------------------------------

## 3.3 Skala dan Performa

-   **\[PROPOSED\]** Pulau MVP sekitar 1024 × 1024 stud. Cukup untuk
    16--24 pemain bertemu tanpa terlalu sering bertabrakan.

-   Aktifkan Workspace.StreamingEnabled agar client hanya memuat area
    sekitar; semua logika penting berjalan di server dan tidak
    bergantung pada part yang ter-stream di client.

-   Gunakan Terrain untuk tanah/laut dan Part/MeshPart modular untuk
    objek; hindari ribuan Part unik (gunakan instance dari ServerStorage
    dan CollectionService tag).

# 4. Game Mode dan Sistem Hubungan

Setiap pemain selalu berada dalam tepat satu **Group** (Solo = grup
beranggotakan 1 orang). Group inilah unit untuk base, extraction, CTF,
dan Surrender. Alliance adalah lapisan hubungan **di atas** Group dan
tidak mengubah keanggotaannya **\[DECIDED\]**.

## 4.1 Tiga Status Pemain

  ------------------------------------------------------------------------
  **Status**     **Definisi**                   **Yang tetap bisa
                                                dilakukan**
  -------------- ------------------------------ --------------------------
  **Solo**       Bermain sendiri tanpa          Gather, crafting, base
                 Permanent Team.                sendiri, PvP, CTF,
                                                Temporary Alliance, Solo
                                                Extraction.

  **Permanent    Tim untuk satu sesi, target    Semua aktivitas solo,
  Team**         1--4 pemain. Base bersama,     ditambah akses base
                 perlindungan, Group            bersama.
                 Extraction, serangan           
                 terkoordinasi.                 

  **Temporary    Kerja sama sementara tanpa     Berburu bersama, kabur
  Alliance**     menjadi satu tim; target awal  bersama, saling melihat
                 2--4 pemain.                   marker.
  ------------------------------------------------------------------------

## 4.2 Aturan Temporary Alliance \[DECIDED\]

-   Memerlukan persetujuan kedua pihak (invite → accept).

-   Tidak mengubah Permanent Team; base tetap terpisah; inventory tetap
    pribadi.

-   Storage tidak otomatis dapat diakses sesama anggota aliansi.

-   Dapat dibubarkan kapan saja oleh anggota mana pun.

-   Tidak memberi invulnerability dan tidak otomatis menonaktifkan PvP.

  -----------------------------------------------------------------------
  **PROPOSED** Friendly fire. Team: **tidak ada** friendly fire (mencegah
  griefing internal). Alliance: **ada** friendly fire agar pengkhianatan
  tetap mungkin, sesuai pilar interaksi sosial. Konsekuensi: pemain bisa
  dijebak oleh sekutu; mitigasi lewat cooldown invite dan indikator warna
  sekutu yang jelas.

  -----------------------------------------------------------------------

## 4.3 Sistem Relasi: Team, Alliance, Hostile

RelationService (fungsi dalam GroupService/AllianceService) menghitung
relasi dua pemain: **Self**, **Team**, **Alliance**, atau **Hostile**
(default untuk semua pemain lain). Semua sistem lain bertanya ke fungsi
ini; jangan menyalin logika relasi ke sistem lain.

  -----------------------------------------------------------------------------
  **Aspek**         **Team**           **Alliance**          **Hostile**
  ----------------- ------------------ --------------------- ------------------
  **Damage PvP**    Tidak (friendly    Ya (friendly fire on) Ya
                    fire off)          **\[PROPOSED\]**      
                    **\[PROPOSED\]**                         

  **Akses base**    Sesuai permission  Tidak (base terpisah) Tidak
                    tim                                      

  **Storage**       Sesuai permission  Tidak otomatis        Tidak

  **Inventory**     Pribadi            Pribadi               Pribadi

  **Loot Bag**      Boleh ambil;       Boleh ambil           Boleh ambil
                    urutan prioritas                         
                    pemilik                                  
                    **\[PROPOSED\]**                         

  **Extraction**    Bisa jadi satu     Boleh masuk manifest  Tidak bisa ikut
                    rombongan          bila aliansi aktif    
                                       saat aktivasi         
                                       **\[PROPOSED\]**      

  **CTF**           Tidak bisa mencuri Bendera sekutu tetap  Target sah
                    bendera sendiri    target sah            
                                       **\[PROPOSED\]**      

  **Recruitment**   Tidak berlaku      Mengalahkan sekutu =  Berlaku
                    (satu tim)         PvP defeat valid,     
                                       tapi cooldown dan     
                                       batas kapasitas       
                                       berlaku               

  **UI marker**     Hijau, nama + HP   Biru, nama            Merah/netral, nama
                    bar                                      hanya dekat
  -----------------------------------------------------------------------------

## 4.4 Lifecycle Alliance

  ------------------------------------------------------------------------
  **Event**      **Perilaku**                      **Validasi server**
  -------------- --------------------------------- -----------------------
  **Invite**     Pengirim mengundang pemain dalam  Rate limit, cooldown
                 jarak interaksi atau lewat daftar per target, kapasitas,
                 pemain.                           tidak Self, bukan Team.

  **Accept**     Kedua pihak setuju; alliance      Invite belum
                 terbentuk atau anggota baru       kedaluwarsa (30 dtk
                 ditambahkan.                      **\[PROPOSED\]**);
                                                   kapasitas 2--4.

  **Decline /    Invite dibuang; cooldown          Tidak boleh spam.
  expire**       pengirim.                         

  **Leave**      Anggota keluar; jika sisa \< 2,   Boleh kapan saja,
                 alliance bubar.                   termasuk saat
                                                   bertempur.

  **Anggota mati Alliance tidak otomatis bubar;    Grace 3 menit
  / disconnect** entri anggota yang disconnect     **\[PROPOSED\]**.
                 dibersihkan setelah grace.        
  ------------------------------------------------------------------------

# 5. Lobby dan Player Formation

### Konsep lobby baru [DECIDED]

Konsep ini **menggantikan lobby lama** yang menempatkan ruang tunggu dan
formasi pemain di Gathering Point dalam pulau. Pre-game sekarang berlangsung
di platform lobby aman yang terpisah dari pulau (`WorldConfig.Lobby`).
Gathering Point di pulau tetap menjadi lokasi permainan/spawn, bukan ruang
tunggu sebelum sesi.

Di platform lobby, pemain masuk ke kotak Gathering Point untuk membuka panel
formasi. Mereka memilih Solo, membuat Permanent Team, atau bergabung dengan
tim yang tersedia. Setelah memilih grup, pemain di kotak dapat memilih mulai
langsung atau menunggu pemain lain. Server menentukan kelompok dan titik
spawn; ketika sesi mulai, seluruh pemain server dipindahkan ke dunia permainan.

![Alur Player Formation dan validasi
server](media/a5d74cae18a32dde9055fa20334e4b948b9ce2c0.png "Alur Player Formation dan validasi server"){width="3.9583333333333335in"
height="6.520833333333333in"}

*Gambar 2. Alur Player Formation dan validasi server; penempatan pre-game
mengikuti konsep lobby baru di atas.*

## 5.1 Desain UI Gathering Point

-   **Panel Mode:** tombol \"Main Solo\" dan \"Buat Tim\".

-   **Daftar Tim:** kartu per tim (nama, leader, slot terisi x/4, tombol
    Gabung). Tim penuh atau terkunci tampil redup.

-   **Panel Tim Saya:** roster, tombol Keluar, dan (khusus leader) Kick
    serta Kunci Tim.

-   **Status Sesi:** hitung mundur mulai sesi, jumlah pemain, pesan
    error validasi.

-   **Notifikasi mulai:** ketika pemain pertama masuk ke kotak Gathering
    Point, semua pemain di lobby menerima ajakan untuk masuk ke kotak.
    Jumlah pemain dihitung server dari posisi karakter, bukan dari data
    yang dikirim client.

-   **Pilihan mulai:** "Mulai langsung" memakai countdown singkat 10 detik
    dan dapat dimulai oleh satu pemain. "Tunggu 4 pemain" mulai menghitung
    countdown standar 30 detik setelah empat pemain berada di kotak. Jika
    jumlah turun di bawah empat selama countdown ini, countdown dibatalkan
    dan lobby kembali menunggu.

## 5.2 Validasi Server

  ------------------------------------------------------------------------
  **Aksi**    **Validasi wajib**                 **Edge case**
  ----------- ---------------------------------- -------------------------
  **Pilih     Sesi dalam state Lobby; pemain     Pemain sudah di tim:
  Solo**      belum punya grup.                  harus keluar dulu.

  **Buat      Belum punya grup; nama lolos       Leader keluar: leadership
  Tim**       filter                             pindah ke anggota tertua;
              (TextService:FilterStringAsync);   tim kosong dihapus.
              jumlah tim \< batas server.        

  **Gabung    Tim ada, tidak terkunci, slot      Dua pemain berebut slot
  Tim**       tersedia (maks 4), pemain belum    terakhir: proses
              bergabung ke tim lain.             berurutan di server; yang
                                                 kedua ditolak.

  **Lock**    Hanya leader yang mengunci;        Tim 1 orang boleh ada;
              minimal 1 anggota.                 berfungsi seperti Solo
                                                 dengan nama tim.

  **Mulai     Peminta Start harus berada di    Penghuni lain tanpa grup
  sesi**      kotak dan sudah memilih Solo/     menjadi Solo otomatis;
              tim. Immediate: minimum 1,        peminta tanpa grup ditolak.
              countdown 10 detik. Wait: 4       Pemain di luar kotak mendapat
              pemain di kotak, countdown 30     notifikasi; wait batal jika
              detik; selesai, grup dikunci.      jumlah turun di bawah 4.
              Minimal start 1 \[DECIDED\].
  ------------------------------------------------------------------------

## 5.3 Spawn Allocation

-   SpawnService membagi pulau menjadi zona spawn (beach) dan menjaga
    jarak minimum antar-grup \[PROPOSED: min 150 stud\].

-   Anggota satu tim spawn berdekatan; Solo spawn di zona yang paling
    sepi.

-   Spawn awal melindungi pemain: respawn protection (Bab 12).

## 5.4 Late Join

  -----------------------------------------------------------------------
  **PROPOSED** Pemain yang masuk saat sesi berjalan: boleh bergabung
  sebagai Solo hingga akhir Night 1; setelah itu masuk mode
  spectator/antrian sesi berikutnya. Konsekuensi: menjaga fairness bagi
  yang sudah berinvestasi; mengurangi jumlah pemain hanya jika server
  sepi, sehingga angka batas ini harus di-tuning.

  -----------------------------------------------------------------------

# 6. Survival System

## 6.1 Statistik Bertahan Hidup

  --------------------------------------------------------------------------------
  **Stat**      **Nilai   **Perilaku**                             **Prioritas**
                awal**                                             
  ------------- --------- ---------------------------------------- ---------------
  **Health**    100       Berkurang karena damage; regen lambat    MVP
                          saat Hunger dan Thirst \> 50%            
                          **\[PROPOSED\]**.                        

  **Hunger**    100       Turun bertahap (nilai awal: 1 poin per   MVP
                          20 detik). Di 0: damage berkala.         

  **Thirst**    100       Turun lebih cepat dari Hunger (1 poin    MVP
                          per 15 detik). Di 0: damage berkala.     

  **Stamina**   TBD       Sprint/dash; drain/regen **[PROPOSED]**       Phase 3
  --------------------------------------------------------------------------------

Semua angka di atas adalah **nilai awal** dan masuk GameConfig.Survival.
Server menghitung dan menyimpan stat; client hanya menampilkan. Stat
disimpan sebagai Attribute di Player atau Humanoid untuk replikasi
sederhana (atau lewat RemoteEvent terukur).

## 6.2 Daftar Resource

  --------------------------------------------------------------------------------------
  **Resource**      **Sumber**       **Kegunaan**       **Stack          **Prioritas**
                                                        \[PROPOSED\]**   
  ----------------- ---------------- ------------------ ---------------- ---------------
  **Wood**          Pohon (Axe)      Crafting,          50               MVP
                                     building, fuel                      

  **Stone**         Batu (Pickaxe)   Crafting, building 50               MVP
                                     tier 2                              

  **Fiber**         Tanaman semak    Tali, bandage,     50               MVP
                                     trap                                

  **Food**          Berburu, buah,   Memulihkan Hunger  10               MVP
                    memasak                                              

  **Water**         Sumber air,      Memulihkan Thirst  5                MVP
                    botol                                                

  **Scrap/Metal**   Scrap pile,      Alat logam,        30               MVP
                    bangkai kapal    building tier 3                     

  **Fuel**          Lokasi tertentu  Komponen Flee,     10               Phase 2
                                     campfire                            

  **Radio Parts**   Ruins, loot      Komponen Flee      5                Phase 2
                    langka                                               

  **Medical         Loot, crafting   Penyembuhan,       10               Phase 2
  Supplies**        lanjut           komponen Flee                       
  --------------------------------------------------------------------------------------

## 6.3 Resource Gathering dan Node

-   **Resource node** adalah Model/Part dengan tag ResourceNode dan
    Attribute (NodeType, Health, MaxHealth).

-   Gathering lewat swing tool atau ProximityPrompt. Server memvalidasi
    jarak (cek Magnitude karakter ke node) dan cooldown. Client tidak
    pernah mengirim \"jumlah yang didapat\".

-   Tier tool menentukan yield dan kecepatan (Axe tier 1 vs 2). Tangan
    kosong boleh mengumpulkan Fiber dan Water saja.

-   **Respawn:** node yang habis diganti visual \"deplete\", lalu pulih
    setelah timer (nilai awal: pohon 5 menit, batu 7 menit, semak 3
    menit) dengan jitter acak. Batas jumlah node aktif per zona dijaga
    di ResourceService agar dunia tidak habis sebelum malam pertama.

-   Anti-farm: batas yield per pemain per menit (soft cap) dan rate
    limit pada event gather.

## 6.4 Inventory

  -------------------------------------------------------------------------
  **Aspek**       **Aturan awal \[PROPOSED\]**
  --------------- ---------------------------------------------------------
  **Kapasitas**   20 slot tas + 5 slot hotbar. Tidak memakai sistem berat
                  agar sederhana.

  **Stacking**    Per item (stackSize di ItemConfig). Item non-stack
                  (senjata, tool) satu per slot dengan durability.

  **Penuh**       Pickup ditolak dengan pesan; resource yang gagal
                  dimasukkan tidak hilang (tetap di node/loot).

  **Authority**   Inventory hidup di server (InventoryService). Client
                  menerima salinan read-only untuk UI.

  **Perubahan**   Semua mutasi lewat satu API (AddItem, RemoveItem,
                  MoveItem) yang atomik dan mencatat log untuk debug
                  exploit.
  -------------------------------------------------------------------------

## 6.5 Crafting

Recipe disimpan sebagai data di RecipeConfig; tidak ada logika
per-recipe di kode. Crafting bisa dilakukan di tangan (recipe dasar)
atau di Workbench (recipe lanjutan). Server memvalidasi bahan, jarak ke
Workbench, dan kapasitas inventory sebelum menukar bahan dengan hasil.

  -----------------------------------------------------------------------------------
  **Hasil**         **Bahan (nilai awal)**  **Stasiun**   **Waktu**   **Prioritas**
  ----------------- ----------------------- ------------- ----------- ---------------
  **Stone Axe**     3 Wood, 2 Stone, 2      Tangan        4 dtk       MVP
                    Fiber                                             

  **Stone Pickaxe** 3 Wood, 3 Stone, 2      Tangan        4 dtk       MVP
                    Fiber                                             

  **Wooden Spear**  4 Wood, 2 Fiber         Tangan        3 dtk       MVP

  **Campfire**      8 Wood, 4 Stone         Tangan        5 dtk       MVP

  **Workbench**     20 Wood, 10 Stone, 6    Tangan        8 dtk       MVP
                    Fiber                                             

  **Claim Flag**    15 Wood, 10 Stone, 5    Workbench     10 dtk      MVP
                    Scrap                                             

  **Metal           4 Wood, 5 Scrap, 2      Workbench     6 dtk       Phase 2
  Axe/Pickaxe**     Fiber                                             

  **Bandage**       3 Fiber, 1 Water        Tangan        3 dtk       Phase 2

  **Melee kuat      3 Wood, 10 Scrap, 4     Workbench     8 dtk       Phase 2
  (mis. Machete)**  Fiber                                             

  **Ranged (Bow) +  6 Wood, 6 Fiber; Arrow: Workbench     8 dtk       Phase 3
  Ammo**            1 Wood, 1 Scrap                                   
  -----------------------------------------------------------------------------------

## 6.6 Rarity

Rarity (Common, Uncommon, Rare) hanya dipakai untuk loot langka dan
komponen extraction. Untuk MVP, cukup field rarity di ItemConfig
(dipakai UI warna border); logika drop berbobot menyusul di Phase 2.

# 7. Inventory dan Full Loot

NIGHTFALL memakai **full loot** **\[DECIDED\]**. Semua yang dibawa
pemain saat mati dijatuhkan dalam Loot Bag. Yang tidak ikut jatuh: isi
storage di base, statistik permanen, serta item premium dan kosmetik.

  ------------------------------------------------------------------------
  **Kategori**         **Saat mati**      **Catatan**
  -------------------- ------------------ --------------------------------
  **Tas, hotbar, item  Jatuh ke Loot Bag  Termasuk tool dan senjata
  yang di-equip**                         (durability tetap).

  **Storage di base**  Tidak jatuh        Tetap rentan pada raid (struktur
                                          bisa dihancurkan; lihat Bab 12).

  **Data akun permanen Tidak jatuh        Disimpan di DataStore.
  (stats)**                               

  **Item premium dan   Tidak jatuh        Tidak masuk inventory sesi; ada
  kosmetik**                              di layer terpisah
                                          (CosmeticService, Phase 3).

  **Flag CTF yang      Jatuh sebagai Flag Dikelola CaptureFlagService (Bab
  dibawa**             (bukan loot)       13).
  ------------------------------------------------------------------------

## 7.1 Loot Bag

-   **Pembuatan:** server membuat Model Loot Bag di posisi kematian,
    mengisi dengan seluruh item, lalu **menghapus** item dari inventory
    pemain dalam satu operasi atomik (hindari duplikasi).

-   **Pickup:** pemain mendekati bag dan menekan interaksi
    (ProximityPrompt). Server memeriksa jarak, kapasitas, dan bahwa bag
    masih ada. Item yang tidak muat tetap di bag.

-   **Despawn:** nilai awal 5 menit **\[PROPOSED\]**; bag kosong dihapus
    segera. Timer di-pause? Tidak; timer tetap berjalan agar dunia tidak
    dipenuhi bag.

-   **Batas:** maksimum bag aktif di server (nilai awal 60); bag tertua
    dihapus jika melebihi dan isinya dikembalikan ke pool event (bukan
    hilang diam-diam; dicatat di log).

-   **Gabung:** dua bag berdekatan (\< 6 stud) boleh digabung untuk
    mengurangi jumlah Instance.

## 7.2 Anti-Exploit Loot

  -----------------------------------------------------------------------
  **Risiko**                **Mitigasi**
  ------------------------- ---------------------------------------------
  **Duplikasi item (dua     Lock per bag di server; pickup diproses satu
  pemain ambil bersamaan)** per satu; item dipindahkan, bukan disalin.

  **Ambil dari jauh**       Cek jarak HumanoidRootPart ke bag; abaikan
                            koordinat dari client.

  **Disconnect saat         Combat tag 30 detik **\[PROPOSED\]**; jika
  bertarung (combat log)**  player leave saat tag aktif, server tetap
                            membuat Loot Bag dari inventory terakhir di
                            PlayerRemoving.

  **Spam pickup**           Rate limit pada Remote; cooldown 0,2 detik.

  **Inventory dimodifikasi  Client tidak punya otoritas; UI hanya cermin.
  client**                  
  -----------------------------------------------------------------------

# 8. Death dan Recruitment System

![Alur kematian dan sistem
recruitment](media/c356e014bbdea7fea42ade2cd0459ae5af171d9b.png "Alur kematian dan sistem recruitment"){width="5.833333333333333in"
height="6.447916666666667in"}

*Gambar 3. Alur kematian dan sistem recruitment*

## 8.1 Kematian karena Monster atau Lingkungan \[DECIDED\]

-   Pemain respawn normal; inventory yang dibawa tetap dijatuhkan (full
    loot).

-   Tidak otomatis kehilangan base.

-   Tidak ada pilihan bergabung dengan musuh. Event ini tidak memicu
    RecruitmentService.

## 8.2 Dikalahkan Pemain Lain \[DECIDED\]

Jika pemain dikalahkan pemain lain (PvP defeat yang valid), ia diberi
dua pilihan:

  -----------------------------------------------------------------------
  **Pilihan**        **Hasil**
  ------------------ ----------------------------------------------------
  **Option 1: Join   Bergabung sukarela dengan tim pengalahnya. Respawn
  the Enemy**        di base tim tersebut. Hak akses mengikuti aturan
                     tim.

  **Option 2: Reject Menolak bergabung. Kehilangan klaim base lama.
  & Rebuild**        Respawn sebagai solo atau membentuk kelompok baru.
                     Harus mencari lokasi base baru.
  -----------------------------------------------------------------------

## 8.3 Aturan Pemain dalam Tim \[DECIDED\]

-   Keputusan bersifat **individual** per pemain.

-   Jika satu anggota menolak, base seluruh tim tidak otomatis hancur.

-   Base tetap milik tim selama masih ada anggota asli yang aktif.

-   Jika seluruh anggota asli bergabung dengan musuh atau meninggalkan
    tim, aturan transfer/release base berlaku (8.5).

## 8.4 Anti-Abuse \[DECIDED\]

  -----------------------------------------------------------------------
  **Kontrol**           **Perilaku**
  --------------------- -------------------------------------------------
  **PvP defeat valid    Killer harus hidup, relasi Hostile (atau
  saja**                Alliance), dan damage terakhir berasal dari PvP
                        dalam window 15 detik **\[PROPOSED\]** (bukan
                        environment).

  **Tidak ada paksaan** Pemain selalu bisa memilih Reject. Timeout
                        pilihan 20 detik **\[PROPOSED\]** = Reject.

  **Cooldown setelah    10 menit **\[PROPOSED\]** sebelum pemain bisa
  recruitment**         direkrut lagi atau berpindah tim lagi.

  **Batas kapasitas**   Tim penuh (4): opsi Join dinonaktifkan; pemain
                        boleh Reject atau membuat Temporary Alliance
                        dengan pengalahnya.

  **Farm kill /         Pasangan killer--victim yang sama: recruitment
  boosting**            hanya sekali per sesi; kill berulang tidak
                        menambah stats permanen.
  -----------------------------------------------------------------------

## 8.5 Transfer dan Release Base

  -----------------------------------------------------------------------
  **PROPOSED** Ketika seluruh anggota asli sebuah grup bergabung dengan
  musuh atau meninggalkan tim: **Release**. Klaim dilepas, flag base
  dihapus, dan struktur tetap berdiri tetapi mengalami decay 25% HP awal
  serta bisa diklaim kembali oleh siapa pun dengan Claim Flag baru dalam
  radius klaim. Alternatif (ditolak sementara): transfer otomatis kepada
  pemenang, karena mudah dieksploitasi (base-snowball) dan membuat
  Surrender Victory terlalu menguntungkan. Konsekuensi Release: ada jeda
  \"perebutan\" yang menambah drama dan tidak menimbun keuntungan
  otomatis.

  -----------------------------------------------------------------------

# 9. Base Claiming dan Building

Base tidak diberikan otomatis **\[DECIDED\]**. Pemain atau tim harus
menemukan lokasi yang cocok dan mengklaimnya dengan **Claim Flag**
(alias Claim Beacon).

## 9.1 Aturan Klaim

  -----------------------------------------------------------------------
  **Aturan**     **Detail**
  -------------- --------------------------------------------------------
  **Jumlah       Satu base utama per Permanent Team; pemain Solo boleh
  base**         punya base sendiri **\[DECIDED\]**.

  **Jarak        Tidak boleh terlalu dekat dengan base lain; nilai awal
  minimum**      120 stud antar-flag **\[PROPOSED\]**.

  **Area         Gathering Point, pantai spawn, extraction point, capture
  terlarang**    point, kaki jembatan/ruins penting (ditandai
                 NoBuildZone).

  **Radius       Nilai awal 60 stud dari flag **\[PROPOSED\]**. Building
  klaim**        hanya boleh di dalam radius.

  **Validasi**   Server: Claim Flag ada di inventory, posisi valid
                 (raycast ke tanah, kemiringan, bukan air), tidak di
                 NoBuildZone, jarak OK, grup belum punya base.

  **Pemilik**    BaseData.ownerGroupId; permission per anggota (Owner,
                 Builder, Access).
  -----------------------------------------------------------------------

## 9.2 Modular Building System

  -------------------------------------------------------------------------------
  **Piece**        **Fungsi**                 **HP awal (tier     **Prioritas**
                                              kayu)               
                                              \[PROPOSED\]**      
  ---------------- -------------------------- ------------------- ---------------
  **Foundation**   Dasar; menentukan grid.    300                 MVP

  **Wall**         Dinding.                   250                 MVP

  **Door**         Akses (kunci sederhana     150                 MVP
                   sesuai permission).                            

  **Window**       Celah pandang/tembak.      120                 Phase 3

  **Roof**         Atap; menutup ruang.       200                 MVP

  **Floor atas**   Lantai untuk bangunan      200                 Phase 3
                   bertingkat.

  **Stairs**       Menghubungkan dua lantai.  180                 Phase 3

  **Fence**        Pagar pertahanan.          120                 Phase 3

  **Storage**      Peti penyimpanan base.     150                 MVP

  **Campfire**     Masak, penerangan, hangat. 80                  MVP

  **Workbench**    Crafting lanjutan.         200                 MVP

  **Watchtower**   Pos pengintai.             400                 Phase 3

  **Turret**       Pertahanan otomatis        Configurable        Phase 3
                   berbasis amunisi.

  **Trap**         Jebakan damage/pelambat.   60                  Phase 3
  -------------------------------------------------------------------------------

**Rencana Advanced Building Phase 3 \[PROPOSED\]:** bangunan dapat diperluas
secara vertikal memakai lantai atas dan layer/elevasi grid, dengan tangga yang
menghubungkan level. Watchtower dibangun dari fondasi, lantai, dan akses yang
mematuhi validasi normal. Turret adalah senjata pertahanan server-authoritative;
prototipe awal direkomendasikan hanya menarget monster hostile saat Raid Active,
memakai amunisi, dan tidak menembak pemain. Target turret, biaya, damage,
cooldown, batas lantai, serta detail support wajib ditetapkan lewat config dan
playtest. Window, Fence, Trap, Storage, dan Repair masuk daftar piece lanjutan;
tidak semuanya otomatis menjadi bagian rilis pertama.

## 9.3 Placement, Grid, dan Kesehatan

-   **Snap-to-grid:** ukuran sel 8 × 8 stud **\[PROPOSED\]**. Piece
    tersambung lewat socket/attachment (Attachment dengan nama SnapN,
    SnapE, dst.).

-   **Preview di client** (ghost model hijau/merah) agar terasa
    responsif; **keputusan akhir di server**: cek ownership, jarak,
    tumpang tindih (workspace:GetPartBoundsInBox dengan OverlapParams),
    radius klaim, bahan, dan batas piece per base (nilai awal 400).

-   **Building health:** tiap piece punya Health (Attribute). Damage
    struktur hanya dari sumber valid dan hanya di Raid Active (Bab 12).

-   **Destruction:** piece hancur menghapus piece yang bergantung
    (support check sederhana: foundation hancur → wall di atasnya
    runtuh) **\[PROPOSED\]**; debris visual tidak memengaruhi gameplay.

-   **Permissions:** Owner (semua), Builder (bangun/bongkar), Access
    (pintu dan storage), None. Diatur di BaseService dan diterapkan oleh
    BuildingService dan StorageService.

# 10. Day dan Night Cycle

PhaseService menjalankan siklus empat fase **\[DECIDED\]**. Semua durasi
diambil dari GameConfig.Phases dan bisa diubah tanpa menyentuh kode
sistem lain.

![Siklus fase Day /
Night](media/f1371a8ba0752680e1cef14766558614b3423ff1.png "Siklus fase Day / Night"){width="6.25in"
height="1.1979166666666667in"}

*Gambar 4. Siklus fase Day / Night*

  ------------------------------------------------------------------------------
  **Fase**        **Durasi   **Monster**    **PvP**     **Raid     **Catatan**
                  awal**                                base**     
  --------------- ---------- -------------- ----------- ---------- -------------
  **Day**         1,5 menit  Hewan liar     Aktif (open Tidak      Persiapan dan
                               saja           PvP)        aktif      eksplorasi.

  **Night         0,5 menit  Mulai spawn    Aktif       Belum      Peringatan
  Preparation**              bertahap                   aktif      malam; pemain
                                                                   kembali ke
                                                                   base.

  **Raid Active** 2 menit    Spawn penuh,   Aktif       Aktif      Objective
                             agresif                               PvP, CTF,
                                                                   raid.

  **Night         0,5 menit  Despawn        Aktif       Berakhir   Night Report
  Ending**                   bertahap saat              di awal    dibuat di
                             fajar                      fase       akhir fase.
  ------------------------------------------------------------------------------

Satu siklus penuh ≈ 4,5 menit. Dengan sesi 90--120 menit, jumlah
malam per sesi ≈ 20--27.

## 10.1 Implementasi Waktu

-   Server memegang **state fase** (phaseName, phaseStartServerTime,
    phaseDuration, nightNumber) dan menyiarkannya ke client sebagai
    Attribute pada Workspace atau lewat RemoteEvent saat fase berganti.

-   Client menginterpolasi Lighting.ClockTime, atmosfer, dan musik
    secara lokal berdasarkan waktu server
    (workspace:GetServerTimeNow()); tidak perlu replikasi per frame.

-   Layanan lain berlangganan sinyal internal PhaseService.PhaseChanged
    (BindableEvent/signal sederhana) untuk mengaktifkan monster,
    mengunci raid, dan mencatat Night Record.

-   Nilai ClockTime tiap fase (mis. Day 6→18, Prep 18→20, Raid 20→4,
    Ending 4→6) disimpan di config visual, terpisah dari durasi
    gameplay.

  -----------------------------------------------------------------------
  **CATATAN** Waktu game pada dasarnya adalah timer; jangan menurunkan
  logika gameplay dari ClockTime. Gunakan timer server untuk keputusan,
  ClockTime hanya untuk visual.

  -----------------------------------------------------------------------

# 11. Monster dan Wildlife

  ----------------------------------------------------------------------------------
  **NPC**     **Peran**      **Aktif**   **Perilaku ringkas**        **Prioritas**
  ----------- -------------- ----------- --------------------------- ---------------
  **Wild      Hewan liar /   Siang       Netral; menyerang bila      MVP
  Boar**      sumber Food                diserang atau didekati      
                                         terlalu dekat. Drop Food.   

  **Night     Monster malam  Malam       Memburu pemain terdekat;    MVP
  Stalker**   utama                      cepat, damage sedang;       
                                         menghindari cahaya kuat     
                                         **\[PROPOSED\]**.           

  **Base      Monster        Raid Active Lambat dan tangguh;         Phase 3
  Brute**     pengepung                  menargetkan struktur base.  
  ----------------------------------------------------------------------------------

## 11.1 Statistik Awal (nilai awal, configurable)

  -------------------------------------------------------------------------------
  **NPC**        **HP**    **Damage**    **Speed**   **Detection**   **Leash**
  -------------- --------- ------------- ----------- --------------- ------------
  **Wild Boar**  60        12            16          30 stud         60 stud

  **Night        120       18            20          70 stud         150 stud
  Stalker**                                                          

  **Base Brute** 600       40 (struktur  10          90 stud         200 stud
                           ×2)                                       
  -------------------------------------------------------------------------------

## 11.2 AI State Machine \[DECIDED\]

Alur: **Idle → Patrol → Detect → Chase → Attack → Search → Return**.

  --------------------------------------------------------------------------
  **State**    **Perilaku**                       **Transisi keluar**
  ------------ ---------------------------------- --------------------------
  **Idle**     Diam beberapa detik di titik asal. Timer habis → Patrol;
                                                  pemain terdeteksi →
                                                  Detect.

  **Patrol**   Berjalan ke waypoint acak di       Terdeteksi → Detect;
               radius home.                       selesai → Idle.

  **Detect**   Verifikasi target (jarak + line of Valid → Chase; gagal →
               sight raycast + tidak dalam safe   Patrol.
               zone). Jeda reaksi singkat.        

  **Chase**    Mengejar via pathfinding; hitung   Dalam jangkauan → Attack;
               ulang path berkala.                target hilang → Search;
                                                  melewati leash → Return.

  **Attack**   Serang dengan cooldown; hitung     Target keluar jangkauan →
               damage di server.                  Chase; mati → Search; HP
                                                  rendah (opsional) →
                                                  Return.

  **Search**   Menuju lokasi terakhir target      Target terlihat → Detect;
               terlihat selama N detik.           timeout → Return.

  **Return**   Kembali ke titik asal (abaikan     Tiba → Idle. Pulih HP
               target baru sampai tiba atau       perlahan.
               sebagian).                         
  --------------------------------------------------------------------------

## 11.3 Pathfinding, Aggro, Damage

-   **Pathfinding:** PathfindingService:CreatePath dengan
    AgentRadius/AgentHeight/AgentCanJump sesuai ukuran model. Hitung
    ulang path tiap 0,5--1 detik saat Chase (bukan tiap frame). Jika
    path gagal, fallback Humanoid:MoveTo langsung ke target.

-   **Aggro:** target terpilih berdasarkan jarak dan threat (damage yang
    diberikan ke monster). Monster melepaskan target jika melewati
    leash, target mati, atau masuk zona aman.

-   **Damage:** monster menyerang lewat hitbox sederhana (overlap
    sphere/raycast di server). Damage ke pemain diproses CombatService
    sehingga satu aturan (armor, protection) berlaku untuk semua sumber.

-   **Network ownership:** SetNetworkOwner(nil) pada NPC agar fisika
    dihitung server dan sulit dimanipulasi.

## 11.4 Spawn, Despawn, dan Performa

  -----------------------------------------------------------------------
  **Topik**     **Aturan**
  ------------- ---------------------------------------------------------
  **Spawn**     Titik spawn terdaftar per zona. Spawn hanya di luar
                pandangan pemain (jarak min. 60 stud, tanpa line of
                sight) dan di luar NoSpawnZone (dekat base, Gathering
                Point).

  **Budget**    Batas total monster aktif (nilai awal 30) dan per pemain
                (maks 4 dalam radius 120 stud) agar server tidak
                kewalahan dan tidak tak adil.

  **Despawn**   Saat Night Ending, monster berjalan menjauh lalu dihapus.
                Monster yang jauh (\> 300 stud dari pemain mana pun)
                dihapus lebih awal.

  **Tick AI**   Loop terpusat 10 Hz di MonsterService (bukan Script per
                monster). Monster dibagi menjadi batch yang di-update
                bergantian.

  **Model       Reuse model yang despawn untuk mengurangi biaya Instance.
  pooling**     

  **Skala**     Profiling dengan MicroProfiler dan Stats sebelum
                menaikkan batas (Bab 24).
  -----------------------------------------------------------------------

# 12. PvP dan Raid

NIGHTFALL memakai **open PvP** **\[DECIDED\]**: pemain bisa menyerang
pemain lain kapan pun di luar zona aman, sesuai relasi (Bab 4). **Raid
terhadap base hanya aktif pada malam hari** **\[DECIDED\]**, yaitu pada
fase Raid Active.

## 12.1 Combat Dasar

-   MVP: melee. Hit detection dilakukan **di server** (raycast/overlap
    dari posisi karakter pada saat serangan), dengan cooldown dan
    validasi jangkauan. Client hanya meminta \"ayunkan\"; server
    memutuskan kena atau tidak.

-   Damage = base damage senjata × pengali (headshot tidak untuk MVP) −
    reduksi; semuanya dari CombatConfig.

-   Ranged (Bow/Ammunition) masuk Phase 3 karena memerlukan lag
    compensation sederhana dan penanganan projectile.

## 12.2 Perlindungan Pemain

  ---------------------------------------------------------------------------------
  **Mekanisme**            **Aturan \[PROPOSED\]**      **Alasan dan konsekuensi**
  ------------------------ ---------------------------- ---------------------------
  **Respawn protection**   10 detik kebal; berakhir     Mengurangi spawn camping;
                           lebih awal jika pemain       tidak boleh jadi exploit
                           menyerang atau memakai item  invulnerability.
                           agresif.                     

  **Anti-spawn-camping**   Titik respawn dipilih        Menjaga pemain yang kalah
                           minimal 80 stud dari         tetap bisa bermain; membuat
                           pembunuh dan dari grup       respawn tidak sepenuhnya
                           Hostile terdekat; titik      dapat diprediksi.
                           respawn acak di zona aman    
                           tim.                         

  **Penalti spawn kill**   Membunuh pemain yang baru    Mencegah farming statistik.
                           respawn berulang kali dari   
                           jarak dekat base-nya tidak   
                           menambah stats permanen      
                           setelah 2 kali.              

  **Offline raid           Jika seluruh anggota grup    Melindungi pemain yang
  protection**             offline \> 3 menit: damage   disconnect tanpa membuat
                           struktur ×0,25 dan storage   base abadi (sesi di-wipe
                           tidak bisa dijarah; flag     berkala).
                           tidak bisa diambil.          

  **Combat tag**           30 detik setelah             Mencegah logout untuk
                           memberi/menerima damage PvP. kabur; loot tetap
                                                        dijatuhkan.
  ---------------------------------------------------------------------------------

## 12.3 Raid dan Struktur

  -----------------------------------------------------------------------
  **Topik**          **Desain**
  ------------------ ----------------------------------------------------
  **Damage terhadap  Hanya aktif pada Raid Active. Senjata melee memberi
  struktur**         damage struktur rendah (×0,3); alat penghancur
                     (Phase 3: Breach Charge/Battering ram) lebih
                     efektif.

  **Raid warning**   Banner global di akhir Night Preparation (\"Raid
                     dimulai dalam 30 dtk\"); notifikasi khusus untuk
                     pemilik base saat struktur mereka diserang
                     (rate-limited agar tidak spam).

  **Base defense**   Dinding berlapis, pintu, watchtower, trap (Phase 3),
                     dan pemain bertahan. Material lebih tinggi (tier) =
                     HP lebih besar.

  **Loot risk**      Storage di base aman sampai pieces penyimpannya
                     dihancurkan; saat hancur, isi jatuh sebagai Loot
                     Bag.

  **Akhir raid**     Pada Night Ending, damage struktur dimatikan;
                     struktur yang sudah rusak tidak otomatis pulih
                     (perbaikan lewat Workbench/hammer **\[PROPOSED\]**).
  -----------------------------------------------------------------------

# 13. Victory System

NIGHTFALL memiliki **tiga jalur kemenangan** yang dapat terjadi
bersamaan untuk kelompok berbeda dalam satu sesi: Flee the Island,
Capture the Flag, dan Surrender Victory. Tidak ada satu pun yang
otomatis mengakhiri seluruh server **\[DECIDED\]**.

## 13.1 Flee the Island

Kelompok mengumpulkan komponen, mengaktifkan **Extraction Point**, lalu
bertahan hingga timer selesai.

![Alur Flee the
Island](media/0fe73180f37313feddaea972d10c04cba4ec91bd.png "Alur Flee the Island"){width="3.9583333333333335in"
height="6.364583333333333in"}

*Gambar 5. Alur Flee the Island*

### Komponen yang dibutuhkan

  -------------------------------------------------------------------------
  **Komponen**      **Group Extraction   **Solo         **Sumber
                    (min. 2 peserta)**   Extraction**   \[PROPOSED\]**
  ----------------- -------------------- -------------- -------------------
  **Fuel Canister** 2                    4              Shipwreck, loot

  **Signal Flare**  1                    2              Crafting (Fuel +
                                                        Fiber)

  **Radio Part**    2                    4              Ruins, loot langka

  **Medical         1                    2              Loot, crafting
  Supply**                                              lanjut

  **Navigation      1                    2              Crafting di
  Device**                                              Workbench

  **Waktu           4 menit              6 menit        --
  bertahan**                                            
  -------------------------------------------------------------------------

Angka di atas adalah nilai awal (**\[PROPOSED\]**) yang harus di-tuning
lewat playtest. Tujuan desain: Solo Extraction **sulit tapi mungkin**;
bahan ≈1,75--2× dan waktu 1,5× dibanding Group, tanpa bantuan rekan.

### Aturan Extraction

-   **Aktivasi:** pemain berinteraksi dengan Extraction Terminal. Server
    memeriksa bahwa komponen ada di inventory (atau disetor peserta
    manifest), jarak, dan tidak ada extraction lain aktif di terminal
    itu.

-   **Pengumuman server:** seluruh pemain mendapat notifikasi, marker
    lokasi, dan countdown **\[DECIDED\]**.

-   **Intervensi:** grup lain boleh menyerang peserta, merebut zona, dan
    mengganggu. Zona extraction memiliki radius; peserta harus tetap di
    dalamnya.

-   **Group Extraction:** minimal 2 pemain harus ikut dan berada di zona
    saat timer selesai. Peserta boleh dari Permanent Team yang sama atau
    dari Alliance yang aktif saat aktivasi **\[PROPOSED\]**.

-   **Solo Extraction:** satu pemain, bahan lebih banyak, waktu lebih
    lama.

-   **Gagal:** semua peserta mati atau zona direbut/ditinggalkan →
    extraction batal; sebagian komponen (50%) jatuh sebagai Loot Bag di
    terminal; terminal cooldown 3 menit **\[PROPOSED\]**.

-   **Sukses:** peserta yang hidup di zona saat timer habis mendapat
    **Flee Victory** dan keluar dari sesi (menjadi spectator/menunggu di
    Gathering Point).

  -----------------------------------------------------------------------
  **PERHATIAN** Flee TIDAK mengakhiri sesi server. Tim lain tetap bisa
  melanjutkan permainan dan menang lewat CTF atau Surrender.
  ExtractionService hanya melaporkan hasil ke VictoryService; hanya
  SessionService yang boleh mengakhiri sesi.

  -----------------------------------------------------------------------

## 13.2 Capture the Flag (CTF)

Setiap base memiliki bendera. Kelompok (termasuk pemain solo) dapat
mencuri bendera lawan dan membawanya ke Capture Point.

![Alur Capture the
Flag](media/53cb33b2866da4842249ec7e66060898412c8ce7.png "Alur Capture the Flag"){width="4.166666666666667in"
height="4.104166666666667in"}

*Gambar 6. Alur Capture the Flag*

  --------------------------------------------------------------------------
  **Aturan**        **Detail**
  ----------------- --------------------------------------------------------
  **Kepemilikan**   Flag tercipta saat base diklaim (FlagData). Group tanpa
                    base tidak punya flag, sehingga tidak bisa jadi target
                    CTF.

  **Waktu**         Flag hanya dapat diambil pada Raid Active
                    **\[PROPOSED\]** agar konsisten dengan aturan raid
                    malam. Flag yang masih dibawa saat Night Ending kembali
                    otomatis.

  **Pengambilan**   Server memvalidasi jarak, relasi Hostile (atau
                    Alliance), dan flag sedang \"home\".

  **Flag carrier**  Movement penalty (kecepatan −25%), tidak bisa
                    sprint/berkendara/membangun; marker terlihat bagi semua
                    \[DECIDED: penalty ada; angka PROPOSED\].

  **Jatuh dan       Carrier mati → flag jatuh di lokasi; defender yang
  return**          menyentuh = return instan; auto-return 60 detik.

  **Capture Point** Titik netral di peta (2--3 titik, MVP-lanjutan 1)
                    **\[PROPOSED\]**. Server memvalidasi carrier ada di zona
                    selama 3 detik.

  **Hasil**         Penyerang: **CTF Victory** atas kelompok target; target:
                    **Defeat**. Kelompok lain tetap bermain **\[DECIDED\]**.
                    Pemain solo juga bisa CTF **\[DECIDED\]**.
  --------------------------------------------------------------------------

  -----------------------------------------------------------------------
  **PROPOSED** Status kelompok yang Defeat: anggotanya kehilangan klaim
  base (diterapkan Release, 8.5), menjadi Solo, dan boleh bermain lagi
  (rebuild), tetapi tidak lagi dapat menjadi target CTF untuk base yang
  sama. Konsekuensi: pemain yang kalah tidak dikeluarkan dari sesi,
  menjaga keterlibatan, tetapi harus diberi pemulihan agar tidak frustasi
  (mis. starter kit kecil).

  -----------------------------------------------------------------------

## 13.3 Surrender Victory

Surrender Victory tercapai bila **semua anggota aktif satu grup lawan**
memilih Join pada grup pemenang **\[DECIDED\]**. Satu kelompok lawan
yang ditaklukkan sudah cukup; tidak perlu seluruh server menyerah.

![Alur Surrender
Victory](media/ac165966460d952f98a7a1a904c7575e8110c468.png "Alur Surrender Victory"){width="4.479166666666667in"
height="4.125in"}

*Gambar 7. Alur Surrender Victory*

-   Sistem membedakan dengan tegas **Join** dan **Reject & Rebuild**
    (field choice di RecruitmentRecord).

-   \"Anggota aktif\" = anggota asli grup target yang masih terhubung
    dan belum meninggalkan grup. Anggota yang disconnect lebih dari 3
    menit tidak menghalangi Surrender **\[PROPOSED\]**.

-   Jika sebagian Reject, grup target tetap ada (sisanya jadi Solo/grup
    baru) dan **tidak** terjadi Surrender Victory.

-   Setelah Surrender Victory: base target mengikuti aturan Release
    (8.5); anggota yang Join menjadi bagian grup pemenang dan
    menghormati batas kapasitas tim.

## 13.4 Victory Summary

VictoryService menyimpan daftar kemenangan sesi. Contoh pada satu sesi:

  ----------------------------------------------------------------------------
  **\#**   **Pemenang**         **Jenis**        **Target**     **Waktu**
  -------- -------------------- ---------------- -------------- --------------
  1        Alpha (3 pemain)     Flee Victory     --             Night 2, 34:10

  2        Bravo (Solo)         CTF Victory      Charlie        Night 3, 61:45

  3        Delta (2 pemain)     Surrender        Echo           Night 4, 88:02
                                Victory                         
  ----------------------------------------------------------------------------

-   Tiap kemenangan dicatat sebagai record dengan type, winnerGroupId,
    targetGroupId (jika ada), nightNumber, sessionTime, dan daftar
    playerIds.

-   Pada setiap kemenangan: banner ke semua pemain dan update stats
    permanen penerima.

-   Di akhir sesi: layar **Victory Summary** menampilkan semua record,
    peringkat opsional, dan Night Report terakhir.

# 14. Session dan Wipe System

Sesi berlangsung sekitar 90--120 menit sebagai rancangan awal
**\[DECIDED\]**. SessionService memiliki state machine sesi.

  ----------------------------------------------------------------------------
  **State**       **Deskripsi**                         **Transisi**
  --------------- ------------------------------------- ----------------------
  **Lobby**       Gathering Point; formasi grup.        Min. pemain/timer →
                                                        Starting.

  **Starting**    Kunci grup, alokasi spawn,            Selesai → InSession.
                  inisialisasi dunia.                   

  **InSession**   Gameplay penuh; fase siang/malam      Waktu habis, sisa grup
                  berjalan.                             ≤ 1, atau admin →
                                                        Ending.

  **Ending**      Tampilkan Victory Summary dan Night   Selesai → Wipe.
                  Report akhir; simpan stats.           

  **Wipe**        Bersihkan state sesi.                 Selesai → Lobby.
  ----------------------------------------------------------------------------

## 14.1 Data Sesi

  -----------------------------------------------------------------------
  **Data**               **Isi**
  ---------------------- ------------------------------------------------
  **Session ID**         GUID (HttpService:GenerateGUID).

  **Day Number / Night   Dihitung PhaseService.
  Number**               

  **Player list, Groups, Membership dan relasi.
  Alliances**            

  **Bases**              Klaim, struktur, flag.

  **Resource state**     Node aktif/habis, loot bag, hewan, monster.

  **Objective state**    Extraction, flag, Victory records.
  -----------------------------------------------------------------------

## 14.2 Aturan Wipe

+-----------------------------------+-----------------------------------+
| **Dihapus saat sesi selesai       | **Tetap (data permanen)**         |
| \[DECIDED\]**                     |                                   |
+===================================+===================================+
| Inventory sesi                    | Permanent Player Statistics       |
|                                   |                                   |
| Base dan seluruh struktur         | Kosmetik dan item premium (bila   |
|                                   | ada)                              |
| Resource di-reset                 |                                   |
|                                   | Pengaturan pemain                 |
| Group dan Alliance                |                                   |
|                                   |                                   |
| Loot Bag, monster, hewan          |                                   |
|                                   |                                   |
| Status objective                  |                                   |
+-----------------------------------+-----------------------------------+

## 14.3 Akhir Sesi dan Reconnect

-   **Kondisi akhir** **\[PROPOSED\]**: (a) timer maksimum (120
    menit); (b) hanya satu grup aktif tersisa; (c) tidak ada pemain.

-   **Reconnect:** pemain yang disconnect disimpan di SessionData (key
    UserId) selama 5 menit **\[PROPOSED\]**; jika kembali, state
    dipulihkan. Jika tidak, inventory dijatuhkan lewat Loot Bag (combat
    tag) atau tetap di storage base.

-   **Wipe aman:** operasi wipe dijalankan terurut: (1) bekukan
    input, (2) simpan stats, (3) hapus Workspace.Runtime, (4) reset
    terrain/world state, (5) reset service in-memory, (6) kembali ke
    Lobby.

# 15. Night Record dan Statistik Permanen

## 15.1 Night Record \[DECIDED\]

Setiap malam dicatat oleh NightRecordService. Saat Night Ending
berakhir, **Night Report** dikirim ke semua pemain.

  -----------------------------------------------------------------------
  **Field**                 **Keterangan**
  ------------------------- ---------------------------------------------
  **nightNumber**           Nomor malam sesi.

  **nightsSurvived (per     Bertahan sampai Night Ending.
  pemain)**                 

  **playerDeaths**          Total kematian (pemisahan PvP vs monster vs
                            lingkungan).

  **monsterKills**          Monster terbunuh.

  **basesRaided /           Base diserang berhasil / bertahan.
  basesDefended**           

  **successfulEscapes**     Flee sukses malam itu.

  **playersDefeated**       Kemenangan PvP.

  **resourcesGathered**     Total resource.
  -----------------------------------------------------------------------

## 15.2 Permanent Player Statistics \[DECIDED\]

  ------------------------------------------------------------------------
  **Statistik**        **Dinaikkan saat**           **Catatan**
  -------------------- ---------------------------- ----------------------
  **Nights Survived**  Pemain hidup di akhir Night  Tidak naik jika sudah
                       Ending.                      Flee atau mati di
                                                    malam itu.

  **Successful         Flee Victory.                Per peserta.
  Escapes**                                         

  **CTF Victories**    CTF Victory.                 Per anggota kelompok
                                                    penyerang.

  **Surrender          Surrender Victory.           Per anggota grup
  Victories**                                       pemenang.

  **Players Defeated** PvP defeat valid.            Pembatas farm (8.4).

  **Times              Memilih Join the Enemy.      --
  Surrendered**                                     

  **Total Deaths**     Setiap kematian.             --

  **Total Resources    Setiap resource valid.       Diakumulasi di memori,
  Gathered**                                        ditulis saat save.
  ------------------------------------------------------------------------

## 15.3 Penyimpanan dengan DataStoreService

-   Gunakan DataStoreService:GetDataStore(\"PlayerLifetimeStats_v1\")
    dengan key \"Player\_\" .. userId.

-   Baca saat PlayerAdded lewat UpdateAsync/GetAsync dalam pcall dengan
    retry dan backoff; jika gagal, pemain tetap bermain dengan statistik
    \"tidak tersimpan\" dan **tidak boleh menimpa** data lama dengan
    default.

-   Tulis dengan UpdateAsync (transform function yang menggabungkan
    nilai sesi dengan data tersimpan) saat PlayerRemoving, setiap
    beberapa menit (autosave), saat akhir sesi, dan di game:BindToClose.

-   Sertakan schemaVersion untuk migrasi data.

-   Aktifkan \"Enable Studio Access to API Services\" di Game Settings
    agar DataStore bisa diuji di Studio (periksa dokumentasi terbaru di
    Creator Hub).

-   Statistik hanya diubah oleh server dari event tervalidasi; tidak ada
    Remote untuk menulis stats.

# 16. UI/UX

UI dibuat dengan ScreenGui di StarterGui dan dikontrol oleh Controller
di client. Semua panel harus dapat dipakai di mobile (tombol besar, area
sentuh ≥ 44 px) dan memakai UIScale/UIAspectRatioConstraint. Warna tidak
boleh menjadi satu-satunya pembeda (tambahkan ikon/pola untuk
aksesibilitas).

  ------------------------------------------------------------------------------
  **Layar**       **Isi utama**                  **Pemicu**      **Prioritas**
  --------------- ------------------------------ --------------- ---------------
  **HUD**         Health/Hunger/Thirst, hotbar,  Selalu          MVP
                  kompas/marker, fase & timer,                   
                  notifikasi.                                    

  **Inventory**   Grid tas, equip, drop, detail  Tombol Tab/ikon MVP
                  item.                                          

  **Crafting      Daftar recipe, kebutuhan       Dekat Workbench MVP
  menu**          bahan, tombol Craft, status    / tombol        
                  stasiun.                                       

  **Building      Pilih piece, preview ghost,    Equip           MVP
  menu**          status valid/invalid.          Hammer/mode     
                                                 build           

  **Team UI**     Roster tim, permission base,   Panel sosial    MVP
                  undang/kick.                                   

  **Alliance UI** Invite, accept/decline, daftar Panel sosial    Phase 2
                  sekutu, leave.                                 

  **Objective     Daftar objective: Flee, CTF,   Panel objective Phase 2
  UI**            Surrender; progres komponen.                   

  **Extraction    Countdown, status zona,        Terminal /      Phase 2
  UI**            peserta, komponen.             broadcast       

  **CTF UI**      Status flag, marker, carrier   Raid Active     Phase 2
                  penalty.                                       

  **Death         Penyebab kematian, timer       Saat mati       MVP (dasar) /
  screen**        respawn, pilihan Join/Reject.                  Phase 2
                                                                 (recruit)

  **Night         Ringkasan malam tim dan        Night Ending    Phase 2
  Report**        server.                                        

  **Victory       Victory Summary dan hasil      Akhir sesi      Phase 2
  screen**        sesi.                                          
  ------------------------------------------------------------------------------

# 17. Monetisasi

  -----------------------------------------------------------------------
  **PROPOSED** Monetisasi umum ditunda sampai core loop stabil dan ada pemain.
  **Revisi keputusan 16 Desember 2026:** unlock dan upgrade Class boleh dibeli
  dengan Robux atau diperoleh dengan grinding Coins; Class memberi modifier
  gameplay dan ini merupakan pengecualian yang disengaja terhadap prinsip
  non-pay-to-win sebelumnya. Class dan level yang sama tetap harus bisa diperoleh
  tanpa Robux. Perubahan ini tidak berarti resource, senjata, revive, atau
  keunggulan gameplay lain otomatis boleh dijual. Harga, kecepatan grinding, dan
  dampak class perlu diukur serta dijelaskan sebelum pembelian. Item premium dan
  kosmetik **tidak pernah jatuh** saat mati **\[DECIDED\]**, sehingga disimpan di
  layer terpisah dari inventory sesi.

  -----------------------------------------------------------------------

-   **Game Pass** (sekali bayar): paket kosmetik, supporter badge.

-   **Developer Product** (berulang): skin/emote individual serta unlock atau
    upgrade Class melalui Robux.

-   Pembelian Class memberi progression gameplay, tetapi class/level yang sama
    tersedia melalui grinding; tampilkan modifier, harga, dan syaratnya
    sebelum pembelian. Keputusan ini tidak mengubah aturan resource atau
    senjata berbayar; monetisasi revive belum diputuskan.

-   Pembelian diverifikasi server lewat MarketplaceService
    (ProcessReceipt untuk Developer Product).

-   Periksa kebijakan Roblox tentang item acak berbayar dan iklan
    sebelum merilis fitur monetisasi.

# 18. Daftar Asset Lengkap

Daftar ini mengelompokkan seluruh aset yang perlu disiapkan.
**Prioritas:** MVP (dibutuhkan loop inti), Phase 2 (fitur lanjutan),
Phase 3 (polish/ekspansi). **Sumber:** Create (dibuat sendiri), Toolbox
(aset gratis Creator Store; periksa lisensi dan kualitas), Marketplace
(beli/aset berlisensi), Custom (dipesan/dibuat khusus).

  -----------------------------------------------------------------------
  **CATATAN** Jangan menunggu aset final untuk mulai membangun sistem.
  **Placeholder** (Part abu-abu, suara bawaan, UI kotak sederhana) boleh
  dipakai sampai Milestone 17--19. Aset yang paling aman ditunda: audio
  final, VFX, animasi khusus, branding (kecuali ikon dummy untuk
  pengujian). Aset yang tidak boleh ditunda: ukuran/skala model modular
  (grid building) dan nama Attachment snap, karena memengaruhi kode.

  -----------------------------------------------------------------------

## 18.1 Environment

  -----------------------------------------------------------------------------------------------------------------------------
  **Asset Name**  **Category**   **Purpose**         **Priority**   **Source**           **Dependencies**     **Notes**
  --------------- -------------- ------------------- -------------- -------------------- -------------------- -----------------
  **Terrain       Environment    Lantai dunia dan    MVP            Create               Terrain Editor       Sculpt kasar dulu
  pulau**                        laut.                                                                        (graybox).

  **Island        Environment    Bentuk pulau, zona. MVP            Create               Terrain, zona        Gunakan blockout;
  layout**                                                                                                    finalisasi
                                                                                                              setelah playtest.

  **Beach**       Environment    Spawn awal, air,    MVP            Create               Terrain              Material Sand;
                                 scrap.                                                                       Water terrain.

  **Forest**      Environment    Kayu, buruan.       MVP            Create + Toolbox     Tree model           Placeholder pohon
                                                                                                              dulu.

  **Rocks**       Environment    Batu dekoratif dan  MVP            Toolbox/Create       --                   Pisahkan dekor vs
                                 node.                                                                        resource node.

  **Trees         Environment    Dekor dan node      MVP            Toolbox/Create       Resource Node        2--3 variasi
  (variasi)**                    kayu.                                                                        cukup MVP.

  **Bushes**      Environment    Dekor/Fiber.        MVP            Toolbox              --                   --

  **Caves**       Environment    Zona risiko tinggi. Phase 3        Create               Terrain carve        Hati-hati
                                                                                                              performa.

  **Ruins**       Environment    Loot                Phase 2        Create/Marketplace   Loot table           --
                                 langka/objective.                                                            

  **Shipwreck**   Environment    Scrap/Fuel.         Phase 2        Create               Loot table           Landmark
                                                                                                              navigasi.

  **Resource      Environment    Zona resource.      MVP            Create               Resource node, zona  Data zona di
  areas**                                                                                                     config.

  **Gathering     Environment    Lobby dan formasi.  MVP            Create               UI formasi           Zona aman.
  Point**                                                                                                     

  **Extraction    Environment    Terminal dan zona   Phase 2        Create               ExtractionService    Landmark besar.
  Point**                        Flee.                                                                        

  **Capture       Environment    Zona setor flag.    Phase 2        Create               CaptureFlagService   2--3 titik.
  Point**                                                                                                     
  -----------------------------------------------------------------------------------------------------------------------------

## 18.2 Base Building

  -----------------------------------------------------------------------------------------------------------------------
  **Asset Name**   **Category**   **Purpose**      **Priority**   **Source**       **Dependencies**     **Notes**
  ---------------- -------------- ---------------- -------------- ---------------- -------------------- -----------------
  **Foundation**   Building       Dasar grid.      MVP            Create           Grid size            Ukuran standar
                                                                                                        8×8.

  **Wall**         Building       Dinding.         MVP            Create           Foundation           Attachment snap.

  **Door**         Building       Akses.           MVP            Create           Wall                 Animasi buka
                                                                                                        sederhana.

  **Window**       Building       Celah.           Phase 3        Create           Wall                 --

  **Roof**         Building       Atap.            MVP            Create           Wall                 --

  **Floor atas**   Building       Lantai           Phase 3        Create           Foundation           Grid vertikal dan
                                  bertingkat.                                                          support tervalidasi.

  **Stairs**       Building       Naik lantai.     Phase 3        Create           Floor atas           Collision harus
                                                                                                        rapi.

  **Fence**        Building       Pagar.           Phase 3        Create           --                   --

  **Storage**      Building       Peti base.       MVP            Create/Toolbox   StorageService       --

  **Campfire**     Building       Masak/cahaya.    MVP            Create/Toolbox   VFX Fire             --

  **Workbench**    Building       Crafting         MVP            Create           CraftingService      --
                                  lanjutan.                                                             

  **Watchtower**   Building       Pos pengintai.   Phase 3        Create           Floor, Stairs       --

  **Turret**       Building       Pertahanan       Phase 3        Create           Ammo, turret logic  Server-authoritative.
                                  otomatis.

  **Trap**         Building       Damage/lambat.   Phase 3        Create           CombatService        --

  **Claim Flag**   Building       Klaim base.      MVP            Create           BaseService          Model tiang
                                                                                                        bendera.

  **Flag Stand     Building       Tempat bendera   Phase 2        Create           CaptureFlagService   --
  (CTF)**                         base.                                                                 
  -----------------------------------------------------------------------------------------------------------------------

## 18.3 Resource dan Item

  -----------------------------------------------------------------------------------------------------------------------
  **Asset Name**           **Category**   **Purpose**   **Priority**   **Source**   **Dependencies**    **Notes**
  ------------------------ -------------- ------------- -------------- ------------ ------------------- -----------------
  **Tree node**            Resource       Sumber Wood.  MVP            Create       Node system         --

  **Rock node**            Resource       Sumber Stone. MVP            Create       Node system         --

  **Fiber plant**          Resource       Sumber Fiber. MVP            Create       Node system         --

  **Scrap pile**           Resource       Sumber Scrap. MVP            Create       Node system         --

  **Food                   Resource       Pemulih       MVP            Create       AnimalService       --
  (pickup/buah/daging)**                  Hunger.                                                       

  **Water source**         Resource       Pemulih       MVP            Create       Terrain Water       --
                                          Thirst.                                                       

  **Ikon item: Wood,       Item           Ikon          MVP            Create       ItemConfig          Placeholder
  Stone, Fiber, Food,                     inventory.                                                    teks/emoji dulu.
  Water, Scrap**                                                                                        

  **Ikon item: Fuel, Radio Item           Komponen      Phase 2        Create       ItemConfig          --
  Parts, Medical                          objective.                                                    
  Supplies**                                                                                            

  **Signal Flare,          Item           Komponen      Phase 2        Create       ExtractionService   --
  Navigation Device**                     Flee.                                                         

  **Loot Bag**             Item           Wadah loot    MVP            Create       LootService         Model kecil
                                          jatuh.                                                        jelas.
  -----------------------------------------------------------------------------------------------------------------------

## 18.4 Weapons dan Tools

  ----------------------------------------------------------------------------------------------------------------------
  **Asset Name**   **Category**   **Purpose**   **Priority**   **Source**           **Dependencies**   **Notes**
  ---------------- -------------- ------------- -------------- -------------------- ------------------ -----------------
  **Axe**          Tool           Tebang pohon. MVP            Create               Gathering          Tier 1 (batu).

  **Pickaxe**      Tool           Tambang       MVP            Create               Gathering          --
                                  batu/logam.                                                          

  **Spear**        Weapon         Melee jarak   MVP            Create               CombatService      Senjata MVP.
                                  menengah.                                                            

  **Melee weapons  Weapon         Variasi       Phase 2        Create/Marketplace   CombatService      --
  lain**                          senjata.                                                             

  **Ranged weapons Weapon         Serangan      Phase 3        Create               Projectile system  Kompleks.
  (Bow)**                         jarak jauh.                                                          

  **Ammunition**   Item           Peluru/anak   Phase 3        Create               Ranged             --
                                  panah.                                                               
  ----------------------------------------------------------------------------------------------------------------------

## 18.5 NPC dan Animasi

  ------------------------------------------------------------------------------------------------------------------------
  **Asset      **Category**   **Purpose**         **Priority**   **Source**           **Dependencies**   **Notes**
  Name**                                                                                                 
  ------------ -------------- ------------------- -------------- -------------------- ------------------ -----------------
  **Wild Boar  NPC            Hewan buruan.       MVP            Create/Toolbox       AnimalService      R15/custom rig
  (model +                                                                                               sederhana.
  rig)**                                                                                                 

  **Night      NPC            Monster malam.      MVP            Create/Marketplace   MonsterService     --
  Stalker                                                                                                
  (model +                                                                                               
  rig)**                                                                                                 

  **Base Brute NPC            Monster pengepung.  Phase 3        Create               Raid system        --
  (model +                                                                                               
  rig)**                                                                                                 

  **Animasi    Animation      Gerak monster.      MVP (dasar)    Create               Rig NPC            Gunakan Animation
  NPC (idle,                                                                                             Editor.
  walk,                                                                                                  
  attack,                                                                                                
  death)**                                                                                               

  **AI         NPC            Perilaku.           MVP            Create (kode)        MonsterService     Bukan aset
  behavior                                                                                               visual.
  (state                                                                                                 
  machine)**                                                                                             

  **Player:    Animation      Gerak dasar.        MVP            Default Roblox       --                 Pakai bawaan.
  Idle, Walk,                                                                                            
  Run, Jump**                                                                                            

  **Player:    Animation      Aksi inti.          MVP            Create/Marketplace   Tool               Placeholder dulu.
  Gather,                                                                                                
  Attack, Hit,                                                                                           
  Death**                                                                                                

  **Player:    Animation      Aksi                Phase 2        Create               BuildingService    --
  Build,                      bangun/interaksi.                                                          
  Interact**                                                                                             

  **Player:    Animation      Membawa bendera.    Phase 2        Create               CTF                --
  Carry flag**                                                                                           
  ------------------------------------------------------------------------------------------------------------------------

## 18.6 UI

  --------------------------------------------------------------------------------------------------------------------
  **Asset Name**  **Category**   **Purpose**        **Priority**   **Source**   **Dependencies**     **Notes**
  --------------- -------------- ------------------ -------------- ------------ -------------------- -----------------
  **HUD**         UI             Stat, hotbar,      MVP            Create       Stats                --
                                 timer.                                                              

  **Inventory**   UI             Kelola item.       MVP            Create       InventoryService     --

  **Crafting      UI             Recipe dan craft.  MVP            Create       CraftingService      --
  menu**                                                                                             

  **Building      UI             Pilih piece.       MVP            Create       BuildingService      --
  menu**                                                                                             

  **Team UI**     UI             Roster tim.        MVP            Create       GroupService         --

  **Alliance UI** UI             Aliansi sementara. Phase 2        Create       AllianceService      --

  **Objective     UI             Objective sesi.    Phase 2        Create       VictoryService       --
  UI**                                                                                               

  **Extraction    UI             Countdown Flee.    Phase 2        Create       ExtractionService    --
  UI**                                                                                               

  **CTF UI**      UI             Status flag.       Phase 2        Create       CaptureFlagService   --

  **Death         UI             Respawn/recruit.   MVP/Phase 2    Create       Recruitment          --
  screen**                                                                                           

  **Night         UI             Ringkasan malam.   Phase 2        Create       NightRecord          --
  Report**                                                                                           

  **Victory       UI             Hasil sesi.        Phase 2        Create       VictoryService       --
  screen**                                                                                           
  --------------------------------------------------------------------------------------------------------------------

## 18.7 Audio, VFX, Branding

  --------------------------------------------------------------------------------------------------------------------------------
  **Asset Name** **Category**   **Purpose**              **Priority**   **Source**            **Dependencies**   **Notes**
  -------------- -------------- ------------------------ -------------- --------------------- ------------------ -----------------
  **Day / Night  Audio          Atmosfer fase.           Phase 2        Toolbox/Marketplace   PhaseService       Crossfade
  ambience**                                                                                                     antar-fase.

  **Ocean, Wind, Audio          Ambience zona.           Phase 2        Toolbox               Zone detection     --
  Forest**                                                                                                       

  **Footsteps,   Audio          Umpan balik aksi.        MVP (dasar)    Toolbox               Aksi terkait       Periksa lisensi.
  Gathering,                                                                                                     
  Crafting**                                                                                                     

  **Combat,      Audio          Intensitas.              Phase 2        Toolbox/Custom        Combat, Monster    --
  Monster                                                                                                        
  sounds**                                                                                                       

  **Extraction   Audio          Peringatan dan UI.       Phase 2        Toolbox/Create        Extraction/UI      --
  alert, UI                                                                                                      
  sounds**                                                                                                       

  **Hit effect,  VFX            Umpan balik damage.      MVP (dasar)    Create                Combat             Jangan gore.
  Damage                                                                                                         
  indicator**                                                                                                    

  **Fire,        VFX            Campfire, suasana.       MVP            Toolbox/Create        --                 --
  Smoke**                                                                                                        

  **Flare,       VFX            Objective visual.        Phase 2        Create                Extraction/CTF     --
  Extraction                                                                                                     
  signal, Flag                                                                                                   
  marker**                                                                                                       

  **Resource     VFX            Umpan balik gather.      MVP (dasar)    Create                Gathering          --
  hit**                                                                                                          

  **Game icon,   Branding       Identitas dan penemuan.  Phase 3        Create/Custom         --                 Dummy untuk beta.
  Thumbnail,                                                                                                     
  Logo**                                                                                                         

  **Loading      Branding       Presentasi/engagement.   Phase 3        Create/Custom         --                 Badge via Creator
  screen, Store                                                                                                  Hub.
  images,                                                                                                        
  Badges**                                                                                                       
  --------------------------------------------------------------------------------------------------------------------------------

# 19. Arsitektur Teknis

Bab ini merangkum arsitektur Roblox Studio, Services, data model, dan
keamanan. Implementasi bertahap ada di dokumen Roadmap. Referensi teknis
utama: **Roblox Creator Hub** (create.roblox.com/docs). Selalu
verifikasi nama API terhadap dokumentasi terbaru sebelum menulis kode.

## 19.1 Diagram Services

![Arsitektur services dan dependensi
utama](media/b354617beb3d903f18a5e2d3e9e7a9bf4d2209c6.png "Arsitektur services dan dependensi utama"){width="9.166666666666666in"
height="4.96875in"}

*Gambar 8. Arsitektur services dan dependensi utama*

  -----------------------------------------------------------------------
  **CATATAN** Aturan dependensi: service tingkat bawah (Inventory, Group,
  Session) tidak boleh require service tingkat atas. Komunikasi ke atas
  memakai event/signal (mis. Combat.PlayerKilled) agar tidak terjadi
  circular dependency.

  -----------------------------------------------------------------------

## 19.2 Rancangan Folder Roblox Studio

Struktur berikut dipakai konsisten di seluruh dokumen. Nama folder
bersifat konvensi; yang penting adalah pemisahan tanggung jawab server,
client, dan shared.

**Struktur folder**

> NIGHTFALL (DataModel)
>
> \|\-- Workspace
>
> \| \|\-- World (terrain, pulau, landmark statis)
>
> \| \`\-- Runtime (dinamis: struktur, loot bag, monster, flag)
>
> \|\-- ReplicatedStorage
>
> \| \|\-- Remotes (RemoteEvent / RemoteFunction)
>
> \| \|\-- Shared (ModuleScript: GameConfig, ItemConfig, \...)
>
> \| \`\-- Assets (aset ringan yang perlu di client)
>
> \|\-- ServerScriptService
>
> \| \|\-- Bootstrap (Script \"Main\": memuat dan init service)
>
> \| \|\-- Services (ModuleScript: \*Service)
>
> \| \`\-- Systems (ModuleScript pendukung: AI, Util server)
>
> \|\-- ServerStorage
>
> \| \|\-- ItemModels
>
> \| \|\-- BuildingModels
>
> \| \`\-- MonsterModels
>
> \|\-- StarterPlayer
>
> \| \`\-- StarterPlayerScripts
>
> \| \`\-- Controllers (ModuleScript + LocalScript \"Main\")
>
> \`\-- StarterGui (ScreenGui UI)

  -------------------------------------------------------------------------------------------
  **Folder**                             **Tanggung jawab**            **Aturan**
  -------------------------------------- ----------------------------- ----------------------
  **Workspace/World**                    Geometri statis: terrain,     Anchored; tidak diubah
                                         pulau, landmark, NoBuildZone, saat runtime kecuali
                                         spawn zone.                   oleh service terkait.

  **Workspace/Runtime**                  Semua Instance dinamis:       Dibuat dan dihapus
                                         struktur, Loot Bag, monster,  server; dibersihkan
                                         flag, projectile.             saat Wipe.

  **ReplicatedStorage/Remotes**          Semua RemoteEvent/Function;   Satu Remote per aksi;
                                         dibuat otomatis oleh Remotes  nama jelas; tidak ada
                                         loader.                       Remote generik
                                                                       \"DoAction\".

  **ReplicatedStorage/Shared**           Config dan util yang dipakai  Hanya data/fungsi
                                         server dan client             aman; tanpa rahasia
                                         (GameConfig, ItemConfig,      server.
                                         RecipeConfig, Types, Signal). 

  **ReplicatedStorage/Assets**           Aset yang perlu dilihat       Model besar tetap di
                                         client (ikon, efek UI).       ServerStorage.

  **ServerScriptService/Bootstrap**      Satu Script Main yang         Satu-satunya Script
                                         meng-require dan              entry point server.
                                         menginisialisasi service      
                                         sesuai urutan.                

  **ServerScriptService/Services**       ModuleScript service (Bab     Singleton; tiap
                                         19.3).                        service punya Init()
                                                                       dan Start().

  **ServerScriptService/Systems**        Logika pendukung non-service: Dipanggil oleh
                                         AI, Pathing, Util server.     service.

  **ServerStorage/\*Models**             Template model item,          Tidak direplikasi ke
                                         bangunan, monster.            client; diklon saat
                                                                       dibutuhkan.

  **StarterPlayerScripts/Controllers**   Controller client: Input, UI, Hanya menampilkan dan
                                         Camera, Audio, Build ghost.   meminta aksi; tidak
                                                                       menentukan hasil.

  **StarterGui**                         ScreenGui UI.                 Binding data dilakukan
                                                                       Controller.
  -------------------------------------------------------------------------------------------

## 19.3 Spesifikasi Services

Setiap service diinisialisasi oleh Bootstrap/Main dalam dua fase: Init()
(buat state, tanpa memanggil service lain) lalu Start() (koneksi event
dan mulai berjalan). Pola ini mencegah masalah urutan require.

### 19.3.1 SessionService

  ---------------- ------------------------------------------------------
  **Tanggung       Memiliki state machine sesi (Lobby, Starting,
  jawab**          InSession, Ending, Wipe), Session ID, kondisi akhir
                   sesi, dan wipe. Satu-satunya service yang boleh
                   mengakhiri sesi.

  **Data yang      SessionData (id, state, startTime, dayNumber,
  dikelola**       nightNumber, daftar pemain).

  **Fungsi utama** Start(), End(reason), GetState(),
                   RegisterPlayer(player), Wipe(), sinyal StateChanged.

  **Hubungan       Memerintah PhaseService, GroupService, SpawnService.
  dengan service   Menerima hasil dari VictoryService. Memanggil
  lain**           NightRecord dan PlayerStats saat Ending.

  **Remote yang    SessionStateChanged (S→C), RequestJoinSession (C→S).
  dibutuhkan**     

  **Validasi       Hanya server mengubah state; late join sesuai aturan;
  server**         hanya SessionService yang boleh memicu End.

  **Edge cases**   Server kosong; shutdown (BindToClose); mode test
                   Studio dengan min. pemain di-override.
  ---------------- ------------------------------------------------------

### 19.3.2 PhaseService

  ---------------- ------------------------------------------------------
  **Tanggung       Menjalankan fase Day, Night Preparation, Raid Active,
  jawab**          Night Ending; menghitung nightNumber dan menyiarkan
                   perubahan.

  **Data yang      PhaseState (name, startedAt, duration, night, day).
  dikelola**       

  **Fungsi utama** Start(), Stop(), GetPhase(), GetTimeRemaining(),
                   IsRaidActive(), sinyal PhaseChanged.

  **Hubungan       Dibaca MonsterService, BuildingService (raid damage),
  dengan service   CaptureFlagService, NightRecordService.
  lain**           

  **Remote yang    PhaseChanged (S→C, berisi nama fase, waktu mulai
  dibutuhkan**     server, durasi).

  **Validasi       Client tidak bisa mengubah fase; durasi dari
  server**         GameConfig dengan batas minimum.

  **Edge cases**   Sesi berakhir di tengah fase; lag server (pakai
                   timestamp, bukan akumulasi dt); jeda saat tidak ada
                   pemain.
  ---------------- ------------------------------------------------------

### 19.3.3 GroupService

  ---------------- ------------------------------------------------------
  **Tanggung       Mengelola Group (Solo/Team), roster, leader,
  jawab**          kapasitas, lock, dan menghitung relasi
                   Self/Team/Alliance/Hostile (bersama AllianceService).

  **Data yang      GroupData; peta playerId → groupId.
  dikelola**       

  **Fungsi utama** CreateGroup, JoinGroup, LeaveGroup, KickMember,
                   TransferLeader, LockAll, GetGroupOf, GetRelation(a,
                   b).

  **Hubungan       SessionService, SpawnService, BaseService,
  dengan service   AllianceService, RecruitmentService, CombatService.
  lain**           

  **Remote yang    GroupCreate, GroupJoin, GroupLeave, GroupKick,
  dibutuhkan**     GroupListUpdated (S→C).

  **Validasi       State Lobby saat formasi; kapasitas; nama difilter;
  server**         hanya leader boleh kick/lock; rate limit.

  **Edge cases**   Leader disconnect; dua join serentak ke slot terakhir;
                   tim kosong; kapasitas berubah akibat recruitment.
  ---------------- ------------------------------------------------------

### 19.3.4 AllianceService

  ---------------- ------------------------------------------------------
  **Tanggung       Mengelola Temporary Alliance: invite, accept, decline,
  jawab**          leave; bubar bila anggota \< 2.

  **Data yang      AllianceData; daftar pendingInvites.
  dikelola**       

  **Fungsi utama** Invite, Accept, Decline, Leave, IsAllied(a, b),
                   GetAllies.

  **Hubungan       GroupService (relasi), CombatService (friendly fire),
  dengan service   ExtractionService (manifest).
  lain**           

  **Remote yang    AllianceInvite, AllianceRespond, AllianceLeave,
  dibutuhkan**     AllianceUpdated.

  **Validasi       Persetujuan kedua pihak; invite kedaluwarsa 30 dtk;
  server**         kapasitas 2--4; bukan satu Team; cooldown invite.

  **Edge cases**   Sekutu pindah grup; pemain sudah di aliansi lain
                   \[PROPOSED: satu aliansi per pemain\]; disconnect.
  ---------------- ------------------------------------------------------

### 19.3.5 SpawnService

  ---------------- ------------------------------------------------------
  **Tanggung       Alokasi spawn awal per grup, titik respawn, respawn
  jawab**          protection.

  **Data yang      Daftar SpawnZone; timer proteksi per pemain.
  dikelola**       

  **Fungsi utama** AllocateInitialSpawns(groups),
                   GetRespawnPoint(player), ApplyProtection(player),
                   Respawn(player).

  **Hubungan       GroupService, BaseService (respawn di base),
  dengan service   RecruitmentService, CombatService.
  lain**           

  **Remote yang    RespawnTimer (S→C).
  dibutuhkan**     

  **Validasi       Jarak dari Hostile; zona aman; titik di atas tanah
  server**         (raycast).

  **Edge cases**   Tidak ada titik valid (fallback ke beach); spawn
                   tertanam di geometri; anggota tim spawn terlalu jauh.
  ---------------- ------------------------------------------------------

### 19.3.6 BaseService

  ---------------- ------------------------------------------------------
  **Tanggung       Klaim, kepemilikan, permission, dan flag base; Release
  jawab**          saat grup kehilangan anggota asli.

  **Data yang      BaseData; indeks spasial sederhana.
  dikelola**       

  **Fungsi utama** ClaimBase, ReleaseBase, GetBaseAt(pos),
                   HasPermission(player, base, level), GetBaseOf(group).

  **Hubungan       GroupService, BuildingService, CaptureFlagService,
  dengan service   RecruitmentService.
  lain**           

  **Remote yang    ClaimBaseRequest, SetBasePermission, BaseUpdated
  dibutuhkan**     (S→C).

  **Validasi       Jarak min. antar-base; NoBuildZone; Claim Flag di
  server**         inventory; satu base per grup; permission.

  **Edge cases**   Pemilik keluar; klaim serentak; release saat struktur
                   sedang dibangun.
  ---------------- ------------------------------------------------------

### 19.3.7 InventoryService

  ---------------- ------------------------------------------------------
  **Tanggung       Inventory server-side: slot, stack, tambah/hapus
  jawab**          atomik. Satu-satunya pintu mutasi item.

  **Data yang      InventoryData per pemain.
  dikelola**       

  **Fungsi utama** AddItem, RemoveItem, HasItems, MoveItem, Clear,
                   Snapshot.

  **Hubungan       Crafting, Loot, Resource gathering, Building,
  dengan service   Extraction, Combat (equip).
  lain**           

  **Remote yang    InventoryMove, InventoryDrop (C→S); InventoryChanged
  dibutuhkan**     delta (S→C).

  **Validasi       Indeks slot valid; qty bilangan bulat \> 0; item ada;
  server**         kapasitas; rate limit.

  **Edge cases**   Gather saat tas penuh; dua operasi serentak;
                   disconnect di tengah operasi.
  ---------------- ------------------------------------------------------

### 19.3.8 LootService

  ---------------- ------------------------------------------------------
  **Tanggung       Membuat, menampilkan, dan menghapus Loot Bag; pickup
  jawab**          tervalidasi.

  **Data yang      LootBag (id, posisi, items, createdAt).
  dikelola**       

  **Fungsi utama** DropFromPlayer, Pickup, Despawn, MergeNearby.

  **Hubungan       InventoryService, CombatService (kematian),
  dengan service   NightRecordService.
  lain**           

  **Remote yang    LootPickup, LootOpened.
  dibutuhkan**     

  **Validasi       Jarak; lock per bag; kapasitas; rate limit.
  server**         

  **Edge cases**   Bag jatuh ke luar peta (reposisi dengan raycast);
                   ribuan bag (batas); dua pemain serentak.
  ---------------- ------------------------------------------------------

### 19.3.9 CraftingService

  ---------------- ------------------------------------------------------
  **Tanggung       Memvalidasi dan mengeksekusi recipe.
  jawab**          

  **Data yang      RecipeConfig (statis); antrean craft singkat.
  dikelola**       

  **Fungsi utama** CanCraft, Craft(player, recipeId).

  **Hubungan       InventoryService, BuildingService (Workbench).
  dengan service   
  lain**           

  **Remote yang    CraftRequest (C→S), CraftResult (S→C).
  dibutuhkan**     

  **Validasi       Recipe id valid; bahan; stasiun dekat; kapasitas
  server**         hasil; cooldown.

  **Edge cases**   Bahan berubah saat proses; stasiun hancur; spam.
  ---------------- ------------------------------------------------------

### 19.3.10 BuildingService

  ---------------- ------------------------------------------------------
  **Tanggung       Placement, health, destruction, repair struktur
  jawab**          modular.

  **Data yang      Daftar struktur per base.
  dikelola**       

  **Fungsi utama** PlacePiece, ValidatePlacement, DamagePiece,
                   DestroyPiece, RepairPiece.

  **Hubungan       BaseService, InventoryService, PhaseService (raid),
  dengan service   CombatService.
  lain**           

  **Remote yang    PlacePieceRequest, DemolishPiece, PieceStateChanged.
  dibutuhkan**     

  **Validasi       Ownership + permission; radius; overlap; bahan; batas
  server**         piece; socket snap valid.

  **Edge cases**   Support runtuh; overlap serentak; batas piece.
  ---------------- ------------------------------------------------------

### 19.3.11 CombatService

  ---------------- ------------------------------------------------------
  **Tanggung       Hit detection, damage, kematian, combat tag, kredit
  jawab**          kill.

  **Data yang      CombatState per pemain.
  dikelola**       

  **Fungsi utama** RequestAttack, ApplyDamage(src, dst, amt, kind),
                   GetLastDamager, sinyal PlayerKilled.

  **Hubungan       GroupService (relasi), LootService,
  dengan service   RecruitmentService, NightRecordService,
  lain**           MonsterService.

  **Remote yang    AttackRequest (C→S), DamageIndicator (S→C).
  dibutuhkan**     

  **Validasi       Cooldown; jarak; relasi (no friendly fire Team); zona
  server**         aman; respawn protection.

  **Edge cases**   Damage serentak; kill steal (window kredit 15 dtk);
                   disconnect; fall damage.
  ---------------- ------------------------------------------------------

### 19.3.12 MonsterService

  ---------------- ------------------------------------------------------
  **Tanggung       Spawn, AI state machine, despawn monster malam.
  jawab**          

  **Data yang      MonsterInstance (state, target, home).
  dikelola**       

  **Fungsi utama** SpawnMonster, Despawn, TickAll, SetBudget.

  **Hubungan       PhaseService, CombatService.
  dengan service   
  lain**           

  **Remote yang    Opsional MonsterAlert.
  dibutuhkan**     

  **Validasi       Hanya server; batas budget.
  server**         

  **Edge cases**   Path gagal; target di zona aman; monster tersangkut;
                   jumlah berlebih.
  ---------------- ------------------------------------------------------

### 19.3.13 AnimalService

  ---------------- ------------------------------------------------------
  **Tanggung       Hewan liar siang hari (Wild Boar) dan drop Food.
  jawab**          

  **Data yang      AnimalInstance.
  dikelola**       

  **Fungsi utama** SpawnAnimals, OnHit, DropLoot.

  **Hubungan       InventoryService/LootService, CombatService.
  dengan service   
  lain**           

  **Remote yang    Tidak ada.
  dibutuhkan**     

  **Validasi       Hanya server.
  server**         

  **Edge cases**   Hewan keluar zona; populasi berlebih.
  ---------------- ------------------------------------------------------

### 19.3.14 ExtractionService

  ---------------- ------------------------------------------------------
  **Tanggung       Terminal Flee: aktivasi, manifest, countdown, hasil.
  jawab**          

  **Data yang      ExtractionData.
  dikelola**       

  **Fungsi utama** Activate, Cancel, Tick, Complete, GetState.

  **Hubungan       InventoryService, GroupService/AllianceService,
  dengan service   VictoryService. Tidak memanggil End sesi.
  lain**           

  **Remote yang    ExtractionActivate (C→S), ExtractionUpdate
  dibutuhkan**     (broadcast).

  **Validasi       Komponen; jarak; terminal bebas; peserta (≥2 Group, 1
  server**         Solo); zona.

  **Edge cases**   Peserta mati/disconnect; terminal diserang; dua grup
                   berebut terminal.
  ---------------- ------------------------------------------------------

### 19.3.15 CaptureFlagService

  ---------------- ------------------------------------------------------
  **Tanggung       Flag base, pickup, carry, drop, return, capture.
  jawab**          

  **Data yang      FlagData.
  dikelola**       

  **Fungsi utama** PickupFlag, DropFlag, ReturnFlag, Capture.

  **Hubungan       BaseService, PhaseService, CombatService,
  dengan service   VictoryService.
  lain**           

  **Remote yang    FlagPickup, FlagUpdate (S→C).
  dibutuhkan**     

  **Validasi       Fase Raid Active; jarak; relasi; status flag.
  server**         

  **Edge cases**   Carrier disconnect; flag di luar peta (auto-return);
                   carrier saat Night Ending.
  ---------------- ------------------------------------------------------

### 19.3.16 SurrenderService

  ---------------- ------------------------------------------------------
  **Tanggung       Mengevaluasi syarat Surrender Victory.
  jawab**          

  **Data yang      Hitungan pilihan per grup target.
  dikelola**       

  **Fungsi utama** OnRecruitmentChoice, EvaluateSurrender(groupId).

  **Hubungan       RecruitmentService, GroupService, VictoryService.
  dengan service   
  lain**           

  **Remote yang    Tidak ada.
  dibutuhkan**     

  **Validasi       Menghitung anggota aktif asli.
  server**         

  **Edge cases**   Disconnect; anggota baru bergabung; grup 1 pemain.
  ---------------- ------------------------------------------------------

### 19.3.17 RecruitmentService

  ---------------- ------------------------------------------------------
  **Tanggung       Menawarkan dan memproses pilihan Join / Reject &
  jawab**          Rebuild setelah PvP defeat.

  **Data yang      RecruitmentRecord; cooldown.
  dikelola**       

  **Fungsi utama** OnPlayerDefeated(victim, killer), Choose(player,
                   choice), ExpirePending.

  **Hubungan       CombatService, GroupService, BaseService,
  dengan service   SurrenderService, SpawnService.
  lain**           

  **Remote yang    RecruitmentOffer (S→C), RecruitmentChoose (C→S).
  dibutuhkan**     

  **Validasi       Defeat valid; kapasitas; cooldown; pilihan milik
  server**         pemain.

  **Edge cases**   Killer mati/keluar sebelum pilih; tim penuh; timeout.
  ---------------- ------------------------------------------------------

### 19.3.18 NightRecordService

  ---------------- ------------------------------------------------------
  **Tanggung       Mengumpulkan metrik malam dan menyusun Night Report.
  jawab**          

  **Data yang      NightRecord.
  dikelola**       

  **Fungsi utama** Increment, BuildReport.

  **Hubungan       Phase, Combat, Loot, Extraction, Base.
  dengan service   
  lain**           

  **Remote yang    NightReport (S→C).
  dibutuhkan**     

  **Validasi       Increment hanya dari server.
  server**         

  **Edge cases**   Sesi berakhir di tengah malam; pemain keluar.
  ---------------- ------------------------------------------------------

### 19.3.19 VictoryService

  ---------------- ------------------------------------------------------
  **Tanggung       Mencatat semua kemenangan dan menyusun Victory
  jawab**          Summary.

  **Data yang      VictoryRecord\[\].
  dikelola**       

  **Fungsi utama** Record(type, winners, target), GetSummary().

  **Hubungan       Extraction, CaptureFlag, Surrender, PlayerStats,
  dengan service   Session.
  lain**           

  **Remote yang    VictoryAnnounced, VictorySummary (S→C).
  dibutuhkan**     

  **Validasi       Hanya dipanggil service objective; dedupe event.
  server**         

  **Edge cases**   Kemenangan serentak; pemenang disconnect.
  ---------------- ------------------------------------------------------

### 19.3.20 PlayerStatsService

  ---------------- ------------------------------------------------------
  **Tanggung       Statistik permanen dan integrasi DataStore.
  jawab**          

  **Data yang      PlayerLifetimeStats.
  dikelola**       

  **Fungsi utama** Load, Save, Increment, Flush.

  **Hubungan       Night, Victory, Combat, Resource.
  dengan service   
  lain**           

  **Remote yang    StatsUpdated (opsional).
  dibutuhkan**     

  **Validasi       Hanya server; tidak menimpa saat load gagal.
  server**         

  **Edge cases**   Error DataStore; save ganda (PlayerRemoving +
                   BindToClose); throttling.
  ---------------- ------------------------------------------------------

# 20. Data Model

Skema awal ditulis sebagai type Luau. Semua field tambahan boleh
ditambahkan, tetapi nama field yang dipakai lintas-service jangan diubah
sembarangan. Data **sesi** hanya hidup di memori server; hanya
PlayerLifetimeStats yang masuk DataStore.

**Type: Session, PlayerSession, GroupData, AllianceData**

> \-- ReplicatedStorage/Shared/Types (ModuleScript, ringkas)
>
> export type SessionState = \"Lobby\" \| \"Starting\" \| \"InSession\"
> \| \"Ending\" \| \"Wipe\"
>
> export type SessionData = {
>
> id: string,
>
> state: SessionState,
>
> startedAt: number, \-- workspace:GetServerTimeNow()
>
> dayNumber: number,
>
> nightNumber: number,
>
> players: { \[number\]: PlayerSession }, \-- key: UserId
>
> groups: { \[string\]: GroupData },
>
> alliances: { \[string\]: AllianceData },
>
> bases: { \[string\]: BaseData },
>
> victories: { VictoryRecord },
>
> }
>
> export type PlayerSession = {
>
> userId: number,
>
> groupId: string,
>
> status: \"Active\" \| \"Disconnected\" \| \"Fled\" \| \"Spectating\",
>
> disconnectedAt: number?,
>
> recruitCooldownUntil: number?,
>
> inventory: InventoryData,
>
> }
>
> export type GroupData = {
>
> id: string,
>
> kind: \"Solo\" \| \"Team\",
>
> name: string,
>
> leaderId: number,
>
> members: { number }, \-- UserId, urutan bergabung
>
> originalMembers: { number }, \-- untuk aturan base/Surrender
>
> locked: boolean,
>
> baseId: string?,
>
> allianceId: string?,
>
> }
>
> export type AllianceData = {
>
> id: string,
>
> members: { string }, \-- groupId atau userId (PROPOSED: userId)
>
> createdAt: number,
>
> }

**Type: Base, Inventory, Extraction, Flag**

> export type BaseData = {
>
> id: string,
>
> ownerGroupId: string,
>
> claimPosition: Vector3,
>
> claimRadius: number,
>
> permissions: { \[number\]: \"Owner\" \| \"Builder\" \| \"Access\" },
>
> pieceIds: { string },
>
> flagId: string?,
>
> claimedAt: number,
>
> state: \"Active\" \| \"Released\",
>
> }
>
> export type ItemStack = { id: string, qty: number, durability: number?
> }
>
> export type InventoryData = {
>
> slots: { \[number\]: ItemStack? }, \-- 1..capacity
>
> hotbar: { \[number\]: ItemStack? }, \-- 1..5
>
> capacity: number,
>
> }
>
> export type ExtractionData = {
>
> terminalId: string,
>
> state: \"Idle\" \| \"Active\" \| \"Succeeded\" \| \"Failed\",
>
> mode: \"Group\" \| \"Solo\",
>
> activatorId: number,
>
> manifest: { number }, \-- UserId peserta
>
> startedAt: number,
>
> duration: number,
>
> cooldownUntil: number?,
>
> }
>
> export type FlagData = {
>
> id: string,
>
> ownerGroupId: string,
>
> state: \"Home\" \| \"Carried\" \| \"Dropped\",
>
> carrierId: number?,
>
> position: Vector3,
>
> droppedAt: number?,
>
> }

**Type: NightRecord, VictoryRecord, PlayerLifetimeStats**

> export type NightRecord = {
>
> nightNumber: number,
>
> deaths: { pvp: number, monster: number, environment: number },
>
> monsterKills: number,
>
> basesRaided: number,
>
> basesDefended: number,
>
> escapes: number,
>
> playersDefeated: number,
>
> resourcesGathered: number,
>
> perPlayer: { \[number\]: { survived: boolean, kills: number, deaths:
> number } },
>
> }
>
> export type VictoryRecord = {
>
> type: \"Flee\" \| \"CTF\" \| \"Surrender\",
>
> winnerGroupId: string,
>
> targetGroupId: string?,
>
> playerIds: { number },
>
> nightNumber: number,
>
> sessionTime: number,
>
> }
>
> \-- Disimpan di DataStore (satu key per pemain)
>
> export type PlayerLifetimeStats = {
>
> schemaVersion: number,
>
> nightsSurvived: number,
>
> successfulEscapes: number,
>
> ctfVictories: number,
>
> surrenderVictories: number,
>
> playersDefeated: number,
>
> timesSurrendered: number,
>
> totalDeaths: number,
>
> totalResourcesGathered: number,
>
> }

  -----------------------------------------------------------------------
  **CATATAN** Simpan **id** (string/number), bukan referensi Instance, di
  data persisten. Referensi Instance hanya dipakai di cache runtime dan
  harus dibersihkan saat Wipe.

  -----------------------------------------------------------------------

# 21. Server Authority dan Keamanan

NIGHTFALL **server-authoritative**: client mengirim \*niat\* (mis.
\"saya mau craft recipe X\"), server memutuskan hasilnya. Perlakukan
setiap argumen Remote sebagai input tidak tepercaya.

  -----------------------------------------------------------------------
  **Area**           **Yang wajib divalidasi server**
  ------------------ ----------------------------------------------------
  **Inventory**      Kepemilikan item, indeks slot, qty bilangan bulat
                     positif, kapasitas.

  **Resource         Node ada dan aktif, jarak, tool/tier, cooldown, soft
  gathering**        cap per menit.

  **Crafting**       Recipe valid, bahan cukup, stasiun dekat, kapasitas
                     hasil.

  **Building         Ownership dan permission, radius klaim, overlap,
  placement**        bahan, batas piece, socket snap.

  **Combat damage**  Cooldown, jarak, relasi, zona aman, respawn
                     protection. Damage dihitung server.

  **Base claiming**  Claim Flag di inventory, jarak antar-base,
                     NoBuildZone, satu base per grup.

  **Loot pickup**    Jarak, lock bag, kapasitas.

  **Team /           Kapasitas, persetujuan, status sesi, cooldown.
  Alliance**         

  **Extraction**     Komponen, jarak, manifest, zona, cooldown terminal.

  **CTF**            Fase Raid Active, jarak, relasi, status flag, waktu
                     di Capture Point.

  **Surrender dan    Hanya dihitung dari data server; tidak ada Remote
  Victory**          yang mengklaim kemenangan.

  **Permanent        Hanya diubah dari event server tervalidasi.
  stats**            
  -----------------------------------------------------------------------

## 21.1 Pola Validasi RemoteEvent

**Rate limiter sederhana per pemain**

> \-- ServerScriptService/Systems/RateLimiter (ModuleScript)
>
> local RateLimiter = {}
>
> RateLimiter.\_\_index = RateLimiter
>
> function RateLimiter.new(maxPerWindow: number, windowSeconds: number)
>
> return setmetatable({
>
> max = maxPerWindow, window = windowSeconds, buckets = {},
>
> }, RateLimiter)
>
> end
>
> function RateLimiter:Allow(player: Player): boolean
>
> local now = os.clock()
>
> local b = self.buckets\[player\]
>
> if not b or now - b.start \>= self.window then
>
> b = { start = now, count = 0 }
>
> self.buckets\[player\] = b
>
> end
>
> b.count += 1
>
> return b.count \<= self.max
>
> end
>
> function RateLimiter:Clear(player: Player)
>
> self.buckets\[player\] = nil
>
> end
>
> return RateLimiter

**Urutan validasi: tipe → rate limit → state → aturan → eksekusi**

> \-- Contoh handler di CraftingService
>
> local limiter = RateLimiter.new(5, 1) \-- maks 5 request per detik
>
> Remotes.CraftRequest.OnServerEvent:Connect(function(player, recipeId)
>
> if typeof(recipeId) \~= \"string\" then return end \-- 1. tipe
>
> if not limiter:Allow(player) then return end \-- 2. rate limit
>
> if not SessionService:IsInSession(player) then return end \-- 3. state
>
> local ok, reason = CraftingService:CanCraft(player, recipeId) \-- 4.
> aturan
>
> if not ok then
>
> Remotes.CraftResult:FireClient(player, false, reason)
>
> return
>
> end
>
> CraftingService:Craft(player, recipeId) \-- 5. eksekusi atomik
>
> end)

## 21.2 Anti-Exploit dan Ketahanan

  -----------------------------------------------------------------------
  **Topik**          **Praktik**
  ------------------ ----------------------------------------------------
  **Rate limiting**  Satu limiter per Remote sensitif; hapus bucket di
                     PlayersService.PlayerRemoving.

  **Cooldown         Simpan lastUsed di server (mis. serangan, craft,
  server-side**      pickup); jangan percaya timer client.

  **Distance         Bandingkan posisi HumanoidRootPart dari server,
  validation**       bukan posisi yang dikirim client. Beri toleransi
                     kecil untuk latensi.

  **Ownership        Cek BaseService:HasPermission dan
  validation**       GroupService:GetRelation di server.

  **Network          NPC dan objek penting dimiliki server
  ownership**        (SetNetworkOwner(nil)); pemain tidak boleh memiliki
                     Part yang menentukan gameplay.

  **DataStore error  pcall + retry dengan backoff; jangan menimpa data
  handling**         saat load gagal; tandai statsAvailable=false dan
                     jangan simpan.

  **Disconnect       PlayerRemoving: jatuhkan loot jika combat tag,
  handling**         simpan stats, tandai Disconnected, mulai grace
                     period.

  **Pencatatan**     Log aksi sensitif (kill, pickup, extraction) dengan
                     UserId dan SessionId untuk investigasi.
  -----------------------------------------------------------------------

  -----------------------------------------------------------------------
  **PERHATIAN** Jangan pernah mengirim ke client data yang bisa
  disalahgunakan (mis. posisi seluruh pemain, isi inventory orang lain).
  Replikasi hanya apa yang UI butuhkan.

  -----------------------------------------------------------------------

# 22. Risiko dan Mitigasi

  -------------------------------------------------------------------------------
  **Risiko**                **Kemungkinan / **Mitigasi**
                            Dampak**        
  ------------------------- --------------- -------------------------------------
  **Scope creep (solo       Tinggi / Tinggi MVP dibekukan (Bab 23); fitur Phase
  dev)**                                    2/3 hanya setelah Definition of Done
                                            tercapai; tiap milestone punya
                                            acceptance criteria.

  **Performa server (AI,    Sedang / Tinggi Budget monster, tick AI terpusat 10
  banyak Instance)**                        Hz, StreamingEnabled, pooling,
                                            profiling berkala (Bab 24).

  **Exploit dan cheating**  Tinggi / Tinggi Server-authoritative, rate limit,
                                            validasi jarak/ownership, logging
                                            (Bab 21).

  **Server sepi (PvP tak    Tinggi / Tinggi Loop PvE tetap seru; minimal pemain
  bermakna)**                               mulai sesi; late join; promosi
                                            bertahap dan private beta.

  **Frustrasi full loot     Sedang / Tinggi Respawn protection, starter kit
  pada pemula**                             kecil, zona aman, tutorial singkat,
                                            loot bag yang bisa diambil kembali.

  **Spawn camping dan       Sedang / Sedang Aturan respawn, penalti farm kill,
  griefing**                                combat tag, laporan pemain.

  **Snowball tim besar**    Sedang / Sedang Batas tim 4, Release base, Alliance
                                            tanpa invulnerability, cooldown
                                            recruitment.

  **Kehilangan data         Rendah / Tinggi UpdateAsync dengan retry, tidak
  permanen**                                menimpa saat load gagal,
                                            schemaVersion, uji BindToClose.

  **Kompleksitas            Sedang / Sedang Dibangun setelah core loop stabil
  Recruitment/Surrender**                   (M15); state machine kecil dan uji
                                            unit untuk edge case.

  **Kualitas dan keamanan   Sedang / Sedang Periksa lisensi; hapus Script bawaan
  aset Toolbox**                            model; sedikit aset; ganti bertahap
                                            dengan aset sendiri.

  **Kebijakan Roblox        Sedang / Tinggi Isi kuesioner kematangan konten
  (kekerasan, chat,                         dengan jujur; filter teks; hindari
  konten)**                                 gore; tinjau Community Standards.

  **Burnout solo dev**      Tinggi / Tinggi Milestone kecil dan terukur; rilis
                                            internal sering; jadwal realistis
                                            dengan buffer; kontrol versi.
  -------------------------------------------------------------------------------

# 23. Strategi Solo Developer dan MVP

## 23.1 Tahapan Pengembangan

  -------------------------------------------------------------------------
  **Tahap**     **Tujuan**         **Isi**               **Selesai bila**
  ------------- ------------------ --------------------- ------------------
  **Playable    Membuktikan loop   Graybox, gather,      Anda dan 1--2
  prototype**   dasar              craft, inventory,     teman mau bermain
                menyenangkan.      satu monster.         20 menit tanpa
                                                         disuruh.

  **Vertical    Satu siklus        Base claim + building Satu sesi pendek
  slice**       siang-malam        dasar, malam dengan   dari Lobby sampai
                lengkap dengan     monster, mati + loot. Wipe berjalan
                kualitas                                 bersih.
                representatif.                           

  **MVP**       Core survival loop M0--M11 + wipe dan    Semua acceptance
                stabil (Bab 23.4). stats dasar.          criteria MVP
                                                         lulus.

  **Feature     Menambah kedalaman Alliance, Flee, CTF,  Tiap fitur lulus
  expansion**   strategi.          Surrender,            acceptance
                                   Recruitment.          masing-masing.

  **Polish**    Rasa dan           UI final, audio, VFX, Playtest publik
                keterbacaan.       onboarding,           terbatas tanpa
                                   balancing.            blocker.

  **Release**   Rilis publik       Branding, beta        Checklist rilis
                bertahap.          privat, rilis, update (Roadmap) tuntas.
                                   rutin.                
  -------------------------------------------------------------------------

## 23.2 Wajib vs Ditunda

+-----------------------------------+-----------------------------------+
| **Wajib untuk MVP**               | **Bisa ditunda (urutan ke         |
|                                   | belakang)**                       |
+===================================+===================================+
| Session + Phase + wipe            | Temporary Alliance                |
|                                   |                                   |
| Group (Solo/Team)                 | Flee the Island (Group lalu Solo) |
|                                   |                                   |
| Resource gathering + inventory    | Capture the Flag                  |
|                                   |                                   |
| Crafting dasar                    | Recruitment dan Surrender         |
|                                   |                                   |
| Base claim + building dasar       | Night Report dan stats DataStore  |
|                                   | lengkap                           |
| Survival (hunger/thirst/health)   |                                   |
|                                   | Ranged weapon, trap, watchtower,  |
| Combat melee + loot bag + respawn | Base Brute                        |
|                                   |                                   |
| Satu monster malam + satu hewan   | Multipulau                        |
|                                   |                                   |
| Raid sederhana                    | Monetisasi                        |
|                                   |                                   |
| HUD dan menu dasar                | Audio/VFX final, branding         |
+-----------------------------------+-----------------------------------+

  -----------------------------------------------------------------------
  **CATATAN** Arsitektur MVP harus **memberi tempat** bagi fitur yang
  ditunda: GroupService.GetRelation, VictoryService, RecruitmentService
  (stub), dan signal PlayerKilled dibuat sejak awal, meski isinya
  sederhana.

  -----------------------------------------------------------------------

## 23.3 Estimasi Kesulitan, Dependensi, dan Waktu

Estimasi memakai asumsi **solo developer, ≈15 jam per minggu, pengalaman
Luau menengah**. Angka sengaja tidak optimistis dan belum mencakup waktu
pembuatan aset seni. Tambahkan buffer minimal 30% untuk bug dan
perubahan desain.

  --------------------------------------------------------------------------------------
  **Milestone**   **Nama**                 **Kesulitan**   **Dependensi**   **Estimasi
                                                                            (minggu)**
  --------------- ------------------------ --------------- ---------------- ------------
  **M0**          Project Setup            Easy            --               1

  **M1**          World Grayboxing         Medium          M0               2--3

  **M2**          Session System           Medium          M0, M1           1--2

  **M3**          Player Formation         Medium          M2               2--3

  **M4**          Resource Gathering       Medium          M3               2--3

  **M5**          Crafting                 Easy            M4               1--2

  **M6**          Base Claiming            Medium          M3, M5           2

  **M7**          Building System          Very Hard       M6               4--6

  **M8**          Survival                 Easy            M4               1--2

  **M9**          Combat and Death         Hard            M4, M7, M8       3--4

  **M10**         Monster AI               Hard            M2, M9           4--5

  **M11**         Raid System              Medium          M7, M10          2--3

  **M12**         Temporary Alliance       Medium          M3               2--3

  **M13**         Flee the Island          Hard            M5, M11          3--4

  **M14**         Capture the Flag         Hard            M6, M11          3--4

  **M15**         Surrender & Recruitment  Hard            M9, M14          3--4

  **M16**         Night Record & Player    Medium          M2, M11          2--3
                  Stats                                                     

  **M17**         UI/UX                    Hard            Semua fitur      5--8

  **M18**         Testing & Optimization   Hard            M17              4--6

  **M19**         Publishing               Easy            M18              2--3
  --------------------------------------------------------------------------------------

Total perkiraan seluruh milestone: **49--71 minggu** (sebelum buffer).
MVP inti (M0--M11 ditambah wipe/stats dasar, UI minimal, pengujian, dan
publish beta) ≈ **34--50 minggu**. Tinjau estimasi ini setiap akhir
milestone.

## 23.4 Definisi MVP

MVP harus dapat dimainkan dan memiliki core loop berikut
**\[DECIDED\]**:

1.  Pemain masuk.

2.  Pemain memilih Solo atau Tim.

3.  Pemain spawn di pulau.

4.  Pemain mengumpulkan resource.

5.  Pemain membuat peralatan.

6.  Pemain mengklaim base.

7.  Pemain membangun pertahanan.

8.  Malam tiba.

9.  Monster menyerang.

10. Pemain bisa melakukan combat.

11. Pemain bisa mati dan menjatuhkan loot.

12. Sesi dapat berakhir dan di-reset.

  -----------------------------------------------------------------------
  **PROPOSED** Definition of Done MVP: dua belas langkah di atas dapat
  diselesaikan oleh 4 pemain nyata dalam satu sesi 30--45 menit (sesi
  pendek lewat config) tanpa error di Output, tanpa duplikasi item, dan
  dengan wipe yang bersih (tidak ada Instance sisa di Workspace/Runtime).
  Arsitektur tidak boleh menghambat Flee, CTF, Alliance, atau Surrender.

  -----------------------------------------------------------------------

# 24. Balancing dan Testing

## 24.1 Parameter yang Harus Configurable

Semua parameter berikut disimpan di ReplicatedStorage/Shared/GameConfig
(atau modul config turunannya). Tidak ada angka balancing di dalam
logika service.

  ------------------------------------------------------------------------
  **Parameter**                   **Nilai awal**       **Bagian config**
  ------------------------------- -------------------- -------------------
  **Day duration**                1 menit 30 detik     Phases.Day

  **Night Preparation / Raid /    30 detik / 2 menit / Phases.\*
  Night Ending**                  30 detik

  **Resource drop**               Per node/tier        Resources

  **Resource respawn**            3--7 menit (+jitter) Resources.Respawn

  **Crafting cost**               Tabel recipe         RecipeConfig

  **Building health**             Tabel piece          BuildConfig

  **Weapon damage**               Per senjata          CombatConfig

  **Monster damage / detection    Tabel monster        MonsterConfig
  range**                                              

  **Extraction material**         Group vs Solo        ExtractionConfig

  **Solo extraction time / Group  6 / 4 menit          ExtractionConfig
  extraction time**                                    

  **Team capacity / Alliance      4 / 4 (target awal   Social
  capacity**                      2--4)                

  **Loot bag despawn**            5 menit              Loot

  **Respawn timer**               5--15 detik (naik    Spawn
                                  bertahap)            
  ------------------------------------------------------------------------

## 24.2 Metode Playtest

  ------------------------------------------------------------------------
  **Tahap**          **Peserta**               **Fokus**
  ------------------ ------------------------- ---------------------------
  **Studio Local     1 developer, 2--4 client  Replikasi, Remote, bug
  Server**           simulasi (Test \> Local   logika multiplayer.
                     Server)                   

  **Playtest teman** 4--8 orang                Keterbacaan, rasa
                                               gather/craft, titik
                                               frustrasi.

  **Private beta**   10--24 orang              Keseimbangan, performa,
                                               exploit.

  **Public alpha**   Terbuka terbatas          Retensi, durasi sesi,
                                               kemenangan per jenis.
  ------------------------------------------------------------------------

## 24.3 Data yang Dicatat

-   Waktu ke craft pertama, ke klaim base pertama, ke kematian pertama.

-   Penyebab kematian (PvP / monster / lingkungan) per malam.

-   Laju resource per menit dan ketimpangan antar-pemain.

-   Tingkat bertahan malam (nights survived) per grup dan jenis grup
    (Solo vs Team).

-   Percobaan dan keberhasilan Flee; durasi dari aktivasi sampai hasil;
    solo vs group.

-   Jumlah CTF dan Surrender; pilihan Join vs Reject.

-   Titik drop-off pemain (keluar sebelum menit X).

-   Performa: Heartbeat server, jumlah Instance, memori, ping rata-rata.

-   Gunakan log server sederhana dahulu; evaluasi AnalyticsService
    Roblox bila diperlukan.

# 25. Quality Control dan Register Keputusan

## 25.1 Pemeriksaan Konsistensi Desain

  ----------------------------------------------------------------------------
  **\#**   **Pemeriksaan**            **Status**                **Rujukan**
  -------- -------------------------- ------------------------- --------------
  **1**    Tidak ada kontradiksi      Lulus; Release base dan   Bab 8.5, 13.2
           antar-mekanik.             Defeat CTF diseragamkan.  

  **2**    Solo dan Team sama-sama    Lulus: Solo Extraction,   Bab 4, 13
           punya jalur layak.         CTF solo, base solo.      

  **3**    Flee tidak otomatis        Lulus: hanya              Bab 13.1, 19.3
           mengakhiri server.         SessionService yang boleh 
                                      End.                      

  **4**    Pemain tersisa tetap bisa  Lulus.                    Bab 13
           menang lewat                                         
           CTF/Surrender.                                       

  **5**    Solo Extraction mungkin    Lulus: bahan 2×, waktu    Bab 13.1
           dengan syarat lebih berat. 1,5× **\[PROPOSED\]**.    

  **6**    Temporary Alliance tidak   Lulus.                    Bab 4
           mengubah Permanent Team.                             

  **7**    Full loot hanya untuk      Lulus.                    Bab 7
           barang bawaan.                                       

  **8**    Kematian karena monster    Lulus.                    Bab 8.1
           tidak memicu recruitment.                            

  **9**    Semua objective dan reward Lulus.                    Bab 21
           divalidasi server.                                   

  **10**   Roadmap mengikuti          Lulus; lihat dokumen      Bab 23
           dependensi dan realistis   Roadmap.                  
           untuk solo dev.                                      
  ----------------------------------------------------------------------------

## 25.2 Register Keputusan \[PROPOSED\]

Semua keputusan di bawah ini **belum final**. Peninjauan dijadwalkan
setelah playtest MVP. Ubah nilai di GameConfig bila memungkinkan; jika
memerlukan perubahan aturan, catat di dokumen ini.

  --------------------------------------------------------------------------------
  **ID**     **Keputusan**                 **Lokasi**   **Konsekuensi / catatan**
  ---------- ----------------------------- ------------ --------------------------
  **P-01**   Pemain per server 16--24      Bab 2        Terlalu sedikit = server
                                                        sepi; terlalu banyak =
                                                        beban AI dan PvP kacau.

  **P-02**   Friendly fire: Team off,      Bab 4        Pengkhianatan sekutu
             Alliance on                                mungkin; butuh indikator
                                                        sekutu jelas.

  **P-03**   Late join sebagai Solo hingga Bab 5        Menjaga fairness;
             akhir Night 1                              mengurangi pemain jika
                                                        server sepi.

  **P-04**   Loot Bag despawn 5 menit;     Bab 7        Menjaga performa; tidak
             combat tag 30 detik                        ada loot abadi.

  **P-05**   Pilihan recruitment timeout   Bab 8        Mencegah stall dan rekrut
             20 dtk; cooldown 10 menit                  berulang.

  **P-06**   Release base: klaim lepas,    Bab 8.5      Menghindari snowball;
             struktur decay 25%                         menambah perebutan.

  **P-07**   Radius klaim 60 stud, jarak   Bab 9        Menentukan kepadatan base
             min. antar-base 120                        di pulau.

  **P-08**   Respawn protection 10 dtk;    Bab 12       Mengurangi spawn camping.
             titik respawn ≥ 80 stud dari               
             killer                                     

  **P-09**   Offline protection (damage    Bab 12       Melindungi yang
             ×0,25, storage aman, flag tak              disconnect; base tidak
             bisa diambil)                              abadi karena wipe.

  **P-10**   Jumlah komponen dan waktu     Bab 13.1     Perlu tuning agar Solo
             Flee (Group 4 mnt, Solo 6                  sulit tapi mungkin.
             mnt)                                       

  **P-11**   Extraction gagal: 50%         Bab 13.1     Memberi risiko tanpa
             komponen jatuh; cooldown                   menghapus progres.
             terminal 3 mnt                             

  **P-12**   Alliance boleh masuk manifest Bab 13.1     Menambah peluang
             Group Extraction                           kolaborasi; membuka
                                                        pengkhianatan.

  **P-13**   Flag hanya bisa diambil saat  Bab 13.2     Konsisten dengan raid
             Raid Active                                malam; mengurangi
                                                        aktivitas siang.

  **P-14**   Capture Point netral di peta  Bab 13.2     Memaksa carrier
             (2--3 titik)                               menyeberang peta;
                                                        alternatif: titik di base
                                                        penyerang.

  **P-15**   Grup Defeat (CTF) tetap       Bab 13.2     Menjaga engagement; butuh
             bermain sebagai Solo dengan                pemulihan seimbang.
             kit kecil                                  

  **P-16**   Akhir sesi: timer 120 mnt,    Bab 14       Menentukan panjang sesi
             atau ≤ 1 grup aktif                        dan hasil.

  **P-17**   Reconnect grace 5 menit;      Bab 13--14   Mencegah deadlock; risiko
             anggota disconnect \> 3 mnt                griefing.
             tidak menghalangi Surrender                

  **P-18**   Minimal 1 pemain memulai sesi Bab 5        Solo dapat mulai tanpa
             \[DECIDED\]                                menunggu pemain lain;
                                                        PvP bisa lebih jarang.

  **P-19**   Monetisasi Class: Robux       Bab 17       Keputusan 16 Des 2026:
             atau grinding; produk lain                 Class memberi modifier
             mengikuti keputusan masing-masing           gameplay; class/level
                                                         yang sama tetap dapat
                                                         diperoleh lewat grind.
  --------------------------------------------------------------------------------

# 26. Glosarium

  ---------------------------------------------------------------------------
  **Istilah**                **Arti**
  -------------------------- ------------------------------------------------
  **Alliance**               Kerja sama sementara antar-pemain tanpa mengubah
                             Permanent Team.

  **Base**                   Area yang diklaim dengan Claim Flag dan dibangun
                             struktur di dalamnya.

  **CTF**                    Capture the Flag; mencuri bendera base lawan dan
                             menyetorkannya ke Capture Point.

  **DataStore**              Layanan penyimpanan persisten Roblox
                             (DataStoreService).

  **Extraction Point**       Lokasi/terminal untuk aktivasi Flee the Island.

  **Full loot**              Semua barang bawaan dijatuhkan saat mati.

  **Gathering Point**        Lobby zona aman tempat formasi grup.

  **GameConfig**             ModuleScript berisi semua parameter yang dapat
                             di-tuning.

  **Graybox**                Level kasar tanpa seni final untuk menguji
                             gameplay.

  **Group**                  Unit pemain dalam sesi: Solo (1 orang) atau Team
                             (maks 4).

  **Hostile**                Relasi default antar-pemain yang bukan
                             Team/Alliance.

  **Loot Bag**               Objek penampung item yang dijatuhkan saat mati.

  **Luau**                   Bahasa skrip Roblox.

  **MVP**                    Minimum Viable Product; versi terkecil yang
                             dapat dimainkan.

  **Night Report**           Ringkasan statistik satu malam.

  **Permanent Team**         Tim yang bertahan selama satu sesi.

  **Recruitment**            Sistem pilihan Join/Reject setelah kalah PvP.

  **Release**                Pelepasan klaim base saat grup kehilangan
                             anggota asli.

  **Remote                   Mekanisme komunikasi client↔server Roblox.
  (RemoteEvent/Function)**   

  **Server-authoritative**   Server memutuskan hasil; client hanya meminta
                             dan menampilkan.

  **Service**                Modul server yang memiliki satu area tanggung
                             jawab (InventoryService, dll.).

  **Surrender Victory**      Kemenangan karena semua anggota aktif satu grup
                             lawan memilih Join.

  **Vertical slice**         Potongan kecil game yang lengkap dari awal
                             sampai akhir dengan kualitas representatif.

  **Wipe**                   Reset penuh state sesi; data permanen tetap.
  ---------------------------------------------------------------------------

# 27. Referensi

Dokumentasi teknis resmi ada di **Roblox Creator Hub**:
https://create.roblox.com/docs. Karena nama dan perilaku API dapat
berubah, selalu cek halaman terbaru. Kata kunci pencarian yang relevan
di situs tersebut:

-   \"Data stores\" (DataStoreService, UpdateAsync, batas request,
    session locking).

-   \"Remote events and callbacks\" dan \"Security tactics and cheat
    mitigation\".

-   \"Pathfinding\" (PathfindingService, AgentParameters).

-   \"ProximityPrompt\", \"CollectionService\", \"Raycasting\",
    \"OverlapParams\".

-   \"Instance streaming\" (StreamingEnabled).

-   \"Luau type checking\" dan \"ModuleScript\".

-   \"MarketplaceService\" (Game Pass, Developer Product,
    ProcessReceipt).

-   \"Text filtering\" (TextService:FilterStringAsync) dan kebijakan
    Community Standards serta pengaturan kematangan konten.

-   Dokumen pendamping: **NIGHTFALL_Development_Roadmap_v1.docx**.
