# AUDIT REPORT - Nightfall (Roblox)

| | |
|---|---|
| **Project** | Nightfall - multiplayer survival, open-world PvP, base building and extraction (Rojo / strict Luau) |
| **Repository** | `/home/hizrawando/Documents/Projects/roblox/Nightfall_Roblox_game` |
| **Commit audited** | `40266dc` ("install all 54 art assets into Studio templates..."), 18 Dec 2026 |
| **Audit date** | 18 Dec 2026 |
| **Scope** | Entire repository: 140 `src` modules (41,443 lines), 22 test files (11,315 lines), configs, docs, assets, art pipeline |
| **Nature** | Static, read-only code audit. No project file was modified. The only files written are the four audit documents. |
| **Companion documents** | `FEATURE_INVENTORY.md` (full matrix), `TECHNICAL_DEBT.md` (findings), `GAMEPLAY_FLOW.md` (flow + gaps), `docs/AUDIT_KEAMANAN.md` (earlier security audit) |

> **Naming note:** the audit brief calls the game *RAX - Raid, Acquire, Extract*. The repository, the GDD and
> every identifier use **Nightfall**; no "RAX" string exists in `src` or `docs`. This report audits the
> repository as it is. If RAX is a rename in progress, the code has not been renamed yet.

---

## Verification method and limits

**What I did:** read the source, configs, tests and design docs; reconstructed every system and its
dependencies; traced remotes end to end; ran the static checks that were available.

**What I could run in this environment:**

| Check | Result |
|---|---|
| `python3 scripts/release_check.py` | **0 errors, 2 warnings** (Robux offers `TrailMoon` and `SkinNightwalker` have `ProductId 0`) |
| `stylua --check src` | **FAIL** - one formatting diff in `src/tools/MonsterRigInstaller.luau:184` |
| Require-graph analysis (custom script) | 140 modules, 629 edges, **0 dependency cycles** |

**What I could NOT run:** Roblox Studio / a live server (no Roblox runtime here), `lune` (tests),
`selene` (lint), `luau-lsp` (type-check), `rojo` (build). They are not installed in the audit environment.
Therefore:

- No feature is called "working" because I saw it run. Statuses separate *code verified by inspection*
  from *runtime verified* (see the legend in `FEATURE_INVENTORY.md`).
- Test results quoted from the project's own documents are marked as such; I did not run them.
- Behaviour that depends on the Roblox engine (physics, DataStore timing, streaming, `BanAsync`) is
  "verify in Studio", not "confirmed".

---

## 1. Executive Summary

Nightfall is a **large, unusually disciplined codebase** with a complete server-authoritative core loop
and an extensive meta-game, built in about one week (55 commits, 11-17 Dec 2026). The architecture rules
are actually followed: no dependency cycles, lower-level services never require higher-level ones, one
RemoteEvent per action (97, no RemoteFunctions), a single reward door, a single `ProcessReceipt`, and
`--!strict` in all 140 files.

The main risks are not architectural:

1. **PvP is broken** by a stale relation check in `CombatService`, which also makes Recruitment and
   Surrender unreachable (CRITICAL).
2. **Nothing has ever been runtime-verified.** Every milestone is documented as "written, not run in
   Studio"; the only Studio-verified work is the 3D asset install. 92 of 152 features are "implemented but
   unverified".
3. **DataStore save races remain** in the three player-data services (previously reported in
   `docs/AUDIT_KEAMANAN.md`, still present).
4. **Live-ops remote overrides cannot work** because they write to the deep-frozen `GameConfig`.
5. **Presentation is early:** no audio at all, almost no VFX, graybox monster rigs, lighting limited to
   `ClockTime`.

**Feature counts (152 identified, see `FEATURE_INVENTORY.md`):**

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

**Overall Development Readiness: 52 / 100** - a strong code foundation that is not yet a proven game.

**Top findings**

| # | Finding | Severity | Reference |
|---|---|---|---|
| 1 | Hostile players can never be damaged (relation compared with non-existent values) | CRITICAL | TD-01 |
| 2 | Overlapping saves can roll back Coins/XP/items; entries dropped on failed save; rejoin race | HIGH | TD-02/03/04 |
| 3 | Live-ops overrides write to a frozen table and silently fail | HIGH | TD-05 |
| 4 | CI is red (stylua) | HIGH | TD-06 |
| 5 | PlayerStats can double-count or lose counters | HIGH | TD-07 |
| 6 | Client controller failure kills the rest of the client UI | HIGH | TD-08 |
| 7 | Sprint and attack touch buttons overlap | HIGH (touch) | TD-09 |
| 8 | Nothing verified in a real runtime | HIGH (risk) | TD-10 |
| 9 | Extraction clears the inventory: no loot retention, the extraction genre's main reward | Design gap | FEATURE_INVENTORY E |
| 10 | No audio, no particles, no lighting atmosphere | Presentation gap | Section 10 |

