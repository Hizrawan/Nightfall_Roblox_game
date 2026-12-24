# Combat poses, bow, weapon models and loot

**Poses** (`src/client/Controllers/WeaponPoses.luau`): R15 swings, punches and the bow are key poses (grip position, tool direction, edge, hips,
chest, feet) solved with two-bone IK and baked by `CombatAnim`. Contact happens at the `Windup` of `CombatConfig`, which is when the server
checks the hit: change both together. While moving only the upper body plays. R6 uses the old poses in `CombatAnim`.

**Bow**: `BowDraw` -> server answers `BowState(true)` (or `false` = refused, the client asks again while the button is held) -> `BowRelease(point)`.
The server solves the launch angle (`CombatMath.LaunchPitch`) and flies the arrow in `Systems/Projectiles`; damage happens only on contact.
`RangedShot` lets every client draw the same arc, `RangedHit` says where it stopped. Numbers: `GameConfig.Combat.Bow`.

**Models**: `art/blender/weapons/RAX_Weapons.blend` -> GLB -> `glb_to_meshes.py` -> `src/tools/PropMeshes/<Id>.json` -> in Studio (edit mode)
`require(game.ServerStorage.Tools.PropMeshBuilder).install("<Id>")` / `.installChest()`, then Ctrl+S. Meshes must be centred on zero before
upload (the builder does it). The previous templates are in `ServerStorage.WeaponModels_Backup`. `HeldItem` (Player attribute, set by
InventoryService) shows everybody's tool to everybody.

**Loot**: `LootMath.Roll` is shared by monster drops (`MonsterConfig.Drops`) and chests (`LootConfig`, `ChestService`, timers in
`GameConfig.Chests`). Found tools have 50-100% durability. Chests refill at the start of each day.

# Gathering

**Rule**: trees and rocks are cut with a normal attack while the matching tool is in hand; everything else (bush, berries, scrap, fuel, water,
crates) is taken whole with one press of E or the on-screen prompt. What glows can be harvested; scenery trees and rocks do not glow.

**Speed**: `ResourceConfig` `Power` per tool tier. Tree 8 / 4 / 2 hits, rock 10 / 5 / 3 hits (wood / stone / iron, `ResourceConfig.HitsFor`, checked
by `tests/run`). `Yield` is for the whole node, so a better tool gives the same amount, only faster. `SoftCap.PerMinute` is 120.

**Flow**: `CombatService` swing -> `ResourceService.AttackNode` -> `NodeHit` (point, direction, attackerId) -> `ResourceController` effects. On the last
hit the tree falls along `direction` for `BreakSeconds`, then the server drops the logs there; stump / rubble (attribute `Remains`) stay until respawn.

**Animations**: ChopTree, MineRock, PickUp are keys in `GatherPoses` (from `art/blender/resources/RAX_Resources.blend` via `clip_to_keys.py`); `WeaponPoses`
fits them to the limb lengths of the avatar, `CombatAnim` plays them. No uploaded clip is needed. **Sounds**: `GameConfig.Resources.Sounds`, played by `WorldSound`; ids were chosen by description, not by ear.

**Models**: Blender -> `glb_to_meshes.py` -> `src/tools/PropMeshes` -> `PropMeshBuilder.installResource("<Id>")` in edit mode, then Ctrl+S. `<NodeType>2` is a
random second look, `Drop<ItemId>` the dropped item. Old ones: `ServerStorage.ResourceModels_Backup`, `DecorArt_Backup`.

**Every tree can be chopped**: at session start `ResourceService.adoptSceneryTrees` turns the `Oak` / `Pine` art of `DecorArt` into `Tree` nodes (zone "Wild")
and stashes the originals in `ServerStorage.SessionScenery`; `Reset` puts them back. Decor rocks stay scenery. Placing a foundation clears a stump on that cell.

**E prompts** hang above the model (`Systems/PromptAnchor`, `GameConfig.Interaction.PromptGap / PromptLift`): use it for every new prompt on a loot model.

# Crafting, recipes and armor

Data: `RecipeConfig` (19 recipes, tabs Tools / Weapons / Armor / Base / Supplies), `ItemConfig`, `ArmorConfig`. Path: starter wood tools -> stone tools and wood
armor -> scrap (by hand, press E) and Hide (hunting) -> iron tools, which are made FROM the stone tool. Everything is crafted at a Crafting Table (E prompt, no HUD
button): each team gets one beside its flag (`StationService.placeHomeTable`), more can be crafted. `lune run tests/recipe_config` plays that path and fails when a recipe
can not be reached, a better item is cheaper, or a text is missing.

| Armor | Blocks | Hits | Cost |
|---|---|---|---|
| Wood | 15% | 40 | 16 Wood, 8 Fiber |
| Stone | 25% | 70 | 24 Stone, 8 Fiber, 3 Hide (Workbench) |
| Iron | 38% | 120 | 18 Scrap, 8 Fiber, 6 Hide (Workbench) |

One slot, worn from the bag with `EquipFromBag(index)` (0 = take off), the first suit is put on by itself. `CombatService.throughArmor` lowers player and monster
hits (not hunger, thirst or falls). It drops with the loot on death. Look: `ArmorService` welds `ServerStorage.ArmorModels/<Id>` to the limbs. Models:
`art/blender/armor/make_armor.py` -> `PropMeshBuilder.installArmor`.

# HUD

`HudKit` holds the layout: hotbar in the middle, survival buttons left (they are the hunger / thirst meters), menu buttons right (touch: 2 x 2 block on the left).
Pictures come from `ItemIcon` (viewport of the real model, copied by `IconService` to `ReplicatedStorage.ItemIcons`): a new item with a model needs no icon work.
Short texts to the player: `HudKit.message`. Panels that cover the HUD use `HudKit.panelGui` and `UIState.set("panel", ...)`.

## Sounds

`SoundConfig` (shared) lists every combat, monster and raid sound: asset, loudness, silence to skip, pitch. `WorldSound.PlaySpec(entry, position?)`
plays it. New monster: add its id under `SoundConfig.Monsters`. Only server-confirmed events make a hit sound. Use Pro Sound Effects assets
(licensed for Roblox), not uploads from other games.

## Shadows of nodes

`GameConfig.Visual.Shadows`: only the main part of a node and parts of 8 studs or more cast a shadow; on touch devices only nodes within 100
studs of the camera do (`cullShadows` in `ResourceController`). Measured in Studio at District 4: most shadow triangles come from the animated
terrain grass (`Terrain.Decoration`), not from models. A script may not change that property: it is a setting of the place.

Nearby events: swings, arrows, animations, node hits and turret shots go only to players within `GameConfig.EventRange` (`Systems/Nearby`). Node respawns still go to everybody.
