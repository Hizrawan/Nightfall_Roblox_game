# Asset audit — everything in `assets/` vs. what this game can use

Audited 19 Dec 2026 against the systems that exist today (survival gathering/crafting,
building pieces, lobby plaza, island zones, melee combat). `assets/` holds ~54 Kenney packs
plus `assets/monsters/` (the two Blender monster FBXs, already the MonsterService source —
not Kenney). All Kenney packs ship under Kenney's licence terms (`License.txt` per pack).

**Style warning that applies to every "implement" verdict below:** Kenney models are flat,
low-poly and chunky. The island's current dressing is semi-realistic Blender work and the
lobby is a detailed blocky build. Mixing the two is a visual decision that must be checked
in Studio per asset — import one, look at it next to its neighbours, then decide. Nothing
here is wired automatically; each row names the exact game slot it would fill.

## Implement — matches an existing system

| Pack | Assets to take | Game slot |
|---|---|---|
| **Survival Kit** (the obvious one) | `tool-axe.fbx`, `tool-axe-upgraded.fbx`, `tool-pickaxe.fbx`, `tool-pickaxe-upgraded.fbx` | Alt/additional held-tool templates: `WeaponModels.<ToolId>` is generic (CombatAnim clones whatever template matches the item id), so dropping these in as `WoodAxe`/`IronAxe` etc. works with zero code. The Blender-built tools already installed there are the more detailed match — Kenney's are the fallback if a template is missing. |
| | `tent.fbx`, `tent-canvas.fbx`, `bedroll.fbx`, `campfire-pit.fbx` | Camp dressing: Gathering Point plaza, beach spawn, base-claim clearings (new decor models under `Workspace/World`, `CanQuery=false`). |
| | `chest.fbx`, `box-large-open.fbx` | The future **StorageChest** building piece (blocked on StorageService, same as the Blender `StorageChest` template). |
| | `workbench.fbx`, `workbench-anvil.fbx`, `workbench-grind.fbx` | Workbench station variants (StationService already clones `StationModels.Workbench`). |
| | `signpost.fbx`, `fence.fbx`, `fence-fortified.fbx` | Zone signposts at Gathering Point/Extraction; `fence-fortified` as an alt look for the Fence building piece. |
| **Pirate Kit** | `mast.fbx` + ropes, `boat-row-*.fbx`, `barrel.fbx`, `crate.fbx`, `cannon*.fbx`, `flag-pirate*.fbx` | The **Shipwreck zone** dressing (hull already Blender-built; cannons/barrels/pennant flags dress the beach and dock). |
| **Graveyard Kit** | `crypt-*.fbx`, `tombstone`/`cross*`, `dead tree` pieces, `character-skeleton.fbx` (static) | **Ruins zone** dressing — night-time mood props and a static skeleton by the Capture temple. (The ghost/vampire/zombie characters are static meshes; animated use would need the monster rig treatment MonsterService already uses for its own models.) |
| **Nature Kit** | extra `tree_*`, `rock_*`, `cliff_*` variants | More node/decor variety for Tree/Rock nodes. Medium priority — style differs most from current decor, test visually first. |
| **Food Kit** | `apple.fbx`, `banana.fbx`, `bottle*.fbx`, bread/meat pieces | World models for the `Food`/`Water` item pickups and loot-bag contents (today InventoryUI is text-only; a held/ground food prop is the cheap win). |
| **Furniture Kit** | `bedSingle/Bunk`, `bookcase*`, `bench*`, table/chair pieces | Future interior building pieces (a "Furniture" category in BuildingConfig) for bases — only after the pieces exist in code. |
| **Fantasy Town Kit / Castle Kit / Modular Dungeon Kit** | individual props only (stalls, pillars, banners, portcullis) | Selective dressing: Ruins pillars (dungeon kit), lobby market props. The lobby and island are already fully built sets — do not bulk-import these. |
| **Brick Kit / Building Kit** | `barricade-*`, `border-*` modular wall pieces | Alt wall/barricade looks for the Fence/Wall pieces; low priority, the Blender pieces already cover the slots. |

## Maybe later — needs a system that does not exist yet

| Pack | Why wait |
|---|---|
| **Cube Pets, Mini Characters, Blocky Characters, Animated Characters \*** | Cute characters with no NPC/pet system to put them in. The animation packs' idle/run/jump are covered in `docs/KENNEY_ANIMATIONS.md`. |
| **Tower Defense Kit / Tower Defense (Classic)** | The Turret building piece already exists (Blender ballista). Re-skinning it with a TD turret is possible but off-theme for a fantasy island. |
| **Factory Kit / City Kit – Industrial** | A few salvage props (pipes, tanks) could dress the Shipwreck scrap area; the rest is modern industry. |
| **Mini Dungeon, Retro Fantasy Kit** | Ruins-zone dressing candidates — same selective-prop approach as Graveyard; pick whichever set looks better in Studio and skip the other. |

## Reject — off-theme for a fantasy survival island

Weapon Pack (modern firearms — the game is melee + bow), Car Kit / Toy Car Kit / Racing Kit /
Train Kit / Road Pack / Watercraft Pack (no vehicles; roads are asphalt), Space Kit /
Space Station Kit / Modular Space Kit / Blaster Kit (sci-fi), City Kit – Commercial /
Suburban / Roads, Holiday Kit, Mini Market, Mini Arcade, Mini Skate, Minigolf Kit,
Marble Kit, Coaster Kit, Platformer Kit, Prototype Kit (urban/modern/graybox — the game
already has its own graybox in BuildingConfig and its own finished lobby/island builds).

## Suggested order

1. Survival Kit camp set (tent + bedroll + campfire pit) at the Gathering Point — cheapest
   visible win, same slots as existing decor code.
2. Pirate Kit Shipwreck dressing (mast, cannons, barrels, pennant flags).
3. Graveyard Kit pieces in Ruins (crypts, crosses, dead trees).
4. Kenney Survival tools as `WeaponModels` fallbacks for Wood/Iron tools until the Blender
   Wood templates are uploaded and installed (build is done — `art/out/glb/WoodAxe.glb`,
   `WoodPickaxe.glb`; the Studio upload + `PropModelInstaller.install("WoodAxe")` step is
   still manual, like the other 54).
5. Everything else only when its system lands (StorageService → chest; furniture pieces →
   Furniture Kit).