---

## 2. Project Architecture

### 2.1 Rojo layout (`default.project.json`)

| Repository path | Roblox location | Count / lines |
|---|---|---|
| `src/shared` | `ReplicatedStorage/Shared` | 38 modules, 7,628 lines |
| `src/server/Bootstrap` | `ServerScriptService/Bootstrap` | 1 Script, 108 lines |
| `src/server/Services` | `ServerScriptService/Services` | 39 ModuleScripts, 17,113 lines |
| `src/server/Systems` | `ServerScriptService/Systems` | 9 modules, 2,405 lines |
| `src/client/Main.client.luau` | `StarterPlayer/StarterPlayerScripts/Main` | 1 LocalScript, 88 lines |
| `src/client/Controllers` | `StarterPlayer/StarterPlayerScripts/Controllers` | 48 modules, 12,052 lines |
| `src/character/Health.server.luau` | `StarterPlayer/StarterCharacterScripts/Health` | 1 Script, 3 lines (comments only) |
| `src/tools` | `ServerStorage/Tools` | 3 Studio tools, 2,046 lines |

The project also declares empty `Workspace/World`, `Workspace/Runtime`, `ReplicatedStorage/Assets`,
`ReplicatedStorage/WeaponModels` and `ServerStorage/{ItemModels,BuildingModels,MonsterModels,PropMeshes,
ResourceModels,StationModels,PropModels}`. There is **no `StarterGui` content** (every UI is created at
runtime by LocalScripts), no `Teams` (custom groups), and no `SoundService` usage.

### 2.2 Boot sequence

**Server** (`Main.server.luau`): `Remotes.createAll()` -> require the 39 services in the explicit
`SERVICE_ORDER` -> `Init()` all (state only) -> `Start()` each in `task.spawn`, with per-service `pcall`
isolation (a failing service is skipped and the boot warns `BOOT INCOMPLETE`).

**Client** (`Main.client.luau`): require the 45 controllers in `CONTROLLER_ORDER` -> `Init()` -> `Start()`
each in `task.spawn`. (Unlike the server, there is no `pcall` isolation: one bad controller aborts the rest -
TD-08.) Two commented-out entries (`InputController`, `UIController`) point at modules that do not exist;
they are inert.

### 2.3 Communication

- **97 named RemoteEvents** (0 RemoteFunctions), one per action, no generic remote. Every name is
  referenced on both the client and the server side (checked programmatically), and
  `release_check.py` enforces that every `Remotes.get` name is declared.
- **Signals** (`shared/Util/Signal.luau`) for server-internal events (`PlayerKilled`, `Recorded`,
  `NightSurvived`, ...). Meta services only listen.
- **Player attributes** for replicated display state (`Hunger`, `Thirst`, `Stamina`, `Sprinting`,
  `CarryingFlag`, `LobbyClass`).
- **ProximityPrompts** for world interaction; the server decides what a prompt does.
- **Server-created instances** (base flags, structures, nodes, bags, monsters, stations) under
  `Workspace/Runtime`, cleared at every wipe.

### 2.4 System dependency map (core loop)

```mermaid
flowchart LR
    Phase[PhaseService] --> Monster[MonsterService]
    Phase --> Raid[RaidService]
    Phase --> Night[NightRecordService]
    Group[GroupService] --> Spawn[SpawnService]
    Group --> Inv[InventoryService]
    Group --> Base[BaseService]
    Group --> Combat[CombatService]
    Inv --> Res[ResourceService]
    Inv --> Craft[CraftingService]
    Inv --> Station[StationService]
    Inv --> Base
    Inv --> Build[BuildingService]
    Inv --> Surv[SurvivalService]
    Inv --> Loot[LootService]
    Base --> Build
    Build --> Combat
    Loot --> Combat
    Monster --> Combat
    Combat --> Spawn
    Combat --> Surv
    Phase --> Capture[CaptureFlagService]
    Base --> Capture
    Combat --> Capture
    Capture --> Victory[VictoryService]
    Extract[ExtractionService] --> Victory
    Combat --> Recruit[RecruitmentService]
    Group --> Recruit
    Recruit --> Surrender[SurrenderService]
    Surrender --> Victory
    Victory --> Session[SessionService]
    Session --> ALL[e v e r y t h i n g]
```

