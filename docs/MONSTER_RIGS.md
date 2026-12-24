# Rig dan animasi monster (Wild Boar, Feral Lynx, Goblin, Alpha Beast)

Referensi: `art/RAX Monster Character Sheets reference.png`. Sumber: `art/blender/monsters/RAX_Monsters.blend`
(mesh, rig, semua klip sebagai action `<Id>_<Klip>`; Alpha Beast di sana hanya salinan rig dari Studio).

| Id | Klip |
| --- | --- |
| WildBoar | Idle, Walk, Run, Charge, Attack (tusk), Hurt, Death |
| FeralLynx | Idle, Walk, Run, Leap, Attack (swipe), Hurt, Death |
| Goblin | Idle, Walk, Run, Attack (tombak), Hurt, Death |
| AlphaBeast | Idle, Hurt, Death (Run dan AttackSwipe: lihat `BOSS_MONSTERS.md`) |

AnimationId ada di `MonsterConfig.<Id>.Animations`; KeyframeSequence yang diunggah ada di
`ServerStorage.<Id>_Animations` (attribute `AssetId`).

Kapan klip diputar (`MonsterAnim`): Walk saat patroli (`Monsters.PatrolSpeedFactor`), Run di atas 65% kecepatan, Charge
menggantikan Run saat mengejar pemain, Leap menggantikan Attack bila monster datang sambil berlari. Death dibekukan di
pose akhir sampai badan dihapus (`Monsters.CorpseSeconds`).

## Mengganti mesh

1. Ekspor `assets/monsters/<Id>.glb` dari Blender (mesh + armature, tanpa animasi), lalu File > Import 3D di Studio.
2. Pindahkan hasilnya ke `ServerStorage.MonsterMeshes.<Id>_Rig`.
3. `require(game.ServerStorage.Tools.MonsterRigInstaller).install("<Id>")` (skala dan ukuran root di `BONE_RIGS`).

## Mengganti animasi

1. Ubah action di Blender, ekspor GLB beranimasi (`<Id>_anim.glb`, mode NLA tracks).
2. `python3 art/blender/monsters/glb_to_clips.py <folder glb> src/tools/MonsterClips <Id>`
3. `require(game.ServerStorage.Tools.MonsterClipBuilder).build("<Id>", "<Klip>")` membuat KeyframeSequence yang cocok
   dengan rig di Studio (arah rest bone dari importer tidak berpengaruh). Unggah, lalu isi id-nya di `MonsterConfig`.

Attack harus mendarat pada `AttackWindup` (Boar 0,4 s; Lynx 0,35 s; Goblin 0,4 s).
