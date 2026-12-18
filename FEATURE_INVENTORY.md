# FEATURE INVENTORY - Nightfall (Roblox)

Audit of the repository as committed at `40266dc` (18 Dec 2026). Static, read-only code audit: nothing was
run in Roblox Studio, and `lune`, `selene`, `luau-lsp` and `rojo` were not available in the audit environment
(see `AUDIT_REPORT.md` section "Verification method"). A status is never based only on a file existing.

**Status legend**

| Status | Meaning |
|---|---|
| IMPLEMENTED & WORKING | Feature exists and I can verify it is functional (engine-provided behaviour or fully inspectable pure data/logic). |
| IMPLEMENTED BUT UNVERIFIED | Code is complete by inspection, but it has no recorded runtime test and I could not run it. |
| PARTIALLY IMPLEMENTED | Some functionality exists; an important component is missing. |
| BROKEN | Code exists but its logic cannot work as intended. |
| PLACEHOLDER | Mockup / temporary / unset data only. |
| NOT IMPLEMENTED | No real implementation found. |
| NOT APPLICABLE | Not relevant to the game as designed. |

Column notes: **Files** = the main modules, not every consumer. **Implemented / Missing** = what the code
really does vs what the feature still lacks. **Deps** = systems it relies on. **Evidence & test** = why the
status was chosen and what to do to confirm it in Studio.

---

## A. Core Gameplay

| Feature | Status | Files | Implemented | Missing | Deps | Evidence & test |
|---|---|---|---|---|---|---|
| Player spawning (lobby) | IMPLEMENTED BUT UNVERIFIED | `SpawnService.luau`, `Systems/LobbyBuilder.luau`, `WorldConfig.luau` | Runtime-built lobby platform with the only `SpawnLocation` (`LobbySpawn`); stray island spawns retired | Runtime confirmation | WorldConfig.Lobby | Code creates the spawn before players join (`SpawnService.Init`). Test: Play, you spawn on the platform. |
| Session entry / teleport to world | IMPLEMENTED BUT UNVERIFIED | `SessionService.luau`, `SpawnService.luau`, `LobbyUI.luau`, `GroupController.luau` | Start request validated (group, inside box), countdown, unassigned -> Solo, groups placed on the Gathering Point ring | Per-player consent (server-wide start is by design), runtime test | Lobby zone, groups, phase | `SessionService.RequestStart` + `BeginSession`. Test with 2 clients. |
| Character movement | IMPLEMENTED & WORKING | Roblox default controller; `Systems/MoveSpeed.luau` | Engine movement; the project only centralises `WalkSpeed` writes in MoveSpeed | - | - | Engine-provided; the only project change is speed modifiers, verified in code. |
| Sprinting | IMPLEMENTED BUT UNVERIFIED | `MovementService.luau`, `MoveController.luau`, `MoveSpeed.luau` | Hold Shift, server-owned stamina, WalkSpeed multiplier, touch hold button | Gamepad binding (the header claims "keyboard/gamepad" but only LeftShift/RightShift are handled); runtime test | Movement config | Code path complete. Test on PC + phone; try a gamepad. |
| Jumping | IMPLEMENTED & WORKING | Roblox default | Engine default jump | - | - | No project code changes it. |
| Stamina | IMPLEMENTED BUT UNVERIFIED | `MovementService.luau`, `SurvivalHUD.luau` | Drain while moving, regen delay, min to start, `Stamina`/`Sprinting` attributes + bar | Stamina is not reset at session wipe (runners are kept until the player leaves) | Movement | Test drain/regen and the HUD. |
| Health | IMPLEMENTED BUT UNVERIFIED | `character/Health.server.luau` (empty), `SurvivalService.luau` | Humanoid health; custom regen in SurvivalService; default regen replaced by an empty script | Verify the empty **Script** really replaces Roblox's default **LocalScript** regen (class mismatch risk) | - | Inspect the character's scripts in Studio Play mode. |
| Death | IMPLEMENTED BUT UNVERIFIED | `CombatService.luau`, `DeathScreenUI.luau` | `Died` -> full loot drop, death cause, `DeathInfo`, `PlayerKilled` signal | - | Combat, Loot | Test PvE / environment deaths; PvP death is currently impossible (see B). |
| Respawn | IMPLEMENTED BUT UNVERIFIED | `CombatService.luau`, `SpawnService.luau` | Roblox respawn, spot in own base or Gathering Point away from enemies, 10 s protection + ForceField | Growing respawn timer (Roblox default used) | Combat, Base, Spawn | Test respawn after each death cause. |
| Player interaction | IMPLEMENTED BUT UNVERIFIED | ProximityPrompts in Resource/Base/Building/CaptureFlag/Extraction/Loot/LobbyBuilder | Server-created prompts for gather, doors, flags, extraction, loot, lobby stations | Prompt text is only client-localised for prompts carrying `ActionKey`/`NameKey` (see J / technical debt) | - | Test every prompt in Studio. |
| Inventory (bag + hotbar) | IMPLEMENTED BUT UNVERIFIED | `InventoryService.luau`, `InventoryController.luau`, `InventoryUI.luau` | 20 bag + 5 hotbar slots, atomic Add/Remove/Exchange/Move/TakeAll, server-authoritative, full snapshots | No `InventoryMove` / `InventoryDrop` remotes, so players cannot move or drop items | ItemConfig | Unit-testable logic; test in Studio. |
| Equipment (equip) | IMPLEMENTED BUT UNVERIFIED | `InventoryService.luau`, `InventoryUI.luau`, `CombatAnim.luau` | Hotbar slot selection (`HotbarSelect`), held-tool model, held tool used by gathering/combat | No armor slots; tools in the bag cannot be equipped (no move remote) | Inventory | Test pick-up / put-away and gather with the held tool. |
| Loot system | IMPLEMENTED BUT UNVERIFIED | `LootService.luau`, `CombatService.luau`, `MonsterService.luau` | Server bags with prompts, merge, 60-bag cap, 5 min despawn, full player loot on death | Manual drop of a single item | Inventory | Kill a boar, take its bag; die with items and take your own bag. |
| Currency (Coins) | IMPLEMENTED BUT UNVERIFIED | `ProgressionData.luau`, `RewardService.luau`, `RankHUD.luau`, `ShopService.luau` | Coins in PlayerProgression, paid only by RewardService, spent by the shop/classes, HUD | - | Progression | Test a session-end grant and a shop purchase. |
| Experience (XP) | IMPLEMENTED BUT UNVERIFIED | `RankService.luau`, `RewardService.luau` | XP from nights, defeats, monsters, crafts, base claims, victories, session end | - | Progression, core signals | Check XP after each source. |
| Level progression | IMPLEMENTED BUT UNVERIFIED | `RankMath.luau`, `ProgressionConfig.luau`, `RankService.luau` | XP curve to level 50, tiers, level-up Coins, stored level | - | Progression | Accumulate XP and watch the level in the HUD. |