`SessionService` is the deliberate orchestrator (it requires 20 services plus `LobbyBuilder` and is loaded
last among the core). `MonsterService` and `CombatService` are bridged by a function table (`MonsterService.SetBridge`)
instead of requiring each other. `ClassModifiers` is the resolver that lets core services read class
bonuses without requiring `ClassService` (which requires `SessionService`).

**Full require graph:** 140 nodes, 629 edges, **0 cycles**. Most depended-on modules: `Remotes` (61
dependents), `GameConfig` (47), `Types` (44), `Signal` (38), `UIKit` (33), `Locale` (24), `RateLimiter` (22),
`GroupService` (21).

### 2.5 Architecture assessment

**Strengths:** clean Rojo split, server authority, explicit load order, service lifecycle convention
(`Init`/`Start`), signal-based decoupling, data-driven configs, heavy documentation headers, per-store
DataStore separation, a single economy and receipt path.

**Structural concerns:** a few modules are very large (`LobbyBuilder` 1,936 lines, `MonsterService` 1,443,
`LeaderboardService` 1,210, `BuildingService` 962, `ModerationService` 959);
`SessionService`'s central position makes it a change hotspot; all UI is built imperatively at runtime
(no design-time UI), and there is no shared notification/toast system (noted by the project itself).

---

## 3. Feature Inventory Matrix

The complete matrix of **all 152 identified features** (status, files, implemented, missing, dependencies,
evidence and test to confirm) is in **`FEATURE_INVENTORY.md`**, grouped by the audit categories A-L.

Summary per category:

| Category | Total | Implemented & Working | Implemented but Unverified | Partially Implemented | Broken | Placeholder | Not Implemented | N/A |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| A. Core Gameplay | 16 | 2 | 14 | 0 | 0 | 0 | 0 | 0 |
| B. Combat | 16 | 0 | 9 | 0 | 1 | 0 | 6 | 0 |
| C. Monster / AI | 17 | 0 | 12 | 4 | 0 | 1 | 0 | 0 |
| D. Resource Gathering | 11 | 0 | 10 | 1 | 0 | 0 | 0 | 0 |
| E. Extraction | 11 | 0 | 8 | 1 | 1 | 0 | 1 | 0 |
| F. Raid / Session | 11 | 0 | 8 | 2 | 0 | 0 | 1 | 0 |
| G. Inventory / Item | 12 | 1 | 4 | 4 | 0 | 0 | 3 | 0 |
| H. Progression | 9 | 0 | 8 | 1 | 0 | 0 | 0 | 0 |
| I. UI / UX | 17 | 0 | 10 | 4 | 0 | 0 | 2 | 1 |
| J. Audio / Visual | 13 | 0 | 0 | 5 | 0 | 0 | 8 | 0 |
| K. Data / Backend | 10 | 0 | 6 | 3 | 0 | 0 | 1 | 0 |
| L. Monetization | 9 | 0 | 3 | 1 | 0 | 2 | 3 | 0 |
| **Total** | **152** | **3** | **92** | **26** | **2** | **3** | **25** | **1** |

(Category counts are read from the same rows as the total; `FEATURE_INVENTORY.md` is the source of truth.)

---

## 4. Working Features

"Working" means I could fully verify it without a Roblox runtime:

- **Character movement and jumping** - Roblox's default controller; the project only routes `WalkSpeed`
  through `Systems/MoveSpeed` (verified: no other script writes a player's WalkSpeed).
- **Item definitions** - `ItemConfig` is pure data (21 items) consumed consistently by every item system.
- **Static architecture invariants** - no require cycles, all files `--!strict`, every remote declared and
  used on both sides, no RemoteFunctions, `release_check.py` passes.

Additionally, the project records (not verified by me) that the 54 Blender models were installed in Studio
on 17 Dec and that BuildingService/BaseService/StationService/ResourceService/StarterKit used them in a
playtest (`assets/README.md`). That confirms the *art integration*, not the gameplay systems around it.

Everything else with complete code is listed as **IMPLEMENTED BUT UNVERIFIED**, not as working.

---

## 5. Incomplete Features

26 features are PARTIALLY IMPLEMENTED; the most important:

| Feature | What exists | What is missing |
|---|---|---|
| Monster attack animations | Procedural slash FX | Rig animation |
| Monster hit reactions / death | Colour flash, 0.75 s removal | Real reaction/death animations |
| Monster respawning | Population refill | Per-monster respawn, corpses |
| Gathering animations | Generic procedural swing | Tool-specific clips, node reaction |
| Extraction rewards | Victory + XP | Loot retention, material reward |
| Map boundaries | Flag/monster out-of-bounds rules | Player boundary / kill plane |
| Player leaving | Group kept, base release, alliance grace | Reconnect grace / offline raid protection |
| Equipment slots | 5-slot hotbar | Armor / accessory slots |
| Item rarity | Data + some UI colour | Gameplay meaning |
| Medkits | Bandage | MedKit item (art exists) |
| Item tooltips | Names/counts in slots | Hover tooltips with stats |
| Skill progression | Class levels | Skill tree |
| Equipment UI | Hotbar buttons | Loadout / armor screen |
| Damage indicators | Text + hitmarker | Directional indicator, floating numbers |
| Respawn screen | Countdown on the death screen | Separate respawn screen |
| Mobile compatibility | Scaling on many panels, touch buttons | Full device audit, overlapping buttons |
| Hit / damage effects | Neon slash, flash, hitmarker | Particles, impact, sound |
| Lighting | `ClockTime` cycle | Atmosphere, fog, bloom, grading |
| Environment effects | Terrain and decor | Weather, ambient motion |
| Animation transitions | Procedural priorities | Blending / real clips |
| Error handling | Server isolation and pcalls | Client isolation, some fire-and-forget threads |
| Exploit prevention | Broad server authority | PvP bug, reconnect grace, extraction consent |
| Session locks / save safety | Lock + version counters | Single-flight writer, revision check |
| Developer Products | Full receipt pipeline | Real product ids |
| Robux purchases | Prompt code | Product ids (all 0) |
| Class Robux | Receipt handler | Product ids (all 0) |

---

## 6. Broken Features

### 6.1 PvP combat (CRITICAL)

`CombatService.applyPlayerHit` (lines 331-345) decides whether a hit is allowed with

```lua
if relation ~= "Enemy" and relation ~= "Neutral" and not friendlyFire then blocked = "Teammate"
```

but `GroupService.GetRelation` returns only `"Self" | "Team" | "Alliance" | "Hostile"` (`Types.Relation`).
A hostile target is therefore treated as a teammate and every hostile melee/ranged hit is discarded
(the attacker sees *Blocked: teammate*).

Cascades: no PvP kills -> no Join/Reject recruitment -> no Surrender victory; no PvP loot; no "Players
Defeated" stat or leaderboard movement; flag defenders cannot kill a carrier. CTF and Flee still work.

### 6.2 PvP during extraction

Same root cause (the extraction zone does not change the damage rules), so the "PvP interactions during
extraction" feature is equally broken.

No other feature is BROKEN by inspection. Two features are documented as reachable only through the PvP
path (Recruitment, Surrender) and are effectively unreachable - they are classified PARTIALLY/UNVERIFIED
in the inventory because their own code is complete.

---

## 7. Missing Features

25 features are NOT IMPLEMENTED (plus 3 placeholders and 1 N/A):

- **Combat depth:** combos, critical hits, blocking, dodging, stagger, knockback.
- **Extraction:** loot retention (the inventory is cleared on extraction; session inventory is never saved).
- **Session:** player matchmaking.
- **Inventory:** item dropping (only death drops), armor inventory, item persistence (by design).
- **UI:** monster health bars, settings.
- **Audio/VFX:** every sound (weapons, monsters, gathering, footsteps, ambient), particle effects, screen
  shake, camera effects.
- **Monetization:** gamepasses, XP boosts, consumable purchases.

Placeholders: monster models (graybox in the repo; the FBX art exists but is not installed in versioned
content), Robux shop purchases, Robux class levels. N/A: main menu (Roblox joins into the lobby).

---

## 8. Gameplay Flow Assessment

Full diagram and gap analysis: **`GAMEPLAY_FLOW.md`**.

Actual journey: join -> lobby platform -> walk into the Gathering Point box -> pick Solo/Team -> Start
(10 s or wait-for-4 30 s) -> teleport to the island -> Day/Night cycle -> gather, craft, claim a base, build,
survive, fight monsters, loot -> CTF capture or Flee extraction -> session timeout -> Victory Summary ->
wipe -> lobby again.

**Working transitions (by code):** lobby formation, start and teleport, the full PvE loop, death/respawn,
late join, wipe and restart.

**Broken or missing transitions:**
1. PvP defeat -> recruitment -> surrender (blocked by 6.1).
2. Extraction -> keeping anything you extracted (inventory cleared, only XP).
3. Disconnect -> rejoin with a grace window (none).
4. Start -> only the players who chose to start (the whole server is moved - a documented design decision).
5. Any runtime verification of the above.

The game is currently a **PvE survival extraction game** in code; the PvP/social half of the design is
written but unreachable.

---

## 9. Technical Debt

Full findings with evidence and fixes: **`TECHNICAL_DEBT.md`**. Priorities:

| Severity | Count | Highlights |
|---|---:|---|
| CRITICAL | 1 | PvP relation check (TD-01) |
| HIGH | 9 | DataStore save overlap / dropped entries / rejoin race (TD-02-04), LiveOps frozen config (TD-05), red CI (TD-06), stats double-count (TD-07), client bootstrap (TD-08), touch button overlap (TD-09), zero runtime verification (TD-10) |
| MEDIUM | 19 | Cross-store purchase rollback, stale failing test, no core-service tests, prompt localization, duplicate/dead config, spawn hitch, broadcast animations, tag scans, UI rebuilds, Health-script risk, extraction after session end, night-record stat error, release-check blind spot, stale README, class receipt retry, session-end flush race, memory growth, gamepad sprint |
| LOW | 11 | Arrow loss, map boundary, Runtime assumption, dead signals, empty admin list, placeholder product ids, empty style bible, stale `build.rbxl`, unused session fields, reward-id pruning, missing settings/audio |

The DataStore items (TD-02-04, TD-07) are not new: they were reported in `docs/AUDIT_KEAMANAN.md` on
16 Dec and the code has not changed since (git confirms). They remain the most important non-gameplay risk.

---

## 10. Visual Audit

The repository contains the *sources* of the visuals (Blender scripts, GLBs, textures), not the Roblox
place content: `build.rbxl` is an ignored, stale local artifact, and the terrain/lobby/installed templates
live only in the developer's Studio place. Visual quality is therefore judged from code, assets and docs.

| Area | Quality | Evidence / notes |
|---|---|---|
| Environment / terrain | **Needs Polish** | `WorldBuilder` generates fbm hills, a highlands massif, river, lake, material rules and ~1,168 decor parts. It is a procedural graybox-to-semi-realistic pass; not in the repo to inspect, and no style bible approved. |
| Trees, rocks, props | **Acceptable** | 54 procedural GLB models (400-2,400 tris each) with baked textures; installed per `assets/README.md`. |
| Buildings | **Acceptable** | 14 building templates (Foundation/Wall/Door/Roof + future pieces), verified visually in Studio per the asset log. |
| Monster models | **Placeholder** | Graybox root+accent in code; the WildBoar/NightStalker FBX and textures exist in `assets/monsters` but are not installed in the repository's place content, and there are no locomotion/attack/death animations. |
| Player models | **Missing (default)** | Roblox avatars; no class-specific characters or outfits beyond cosmetic colours. |
| Weapons | **Acceptable** | 8 held-tool/weapon templates; bow has a graybox fallback. |
| Animation | **Needs Polish** | Procedural pose-based swings and actions on the client (`CombatAnim`, 1,512 lines); no animation clips for monsters, no blending. |
| UI consistency | **Acceptable** | `UIKit` theme applied across the L13-restyled panels; some touch overlap (TD-09) and older panels not device-audited. |
| Lighting | **Needs Polish** | Only `Lighting.ClockTime` is driven by the phase; no Atmosphere, fog, bloom, colour correction or sun rays. |
| Materials | **Acceptable** | Terrain material rules (slope/height/noise), model materials, neon accents. |
| Particle effects | **Missing** | No `ParticleEmitter` anywhere. |
| Audio | **Missing** | No `Sound` is created anywhere; no SoundService usage; no audio assets in the repo. |

The visual direction ("realistic fantasy RPG, Monster Hunter atmosphere, earthy palette") exists in the
docs and in the asset generator, but the style bible is still an empty scaffold and the final look is not
approved.
**Unused assets (ready but not wired):** `Stairs`, `Ramp`, `Fence`, `Window`, `Ladder`, `SpikeTrap`,
`TorchPost`, `Watchtower`, `Turret`, `StorageChest` (future building pieces), `IronAxe` / `IronPickaxe`
(no recipe), `Barrel`, `Lantern` (props) and the small item models (the inventory is still text labels).
No duplicate scripts were found: every `src` module is either loaded by the bootstrap order lists or
required by another module.

---

## 11. Risk Assessment

| # | Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|---|
| R1 | PvP unreachable in any release | Certain today | Critical | Fix TD-01 and test 2-client PvP |
| R2 | Player data loss / rollback under DataStore trouble | Medium (needs slow store) | Critical (Coins, purchases, Robux items) | Fix TD-02-04 before monetization |
| R3 | Unknown runtime failures because nothing was ever run | High | High | First full Studio playtest (TD-10) |
| R4 | Live-ops config silently inactive | Certain | High (ops feature does nothing) | Fix TD-05 |
| R5 | CI red / release checks bypassed | Certain | High (process) | Fix formatting (TD-06) |
| R6 | Extraction has no loot reward - players may find the loop pointless | High (design) | High | Decide a loot-retention/reward design |
| R7 | No audio, minimal VFX - flat feel | Certain | Medium | P3 presentation pass |
| R8 | Touch UI overlap on phones | High on touch | Medium | Fix TD-09 and audit devices |
| R9 | No reconnect grace / offline raid protection | Medium | Medium | Grace window design |
| R10 | Robux products absent - monetization can not launch | Certain | Medium | Creator Hub products (L8/L12 docs) |
| R11 | No admins configured in live servers | Certain until set | Medium | Fill AdminList, run L10 Studio test |
| R12 | World/place not in version control - a lost `.rbxl` loses the map | Medium | High | Save backups; the world can be regenerated by WorldBuilder, but the place settings/templates can not |

---

## 12. Development Readiness Score

**Method.** Each area is scored 0-100 from three components, weighted
`50% completeness + 25% robustness/correctness + 25% runtime verification`. Completeness counts which
features of the area exist; robustness counts defects, races and security issues found by inspection;
verification counts real runtime evidence (Studio playtests, green automated tests I could run). These are
engineering judgments from static evidence, not benchmarks. No score was inflated: with no Studio session
run, the verification component is near zero almost everywhere.

| Area | Completeness | Robustness | Verification | **Score** | Why |
|---|---:|---:|---:|---:|---|
| Core Gameplay | 85 | 65 | 10 | **61** | Full loop (spawn, session, gather, craft, build, survive, extract), but PvP broken, no revive, no armor, never run. |
| Combat | 60 | 55 | 10 | **46** | Melee, ranged, feedback and durability exist; PvP broken; no combos/block/dodge/stagger/knockback/crit. |
| Monster AI | 78 | 65 | 10 | **58** | Complete 8-state machine, pathfinding, 2 archetypes, budgets; graybox models, no real animations, unrun. |
| Resource Gathering | 90 | 78 | 10 | **67** | Very complete (tools, tiers, depletion, respawn, soft cap, feedback); one-frame spawn hitch; unrun. |
| Extraction | 65 | 65 | 10 | **51** | Terminal, cost, countdown, success/failure; no loot retention/reward, run can outlive session end, PvP broken nearby. |
| Inventory | 72 | 80 | 10 | **59** | Strong atomic server inventory; no move/drop remotes, hotbar-only equipment, no persistence. |
| Progression | 85 | 60 | 20 | **63** | Huge meta layer (XP, classes, missions, shop, cosmetics, boards, daily, tutorial, moderation) with Lune tests; save races; no Studio run. |
| UI/UX | 78 | 58 | 10 | **56** | 45 controllers, consistent theme, many HUDs; no settings, partial mobile, touch overlap, unverified layout. |
| Visual Quality | 55 | 60 | 30 | **50** | 54 good procedural models (art integration Studio-verified) but graybox monsters, no style bible, minimal lighting. |
| Audio/VFX | 12 | 40 | 0 | **16** | No audio at all, no particle emitters, only neon/pose effects. |
| Backend | 85 | 62 | 15 | **62** | Server authority, layered services, versioned stores, validation; save races, client bootstrap; no Studio test. |
| Monetization | 30 | 60 | 0 | **30** | Complete receipt/validation code, but every Robux product id is 0 and no gamepass exists; never tested with a real product. |
| **Overall Development Readiness** | - | - | - | **52** | Unweighted mean of the twelve areas = 51.6, rounded to 52. A weighted view (core gameplay matters more than audio) is ~55, but the CRITICAL PvP defect and the total absence of runtime verification keep it at 52. |

What 52 means: the codebase is more than half-way to a shippable game in *breadth*, but it is not yet a
proven, playable product. The fastest way up is not more features - it is the first real playtest, the PvP
fix and the save-safety fix.

---

## 13. Recommended Development Roadmap

### P0 - Critical fixes (do first)

| Problem | Proposed solution | Dependencies | Expected outcome | Priority |
|---|---|---|---|---|
| PvP damage always blocked (TD-01) | Fix the relation check to use `"Hostile"` (keep Alliance friendly-fire from config); add a 2-client Studio test | None | PvP, recruitment, surrender, PvP loot and the defeat stat become reachable | **P0** |
| Save overlap / lost entries / rejoin race (TD-02-04, TD-07) | Single-flight writer per entry + monotonic revision checked in `UpdateAsync`; keep entries until a release save succeeds; never create a second entry while one releases | Progression/Cosmetic/PlayerStats code | No rollback of Coins/XP/items, no lost visit data under DataStore trouble | **P0** |
| Never runtime-tested (TD-10) | Run `docs/RELEASE_CHECKLIST.md` section B: 2-4 clients through the full core loop, two sessions in a row, watch the Output and `[Telemetry]` lines | A Studio place with the world and templates | A real baseline of bugs, instead of assumptions | **P0** |
| CI red (TD-06) | `stylua src` and commit | None | Green pipeline | **P0** |

### P1 - Complete existing systems

| Problem | Proposed solution | Dependencies | Expected outcome | Priority |
|---|---|---|---|---|
| Live-ops overrides cannot apply (TD-05) | Either keep GameConfig frozen and read overrides through a LiveOps accessor, or make tunable tables mutable; test with a frozen config | LiveOpsService, RewardService | Remote config works as designed | P1 |
| Client bootstrap not isolated (TD-08) | pcall each require/Init in `Main.client.luau` | None | One bad controller no longer blanks the UI | P1 |
| Touch buttons overlap (TD-09) | Separate the sprint and attack anchors | MoveController, CombatHUD | Both actions usable on phones | P1 |
| Stale failing test (TD-12) + no core-service tests (TD-13) | Fix or update the animal test; add scenario tests for Combat relations, Extraction and Building/Base | Lune harness | The suite is green and protects the core | P1 |
| No reconnect grace / offline protection | Add a grace window before a base is released and an alliance member is dropped | BaseService, AllianceService, SessionService | Fair reconnects without offline-raid holes | P1 |
| Server prompt localization (TD-14) | Give every server prompt `ActionKey`/`NameKey` and let the client rewrite it (as resource nodes and doors already do) | Client prompt localizer | Consistent language for all players | P1 |
| Stale README (TD-25) | Update the gathering/combat/monster test instructions | None | Testers follow the real behaviour | P1 |

### P2 - Improve gameplay quality

| Problem | Proposed solution | Dependencies | Expected outcome | Priority |
|---|---|---|---|---|
| Extraction has no loot reward | Design decision: keep a share of extracted loot as meta reward (Coins/XP/loot-chest) and show it in the summary; wire through RewardService | RewardService, ExtractionService, GDD | The extraction loop has purpose | P2 |
| Monster feedback | HP bars over monsters, a monster alert remote, real death/hit animation, attack telegraphs | MonsterService, CombatAnim, UI | Readable combat | P2 |
| Performance hot spots (TD-16-20) | Spread node spawning over frames; radius-filter ActionAnim; spatial index for foundation obstacles; event-driven Alliance billboards; retained-mode CraftingUI | None | Lower join hitch, less bandwidth/CPU | P2 |
| Settings UI | A small settings panel (audio once it exists, language id/en - `Locale.setLanguage` exists, scale) | UIKit | Player agency, accessibility | P2 |
| Memory growth (TD-28) | Clear per-session tables at wipe (`RankService.counts`, `CombatService.states`, `MovementService.runners`) | None | Stable long servers | P2 |
| Extraction can finish after session end (TD-22) | Abort or freeze the run when the service closes | ExtractionService | No victory after the summary | P2 |

### P3 - Visual and audio polish

| Problem | Proposed solution | Dependencies | Expected outcome | Priority |
|---|---|---|---|---|
| No audio at all | Audio pass: weapon swings, monster vocals/attacks, gather hit, footsteps, ambient day/night, UI clicks; use SoundService groups and a small sound registry | Asset creation, `assets` pipeline | The game feels alive | P3 |
| Flat lighting | Atmosphere, fog by phase, colour grading, bloom at night, campfire contrast | Lighting setup | Night reads as night, campfires as safety | P3 |
| No particles | Impact, dust, blood-free hit sparks, campfire smoke, flag sparkle, extraction beam | Same registry | Combat and moments read better | P3 |
| Animation quality | Real monster locomotion/attack/death clips (FBX rigs exist), tool swing clips or improved procedural poses, blending | `MonsterRigInstaller`, animator | Less stiff | P3 |
| Style bible empty | Approve references and a palette for UI, creatures, environments | Art direction | Consistent final look | P3 |
| Mobile/controller | Full device emulator audit, safe areas, gamepad bindings (sprint missing) | TD-09 | Playable on all devices | P3 |

### P4 - New features

| Problem | Proposed solution | Dependencies | Expected outcome | Priority |
|---|---|---|---|---|
| Building is 4 pieces | Stairs, ramp, fence, window, ladder, watchtower, turret, storage chest (templates already exist) | BuildingConfig, StorageService | Deeper base gameplay | P4 |
| One weapon tier | Iron tools/weapons + recipes | ItemConfig, RecipeConfig | Longer progression | P4 |
| Two monster archetypes | Base Brute, ranged monster, elites | MonsterConfig + AI | More PvE variety | P4 |
| No revive/downed | Downed state, revive window, body carry (Phase 3 P3-17) | Combat, UI | Team rescue gameplay | P4 |
| No matchmaking | Party/skill matchmaking if player count grows | Roblox APIs | Better sessions | P4 |
| Monetization | Create the 17 Developer Products (2 shop, 15 class), optionally gamepasses; run the purchase/rejoin tests | Creator Hub, L8/L12 docs | Revenue-capable build | P4 |

---

## Appendix A - Repository statistics

| Metric | Value |
|---|---|
| Commits | 55 (11-17 Dec 2026) |
| Tracked files | 325 (142 in `src`, 22 tests) |
| `src` modules | 140 `.luau`, 41,443 lines |
| Server | 39 services (17,113), 9 systems (2,405), 1 bootstrap (108) |
| Client | 1 entry (88), 48 controllers (12,052) |
| Shared | 38 modules (7,628) |
| Tools | 3 Studio modules (2,046) |
| Tests | 22 files, 11,315 lines |
| RemoteEvents / RemoteFunctions | 97 / 0 |
| DataStores | 5 player/meta stores + 8 leaderboard board stores + 1 entries store |
| `--!strict` coverage | 140 / 140 files |
| Require edges / cycles | 629 / 0 |
| `release_check.py` | 0 errors, 2 warnings |
| `stylua --check src` | 1 failing file |

## Appendix B - Evidence index

| Claim | Where to verify |
|---|---|
| PvP relation bug | `src/server/Services/CombatService.luau:331-345` vs `GroupService.luau:588-602`, `Types.luau:18` |
| Save races | `ProgressionService.luau:214-305`, `CosmeticService.luau:236-322`, `PlayerStatsService.luau:122-221`, `docs/AUDIT_KEAMANAN.md` |
| LiveOps frozen config | `LiveOpsService.luau:72-76`, `GameConfig.luau:9-17,626` |
| CI failure | `stylua --check src` -> diff in `MonsterRigInstaller.luau:184`; `.github/workflows/ci.yml` |
| No audio | `grep -rn 'Instance.new("Sound' src` -> no matches |
| No particles | `grep -rn ParticleEmitter src` -> no matches |
| Extraction clears loot | `ExtractionService.luau:160-169` (`InventoryService.Clear`) |
| No move/drop remotes | `Remotes.luau` (no `InventoryMove` / `InventoryDrop`) |
| Service/controller registration | `Main.server.luau`, `Main.client.luau` |
| Dependency graph | Require analysis over `src/**/*.luau` (0 cycles) |