## B. Combat

| Feature | Status | Files | Implemented | Missing | Deps | Evidence & test |
|---|---|---|---|---|---|---|
| Melee attacks | IMPLEMENTED BUT UNVERIFIED | `CombatService.luau`, `CombatHUD.luau`, `CombatAnim.luau` | Click / R / touch button, wind-up, server cone hit, cooldown, durability wear | - | Inventory, Group | Test 2 players + boar. |
| Attack combos | NOT IMPLEMENTED | - | Single swings only | Combo chains | - | No combo code exists. |
| Attack animations | IMPLEMENTED BUT UNVERIFIED | `CombatAnim.luau`, `CombatConfig.luau` | Procedural per-style poses (Punch/Slash/Chop/Mine/Thrust/Draw) | Rig-quality animation clips, blending | - | Watch each weapon swing. |
| Hit detection | IMPLEMENTED BUT UNVERIFIED | `CombatService.luau`, `CombatMath.luau`, `Systems/Sight.luau` | Cone + range + line of sight, wider-cone retry, structures ray, ranged ray | - | - | Test edge cases (behind a wall, moving target). |
| Damage calculation | IMPLEMENTED BUT UNVERIFIED | `CombatConfig.luau`, `CombatService.luau` | Flat per-weapon damage; melee vs structures x0.3 | Crit/multipliers outside this | - | Compare damage numbers with CombatConfig. |
| Critical hits | NOT IMPLEMENTED | - | - | - | - | No code. |
| Blocking | NOT IMPLEMENTED | - | - | - | - | No code ("Blocking" only appears as words in comments). |
| Dodging | NOT IMPLEMENTED | - | - | - | - | No dodge; stepping out of range during the wind-up avoids a hit. |
| Stagger | NOT IMPLEMENTED | - | - | - | - | No code. |
| Knockback | NOT IMPLEMENTED | - | - | - | - | No code. |
| Player versus Player combat | **BROKEN** | `CombatService.luau:331-341`, `GroupService.luau:588-602` | Melee/ranged hit path exists | Correct relation check | GroupService | `applyPlayerHit` blocks unless relation is `"Enemy"`/`"Neutral"`, but `GetRelation` returns `"Hostile"` for enemies, so every hostile hit is answered `Blocked / Teammate` (Locale `combat.blocked.Teammate`). Test: two players in different groups, swing at each other. |
| Player versus Environment combat | IMPLEMENTED BUT UNVERIFIED | `CombatService.luau`, `MonsterService.luau` | Melee and bow hits on monsters/wildlife, kill credit, loot | - | Monster | Test with boar/stalker. |
| Combat feedback | IMPLEMENTED BUT UNVERIFIED | `CombatHUD.luau`, `Types.luau` | Hit/kill/hurt/blocked messages, hitmarker flash | Directional damage indicator | - | Visual check. |
| Weapon switching | IMPLEMENTED BUT UNVERIFIED | `InventoryService.luau`, `CombatService.weaponOf` | Held hotbar weapon wins, else best carried | No dedicated weapon wheel | Inventory | Equip two weapons and compare damage. |
| Ranged combat (bow trial) | IMPLEMENTED BUT UNVERIFIED | `CombatService.luau`, `CombatConfig.luau`, `CombatAnim.luau` | Server hitscan, arrow consumed per accepted shot, tracer remote | Ammo is not refunded if the shot is interrupted | Inventory | Shoot a target and a wall. |
| Weapon durability | IMPLEMENTED BUT UNVERIFIED | `InventoryService.luau`, `CombatConfig.luau` | Wear per landed hit, item breaks at 0 | No repair path for weapons | Inventory | Hit many times and watch durability. |

## C. Monster / AI

| Feature | Status | Files | Implemented | Missing | Deps | Evidence & test |
|---|---|---|---|---|---|---|
| Monster spawning / population | IMPLEMENTED BUT UNVERIFIED | `MonsterService.luau`, `MonsterMath.luau`, `GameConfig.Monsters` | Phase-driven population, budgets, ring spawn, despawn | - | Phase, World | Watch populations across a full day/night. |
| AI state machine | IMPLEMENTED BUT UNVERIFIED | `MonsterService.luau` | Idle, Patrol, Detect, Chase, Attack, Search, Return, Despawn | Base Brute / ranged / special states | - | Observe state attribute on models. |
| Patrol | IMPLEMENTED BUT UNVERIFIED | `MonsterService.luau` | Random patrol point inside PatrolRadius, avoids safe zones | - | Pathfinding | Watch monsters roam. |
| Idle | IMPLEMENTED BUT UNVERIFIED | `MonsterService.luau` | Timed pause between patrols | - | - | - |
| Detection | IMPLEMENTED BUT UNVERIFIED | `MonsterService.luau`, `Systems/Sight.luau` | Radius by aggression, line of sight, campfire light avoidance, class reduction | - | - | Approach from behind a wall / near a campfire. |
| Aggro / target selection | IMPLEMENTED BUT UNVERIFIED | `MonsterService.luau`, `MonsterMath.TargetScore` | Distance + threat score, provoked boars | - | - | Hit a boar from range. |
| Chasing / pathfinding | IMPLEMENTED BUT UNVERIFIED | `MonsterService.luau` | PathfindingService with direct-MoveTo fallback, stuck detection, leash | - | Navmesh | Chase a player around a base. |
| Attacking players | IMPLEMENTED BUT UNVERIFIED | `MonsterService.luau`, `CombatService.DamagePlayer` | Wind-up, re-check at hit, cooldown, bridge to combat | - | Combat bridge | Stand close and take a hit. |
| Attack animations | PARTIALLY IMPLEMENTED | `CombatAnim.luau` | Client-side neon slash FX on `MonsterAttack` | Actual rig animation | - | Watch a monster attack. |
| Damage to players | IMPLEMENTED BUT UNVERIFIED | `CombatService.luau:761-778` | Single damage rule set, protection + safe zone apply | - | - | Take monster damage. |
| Taking damage | IMPLEMENTED BUT UNVERIFIED | `MonsterService.Damage` | HP in the service, attacker threat, target switch | - | Combat | Hit a monster. |
| Hit reactions | PARTIALLY IMPLEMENTED | `CombatAnim.flashMonster` | Brief colour flash | Real hit reaction animation | - | Visual check. |
| Death animations | PARTIALLY IMPLEMENTED | `MonsterService.killMonster`, `CombatAnim` | Death flash, model removed after 0.75 s | Real death animation | - | Kill a monster. |
| Loot drops | IMPLEMENTED BUT UNVERIFIED | `MonsterService.dropLoot`, `LootService.luau` | Weighted drops through the loot bag | - | Loot | Kill a boar. |
| Respawning | PARTIALLY IMPLEMENTED | `MonsterService.populate` | Population is refilled over time | No per-monster respawn point / corpse; no respawn of named elites | - | Observe over a night. |
| Monster models | PLACEHOLDER | `MonsterConfig.luau`, `ServerStorage/MonsterModels` (empty in repo) | Graybox root part + accent; FBX/PNG files exist in `assets/monsters` | The FBX are not installed in the repository's place; no locomotion animation | Art pipeline | Install via `MonsterRigInstaller` in Studio. |
| Wildlife (boars) | IMPLEMENTED BUT UNVERIFIED | `MonsterService.luau`, `MonsterConfig.luau` | Day animals, territorial charge, provoke, drops Food | Fleeing at low HP, taming | - | Approach a boar. |

## D. Resource Gathering

| Feature | Status | Files | Implemented | Missing | Deps | Evidence & test |
|---|---|---|---|---|---|---|
| Tree harvesting | IMPLEMENTED BUT UNVERIFIED | `ResourceService.luau`, `ResourceConfig.luau` | Tree nodes, Axe required and held, yield, depletion, respawn | - | World graybox, Inventory | Hold an axe and gather. |
| Stone mining | IMPLEMENTED BUT UNVERIFIED | same | Rock nodes, Pickaxe required and held | - | - | Hold a pickaxe and gather. |
| Resource nodes spawning | IMPLEMENTED BUT UNVERIFIED | `ResourceService.SpawnNodes` | Counts per zone from ResourceConfig, ground + safe/no-build/spawn-clearance checks | Spawns every node in one frame (hitch) | WorldBuilder markers | Start a session and count nodes. |
| Gathering animations | PARTIALLY IMPLEMENTED | `ActionAnim.luau`, `CombatAnim.luau` | Generic procedural gather swing + tool id | Per-tool clips, node shake | - | Visual check. |
| Gathering tools (class/tier/held) | IMPLEMENTED BUT UNVERIFIED | `ResourceService.luau`, `ItemConfig.luau` | Held tool class + tier gate, distinct `NeedAxe` / `HoldTool` codes | More tiers (only tier 0/1 exist) | Inventory | Try each node with/without the tool. |
| Hit detection (distance) | IMPLEMENTED BUT UNVERIFIED | `ResourceService.onTriggered` | Server distance, cooldown, alive, group check | - | - | Walk away and gather. |
| Resource health / depletion | IMPLEMENTED BUT UNVERIFIED | `ResourceService.deplete` | Health attribute, tier power, depleted visual, prompt disabled | - | - | Hit a node until it empties. |
| Resource respawning | IMPLEMENTED BUT UNVERIFIED | `ResourceService.deplete` | Jittered timer, clamped, respawns in place, generation guard | - | - | Wait 3-7 min. |
| Resource drops / rewards | IMPLEMENTED BUT UNVERIFIED | `ResourceService.yieldFor` | Tier yield multiplier, soft cap, Forager bonus, inventory add | - | Inventory | Compare yields with/without tool. |
| Gathering feedback | IMPLEMENTED BUT UNVERIFIED | `GatherFeedback`, `ResourceController` | Toast, failure reason, animation | - | - | Visual check. |
| Anti-farm soft cap | IMPLEMENTED BUT UNVERIFIED | `ResourceService.luau` | Per-minute cap with reduced yield, never below 1 | - | - | Gather rapidly for a minute. |

## E. Extraction

| Feature | Status | Files | Implemented | Missing | Deps | Evidence & test |
|---|---|---|---|---|---|---|
| Extraction point / terminal | IMPLEMENTED BUT UNVERIFIED | `ExtractionService.buildTerminal` | Neon terminal at the ExtractionPoint zone with a prompt | A dedicated extraction area design | World | Walk to the extraction zone. |
| Extraction interaction | IMPLEMENTED BUT UNVERIFIED | `ExtractionService.activate` | Prompt starts a run, pools cost from everyone in the zone | Explicit consent of the other participants | Group | Trigger with 1 and 2 players. |
| Extraction countdown | IMPLEMENTED BUT UNVERIFIED | `ExtractionService.tick` | Duration from the mode, members must stay in the zone (grace on leave) | - | - | Start and wait. |
| Extraction conditions | IMPLEMENTED BUT UNVERIFIED | `ExtractionService.activate` | Item cost, team/solo mode by group size, zone, cooldown | No raid/phase condition | Inventory | Try without the items. |
| Successful extraction | IMPLEMENTED BUT UNVERIFIED | `ExtractionService.tick`, `VictoryService` | Victory "Flee", inventory cleared, player sent to lobby | - | Victory | Complete a run. |
| Failed extraction | IMPLEMENTED BUT UNVERIFIED | `ExtractionService.fail` | Members leaving / dying aborts, 50% of the spent items dropped, cooldown | - | Loot | Leave the zone. |
| Extraction rewards | PARTIALLY IMPLEMENTED | `RankService`, `VictoryService` | Victory record + XP, stats | Loot retention, cosmetics, any "raid reward" tied to what you extracted | Progression | Check XP after fleeing. |
| Loot retention | NOT IMPLEMENTED | `ExtractionService` | - | Everything is cleared (`InventoryService.Clear`) and the session inventory is not persisted | - | By design per the current code; it is a design decision to revisit for an extraction game. |
| Death penalties | IMPLEMENTED BUT UNVERIFIED | `CombatService.dropLoot` | Full inventory dropped as a bag at death | Meta/progression penalty (GDD 8.2 waits for a stat penalty) | Loot | Die and check the bag. |
| PvP during extraction | **BROKEN** | `CombatService.luau:335` | Same hit path as normal PvP | PvP damage | GroupService | Blocked by the relation bug (see B). |
| Extraction UI / markers | IMPLEMENTED BUT UNVERIFIED | `ExtractionUI.luau`, `CompassHUD.luau` | Banner, countdown, compass marker | - | - | Visual check. |

## F. Raid / Game Session

| Feature | Status | Files | Implemented | Missing | Deps | Evidence & test |
|---|---|---|---|---|---|---|
| Session lifecycle state machine | IMPLEMENTED BUT UNVERIFIED | `SessionService.luau` | Lobby -> Starting -> InSession -> Ending -> Wipe -> Lobby, token guards, safe() steps | Runtime test | Everything | Play two sessions in a row. |
| Raid phases / day-night cycle | IMPLEMENTED BUT UNVERIFIED | `PhaseService.luau`, `PhaseController.luau` | Timestamp-based Day -> NightPreparation -> RaidActive -> NightEnding, server time only | - | - | Watch the HUD through a night. |
| Raid timer | IMPLEMENTED BUT UNVERIFIED | `SessionService.luau`, `PhaseService.luau` | Session timeout (30 min Studio / 120 min live) + phase countdowns | Session `MinDuration` is unused | - | Let a session time out. |
| Map boundaries | PARTIALLY IMPLEMENTED | `WorldConfig.luau`, `CaptureFlagService.luau`, `MonsterService.luau` | Flags return out of bounds, monsters despawn far away, island geometry | No player boundary / kill plane (only Roblox's default falling-parts height) | World | Walk/swim out of the island. |
| Player matchmaking | NOT IMPLEMENTED | - | - | Skill/party matchmaking (Roblox server browser only) | - | Not in the MVP design. |
| Player joining / late join | IMPLEMENTED BUT UNVERIFIED | `SessionService.handleLatePlayer` | Solo late join until day 1 ends, then spectator; grouped reconnect placed alone | Reconnect grace period | Group, Spawn | Join mid-session. |
| Player leaving / disconnect | PARTIALLY IMPLEMENTED | `GroupService`, `BaseService`, `AllianceService`, `RecruitmentService` | Lobby removes the group; mid-session membership is kept; bases are released when no original member is online; alliance grace | Reconnect grace / offline raid protection | - | Leave mid-session and rejoin. |
| Raid completion / session end | IMPLEMENTED BUT UNVERIFIED | `SessionService.End/Wipe` | Timeout, summary, wipe after 30 s, all runtime cleared | Victories never end the session (by design) | - | Watch a full session end. |
| Raid rewards | IMPLEMENTED BUT UNVERIFIED | `RewardService`, `RankService` | Session-end Coins, session XP, victory XP | Loot-based rewards | Progression | Check the balance after a session. |
| Lobby start flow | IMPLEMENTED BUT UNVERIFIED | `SessionService.luau`, `LobbyUI.luau` | Immediate (10 s, min 1) or Wait for 4 (30 s), server counts players in the box | Per-player consent (server-wide by design) | Lobby | Test both modes with several clients. |
| Victory summary | IMPLEMENTED BUT UNVERIFIED | `VictoryService.luau`, `VictoryUI.luau` | Announced victories + end-of-session summary + personal totals | No ranking screen | NightRecord | End a session. |

## G. Inventory / Item

| Feature | Status | Files | Implemented | Missing | Deps | Evidence & test |
|---|---|---|---|---|---|---|
| Item definitions | IMPLEMENTED & WORKING | `ItemConfig.luau` | 21 item ids with kind, stack, rarity, tool class/tier, durability, station type | More tools / iron tier | - | Pure data, consumed by every item system (verified by inspection). |
| Item rarity | PARTIALLY IMPLEMENTED | `ItemConfig.luau`, `ScoutMarkers.luau`, `ShopUI.luau` | Rarity on items and cosmetics; Scout marks rare nodes | No rarity-driven stats or loot tables | - | Visual check. |
| Item stacking | IMPLEMENTED BUT UNVERIFIED | `InventoryService.luau` | Per-item stack size, partial stacks, merge on move | - | - | Gather more than one stack. |
| Item pickup | IMPLEMENTED BUT UNVERIFIED | `LootService.luau` | Prompt -> AddStack -> feedback, partial pickup when full | - | Inventory | Take a loot bag. |
| Item dropping | NOT IMPLEMENTED | - | Only automatic loot on death | A player-initiated drop remote/UI | - | No `InventoryDrop` remote exists. |
| Equipment slots | PARTIALLY IMPLEMENTED | `InventoryService.luau`, `InventoryUI.luau` | 5-slot hotbar with selection | Armor / accessory slots | - | - |
| Weapon inventory | IMPLEMENTED BUT UNVERIFIED | `CombatService.weaponOf` | Held weapon, else best carried | - | - | Try every weapon. |
| Armor inventory | NOT IMPLEMENTED | - | - | - | - | No armor items or slots. |
| Consumables | IMPLEMENTED BUT UNVERIFIED | `SurvivalService.luau`, `SurvivalHUD.luau` | Food, Water, Bandage (F/G/J/K) | More consumables | Inventory | Eat and drink. |
| Medkits | PARTIALLY IMPLEMENTED | `RecipeConfig.luau`, `SurvivalService.luau` | Bandage item heals; Medic can heal allies | A MedKit item (art exists) | Class | Craft and use a bandage. |
| Item tooltips | PARTIALLY IMPLEMENTED | `InventoryUI.luau` | Item names / counts in slots | Hover tooltips with stats and description | - | - |
| Item persistence | NOT IMPLEMENTED | - | - | Session inventory is wiped by design; only meta data is saved | - | A design decision, not a bug. |

## H. Progression

| Feature | Status | Files | Implemented | Missing | Deps | Evidence & test |
|---|---|---|---|---|---|---|
| XP | IMPLEMENTED BUT UNVERIFIED | `RankService.luau`, `RewardService.luau` | XP from 8 gameplay sources, session caps, LiveOps multipliers | - | Progression | Check each source. |
| Levels | IMPLEMENTED BUT UNVERIFIED | `RankMath.luau`, `ProgressionConfig.luau` | Curve to 50, tiers, level rewards | - | - | Gain a level. |
| Class system | IMPLEMENTED BUT UNVERIFIED | `ClassService.luau`, `ClassConfig.luau`, `ClassMath.luau` | 5 classes x 3 levels, Coins/Robux purchase, rank gate, locked snapshot per session | Robux products (ProductId 0) | Progression, Shop, Session | Buy and use a class. |
| Class selection | IMPLEMENTED BUT UNVERIFIED | `ClassService.luau`, `ClassUI.luau` | Lobby-only selection, `ClassUpdated` snapshot | - | - | Pick a class in the lobby. |
| Class abilities | IMPLEMENTED BUT UNVERIFIED | `ClassModifiers.luau` + consumers | Passive modifiers (gather, bag, build cost, food, hunger, detection, bandage, regen, scout) | Active abilities | Core services | Read the modifier in game. |
| Skill progression | PARTIALLY IMPLEMENTED | `ClassConfig.luau` | Class levels only | Skill tree / separate skills | - | - |
| Unlockable content | IMPLEMENTED BUT UNVERIFIED | `ClassConfig.luau`, `CosmeticConfig.luau` | Classes and cosmetics | - | - | - |
| Permanent upgrades | IMPLEMENTED BUT UNVERIFIED | `ClassConfig.luau` | Class levels are permanent | - | - | Rejoin and keep the class. |
| Progress saving | IMPLEMENTED BUT UNVERIFIED | `ProgressionService.luau`, `ProgressionData.luau` | DataStore + session lock + migration + validation | Overlap-safe writer (see technical debt) | - | Rejoin and check the balance. |

## I. UI / UX

| Feature | Status | Files | Implemented | Missing | Deps | Evidence & test |
|---|---|---|---|---|---|---|
| Main menu | NOT APPLICABLE | - | Roblox joins straight into the lobby | - | - | The lobby is the entry screen. |
| Lobby UI | IMPLEMENTED BUT UNVERIFIED | `LobbyUI.luau` | Mode choice, team list, my group, countdown status, in-box gate | - | Group | Test with 2-4 clients. |
| HUD (phase, compass, rank, survival) | IMPLEMENTED BUT UNVERIFIED | `PhaseHUD`, `CompassHUD`, `RankHUD`, `SurvivalHUD` | Phase + two countdowns, compass markers, level/XP/Coins, health/hunger/thirst/stamina | - | - | Visual check. |
| Health bar | IMPLEMENTED BUT UNVERIFIED | `SurvivalHUD.luau` | Humanoid health bar | - | - | Take damage. |
| Stamina bar | IMPLEMENTED BUT UNVERIFIED | `SurvivalHUD.luau` | Stamina bar from the player attribute | - | Movement | Sprint. |
| Inventory UI | IMPLEMENTED BUT UNVERIFIED | `InventoryUI.luau` | Hotbar always in session, bag panel, gather toast | Move/drop actions | - | Open the bag. |
| Equipment UI | PARTIALLY IMPLEMENTED | `InventoryUI.luau` | Hotbar buttons | Armor / loadout screen | - | - |
| Interaction prompts | IMPLEMENTED BUT UNVERIFIED | Server prompts + `ResourceController` | Roblox prompt UI, localized where marked | Server-side locale text for other prompts | - | Walk around and hold E. |
| Loot notifications | IMPLEMENTED BUT UNVERIFIED | `CombatHUD.luau` | Toast on pickup / full | - | - | Pick up a bag. |
| Damage indicators | PARTIALLY IMPLEMENTED | `CombatHUD.luau` | Text feedback + hitmarker | Directional indicator, floating damage numbers | - | Get hit from different sides. |
| Monster health bars | NOT IMPLEMENTED | - | - | World-space HP bar | - | No BillboardGui is created for monsters. |
| Extraction indicators | IMPLEMENTED BUT UNVERIFIED | `ExtractionUI.luau`, `CompassHUD.luau` | Banner, countdown, marker | - | - | Start an extraction. |
| Death screen | IMPLEMENTED BUT UNVERIFIED | `DeathScreenUI.luau` | Cause text, killer name, respawn countdown, red tint | - | DeathInfo | Die. |
| Respawn screen | PARTIALLY IMPLEMENTED | `DeathScreenUI.luau` | Countdown while dead | Separate respawn choice screen | - | - |
| Settings | NOT IMPLEMENTED | - | - | Any settings menu (graphics, audio, keybinds) | - | No settings code exists. |
| Tutorial | IMPLEMENTED BUT UNVERIFIED | `TutorialService.luau`, `TutorialUI.luau`, `TutorialConfig.luau` | 5-step checklist in real sessions, hints, skip, one reward | Separate safe practice session (design decision open) | Many core signals | Play as a new account. |
| Mobile compatibility | PARTIALLY IMPLEMENTED | `UIKit.luau` + controllers | `applyScale` on many panels, touch buttons, 44 px targets | Full touch/gamepad audit; overlapping sprint/attack buttons; older panels not audited | - | Device emulator, all panels. |

## J. Audio / Visual Feedback

| Feature | Status | Files | Implemented | Missing | Deps | Evidence & test |
|---|---|---|---|---|---|---|
| Weapon sound effects | NOT IMPLEMENTED | - | - | Any SFX | - | No Sound instance is created anywhere in `src`. |
| Monster sound effects | NOT IMPLEMENTED | - | - | - | - | - |
| Gathering sound effects | NOT IMPLEMENTED | - | - | - | - | - |
| Footsteps | NOT IMPLEMENTED | - | - | - | - | - |
| Ambient audio | NOT IMPLEMENTED | - | - | - | - | - |
| Hit effects | PARTIALLY IMPLEMENTED | `CombatAnim.luau`, `CombatHUD.luau` | Neon slash parts, hit flash, GUI hitmarker | Particles, impact decals, sound | - | Visual check. |
| Damage effects | PARTIALLY IMPLEMENTED | `CombatAnim.luau` | Hurt animation, red flash for monsters | Blood/impact FX | - | - |
| Particle effects | NOT IMPLEMENTED | - | - | No `ParticleEmitter` exists in the project | - | - |
| Screen shake | NOT IMPLEMENTED | - | - | - | - | - |
| Camera effects | NOT IMPLEMENTED | - | - | - | - | - |
| Lighting | PARTIALLY IMPLEMENTED | `PhaseController.luau` | ClockTime follows the phase, lobby golden hour | No Atmosphere, fog, bloom, colour grading, sun rays, night lighting design | - | Watch a night. |
| Environment effects | PARTIALLY IMPLEMENTED | `WorldBuilder.luau`, `LobbyBuilder.luau` | Terrain, river, lake, decor, lobby plaza | Weather, fog, ambient motion | - | Visual check. |
| Animation transitions | PARTIALLY IMPLEMENTED | `CombatAnim.luau` | Procedural poses with priorities | Blending / real clips / state transitions | - | Visual check. |

## K. Data / Backend

| Feature | Status | Files | Implemented | Missing | Deps | Evidence & test |
|---|---|---|---|---|---|---|
| DataStore usage | IMPLEMENTED BUT UNVERIFIED | 5 DataStores + leaderboard stores | Versioned, unique store names; ordered stores for boards | - | - | Enabled API access in Studio. |
| Player data saving / loading | IMPLEMENTED BUT UNVERIFIED | `ProgressionService`, `CosmeticService`, `PlayerStatsService` | Session locks, migration, retries, never-overwrite-on-failure | Overlap-safe single writer | - | Rejoin test. |
| Inventory persistence | NOT IMPLEMENTED | - | - | Session inventory is intentionally not saved | - | By design. |
| XP / currency persistence | IMPLEMENTED BUT UNVERIFIED | `ProgressionService`, `RewardService` | Coins/XP/idempotency keys in one commit | - | - | Rejoin test. |
| Error handling | PARTIALLY IMPLEMENTED | `Main.server.luau`, services | Server boot isolates failures, loops pcall'd, Session steps protected | Client bootstrap has no pcall; several fire-and-forget threads | - | Force a bad module in Studio. |
| Data validation | IMPLEMENTED BUT UNVERIFIED | `ProgressionData`, `CosmeticData`, `RewardMath`, `ModerationMath` | Migrate/clean/invariants on every write | - | - | Lune tests exist. |
| RemoteEvent security | IMPLEMENTED BUT UNVERIFIED | `Remotes.luau` + handlers | 97 named RemoteEvents, no RemoteFunction, no generic action remote, type checks + rate limits | A few handlers rely on the called function to validate | - | Penetration test in Studio. |
| Server-side authority | IMPLEMENTED BUT UNVERIFIED | All services | Client sends intent; server decides position, damage, rewards, prices | - | - | Review + exploit test. |
| Exploit prevention | PARTIALLY IMPLEMENTED | - | Dev flags Studio-guarded, admin list server-only, prices server-side | PvP bug, no reconnect grace, extraction pooling without consent, lobby start for all | - | See technical debt. |
| Session locks / save race safety | PARTIALLY IMPLEMENTED | `ProgressionService.save`, `CosmeticService.save`, `PlayerStatsService.save` | Session lock + version counters | Overlap after `FlushTimeoutSeconds`; entries discarded on remove | - | Reproduce with a slow fake DataStore. |

## L. Monetization

| Feature | Status | Files | Implemented | Missing | Deps | Evidence & test |
|---|---|---|---|---|---|---|
| Gamepasses | NOT IMPLEMENTED | - | - | Everything (not in the design) | - | - |
| Developer Products | PARTIALLY IMPLEMENTED | `ShopService.luau`, `ShopConfig.luau`, `ClassService.luau`, `ClassConfig.luau` | Single ProcessReceipt, product handlers, idempotent receipts, save-before-grant | Real ProductIds (all are 0) | - | Create products in Creator Hub. |
| Robux purchases | PLACEHOLDER | `ShopConfig.luau`, `ClassConfig.luau` | The prompt code exists but every product id is 0, so nothing can be bought with Robux | Product ids | - | `release_check.py` warns. |
| XP boosts | NOT IMPLEMENTED | - | LiveOps multiplies XP during events | Purchasable boosts | - | - |
| Class progression boosts | PLACEHOLDER | `ClassService.luau`, `ClassConfig.luau` | Robux class unlock/upgrade code path | Product ids | - | - |
| Consumable purchases | NOT IMPLEMENTED | - | - | - | - | - |
| Purchase validation | IMPLEMENTED BUT UNVERIFIED | `ShopService.processReceipt` | Server-side price/currency, product lookup, receipt id, rank + level re-check | - | - | Test a real purchase. |
| Receipt processing | IMPLEMENTED BUT UNVERIFIED | `ShopService.luau` | One callback, retries, NotProcessedYet on uncertainty, PurchaseGranted after save | - | - | Test rejoin / double receipt. |
| Reward delivery | IMPLEMENTED BUT UNVERIFIED | `CosmeticService`, `ProgressionService` | Item + receipt saved together; Coins debited atomically | - | - | Rejoin and keep the item. |

---

## Status summary (counted from the tables above)

| Status | Count |
|---|---:|
| IMPLEMENTED & WORKING | 3 |
| IMPLEMENTED BUT UNVERIFIED | 92 |
| PARTIALLY IMPLEMENTED | 26 |
| BROKEN | 2 |
| PLACEHOLDER | 3 |
| NOT IMPLEMENTED | 25 |
| NOT APPLICABLE | 1 |
| **Total** | **152** |

"IMPLEMENTED & WORKING" is used sparingly: the default movement/jump controller and the item data table are
the only things I can fully verify without a Roblox runtime. Everything else that has complete code is marked
UNVERIFIED, because no Studio session, no `lune` run and no `selene` / `luau-lsp` run happened in this audit.
