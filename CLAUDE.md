# RAX: project rules

Roblox game (Rojo, strict Luau). Design source of truth: `docs/NIGHTFALL_GDD_v1.md` and, for the meta-game
layer after M19, `docs/NIGHTFALL_GDD_Phase2.md` (milestones L1-L12). Both Indonesian. Solo developer. Always verify Roblox API names against the Creator Hub.

## Conventions

- Every `.luau` file starts with `--!strict`. Format with `stylua src`, lint with `selene src`.
- GDD tags: **[DECIDED]** do not change without written reason; **[PROPOSED]** tunable after playtest.
- No balancing numbers in service logic: they live in `src/shared/GameConfig.luau`.
- Server-authoritative: client sends intent, server decides. Treat every remote argument as untrusted
  (GDD Bab 21). One RemoteEvent per action; no generic "DoAction" remote.
- Services are singletons in `src/server/Services` with `Init()` (create state, never call other
  services) then `Start()` (connect events). Register them in `SERVICE_ORDER` in `Main.server.luau`.
- Lower-level services (Inventory, Group, Session) never require higher-level ones; go up via signals
  (e.g. `Combat.PlayerKilled`).
- Persist ids, never Instance references. Only `PlayerLifetimeStats` (M16), `PlayerProgression` (L1) and `PlayerCosmetics` (L7)
  go to DataStore, each in its own store; session data is server memory and is wiped at session end. Dynamic Instances go under `Workspace/Runtime`.
- Location data carries an `IslandId` from the start (MVP has one island).
- Phase logic uses server timers (`workspace:GetServerTimeNow()`), never `Lighting.ClockTime`.

## Scope

MVP = M0-M11 core survival loop (GDD Bab 23). Alliance, Flee, CTF, Surrender, Recruitment come later,
but leave room now: `GroupService.GetRelation`, `VictoryService`, `RecruitmentService` (stub) and the
`PlayerKilled` signal exist from the start.

Current milestone: M0 done; M2 first pass written (`SessionService`, `PhaseService`, `Remotes`, `Signal`,
`RateLimiter`, client `PhaseController`) but NOT yet run in Studio or checked with stylua/selene/luau types.
M1 graybox written: zone data in `src/shared/WorldConfig.luau`, Studio-only generator
`src/tools/WorldBuilder.luau` (ServerStorage.Tools; see README), also unverified in Studio.
M3 written (unverified in Studio): `GroupService`, `SpawnService`, lobby countdown + late join in
`SessionService`, client `GroupController` + `LobbyUI`, `Locale` (id/en strings; add keys to BOTH tables).
Group actions are lobby-only (formation gate opened by SessionService); reasons are stable codes
(`err.<Code>` keys in Locale). Studio testing uses `GameConfig.Dev` (MinPlayers 1, 15 s countdown).
M4 written (unverified in Studio): `InventoryService` (bag 20 + hotbar 5, atomic Add/Remove/Move, no
yields), `ResourceService` (nodes spawned at session start under `Workspace/Runtime/Resources`, tagged
`ResourceNode`, gathered through server-created ProximityPrompts; server checks distance, cooldown, tool
tier, bag space, soft cap), `ItemConfig` and `ResourceConfig` (derived configs for keyed tables; scalar
tunables stay in `GameConfig.Resources` / `Inventory`), client `InventoryController`, `ResourceController`,
`InventoryUI`. Studio gives testers a stone axe + pickaxe (`GameConfig.Dev.GrantStarterTools`) until M5.
Not in M4: InventoryMove/Drop remotes, tool durability use, equip (hotbar stands in for "tools in hand").
HUD: `PhaseHUD` shows the phase and two countdowns (night falls in / dawn in), derived from server phase
timestamps via `PhaseController.GetCountdowns()`. Display only.
Type-check: `rojo sourcemap default.project.json -o sourcemap.json` then
`luau-lsp analyze --definitions=globalTypes.d.luau --sourcemap=sourcemap.json src` (clean as of M4).
Lobby split (after M4, unverified in Studio): players spawn on a separate platform (`WorldConfig.Lobby`,
built by `src/server/Systems/LobbyBuilder.luau`), the lobby start flow offers Immediate (10 s, minimum 1)
or WaitForPlayers (server counts 4 players in the box, then starts the 30 s countdown). Box occupancy
broadcasts a prompt to other lobby players. `LobbyStartRequest` sends the selected mode to
`SessionService.RequestStart(player, mode)`; the server validates group and position. `SpawnService` teleports
groups to the in-world Gathering Point ring (`GameConfig.Spawn.InitialMode`; "Beach" keeps the old arc).
Players placed in the world respawn at the Gathering Point until M9 respawn points exist. This changes GDD
Bab 5 (lobby was the in-world Gathering Point, spawn on the beach): record it in the GDD when confirmed.
LobbyBuilder owns the platform/walls/zone/spawn/station sensor parts and prompts (180x180 at `WorldConfig.Lobby`;
16-high glass walls at +/-90; `LobbySpawn` 16x16 at z+74 on the south edge; `LobbyZone` 34x12x34 at z-58 with
`LobbyZoneFloor` top +0.20; station sensor parts 8x6x2 in a ring at the config offsets/yaws, all six prompts via
`LIVE_STATIONS`). It no longer creates station name BillboardGuis
(legacy ones are destroyed on re-ensure): names are physical gold-framed wooden signboards (title only, SurfaceGui
on the board) built into the `guild-plaza` make-map asset by fwjelaa (FWJ STUDIOS) and saved in the place file
(`Workspace/Map_guild-plaza`, not synced by Rojo; script outside repo in
`~/.config/opencode/skills/make-map/maps/guild-plaza/build.luau`). Map: 180x180 platform dressed as a cobbled
guild-town square — central fountain at (0,+20), six distinct themed station buildings on the ring (gilded bazaar
hall, wardrobe & armoury, adventurers' board pavilion, hall of champions, wayfarer's portal, training longhouse),
20-wide paths, lawn beds/trees, 12 lamps, 4 benches, vendor carts, Guild Hall NW, open forge NE, keep gate +
watchtowers north behind the 34x34 Gathering Court, stepped sky-island underside; 2,967 parts, 36 local lights
(0 shadow lights), 6 signboard SurfaceGuis; `K.qa` passes and all 12 walk routes succeed (built/saved in Studio,
place version 169). Rebuild dressing via the map build in edit mode then Ctrl+S; run
`require(game.ServerStorage.Tools.WorldBuilder).buildLobby()` after changing `WorldConfig.Lobby` (resizes/re-syncs
the functional parts). `LobbyBuilder.ensure()` skips its old graybox `Decor` while `Map_guild-plaza` exists (old
decor is stashed in `ServerStorage.MapStash`). `GameConfig.Visual.LobbyClockTime` is 17.6 (golden hour; PhaseService
resets Lighting outside sessions; the map itself sets no Lighting preset).
World island dressed (semi-realistic fantasy, `WorldBuilder.build` default `maxPhase` 2): fbm rolling hills + RockyHighlands massif with spires, a carved river from the highlands to the Shipwreck coast and a forest lake bowl (water via per-column `waterLevelAt`), terrain material by slope/height/noise rule, and seeded decor under `World/Island01/Decor` (1,168 parts: Gathering Point plaza + standing stones + campfire, Capture temple with amber beam, Extraction stone portal + dock + teal beam, shipwreck hull, Ruins walls/tower, ~115 trees, ~90 rocks; clearings kept free of safe/no-build cores, spawn discs, river and lake; zone markers now faint dev discs, labels 140 studs). Rebuild in Studio: `require(game.ServerStorage.Tools.WorldBuilder).build({ rebuild = true })` then Ctrl+S (terrain is saved in the place file; Rojo does not sync it). Monster meshes: Blender models built with the fwjelaa make-model pipeline (build scripts in the skill pack `~/.config/opencode/skills/make-model/build/`; outputs in `assets/monsters/`, 17,658 tris WildBoar from the user's painting + 17,805 tris NightStalker, both ROBLOX READY). To activate: File > Import 3D each FBX into `ServerStorage/MonsterMeshes/<Id>` (+ SurfaceAppearance from the PNGs), then run `require(game.ServerStorage.Tools.MonsterRigInstaller).install("<Id>")` and Ctrl+S; MonsterService then clones the mesh (HipHeight 0 for both) instead of the graybox. Not yet verified in Studio with the real meshes.
Lobby GUI (unverified in Studio): `LobbyUI` opens only while the local character is inside the Gathering Point box
(part tagged `LobbyZone`, built by `LobbyBuilder`, size/offset in `WorldConfig.Lobby`). Walking out, Close, or Leave hides
it; Close/Leave fire `LobbyZoneExit` and `SessionService.ExitLobbyZone` walks the player to `LobbyBuilder.GetExitCFrame()`.
The player requesting Start must have a chosen group and be inside the box; ungrouped players are assigned Solo
when the session begins.
M5 written (type-checked, unverified in Studio): `RecipeConfig` (6 MVP recipes, data only), `CraftingService` (timed craft,
one at a time, rules re-checked at completion, ingredients->result is one atomic `InventoryService.Exchange`, remotes
CraftRequest/CraftCancel/CraftResult), `StationService` (STAND-IN for M7: places Campfire/Workbench from the bag, tagged
`CraftingStation` with StationType/OwnerUserId/OwnerGroupId/IslandId; BuildingService must keep that contract), client
`CraftingController` + `CraftingUI` (C key / Craft button). Workbench recipes need a Workbench within
`GameConfig.Crafting.StationRange`. ClaimFlag is craftable but placed by M6. `GameConfig.Dev.GrantStarterMaterials` gives Studio
testers raw materials.
Open design gap: GDD says bare hands only gather Fiber/Water, but Stone Axe needs Wood+Stone, so a real player cannot start.
Decide: starter kit, hand-gathering at tier 0 (edit `ResourceConfig`), or loose pickups. Dev kit hides it in Studio.
M6 written (type-checked, unverified in Studio): `BaseService` (ClaimBase via `ClaimBaseRequest`, one active base per group,
radius 60 / min flag distance 120 / max slope in `GameConfig.Bases`; Owner > Builder > Access > None, owner changes teammates
with `SetBasePermission`; `GetBaseAt`, `GetBaseOf`, `HasPermission` are the API BuildingService (M7) must use; Release when no
original member is left in the server, `BaseService.Released` signal so M7 can decay structures 25%; owner leaving passes
Owner to the next original member), `GroundProbe` (shared ground raycast, also used by StationService), client
`BaseController` + `BaseUI` (B key / Base button). Flag model is a graybox tagged `BaseFlag` under Runtime/Bases.
`GameConfig.Dev.GrantClaimFlag` gives Studio testers one Claim Flag. Not in M6: respawn at base (M9), building inside the
radius (M7), reconnect grace and recruitment-driven Release (later), flag capture (CTF).
M6 notes for M7: the claim only checks the flag spot against Safe/NoBuild zones, so BuildingService must check `ZoneAt` for every
piece; `Released` fires synchronously (no yielding listeners) and not on `Reset`, so clear M7 state on `SessionService.Wiped`.
Claiming is leader-only for teams (`GameConfig.Bases.LeaderOnlyClaim`, PROPOSED). Ground must be Terrain-or-World geometry hit by
`GroundProbe`; real map props under Workspace/World need CanQuery=false or a ground tag.
M7 written (type-checked with luau-lsp, grid math unit-tested outside Studio, NOT run in Studio): `BuildingConfig` (shared: piece
data + pure grid math, `Snap`/`Key`/`CenterXZ`, used by both server and the client ghost), `BuildingService` (Foundation, Wall, Door,
Roof; 8x8 grid; one remote per action `PlacePieceRequest(pieceType, position)` / `DemolishPiece(pieceId)`, answers on `BuildResult`,
`PieceStateChanged` to the owning group), client `BuildController` + `BuildUI` (V key / Build button; ghost green/red is only a hint).
Rules: Builder+ on the group's Active base, piece centre inside the claim radius and outside Safe/NoBuild zones, free slot, cost in the
bag (`BuildingConfig.Pieces`, PROPOSED), `MaxPiecesPerBase` 400; Foundation needs dry flat ground (spread <= `MaxFoundationSpread`), no
resource node/station on the cell and a step <= `MaxStepHeight` to neighbouring foundations; Wall/Door need a foundation beside the
edge; Roof needs a foundation plus a wall/door on its edges. Destroying a piece collapses dependents (no refund); demolish refunds
`RefundFraction`. `DamagePiece` only works during RaidActive (GDD 12.3) and is for CombatService (M9) / raid (M11) to call.
`BaseService.Released` decays every piece 25% of max HP (GDD 8.5); the next `BaseService.Claimed` adopts standing pieces inside its radius.
Pieces: Model under `Workspace/Runtime/Structures`, tag `BuildingPiece`, attributes PieceId, PieceType, BaseId, OwnerGroupId, IslandId,
GridKey, SurfaceY, Health, MaxHealth (+ Open on doors). Doors toggle through a server ProximityPrompt (Access+; a Released base's doors
open for anyone). `SessionService` calls `BuildingService.SetOpen/Reset`. `StationService` now places on foundation floors
(`GroundProbe.CastOnStructures`) and refuses to place on top of a wall or door.
Not in M7: Storage piece (needs StorageService), Campfire/Workbench still placed by `StationService` (not limited to the claim radius,
not counted in `pieceIds`), repair tool (`RepairPiece` exists, no remote or item), Window/Stairs/Fence, door animation, a player standing
inside a wall that gets placed on them. Verify in Studio: the foundation obstacle check relies on the tags `ResourceNode` and
`CraftingStation`; foundation ground samples need Terrain or Workspace/World geometry (same as M6).
Tooling note: `selene` could not fetch the Roblox std (API dump blocked here), so selene has NOT been run on M5-M7 code; stylua and
luau-lsp are clean.
M8 written (type-checked, math unit-tested outside Studio, NOT run in Studio): `SurvivalService` (hunger/thirst decay, damage at 0,
regen when both > 50%, `ConsumeItem`/`ConsumeResult`, values in `GameConfig.Survival`, replicated as Player attributes `Hunger`/`Thirst`),
`SurvivalMath` (shared, pure), client `SurvivalHUD` (bars, F eat, G drink). `src/character/Health.server.luau` is deliberately empty: it
replaces Roblox's default regen. SessionService calls `Enroll`, `SetOpen`, `Reset`. Death refills stats to `RespawnValue` on respawn;
M9 owns death proper. Not in M8: stamina (Phase 2), cooking.
M9 written (type-checked, arc math unit-tested outside Studio, NOT run in Studio): `CombatService` (`AttackRequest` with no args;
server picks best hotbar weapon or fists from `CombatConfig`, cone + range + line of sight, no damage to teammates / in safe zones /
to protected players; walls and doors via `BuildingService.DamagePiece`; combat tag, 15 s kill credit, `PlayerKilled(victim, killer?)`;
respawn in own base or Gathering Point away from enemies with 10 s protection), `LootService` (full loot bags, server ProximityPrompt
instead of a LootPickup remote, merge, cap 60, 5 min despawn), client `CombatHUD` (R / Attack button).
Not in M9: recruitment choice (M15), ranged, swing animation, per-death growing respawn timer (Roblox default used), offline raid
protection (M11), Night Record / stats hooks (M16). Known gap: GDD 8.2 spawn-kill stat penalty waits for M16.
M10 written (syntax-checked + stylua-formatted + `MonsterMath` unit-tested outside Studio; NOT type-checked with luau-lsp, NOT run
in Studio): `MonsterConfig` (shared, GDD 11.1 stats for WildBoar + NightStalker, rest PROPOSED), `MonsterMath` (pure: population per phase,
target score, weighted pick), `GameConfig.Monsters` (tick 10 Hz, 2 batches, budget 30 hostile / 12 animals / 4 per player in 120 studs,
spawn + despawn + pathfinding + light rules), `MonsterService` (ONE engine for night monsters and wildlife: the GDD's AnimalService is
folded in; state machine Idle/Patrol/Detect/Chase/Attack/Search/Return + Despawn; PathfindingService with direct-MoveTo fallback, stuck
detection, SetNetworkOwner(nil), HP kept in the service not Humanoid.Health, model pool, graybox rig unless ServerStorage.MonsterModels has a
model named like the archetype Id with Humanoid + HumanoidRootPart), `Systems/Sight` (shared line-of-sight raycast, CombatService now uses it).
Population follows `PhaseService`: Day = boars; Night Preparation ramps stalkers 0 -> `PrepFraction`; Raid Active full; Night Ending walks
them away and removes them. Night spawns appear 60-140 studs from a random player, out of sight, outside safe zones and base margins.
Neutral boars only fight when provoked or approached within `ProvokeRadius`. Stalkers skip players inside campfire light
(`GameConfig.Monsters.Light`, PROPOSED; set Enabled=false to drop it). Boars drop Food through `LootService`.
Combat wiring: MonsterService never requires CombatService; CombatService registers `SetBridge{DamagePlayer, IsTargetable}` so respawn
protection and safe zones apply to monster damage, and calls `MonsterService.FindHit/Damage` when a swing lands (nearest of monster vs
player wins; swinging from a safe zone is blocked). A monster killing blow clears PvP kill credit (GDD 8.1). `PlayerKilled` now carries a
third arg `cause` ("Player" | "Monster" | "Environment") for M16. `CombatFeedback` has `monster` (archetype id; client resolves the name).
`MonsterService.MonsterKilled(defId, killer?, position)` signal is for M16 `monsterKills`. SessionService: SetOpen(true) at start,
SetOpen(false) (removes all monsters) at End, Reset at Wipe. Studio helpers: `GameConfig.Dev.MonsterScale`, and
`require(game.ServerScriptService.Services.MonsterService).DebugSpawn("NightStalker")` during a running session.
Not in M10: structure damage / Base Brute (raid, M11: until then a closed door fully stops stalkers), animations, sounds, HP bars, MonsterAlert
remote, boar fleeing at low HP, per-night stat scaling beyond head-count.
Next: verify M1-M10 in Studio (esp. M10: Humanoid rig with only a root part, ground/water spawn checks, pathing around structures), then M11.
M11 first pass (NOT run in Studio, not type-checked): `RaidService` + client `RaidUI` (warning 30 s before Raid Active, start, end),
Night Stalkers breach walls/doors in their way during Raid Active (`GameConfig.Raid`, PROPOSED). Already there from M7/M9: raid-only
structure damage, melee x0.3, attack notice to the owning group. Not done: offline raid protection (blocked: BaseService releases a base
as soon as no original member is in the server, needs a reconnect grace first), Storage piece/raid loot, repair remote.
M12 first pass (NOT run in Studio, not type-checked): `AllianceService` (invite/accept/leave, max 4, 30 s invite, 3 min disconnect
grace, values in `GameConfig.Alliance`, registers `GroupService.SetAllianceResolver`), client `AllianceUI` (H / button, blue ally names).
Members are UserIds (GDD PROPOSED). Friendly fire follows `GameConfig.Social.FriendlyFire`. Extraction manifest comes with M13.
M13 first pass (NOT run in Studio, not type-checked): `ExtractionService` (terminal at the ExtractionPoint zone, Group/Solo,
`GameConfig.Extraction`), `VictoryService` (Flee records, `Recorded` signal for M16), client `ExtractionUI`, 5 new items, 2 recipes,
3 resource nodes (Shipwreck, Ruins). Fled players go back to the lobby with an empty bag; they stop draining and stay
spectators until the wipe.
Added after M13 (not run in Studio): Machete weapon (Workbench recipe) and procedural swing animation (`CombatAnim`, `SwingAnimation`).
M14 written (type-checked with luau-lsp, NOT run in Studio): `CaptureFlagService` (GDD 13.2). The Home flag IS the BaseService flag Model
(`BaseService.GetFlagModel`; a ProximityPrompt is added to its Pole, the Cloth is hidden while the flag is away); a Dropped flag is a separate
Model under `Workspace/Runtime/CaptureFlags`. Flag only takeable during Raid Active (P-13) by a group other than the owner (allies' flags are
valid targets); carrier gets WalkSpeed x0.75, a back banner and a head marker visible to all, and the Player attribute `CarryingFlag`
(BaseService.ClaimBase, BuildingService.ValidatePlacement/Demolish and StationService.Place refuse with reason `CarryingFlag`; no sprint or
vehicles exist yet). Carrier dies/leaves -> Dropped; a defender walking within `DefenderTouchRadius` (or using the prompt) returns it at once;
60 s auto-return; the raid ending, leaving the island, the void, a safe zone (`ReturnWhenCarrierInSafeZone`) or water return it home.
Capture: carrier stays `CaptureSeconds` inside the Capture Point (zone `CapturePoint1` at the island centre in `WorldConfig`, NoBuild;
`GameConfig.CaptureFlag.CapturePointRadius` must equal the zone radius) -> `VictoryService.Record("CTF", attackerGroupMembers)`, the target's
base is Released, a Team is split into Solo groups (`GroupService.SplitToSolos`) and each defeated player gets `CaptureFlag.DefeatKit` (P-15).
`CaptureFlagService.Captured(attackerIds, defenderIds, targetName)` is the hook for M16 (defeats). Remote: `FlagUpdate` (S->C, per-player
payload). Client `CaptureFlagUI` (event banner, "your flag is away" alert, carrier panel with capture bar, Capture Point markers).
Fixed while here: `GameConfig` had a second stale `Extraction = { SoloDuration, GroupDuration }` block at the bottom that overrode the real
M13 table (ExtractionService would have indexed nil); it is removed.
Not in M14: offline-owner flag protection (same gap as M11), more than one Capture Point (add zones + they are picked up automatically),
flag carry animation, sounds, stats (M16). Known type-check noise from before M14: MonsterService HANDLERS indexing and `pcall(update)` arity,
AllianceService `or {}` unions (luau-lsp only).
M15 written (type-checked with luau-lsp, NOT run in Studio): `RecruitmentService` + `SurrenderService` (GDD 8, 13.3).
RecruitmentService listens to `CombatService.PlayerKilled` (cause "Player" only; Hostile or Alliance killer) and offers the victim Join /
Reject (`RecruitmentOffer` S->C, `RecruitmentChoose` C->S, rate limited; client `RecruitmentUI`). Anti-abuse in `GameConfig.Recruitment`:
20 s timeout = Reject, 10 min cooldown per victim, one offer per killer-victim pair per session, Join disabled when the killer's team has
4 members. Join: `BaseService.HandleMemberDeparture(old, victim, revoke=true)` (ownership passes on, base Released when no original member
is left, leaver loses access), `GroupService.Recruit` (bypasses lock/formation, respects capacity, a Solo winner becomes a Team, recruits are
NOT originalMembers), `AllianceService.LeaveAlliance`, `BaseService.HandleMemberArrival` (default level); a victim who already respawned is
moved with `CombatService.PickBaseSpot` + `SpawnService.Teleport`, a dead one respawns at the new base by itself. Reject (config
`RejectLeavesGroup`, GDD 8.2 "loses the old base claim"): a Solo victim's base is Released, a Team member leaves via `GroupService.DetachToSolo`
(team and base stay). Interpretation note: the GDD does not say whether a Team member's Reject costs them their team; set it to false to make
Reject change nothing. `RecruitmentService.Resolved(record, fromOriginal, fromName)` is the hook for M16 (Join vs Reject counts).
SurrenderService tracks, per conquered group, the original roster snapshot taken at its first offer; Surrender Victory = every ACTIVE original
member (online, or offline less than 3 min) chose Join on the same winner group (1-player groups too) -> `VictoryService.Record("Surrender",
winner members)` + a banner via `RecruitmentOffer` kind "Surrender" (the GDD lists no remote for it; this one is only the banner). Re-checked
every `Surrender.CheckSeconds`. `SurrenderService.Surrendered(winnerId, targetName, ids)` for M16.
Not in M15: Temporary Alliance offer when the team is full (use the existing alliance UI), stats (M16), a dedicated Victory Summary screen (M17).
M16 written (type-checked with luau-lsp, NOT run in Studio): `PlayerStatsService` + `NightRecordService` (GDD 15, 19.3.18, 19.3.20).
NightRecordService is the only listener of gameplay events for statistics (PlayerKilled, MonsterKilled, ResourceService.Gathered,
VictoryService.Recorded, RecruitmentService.Resolved, BuildingService.PieceDestroyed, Base Claimed/Released, PhaseChanged). It opens a
NightRecord at NightPreparation, snapshots the active bases at RaidActive, closes it when the Day phase starts (= Night Ending is over) and
fires `NightReport` (S->C, per player: record without perPlayer, own row `mine`, lifetime stats) to everybody. A session that ends mid-night
sends a `partial` report and gives no Nights Survived credit. Definitions (PROPOSED): basesRaided = bases that lost a piece to Damage/Collapsed;
basesDefended = bases active at raid start, still active, no piece lost; per-player kills = PvP + monster kills; Players Defeated counts once
per killer-victim pair per session for the permanent stat (GDD 8.4), every defeat for the NightRecord. Nights Survived: in a group, not fled,
alive and not dead that night. `NightRecordService.GetHistory()` is for the M17 Victory Summary.
PlayerStatsService: DataStore `PlayerLifetimeStats_v1`, key `Player_<userId>`, schemaVersion 1 (`migrate` accepts any older/garbled shape).
Counters are additive: a session keeps `base` (loaded) and `delta` (since last save) and saves with UpdateAsync(old + delta), so a double
save or two servers cannot overwrite each other. Load = pcall + retry/backoff; on failure `available=false` and NOTHING is ever saved for that
player (never overwrites with defaults) and the report says "not saved". Saves: PlayerRemoving, autosave (5 min), session end (`FlushAll`),
BindToClose. Test in Studio needs Game Settings > Security > "Enable Studio Access to API Services"; without it stats are simply "not saved".
No remote writes stats; `StatsUpdated` (optional in the GDD) was not added: the report carries the lifetime numbers.
Not in M16: Victory Summary screen / session ranking (M17), a stats screen outside the Night Report, `VictoryAnnounced` banners for Flee/CTF.
M17 PARTIAL (type-checked with luau-lsp, NOT run in Studio): the screens GDD Bab 16 listed but we did not have yet, plus mobile scaling.
New client modules (Controllers/): `DeathScreenUI` (cause + respawn countdown from the new `DeathInfo` remote, fired by CombatService with
Players.RespawnTime), `VictoryUI` (every `VictoryAnnounced` banner + the Victory Summary from `VictorySummary` at session end; it is the ONLY
announcer for Flee/CTF/Surrender - the old Surrender banner in RecruitmentUI/SurrenderService and the CTF "Captured" banner in CaptureFlagUI were
removed), `ObjectiveUI` (Flee / CTF / Surrender how-to, live status, [x]/[ ] of my victories; button top-right + O key), `CompassHUD` (strip with
N/E/S/W and [B] base, [C] Capture Point, [X] Extraction Point, [F] own dropped flag + distance), `UIState` (tiny shared store: "flags",
"extraction", "myVictories"; display data only; not a controller, like UIKit).
Server: `VictoryService` now stores winner/target/player names + night, announces (`VictoryAnnounced`), `GetSummary()` and
`SendSummary(reason, duration, personal)` which SessionService calls in End() with `NightRecordService.GetTotals(userId)`.
`VictoryService.Record(kind, ids, info?)` takes optional {winnerName, targetName}; CTF and Surrender pass them.
UIKit: `applyScale(gui)` (UIScale = viewport height / 800 clamped 0.7-1.2, opt-in) and `touchHeight(h, gui)` (>= 44 screen px). Applied to the M14-M17 guis
only; the older panels (Inventory, Crafting, Build, Base, Lobby, HUDs) still use fixed sizes and were NOT audited for phones.
Not done in M17 (needs Studio device-emulator playtests): mobile/touch audit of the older panels, a shared notification stack (each UI still has
its own toast), UI polish/icons/sounds, gamepad support, Alliance/Team UI restyle. Glyphs are ASCII on purpose ([x], [B]) because Gotham has no
check-mark/emoji support.
Zone/spawn geometry carries tags (Zone, SafeZone, NoBuildZone, ResourceZone, SpawnZone, LobbySpawn) and
an `IslandId` attribute; graybox parts have CanQuery=false so ground raycasts ignore them.
Lifecycle hooks are `Init`/`Start`; GDD "Start()" on Session/Phase is `BeginSession()`/`Begin()` to avoid the clash.
New remotes: add the name to `Remotes.luau` (typed `RemoteName`), never create them ad hoc.
M18 first pass (NOT run in Studio, NOT type-checked, stylua/selene NOT run: the checks could not be run in the build environment):
audit fixes from a read-only performance review: CaptureFlagService and ExtractionService loops are pcall-protected; MonsterService
`pathEpoch` keeps `pathsInFlight` correct after a wipe and `clearAll` clears player/campfire caches; LootService merges stacks by `id` and no
longer extends the despawn timer; `Sight` reuses one RaycastParams; PhaseController resets `Lighting.ClockTime` to
`GameConfig.Visual.LobbyClockTime` outside a session; BaseUI key moved B -> N (bag keeps B). New: `TelemetryService` (observer, log only),
`GameConfig.Telemetry`, `tests/run.luau` (Lune). Security audit (remotes, DataStore) was cut off by a usage limit: NOT done yet.
Open from the performance audit (not fixed): CompassHUD/SurvivalHUD per-frame string and table allocation, CraftingUI full rebuild on every
inventory change, BuildController per-frame RaycastParams, AllianceUI billboards rebuilt every 2 s, BuildingService `GetTagged` scans,
ResourceService.SpawnNodes runs in one frame. Next: run stylua/selene/luau-lsp, then the Studio checklist in README, then the security audit.
M18 second pass (NOT run in Studio, not type-checked): security audit done (no critical). Fixed: SessionService steps run through `safe()` (a throw no
longer wedges Starting/InSession/Wipe; the timeout is scheduled right after InSession); a grouped player who rejoins is placed alone
(`SpawnService.PlaceSingle`), not the whole team; Survival/Surrender/PlayerStats loops are pcall-protected; PlayerStats retries a failed load at
autosave and never overwrites newer-schema or garbled records (`UpdateAsync` returns nil, unknown fields kept); Main.server isolates service
require/Init failures (`BOOT INCOMPLETE` warning, Start skipped). Performance: CompassHUD (markers refreshed at 4 Hz, text only on change),
SurvivalHUD (writes only on change), CraftingUI (rebuild debounced 0.1 s, still a full rebuild), BuildController (reused RaycastParams, ghost
writes on change). Still open: AllianceUI billboards rebuilt every 2 s, BuildingService GetTagged scans, ResourceService.SpawnNodes in one
frame, CraftingUI not retained-mode; design decisions listed at the end of docs/RELEASE_CHECKLIST.md.
M19 first pass: `GameConfig.Release` (Version, Channel), boot log line, Telemetry carries the version, `scripts/release_check.py` (runs with plain
Python, passes), `docs/RELEASE_CHECKLIST.md`. No monetisation (GDD 17). Branding/icon/thumbnail are manual in Creator Hub.

## Phase 2 (meta-game, GDD Phase 2 `docs/NIGHTFALL_GDD_Phase2.md`, milestones prefixed L)

Meta services only LISTEN to core services (signals) and never get called by them (Phase 2 Bab 15.1). Meta data never
enters the session inventory and never drops on death.
L1 written (type-checked with luau-lsp, scenario-tested under Lune, NOT run in Studio): `ProgressionService` (server) owns
`PlayerProgression` in DataStore `PlayerProgression_v1`, key `Player_<userId>`, schemaVersion 1, config in `GameConfig.Progression`.
`ProgressionData` (shared, pure, no Roblox APIs so Lune can test it; the types live there, not in Types.luau) holds the data shape,
`Migrate` (any stored shape -> valid table), `Encode` (keeps unknown fields), `CheckLock`, `PruneRewardIds`.
API for L2+: `ProgressionService.Get(player)` (a copy, nil while unavailable), `Mutate(player, fn)` (fn gets a COPY, must not yield,
rejected if it throws or breaks an invariant such as negative coins / level < 1, and may `return false` to cancel without marking
dirty; the only way to change data), `IsAvailable`, `Flush`,
`FlushAll(release?)`, signal `Loaded(player)`. Coins and XP must never change through a remote; RewardService (L2) is the only
caller that adds them. Client: `ProgressionController` keeps the snapshot from `ProgressionUpdated` (S->C, `ProgressionPayload`,
no reward ids) and exposes `Get()` / `Changed` / UIState "progression"; `RequestProgression` (C->S, no args, rate limited) asks for it.
Safety design (do not weaken): a SESSION LOCK `{serverId, at}` lives inside the saved record, is taken in the load `UpdateAsync`,
renewed by every autosave (2 min), released by the last save on PlayerRemoving / BindToClose, and taken over only when older than
`LockStaleSeconds` (6 min). A server whose lock is gone stops writing (`available=false`). A failed load (DataStore down, lock held,
garbled record, newer schemaVersion) means `available=false`: Mutate refuses and NOTHING is saved, so defaults can not overwrite
real data; a failed first load is retried at autosave. `UpdateAsync` returns nil when its callback cancels, so outcomes are captured in
upvalues. `GameConfig.Dev.ProgressionMemoryOnly` (Studio only, default false) gives fresh never-saved data when the store is unreachable.
Not in L1: reward/XP/level logic (L2, L3), missions (L5), cosmetics store `PlayerCosmetics_v1` (L7), any UI, flushing at session end
(Stats does not either; add `FlushAll()` where L2 grants session rewards), a DataStore budget check for many players.
Tests: `lune run tests/run` (pure logic incl. `ProgressionData`) and `lune run tests/progression_service` (runs the real service
source against a fake DataStore with two simulated servers: lock held / stale / lost, failed loads, garbled and newer records,
PlayerRemoving, BindToClose, rejected mutations; a mutation test confirmed it fails when the lock logic is broken).
`release_check.py` now also requires every `DataStoreName` to end in `_v<number>` and to be unique.
Known toolchain notes: stylua reports formatting diffs in files from M-milestones before L1 (not touched here); the new L1 files are
stylua-clean and have no luau-lsp diagnostics. selene was not run.

L2 written (type-checked with luau-lsp, scenario-tested under Lune, NOT run in Studio): `RewardService` (server) is the ONLY place that pays Coins/XP
(GDD Phase 2 Bab 3.2). No remote: server services call `RewardService.Grant(player, {rewardId, source, coins?, xp?})` from events they already
validated. Returns `{status, coins, xp, clipped}`, status = Granted | Duplicate | Unavailable | CapReached | NoSession | UnknownSource | Invalid; never throws.
Rules (do not weaken): `source` must be registered in `GameConfig.Rewards.Sources` (`Capped` = counts toward the session soft cap; SessionEnd is
capped, Mission / RankUp / Achievement are not: GDD 4.8 says a class costs ~7 capped sessions "without daily missions"; add new sources there,
e.g. L3's XP sources as Capped); `rewardId` (<= 64 chars) is the idempotency key stored in `appliedRewardIds` in the SAME `Mutate` commit as the
balance, so id and money are saved or lost together; the soft cap (600 Coins / 1500 XP per player per session, `RewardMath.ApplyCap` clips,
counters in server memory keyed by session id, so a rejoin on the same server does not reset them; a capped source outside a session is
`NoSession`); no loaded data = no reward (`Unavailable`). A fully capped request is not recorded. Audit: every payment is a `RewardService.GetLog(userId?)`
entry (ring buffer, `Rewards.LogSize`), a `[Telemetry] {"event":"reward",...}` line and the `RewardService.Granted(player, entry)` signal (L3 / L4 listen).
`RewardMath` (shared, pure, Lune-tested) holds `Validate` and `ApplyCap`; its types live there. Wired source: at `SessionService.Ended`, every
connected player with a group gets `Rewards.SessionEndCoins` (50, [PROPOSED] value, id `SessionEnd:<sessionId>`), then `ProgressionService.FlushAll()`.
Load order: RewardService is last in SERVICE_ORDER (it requires Group, Progression, Session and Telemetry).
Not in L2: XP sources and levels (L3), mission/achievement payments (L5/L4), any HUD or toast for Coins (L3 adds the first HUD; until then check
`ProgressionController.Get()`, `RewardService.GetLog()` or the Telemetry lines), spending Coins (ShopService, L8, uses `Mutate` directly).
Tests: `lune run tests/reward_service` runs the real RewardService on the real ProgressionService (mocks: Session, Group, Telemetry) via
`tests/support/ServiceHarness.luau` (shared with `tests/progression_service`); mutation-tested (removing the duplicate check, the cap, the usage
count, the participant check, the end-of-session save or the id recording each fails it).

L3 written (syntax-checked, NOT run in Studio, not type-checked): `RankService` (XP sources of Bab 4.1 -> `RewardService`, pays
`Level:<n>` Coins, stores `data.level`), `ProgressionConfig`, pure `RankMath`, client `RankHUD`. `NightRecordService` gained
`NightSurvived` / `Defeated` signals. Not done: tier cosmetics (L7), nametag/lobby rank and hide-rank setting, Lune scenario test.

L4 written (syntax-checked, NOT run in Studio, not type-checked): `AchievementService`, `AchievementConfig` (8 entries, BadgeId 0 until
badges exist in Creator Hub), client `AchievementUI`. Not done: cosmetic rewards (L7), English text, Lune scenario test.

L5 written (type-checked with luau-lsp except a pre-existing RewardService.luau:126 diagnostic, scenario-tested under Lune, NOT run in Studio):
`MissionService` (server, listens only) + `MissionConfig` (shared pool/settings, 15 missions: 10 daily Easy/Medium/Hard, 5 weekly) + pure `MissionMath`
(day/week keys at 00:00 WIB, draw, reset, matching, session limit, reroll) + client `MissionUI` (button "Misi" + panel, red dot when something is claimable).
Remotes: `MissionClaim(scope, missionId)`, `MissionReroll(missionId)` (C->S), `MissionResult` (S->C). Missions travel to the client inside `ProgressionUpdated`.
Rules (do not weaken): progress only from core signals while `SessionService.IsInSession()` (except the "session finished" event); payment only via
`RewardService.Grant` source `Mission`, reward id `Mission:<D|W><period>:<id>` (idempotent; claimed flag saved after payment, a lost flag heals as Duplicate);
a finished-unclaimed mission survives ONE reset and is auto-paid at the next one BEFORE the list is replaced (a failed payment keeps everything);
`SessionLimit` per mission (anti-abuse); max 1 PvP daily mission; one reroll per day, only for unfinished current-day missions.
Data change: `MissionProgress.period` (dayKey/weekKey it was drawn in, 0 = legacy) in `ProgressionData`; schemaVersion stays 1 (field is optional on load).
`BuildingService.PiecePlaced` gained a 4th argument (the builder). `tests/support/ServiceHarness` gained a fake clock (`server.clock.now`), `Random` and
`Players:GetPlayerByUserId`. Tests: `lune run tests/mission_math` (74) and `lune run tests/mission_service` (90, mutation-tested).
L5 completion pass: `WorldConfig.Lobby.Stations` + `LobbyBuilder.ensureStations` create the docking parts under `Workspace/World/Lobby/Stations`
(tag `LobbyStation`, attrs StationId/Milestone; all 6 meta stations, later milestones just add a prompt via `LIVE_STATIONS`); the Mission Board has a
ProximityPrompt that `MissionUI` listens to. `MissionService` flushes progression after the "session finished" event. Studio test list: `docs/L5_STUDIO_TEST.md` (still to be run).
Not in L5: lobby-type missions, Locale (English) strings,
"Claim all" button, event-weighted draws. Coins/targets are [PROPOSED]. Open design question: weekly "Menang 2 kali" may be hard at 4-player sessions; tune after playtest.

L6 written (type-checked with luau-lsp, scenario-tested under Lune, NOT run in Studio):
`LeaderboardService` (server, listens only) + `LeaderboardConfig` (shared, 8 boards: RankXp, NightsSurvived, SuccessfulEscapes, CtfVictories = AllTime;
WeeklyXp = Weekly; LongestSurvival, FastestGroupFlee, FastestSoloFlee = Session) + pure `LeaderboardMath` (scores, scopes, Improve/Add rules, rows, Survival tracker,
formatting) + client `LeaderboardUI` (button "Papan" + tabbed panel; also opened by the Leaderboard Wall prompt) + a SurfaceGui on the lobby `LeaderboardWall` part
(rotates through the boards). Remotes: `LeaderboardRequest(boardId)` C->S, `LeaderboardData` S->C. Tunables: `GameConfig.Leaderboard`.
Rules (do not weaken): OrderedDataStores `Leaderboard_<Board>_v1`, key = UserId (team board: lowest member UserId, details in `LeaderboardEntries_v1`);
scopes AllTime "global", Weekly "w<weekKey>" (Monday 00:00 WIB like missions), Session "c<ConfigVersion>" (raise it when phase lengths / Flee rules change).
All writes go through ONE spaced queue (WriteSpacingSeconds, OrderedWrite budget check, coalesced per board+player) as UpdateAsync with a pure rule: Improve
never lowers a record, Add adds weekly XP. All-time totals are re-checked per player every WriteIntervalSeconds and written only when they grew; weekly XP is summed
in memory from `RewardService.Granted` and flushed in one job (a failed job goes back into the pending total); session records are written at session end / flee /
leave. Top lists are read with GetSortedAsync once per RefreshSeconds per board (spread), names and team details cached; a request only copies the cache
(only "my score" on weekly/session boards does one cached GetAsync). Session boards count only sessions with >= `MinSessionPlayers` (Studio: `Dev.MinPlayers`),
records under `MinRecordSeconds` are dropped. Longest Survival counts alive seconds only while the player gathered / crafted / built / DAMAGED something within
`ActiveWindowSeconds`; a death banks the life; fled players stop. No Players Defeated board (Q-07). `Exclude(userId)` (for the L10 admin tool) removes an account everywhere.
Changes elsewhere: `CombatService.DamageDealt(attacker)` signal (fires only for real damage to a player or monster); `LobbyBuilder.LIVE_STATIONS` gained LeaderboardWall;
`tests/support/ServiceHarness` gained fake OrderedDataStores, an entries store, `workspace:GetServerTimeNow` (`server.serverTime`) and `Enum`.
Tests: `lune run tests/leaderboard_math` (135) and `lune run tests/leaderboard_service` (69). Studio list: `docs/L6_STUDIO_TEST.md` (still to be run).
Known limits: a weekly Add that timed out AFTER being applied is counted twice; no "rank of player X" in OrderedDataStore, so players below the top 50 see only
their value; the final all-time snapshot of a leaving player can lag (PlayerStatsService drops its data first), it is corrected at the next visit; the exclusion list
is static + runtime (L10 must persist it). Not in L6: Locale (English) strings, the lobby shop/rank wall, per-board rewards for rank.

L7 written (scenario-tested under Lune, mutation-tested, NOT run in Studio, NOT type-checked with luau-lsp: the tool could not be installed here; stylua 2.x clean on the new files, selene not run):
`CosmeticService` (server, listens only) owns DataStore `PlayerCosmetics_v1` (`GameConfig.Cosmetics`), same session-lock / never-overwrite design as ProgressionService, SEPARATE store
so a progression outage cannot touch purchases. `CosmeticConfig` (shared catalog: 16 items, Skin / Nametag / Effect / Emote, Source Starter | Rank | Achievement | Shop; `RankRewards`,
`AchievementRewards`) + pure `CosmeticData` (types, Migrate, IsValid, Owns, AddOwned, SetLoadout, Encode; the catalog is passed in because shared modules cannot require siblings under Lune).
Systems `CosmeticAppearance` is the only code that touches the character: BodyColors (original colours backed up so "no skin" restores them), one title BillboardGui on the Head, one Trail
on the root part (forced >= `TrailMinTransparency`). Colours only: a skin cannot change transparency, size or material (GDD 8.1; `tests/cosmetic_data` fails if an item gets any other field).
Rules (do not weaken): Starter items are owned by everybody and never stored; ids are never renamed or reused; Migrate keeps owned ids the catalog does not know (older builds must not erase
newer grants) but drops loadout entries that are unknown / unowned / wrong category; every mutation must pass `CosmeticData.IsValid`.
API: `Get`, `Owns`, `IsAvailable`, `Grant(player, itemId, source, receiptId?)` -> Granted | AlreadyOwned | Duplicate | UnknownItem | Invalid | Unavailable (a receipt id is processed once; L8 must
report PurchaseGranted only after `Flush` returns true), `Flush`, `FlushAll`, signals `Loaded`, `Granted(player, itemId, source)`.
Entitlements are DERIVED, not pushed: after ProgressionService.Loaded, CosmeticService.Loaded and every `RewardService.Granted` (debounced `EntitlementDelaySeconds`) the service adds every
rank reward with level <= data.level and every achievement reward the player already has, so a missed grant heals itself. RankService / AchievementService are not touched.
Remotes: `LoadoutSet(slot, itemId?, index?)` C->S (ladder: types -> rate limit 10/5 s -> state -> rules -> atomic Mutate; answers on `LoadoutResult {ok, reason, slot}`; reasons BadSlot, BadIndex,
UnknownItem, WrongCategory, NotOwned, Duplicate, Full, NotInLobby, Unavailable), `CosmeticsUpdated` S->C (own owned + loadout, no receipts), `RequestCosmetics`, `EmotePlay(index)` C->S
(loadout slot, alive, 2 s cooldown + rate limit) and `EmotePlayed(userId, emoteId)` S->C to everybody (each client plays the animation on that character).
Lobby only (GDD 8.3): edits need `SessionService.GetState() == "Lobby"` or the player being a spectator (late join / fled, they wait in the lobby). The saved loadout is applied on
`Player.CharacterAppearanceLoaded` (every spawn and respawn) and right after each edit; this replaces the GDD wording "sent at session start and applied by SpawnService" (nothing can change
mid-session, and SpawnService only teleports the living character), so SpawnService is not touched.
Client: `CosmeticController` (snapshot, requests, plays emotes), `LockerUI` (button "Locker" at (396,100) + the lobby Locker station prompt; tabs per category; locked items show how to get them),
`EmoteBar` (bottom-left, keys Z / X / Y). `LobbyBuilder.LIVE_STATIONS` gained Locker.
PLACEHOLDERS to verify in Creator Hub: the four emote `AnimationId`s (Roblox default R15 emote animations from memory; an empty / wrong id plays nothing) and `Cosmetics.NametagOffset`
(tune so the title sits under the Roblox display name). Skins are colour-only until art assets exist.
Not in L7: the Shop (L8; the 4 `Source = "Shop"` items only exist so the Locker can list them), tool skins (GDD 8.1 lists them but 8.3 gives them no loadout slot), victory effects (effects are
movement trails only), emote animation cancel for other players' characters, Locale (English) strings, nametag over the lobby rank (L3 never built a rank nametag), preview of unowned items
(belongs to the Shop). Harness: `FireAllClients` + `server.broadcasts`, pushes now carry `remote`.
Tests: `lune run tests/cosmetic_data` (264) and `lune run tests/cosmetic_service` (78; mutation-tested: lobby check, lock check, receipt check, emote cooldown, held-lock check each make it fail).
Studio list: `docs/L7_STUDIO_TEST.md` (still to be run).

L8 written (type-checked with luau-lsp, scenario-tested under Lune, mutation-tested, NOT run in Studio): lobby shop (GDD Phase 2 Bab 8.2, 15.4, 15.5).
`ShopConfig` (shared data: 6 Coins + 2 Robux offers, price [PROPOSED], `ProductId` 0 until the Developer Products exist, `Pool` = may be Featured),
pure `ShopMath` (ValidateOffers, deterministic Featured rotation, 00:00 WIB period keys, Featured Coins discount, receipt id), `GameConfig.Shop`,
`ShopService` (server), client `ShopController` + `ShopUI` (button "Shop" at (524,100), tabs, two-tap "Yakin?" for Coins) + `ShopPreview`
(ViewportFrame clone of the local character, client only). `CosmeticConfig` gained 5 Shop items (SkinDusk, SkinNightwalker, TagLoneWolf,
TrailMoon, EmoteLaugh; EmoteLaugh's AnimationId is a PLACEHOLDER to verify). Lobby station `ShopKiosk` now has a prompt.
NO new DataStore: Coins are spent from PlayerProgression, items and Robux receipts live in PlayerCosmetics.
Remotes: `RequestShop` (C->S), `ShopUpdated` (S->C, offers with the server's prices), `ShopPurchase(itemId)` (C->S, no price / currency from the client), `ShopResult` (S->C).
Rules (do not weaken): ladder types -> rate limit -> enabled -> offer -> lobby -> busy -> data available -> not owned -> execute. Coins: one synchronous
section (no yield) = Progression `Mutate` takes the Coins and writes key `Shop:<itemId>` into appliedRewardIds, then `CosmeticService.Grant`; any
grant status but Granted refunds in the same run; then it saves the ITEM first, the Coins second. Key present + item not owned (crash) = the next
attempt completes it WITHOUT charging. Robux: `ShopPurchase` only opens `PromptProductPurchase`; the grant is in `ProcessReceipt` (the game's ONLY
one: never set it elsewhere), receipt id `RB:<PurchaseId>` stored in `PlayerCosmetics.receipts` with the item, `PurchaseGranted` only after
`CosmeticService.Flush` is true; unknown product / absent player / data not loaded / failed save = `NotProcessedYet`. Receipts work in any session
state and when the shop is disabled. Audit: `ShopService.GetLog`, Telemetry `purchase` / `purchase_refund` / `purchase_refund_FAILED`, signal `Purchased`.
Q-01 (no Coins for Robux) and Q-08 (no loot boxes) are enforced by `ShopMath.ValidateOffers` (run by tests/shop_math).
Tests: `lune run tests/shop_math` (231) and `lune run tests/shop_service` (160). Harness gained `gameServices`, `sharedModules`, `backend.separate`.
Studio list + Creator Hub steps: `docs/L8_STUDIO_TEST.md`. Release: create the Developer Products and fill `ProductId` (release_check warns).
Not in L8: bundles / supporter pack, Game Passes, tool skins, class unlock (L12), per-item limited-time windows, Locale (English), refund tooling for the admin (L10).
Known limits: if both stores' saves fail after a purchase it stays in memory and is saved by the autosave (the result says `saved=false`);
a DevProduct bought twice for an owned item is accepted (money is spent), not refunded.

L9 written (scenario-tested under Lune, mutation-tested, stylua-clean on the new files, NOT run in Studio, NOT type-checked with luau-lsp): beginner guide (GDD Phase 2 Bab 10).
`TutorialService` (server, listens only; last in SERVICE_ORDER) + `TutorialConfig` (shared: 5 steps Gather 5 / Craft 1 / Claim 1 / Build 1 / Night-or-Monster 1, and 4 first-time hints B C V N)
+ pure `TutorialMath` (counting, payload, ValidateSteps) + client `TutorialUI` (button "Panduan" at (652,100), tracker top right, checklist panel, two-tap Skip, key hints,
opened by the lobby `TutorialPortal` prompt). Tunables: `GameConfig.Tutorial`; reward source `Tutorial` (not capped) in `GameConfig.Rewards.Sources`.
DESIGN CHANGE vs GDD 10: it is a checklist inside the player's real sessions, NOT a separate no-PvP practice session (SessionService has one session per server; a private one needs
a reserved server + a lock hand-off of PlayerProgression_v1). Open decision, see docs/L9_STUDIO_TEST.md "Design note".
Rules (do not weaken): steps advance only from core signals while `SessionService.IsInSession()` (steps count in any order; wildlife kills do not count, only `MonsterConfig` Kind "Monster");
the only remotes are `RequestTutorial` / `TutorialSkip` (no arguments); finishing pays `Tutorial.RewardCoins` through RewardService (id `Tutorial:done`) and grants `CosmeticConfig.TutorialRewards`
(receipt `Tutorial:<itemId>`, items TagRookie + SkinScout, Source "Tutorial") BEFORE saving `tutorialDone = true`; every step is idempotent so a failed payment retries
(`CompletionRetries`) without paying twice, and a later event retries again after it gave up. Skip saves `tutorialDone` and pays nothing; a player with `tutorialDone` never gets the guide again.
Progress lives in server memory per visit (only `tutorialDone` is persisted, GDD 15.3). `TutorialService.Completed(player, "Finished" | "Skipped")` is the hook for L11 analytics.
Not in L9: a separate practice session, touch hints (hints are keyboard keys; the panel works on mobile), English strings, `hintsSeen` persistence, reuse of the GDD 13.2 defeat starter kit.
Tests: `lune run tests/tutorial_math` (81) and `lune run tests/tutorial_service` (80; mutation-tested: session check, wildlife filter, owner check, skip reward, flag-before-payment, completing guard). MonsterConfig is mocked in the service test (Lune has no NumberRange). Studio list: `docs/L9_STUDIO_TEST.md` (still to be run).

L10 written (scenario-tested under Lune, mutation-tested, syntax-checked + stylua-clean on the new files, NOT run in Studio, NOT type-checked with luau-lsp): moderation and admin tools (GDD Phase 2 Bab 12).
`ModerationService` (server; last in SERVICE_ORDER; nothing calls it, it listens to remotes and COMMANDS Leaderboard / Reward, reads Shop and Session) + `ModerationConfig` (shared data: 3 report
categories, 4 ban reasons with fixed player-facing `Display` text, 4 ban durations, 4 log kinds) + pure `ModerationMath` (validation, report limiter, State / Log Migrate + idempotent Apply*, log view, text) +
`Systems/AdminList.luau` (SERVER-ONLY list of admin UserIds; EMPTY until you fill it, boot warns, `release_check.py` warns; never move it to src/shared) + client `ReportUI` (button "Lapor" at (780,100)) and
`AdminUI` (button "Admin" at (892,100); built only after the server sent `AdminState`, which only admins get). Tunables: `GameConfig.Moderation`; Studio: `GameConfig.Dev.StudioAdmin` makes every tester an admin.
Reports: `ReportPlayer(targetUserId, category)` -> `ReportResult`. NO free text (nothing to filter; team names already go through TextService in GroupService). Target must be in this server; limits: rate limit, cooldown 20 s,
5 per reporter per session (lobby = its own bucket), one per reporter/target/category; 3 DIFFERENT reporters on one target in a session -> one `Alert` entry + a notice to online admins. A report NEVER punishes anybody.
Admin remotes (one per action): `RequestAdmin`, `AdminKick`, `AdminBan`, `AdminUnban`, `AdminLeaderboard(userId, exclude)`, `AdminGrant(userId, "Coins"|"Xp", amount)`, `AdminRevoke(userId, amount)`, `AdminLogRequest(kind)`;
answers `AdminState` (admins only), `AdminResult`, `AdminLogData`. Ladder: types -> rate limit -> ADMIN CHECK (non-admins get NO answer, first denial is a Telemetry `admin_denied`) -> rules -> execute. Do not weaken:
admins can not be kicked/banned through the panel and nobody can target themselves; reasons and durations are CODES (BanAsync filters DisplayReason and fails when filtered, so no typed text); ban = `Players:BanAsync`
(universe wide, `ExcludeAltAccounts = not Moderation.BanAltAccounts`) / `UnbanAsync` with retries and a busy guard per target; every executed action (also a failed one) is an `Action` log entry.
Storage (DataStore `Moderation_v1`): key `State` = leaderboard exclusions (UpdateAsync merge across servers; Exclude applies at once then saves, restore applies only AFTER the save; a newer schemaVersion is never overwritten;
boot calls `LeaderboardService.Exclude(id, true)` = "already removed", no queued removals) and key `Log` = reports + actions (cap 300, ids unique so a retried batch is stored once, actions saved at once, reports every 20 s,
BindToClose flush). Rewards and Purchases tabs show the services' own in-memory logs (this server only). New in other files: `LeaderboardService.Exclude(userId, alreadyRemoved?)` and `Include(userId)` (refuses the
static config list), `RewardService.Revoke(player, {revokeId, source, coins})` (Coins only, never below 0, idempotent id in the same commit, log entry with NEGATIVE coins, Telemetry `reward_revoke`, NO Granted signal),
`RewardMath.ValidateRevoke`, `GameConfig.Rewards.Sources.Admin` (uncapped) + `Rewards.RevokeSources`. Grants use reward id `Admin:<admin>:<time>:<n>` and save the player at once.
Tests: `lune run tests/moderation_math` (93), `lune run tests/moderation_service` (155; mutation-tested: admin gate, admin protection, alt setting, restore-before-save, busy guard, alreadyRemoved), `tests/reward_service` gained Revoke (66).
Harness: `options.systemModules` replaces a `ServerScriptService.Systems.<name>` module (e.g. the admin list). Studio list: `docs/L10_STUDIO_TEST.md` (still to be run).
Not in L10: reports about players who already left, a report note field, auto-punishment, per-admin roles (one list, every admin can do everything), XP revoke, grant/revoke for offline players, a persisted Rewards/Purchases log,
Locale (English) strings, mobile audit of the two panels. Known toolchain gaps: luau-lsp and selene not run. Pre-existing before L10 (not touched): tests/shop_service has 4 failing "rotation push" checks.
Verify in Creator Hub: `Players:BanAsync` / `UnbanAsync` config fields (UserIds, ApplyToUniverse, Duration -1 = permanent, DisplayReason, PrivateReason, ExcludeAltAccounts) and that Studio allows them in your place.

L11 written (scenario-tested under Lune, mutation-tested, NOT run in Studio, NOT type-checked with luau-lsp, stylua/selene see the note below): live-ops events, remote config and log metrics (GDD Phase 2 Bab 13).
`LiveOpsConfig` (shared data: event kinds, `MultiplierSources` = capped gameplay income only, built-in `WeekendDoubleXp` x2 on Sat+Sun WIB, `Tunables` whitelist with ranges) + pure `LiveOpsMath`
(WIB dates / weekday, event validation, windows, "largest wins, never stacks", `Sanitize` of an untrusted record, retention / level-bucket helpers) + `LiveOpsService` (server; loads before RewardService) +
`AnalyticsService` (server, listens only; after TutorialService). Tunables: `GameConfig.LiveOps`, `GameConfig.Analytics`.
LiveOpsService: DataStore `LiveOps_v1`, key `Config` = `{schemaVersion, overrides = {["Rewards.SessionEndCoins"] = 80}, events = {...}}`; READ-only for the game, written only by `Publish(overrides, events)` (command bar / trusted tool: validates,
UpdateAsync, pings the MessagingService topic `NightfallLiveOps`, never overwrites a newer schema). Refresh every `RefreshSeconds` and on a ping (the ping carries no data). Do not weaken: a failed / garbled / newer-schema read keeps the CURRENT state;
invalid entries are dropped and warned while valid ones apply; overrides only for `LiveOpsConfig.Tunables` inside their range and only values read AT CALL TIME (a number cached in a local at Init ignores the override); removing an override restores the
shipped value; events are capped by `MaxMultiplier` (3) and never touch Mission / RankUp / Achievement / Tutorial / Admin. A record is a WHOLE (a Publish replaces the previous overrides and events).
RewardService hook: `Grant` multiplies `coins` / `xp` of an eligible source by `LiveOpsService.GetMultiplier("Coins"|"Xp", source)` and scales the session cap by the same factor (so a double-XP event is not cut off at the normal cap); the audit log keeps
`requestedCoins/requestedXp` = what the caller asked, `coins/xp` = what was paid. Idempotency ids are untouched.
AnalyticsService (GDD 13 "log server sederhana"): `visit` line per player per stay (retention label new / d1 / d7 / other by WIB calendar day since `firstSeenAt`), `metrics` line every `Analytics.FlushSeconds` and at session end (coins / xp per source,
missions claimed + distinct players, shop viewers / buyers / purchases / spend per currency, level distribution of players online; counters reset after each line), `tutorial_end`. It changes nothing except stamping `firstSeenAt` once.
Data change: `PlayerProgression.firstSeenAt` (0 = not stamped; old records migrate to 0; not sent to the client; schemaVersion stays 1). New signal `ShopService.Viewed(player)`.
Tests: `lune run tests/liveops_math` (117), `tests/liveops_service` (66), `tests/analytics_service` (37); `tests/run` gained the firstSeenAt checks. Harness: ONE GameConfig table per simulated server (`server.config`), so runtime tunable changes are visible to every module.
Studio list: `docs/L11_STUDIO_TEST.md` (still to be run).
Not in L11: event missions and limited-time shop items (GDD 13 lists them; `LiveOpsService.GetActiveEvents()` is the hook, MissionService / ShopConfig do not read it yet), a client banner for running events, retention joins (the lines are
meant to be aggregated offline), Roblox AnalyticsService, per-event Studio clock override, Locale (English) strings.


L12 written (class system, GDD Phase 2 Bab 4.5-4.9; type-checked with luau-lsp, scenario-tested under Lune, mutation-tested, NOT run in Studio):
`ClassService` + `ClassConfig` / pure `ClassMath` + client `ClassController`, `ClassUI`, `ScoutMarkers`. Data in PlayerProgression_v1
(`classes`, `activeClass`, `classReceipts`; schemaVersion stays 1). Core services read bonuses ONLY through `Systems/ClassModifiers.Get(player, stat)`
(never require ClassService: it requires SessionService, which would cycle). Class is snapshotted at session `Starting`, cleared at `Lobby`.
Robux goes through `ShopService.RegisterProductHandler` (ProcessReceipt stays single). Added for Medic: item/recipe `Bandage`, remote `BandageAlly`,
keys J / K. Decisions taken (revisit): BandageCraftSpeed cap 30% (GDD default 25%, table says 30%); first class free = while none owned; lobby class
is replicated as Player attribute `LobbyClass` (nothing displays it yet). Not in L12: showing other players' class in the lobby UI, per-class
win / Flee analytics (only `class_lock` and `class_purchase` telemetry lines), Locale (English) for the panel, GDD v1 Bab 17 revision (Q-14).
Tests: `lune run tests/class_service`. Studio list: `docs/L12_STUDIO_TEST.md`.

L13 written (type-checked with luau-lsp: no new diagnostics in the L13/restyled files; pre-existing errors remain in
`LockerUI` and `InventoryUI` on untouched lines. Lune-tested, stylua-clean, selene run; NOT run in Studio): daily login reward
(GDD Phase 3 P3-14) + full UI restyle to the three reference images.
Daily reward: `DailyRewardConfig` (7-day [PROPOSED] mock label/rarity/icon track, display only; items never enter session
inventory) + pure `DailyRewardMath` (WIB day key / reset countdown, NormalizeState, Evaluate, Claim, RewardForDay wraps past the
cycle, Payload, ValidateReward, RewardId) + server `DailyRewardService` (last in relevant order after RewardService; listens to
ProgressionService.Loaded, PlayerRemoving and remotes; nothing calls it) + client `DailyRewardController` and `DailyRewardUI`
("Hadiah" button at right slot 1, ornate 660x496 panel, 7 cards, Day 7 grand prize, rarity pills, streak bar, countdown to
00:00 WIB via `workspace:GetServerTimeNow()` offset, auto-open once per WIB day when claimable, pending timeout 6 s) + tunables
`GameConfig.DailyReward` (Enabled, CycleLength 7, UtcOffsetHours 7, RolloverCheckSeconds 30, RewardSource "Daily",
RewardIdPrefix "Daily:", RateLimit, RequestRateLimit, LogSize) + `Rewards.Sources.Daily = { Capped = false }`. State lives in
`PlayerProgression.dailyReward = { lastClaimDay, streak, lastClaimAt }` (ProgressionData defaults 0, Migrate cleans, IsValid
checks, ClientView copies; schemaVersion stays 1, no new DataStore). Model [PROPOSED]: consecutive WIB claims advance Day 1 ->
Day 7, next day wraps to Day 1, a missed WIB day resets to Day 1, no auto-claim, closing UI never claims or loses anything.
Rules (do not weaken): server computes dayKey from `os.time()` + UtcOffsetHours, client sends no args/amounts; claim ladder
rate limit -> Enabled -> progression available -> evaluate -> reward config valid -> `RewardService.Grant(player, {rewardId =
"Daily:<dayKey>", source = "Daily", coins, xp})` -> `ProgressionService.Mutate` save state. Already claimed same day answers
`AlreadyClaimed`; if the state save fails after payment it answers `SaveFailed`, and retrying gets `Duplicate` from
RewardService (no double pay) and saves the state then (`Claimed`, duplicate=true). Progression unavailable: payload
available=false/claimable=false, claim `Unavailable`, nothing paid/saved. Remotes: `RequestDailyReward` / `DailyRewardClaim`
(C->S, no args), `DailyRewardUpdated` (S->C Payload), `DailyRewardResult` (S->C ResultPayload). Rollover loop pushes fresh
payload when the WIB day changes. Audit: `DailyRewardService.GetLog(userId?)`, Telemetry `daily_reward`, Claimed signal; every
payment also in RewardService log/source Daily.
UI restyle: `UIKit` holds the theme tokens/helpers (`panelChrome`, `gilded`, `heading`, `flourishTitle`, `primaryButton`,
`goldGradient`, `rarityColor`, `bar`, `pill`, `tabBar`, `menuButton`, etc.) and all existing controllers were updated to the
same look (gold serif uppercase titles, slate-gold panels, dark text on gold buttons, gold hover, warm error text, selected
tabs dark text, rarity colors, gilded floating panels). Older panels still use fixed sizes and were NOT mobile-audited;
`applyScale`/`touchHeight` remain opt-in. Intentional local colors kept for owned/Robux greens and HUD/ghost states.
Tests: `lune run tests/daily_reward_math` (118), `lune run tests/daily_reward_service` (67; fake DataStore, real
Progression+Reward+DailyReward, clock control, rejoin, rate limits, failed state save healing, unavailable, disabled, rollover
push); `tests/run.luau` gained dailyReward Migrate/IsValid/ClientView checks (pre-existing failure "animals only by day" in
`MonsterMath.AnimalTarget` RaidActive remains, unrelated). `release_check.py` passes. Studio list: `docs/L13_STUDIO_TEST.md`
(still to be run). Known toolchain notes: luau-lsp reports pre-existing diagnostics in other files (MonsterService,
InventoryService, CombatAnim, etc.) and selene reports a pre-existing `if_same_then_else` error in `BuildController.luau`
plus warnings outside L13. Not in L13: automatic claim, per-day different cycle lengths, storing mock items in inventory,
English Locale strings, real art icons for reward cards.

Combat / gathering / ranged pass (written after L13; stylua + selene clean on the touched files, luau-lsp clean on them
except pre-existing diagnostics, `lune run tests/run` 117 passed / 1 pre-existing failure, NOT run in Studio):
PC attack is a plain left click on the world (`CombatHUD`: `InputBegan` MouseButton1, skipped when the click landed on a
GUI or when build mode owns it; R stays as a keyboard fallback and the on-screen button for touch). The aim is the world
POINT under the cursor (`aimPoint`, camera ray, local character excluded) and is sent as the optional `AttackRequest`
argument; the client turns the character toward it, the server flattens / validates it (`aimDirection` / `aim3D`: NaN,
infinity and > 700 studs rejected). Hit forgiveness in `GameConfig.Combat`: `RangeTolerance` (2.5 studs added to the melee
range AND the ray length) and `ArcToleranceDegrees` (45 extra cone, used only when the aimed cone found nothing) - with the
cursor aim these fix "kelihatan kena tapi tidak masuk". Ranged trial: `HuntingBow` = server hitscan ray from the chest
(`AimOriginHeight`), new S->C remote `RangedShot` draws exactly the path the server resolved, one `Arrow` leaves the bag
per accepted shot BEFORE the cooldown is taken (empty quiver = `combat.blocked.NoAmmo`, never locks the weapon). New data:
`WeaponSpec.Ranged` / `AmmoItem`, `SwingStyle` "Draw", items `HuntingBow` + `Arrow`, recipes `HuntingBow` (Hand) and
`Arrow` (6 per craft, Hand). Gathering now needs the right tool HELD (`ResourceService` reads
`InventoryService.GetSelectedRef`; owning it in the bag is not enough, GDD 6.3) with two codes: `NeedAxe`/`NeedPickaxe`
(not owned or tier too low) and `HoldTool` (owned but not in hand) - both in Locale id + en. To keep the opening playable
the first axe / pickaxe recipes (Wood + Stone) are fed by `GameConfig.StarterKit` (StoneAxe, StonePickaxe, HuntingBow,
20 Arrow), granted to every player at session start and on late join by `SessionService.grantStarterKit` (guarded so a
reconnect in the same session never gets a second copy); `GameConfig.Dev.GrantStarterTools` is false now. Swing poses in
`CombatAnim.SWING_POSES` carry hips and legs (root lean + stance) for every style, plus a `Draw` pose (nock, draw to the
cheek, release) and a hitmarker flash in `CombatHUD`. Not verified in Studio: click-to-aim feel, bow balance, the
`StarterKit` on a real session, and whether left-click collides with any future interaction.
Art integration (17 Dec 2026, verified in Studio): all 54 Blender GLBs uploaded as Open Cloud Model assets
(ids in `art/out/uploads.json`), inserted under `ServerStorage/PropMeshes/<Id>`, and installed by
`src/tools/PropModelInstaller.luau` (`installAll`): BuildingModels 14, ResourceModels 10, StationModels 3,
ItemModels 17, PropModels 2, WeaponModels 8. Installer fixed to clone parts out of imports, re-express them in
the authored frame (origin at import pivot, world-aligned axes), scale about the origin, and leave templates
without a PrimaryPart (WorldPivot at origin; `clone:PivotTo(frame)` is the positioning contract). LootService
template branch no longer needs a PrimaryPart. `RockBoulder` installs as `ResourceModels.Rock`
(`TemplateName`), matching `ResourceConfig.NodeType`. Playtest confirmed templates used by BuildingService
(Foundation/Wall/Door/Roof), BaseService ClaimFlag (Pole+Cloth), StationService Campfire (Glow Neon+PointLight),
ResourceService nodes (`Solid`, WaterSpring Glass) and StarterKit. `stylua`/`selene` clean on touched files;
`lune run tests/run` 117 passed, 1 pre-existing failure. Details/checklist in `assets/README.md`.

P3.5 Advanced Building (written 18 Dec 2026; type-checked with luau-lsp with no new diagnostics in the
P3.5 files, stylua + selene clean on touched files, `lune run tests/building_config` 293 passed,
`lune run tests/run` 120 passed, `scripts/release_check.py` passes; NOT run in Studio):
multi-storey building grid with layer-qualified slots. `BuildingConfig` now holds 14 pieces
(Foundation, Floor, Wall, Roof, Door, Window, Ladder, Stairs, Ramp, Fence, SpikeTrap, Turret,
Watchtower, TorchPost), categories/order, `LayerFor`, `DirVector/DirYaw/DirFromLook`, `Snap`, keys
(`F:0:gx:gz`, `U:layer:gx:gz`, `R:layer:gx:gz`, `E:layer:gx:gz:axis`, `X:layer:gx:gz`), pure
`CheckRules` (shared by server + client ghost), `PlacementCFrame` and `GhostShape`. Rules: Floor layer
L>=2 needs Floor L-1; Floor/Roof need an edge on the layer below and no roof/stairwell blocking;
Stairs/Ramp occupy their cell fixture, need open space above + landing Floor at L+1 in `Dir` + free
landing edge, and block any edge piece on the landing edge; Ladder is an edge piece needing walkable
L and L+1 beside it; Watchtower blocks Floor 1..2 / Roof 0..1 / Fixture 1..2 of its cell; MaxLayers 4,
MaxVerticalReach 16. New tunables in `GameConfig.Building` (`FloorThickness`, `MaxLayers`,
`MaxVerticalReach`) and `GameConfig.Defense` (all [PROPOSED]): Turret (Range 42, Damage 14, Cooldown
0.9, MaxAmmo 24, AmmoItem Arrow, StartAmmo 0, ActiveOnlyDuringRaid, MuzzleHeight 4.2, AimFollow 0.6,
LoadReach 14, LoadRateLimit 4/2), Trap (Radius 4.6, VerticalTolerance 4.5, Damage 12, Cooldown 1.4),
Torch (LightRange 22, LightBrightness 2). `BuildingService` rewritten on the layered tables:
occupancy `Query` incl. `FixtureDir`, support/cascade `isSupported`/`DestroyPiece` (fixpoint over the
base's pieces), demolish refund of actually paid cost, door prompt, turret load prompt (server
ProximityPrompt, consumes Arrow from bag, Access+ on active base, rate limited, answers
`BuildResult` action `LoadAmmo`), template scaling (Floor from Foundation, Ramp Y x2) and invisible
`WalkCollider` for Stairs/Ramp, invisible TrussPart `Climb` for Ladder, PointLight for TorchPost, tags
`BuildingPiece`/`TorchPost`, attributes incl. `Layer`, `SurfaceY`, `Dir`, `Ammo`. Door remotes stay
server-prompt based; `PlacePieceRequest(pieceType, position, layer?, dir?)`; one remote per action.
Client `BuildController` picks aim layer from the hit model (`Layer` attr), skips non-walkable pieces,
Q/E rotates directional pieces, ghost uses `CheckRules`, sends target layer + dir; `BuildUI` is now
categorized tabs + scroll list + cost colours + live status/reason + Demolish + toast.
`DefenseService` (new, after RaidService in SERVICE_ORDER; Reset called from SessionService.Wipe):
5 Hz pcall-protected tick; Turret only targets `MonsterService.FindHostilesNear` (Kind "Monster",
never players/wildlife), only during Raid Active (`ActiveOnlyDuringRaid`), checks LOS through
`Sight.ClearIgnoring(muzzle, target, ownModel)` (new `Sight.ClearIgnoring`), consumes ammo BEFORE shot,
rotates head parts toward target (template `Head` or graybox `Head`/`Barrel`) around turret centre,
fires `TurretShot(origin, target)` S->C only after accepted hit; SpikeTrap triggers on hostiles on its
own floor band; TorchPost now lights `MonsterService.isLit` (torches cached with campfires, cleared in
`clearAll`); `MonsterService.FindHostilesNear(position, radius)` exported. `CombatAnim` draws
`TurretShot` with `drawTracer`. `Types.BuildResultPayload.action` includes `LoadAmmo`, reason doc
updated, `Remotes` has `TurretShot`, Locale id/en has all build/piece/category/error/turret.load keys.
Templates already in `ServerStorage.BuildingModels` are reused: Stairs/Ramp rise toward +Z (matching
Dir 0 + collider), Turret template faces -Z and is rotated 180° to point along Dir; verify orientation
in Studio. Tests: `tests/building_config.luau` (293 pure checks across all 14 defs, layers/keys/
snapping/directions/geometry, CheckRules for every piece incl. third storey, stair landing edges,
watchtower volume, ladders, ramps/stairs, blockers, limits). `docs/P3_5_STUDIO_TEST.md` is the
Studio checklist/report template (multi-level traversal, collapse, defense, UI/perf, known notes).
Not in P3.5: StorageChest (needs StorageService), repair tool/remote, Watchtower interior floors/climb
path, mobile audit/touch Q/E rotate, per-base turret cap, Locale doc-comment cleanup outside touched files.

Shop + leaderboard presentation pass (18 Dec 2026; stylua + selene clean on touched files, luau-lsp no
new diagnostics in touched files (globalTypes.d.luau absent here, so only pre-existing noise in untouched
LobbyBuilder decor remains), `lune run tests/leaderboard_service` 69, `moderation_service` 155,
`tests/run` 120 passed; `tests/shop_service` still 156 passed / 4 pre-existing rotation-push failures;
NOT run in Studio): `ShopUI` rewritten after the reference mock: a CanvasGroup panel anchored right
(47% x 94% of the screen) slides/fades in from the right edge (0.4 s Quad Out), closing reverses it;
a dim gradient keeps the lobby readable on the left where the ShopPreview clone (transparent bg,
spinning) stands on a stage that slides in with the panel; cards stagger in (GroupTransparency + rise,
0.05 s apart, capped). Featured tab: hero card spans 2 columns with a gold FEATURED ribbon; other tabs
a uniform manual 3-column grid (offsets from the list width, re-rendered only when AbsoluteSize changes
by > 4 px). Card art is rarity-tinted colour-block skin / title / trail-comet / emote compositions (no
per-card ViewportFrames); the price pill is the buy button (gold-gradient Coins with the two-tap
"YAKIN?" kept, crimson Robux, grey DIMILIKI / SEGERA HADIR), COBA + clicking the art previews on the
stage. `LeaderboardUI` is DELETED (out of `CONTROLLER_ORDER`): the boards are physical now.
`LobbyBuilder.ensureLeaderboardMonument` builds the compact stepped stone relic in the old
north-east leaderboard pocket (market-centre offset local (31, -12), turned toward the fountain,
Scale 0.68): plinth steps (2 east of the wall centreline) + amber glow strip, back wall, top beam
with gold trim, a "PAPAN LEGENDA" signboard mounted above the beam/pilaster caps (local y 16.75),
end pillars with lanterns, pilasters, and one permanent board for each id in
`GameConfig.Leaderboard.MonumentBoards` = { RankXp, NightsSurvived, WeeklyXp, FastestGroupFlee }
(4 boards of 11 x 13.5 studs, north to south; order = that list; the other 4 LeaderboardConfig
categories stay tracked server-side and appear just by adding their id): stone frame, gold inner
trim proud of the panel, dark panel tagged `LeaderboardBoard` (attribute BoardId) carrying a
SurfaceGui skeleton (Title/Hint/divider/12 rows/Footer, PixelsPerStud 45/scale, Face Right =
local +X facing the fountain) whose texts `LeaderboardService` owns. `GameConfig.Leaderboard.MonumentRows = 12` replaces
`WallRows`/`WallRotateSeconds`; stale monument parts (boards dropped from the list) and station
parts no longer in `WorldConfig.Lobby.Stations` are destroyed on ensure. The leaderboard STATION
is gone: `LeaderboardWall` was removed from `WorldConfig.Lobby.Stations`, LobbyBuilder
STATION_STYLE/LIVE_STATIONS/buildDecor and the guild-plaza map builder (`STATIONS`, the "Hall of
Champions" landmark + decor blocks, its sign and radial path); the service's prompt-teleport
handler is deleted. The service's old rotating single wall is replaced by collectBoards/
updateBoard/updateMonument (top-3 rank colours), called after each board Refresh, after Exclude,
and by a 30 s safety loop; the `LeaderboardRequest`/`LeaderboardData` remotes and `GetPayload`
are consumed again by `LeaderboardUI` (below). Guild-plaza map changes (skill build.luau,
rebuilt and saved in Studio, place version 186): five station buildings remain, the NE stall is
replaced by the `PathLeaderboard` radial footpath from the market disc along the old stall axis,
the three NE scatter trees ((31,-19),(17,-22),(31,0)) and the NE route lamp at (17,3) that sat on
the sightline are removed (11 lamps now). Runtime only: LobbyBuilder hides small (<= 16 stud)
`Map_guild-plaza` prop models in the rotated relic footprint (`hideClashingProps`). `ShopUI` now
uses `ZIndexBehavior.Sibling` + `DisplayOrder = 12` (a CanvasGroup panel at Z2 hid Z1 children
under Global), lays cards out in UIScale logical width (2 columns when logical width < 460,
hero full width in 2-col; compact portrait panel 94%x92% hides the preview stage). Verified in
Studio Play (narrow desktop viewport 572x504: panel, tabs, hero/3rd card, preview and close all
render; no console errors); portrait phone emulation still unverified. Shop Studio checklist:
`docs/UI_SHOP_LEADERBOARD_STUDIO_TEST.md`.

Papan Legenda panel + lobby hint (after L13; type/style clean on touched files, `lune run tests/run`
120 passed, verified in Studio Play): `LeaderboardUI` is back as the readable view over the
physical boards. `LobbyBuilder` adds a server `ProximityPrompt` `LeaderboardPrompt` on the relic's
`TitleSign` ("Lihat papan", `Panel = "Leaderboard"`, E / gamepad X, 20 studs, no LOS) plus the
`Papan` menu button (left col 2 row 0). The centered `PAPAN LEGENDA` panel (DisplayOrder 12,
ZIndexBehavior Sibling, applyScale) has one tab per board: `GameConfig.Leaderboard.MonumentBoards`
first in that order, then the remaining `LeaderboardConfig.Boards` (8 tabs, 2x4 grid, tab height
follows `UIKit.touchHeight`; compact portrait 94%x90%). Rows: rank (gold/silver/bronze), name with
team `members`, formatted value (`FormatValue(def.Unit, value)`), own row highlighted; `mine`
line, footer age or weekly `formatReset` (days/hours, not `UIKit.formatClock`); requests
`LeaderboardRequest(boardId)` on open/tab/30 s and renders `LeaderboardData` only for the selected
id; `UIState` panel "Leaderboard" closes other panels and vice versa; X closes and `Papan` / the
prompt reopens. Verified in Play: prompt at the relic opened the panel (Total XP + XP Mingguan
rows/mine/footer), X closed, Papan reopened; daily-reward auto-open can close it through UIState.
`LobbyUI` hint: old top 90%x12% banner that covered RankHUD/menu buttons is gone. Now a compact
bottom-centre pill in its OWN `RAXLobbyHint` ScreenGui with `DisplayOrder = 0` (so every panel,
menu and HUD draws above it and it cannot block clicks), `applyScale`, 38% width min 250/max 460
x 36, closable X (28). Only shown while the Lobby panel is closed; countdown always uses key
"countdown", the enter/start/join nudges share key "nudge" so dismissing once hides them until the
player steps into the box (or the session leaves Lobby); entering the box clears dismissal; the
pill is hidden while the Lobby panel is open and stays hidden when inside the box. Locale
`lobby.joinStartBox` shortened in id + en. Verified in Play: small pill at bottom centre (clear of
RankHUD/menu), close hid it, entering the box opened the Lobby panel + hid it, leaving reset and
showed the hint again. Studio status: `docs/UI_SHOP_LEADERBOARD_STUDIO_TEST.md`.

Tools Lv1-3 + Kenney anims/assets + Profile + Leaderboard pinned row (19 Dec 2026; stylua + selene
clean on touched files, luau-lsp no new diagnostics in the new files (globalTypes.d.luau absent
again), `tests/run` 120 passed, mission/tutorial/leaderboard/cosmetic tests pass, shop_service
still 4 pre-existing rotation failures, release_check passes; VERIFIED in Studio Play where
noted, place saved v198):
(1) Axe/Pickaxe tiers: Lv1 Wood (`WoodAxe`/`WoodPickaxe`, Tier 1, Hand recipes Wood2+Fiber2), Lv2
Rock = the existing `StoneAxe`/`StonePickaxe` ids (Tier 1 -> 2, Uncommon; ids kept because the
Blender templates carry those names), Lv3 Metal = `IronAxe`/`IronPickaxe` (Tier 3, Rare, Workbench,
Scrap 8/10). `ResourceConfig.Tiers` gains [2]/[3] (Power 35/50, Yield 2/2.75x) and ScrapPile
`MinTier` 1 -> 2, closing the loop Wood -> Stone -> Scrap -> Iron. StarterKit now hands out the
Wood pair (SessionService guard accepts WoodAxe or StoneAxe); Dev starter Scrap 6 -> 14. Combat
stats + swing anims added for all six; CombatAnim graybox heads are material-tinted per tier and
gather poses now key off `ItemConfig.ToolClass` instead of the two Stone ids. Wood GLBs built with
the Blender pipeline (`art/out/glb/WoodAxe.glb` 768 tris, `WoodPickaxe.glb` 660 tris; defs in
`assets_nightfall.py`, SPECS in PropModelInstaller). NOT uploaded yet: the Assistant's local file
access blocks `art/out/glb` for Open Cloud (Studio must insert/install the two GLBs manually;
`install("WoodAxe")` / `install("WoodPickaxe")`), so Studio Play still uses the graybox fallback.
Studio Play verified: starter kit, all 6 tool recipes listed/craftable, Wood Pickaxe gathers Tree,
Wood Pickaxe rejected on ScrapPile (needs tier 2), Stone Pickaxe gathers ScrapPile, prompt texts
Chop/Salvage, attack works with the tool held.
(2) Kenney animations: `src/shared/KenneyAnimConfig.luau` wires 6 clips (Attack, Punch, Shoot,
Death, InteractStanding, InteractGround) into CombatAnim via `playKenney` (Animator at Action
priority, time-stretched to the server-resolved frame; R15 only, procedural fallback for R6 or an
empty id). The FBXs animate Kenney's own `Root` IK rig, not R6/R15; all 6 were retargeted onto R15
in Blender (world-rotation deltas + rest limb alignment, root motion scaled to R15 hips, 30 fps
linear keys) and uploaded as Animation assets via Studio `AssetService:CreateAssetAsync`
(ids in KenneyAnimConfig: Attack 102868345085135, Punch 76514795693997, Shoot 138740351604874,
Death 84241443149958, InteractStanding 130879134305543, InteractGround 81358344845301). First
upload attempt can time out; retry succeeds. Studio Play verified: all six load at their measured
lengths through AnimationClipProvider, Kenney_Attack plays on a weapon swing and Kenney_Shoot on
bow fire at Action priority/weight 1. Selection + rejection reasons (locomotion = Roblox default
Animate, crouch/kick/racing unused) and the retarget recipe: `docs/KENNEY_ANIMATIONS.md`.
(3) Asset audit of all ~54 packs in `docs/ASSET_AUDIT.md`: implement Survival Kit (camp set,
chest->StorageChest, tool fallbacks), Pirate (Shipwreck), Graveyard (Ruins), selectively Nature/
Food/Furniture/Town/Dungeon props; later Cube Pets/characters/TD/Factory; reject Weapon (modern
guns), cars/space/city/holiday/mini packs. Style-mixing warning included; nothing auto-wired.
(4) `ProfileUI` (menu "Profil", left col 0 row 2, registered after LockerUI): header (name, level,
XP), Uang Saya (Coins), Gelar Dipakai (equipped Nametag title + "GANTI GELAR DI LOCKER"), Badge
Saya ([x]/[ ] over all AchievementConfig entries + count), Streak Harian (DailyReward streak/
claimable + claim shortcut through DailyRewardController), Aset Saya (owned per category +
equipped summary + "LIHAT DI LOCKER"). Display only; re-requests Progression/Cosmetics/Daily on
open and re-renders on their Changed signals. LockerUI gained the open-by-other-panel path:
UIState panel=="Locker" opens it, UIState "lockerTab" pre-selects the tab (guarded against the
re-entrant UIState.set). Title button opens Locker at the Nametag tab, assets button at the
current tab. Studio Play verified: all sections render and both locker buttons switch to Locker.
(5) LeaderboardUI pinned mine row: shows at most VISIBLE_ROWS = 10 (was 50 + scroll); when the
player has a score but is not visible in the shown rows (outside the top 10, or a board shorter
than 10 rows where the player is absent), a divider is drawn and the player's own row (real
rank/value, gold-highlighted) is pinned last; the 10th ordinary row is hidden only when 10 rows
exist. Inside the top 10 nothing changes (own row already highlighted); the "Kamu: ..." footer
line stays. Studio Play verified with synthetic LeaderboardData: 10 rows/rank 42, 12 rows/rank 4,
3 rows/rank 27, and a value-only mine entry all render as intended.

UI/tutorial/mobile + combat aim pass (20 Dec 2026; stylua clean, selene 0 errors on touched files,
`lune run tests/run` 136, tutorial_math 101, tutorial_service 87, release_check passes, verified
in Studio Play): tutorial rebuilt around ONE active objective (`TutorialUI`: card below the
compass centered on wide screens / left of the right menu on narrow, contextual hints, world
beam + billboard marker to the current target, pulsing Panduan button, one-time 25 s stuck hint,
Details panel with first-time/returning intro from `TutorialMath.IsFirstTime(firstSeenAt, now)`
and the five-step checklist; `TutorialConfig` Step gains Objective/Pointer/TargetTag and loses
Hints; `TutorialMath.Payload.firstTime`; server progress/rules and reward untouched; all strings
via Locale id+en; touch targets >= 44). Lobby: `LobbyUI` restored to the original HEAD menu
(Play Solo / Create Team + team name / Teams / My Group / Start now (10 sec) / Wait for 4
players; bottom `RAXLobbyHint` pill; no "Main dengan teman" keys). Lobby-only menu buttons hide
outside Lobby via `PhaseController.IsLobby()`; `ShopUI`/`LeaderboardUI`/`ProfileUI`/
`TutorialPanel` ScreenGuis are DisplayOrder 9 (above HUD/menu, BELOW the RAXLobby modal at 10,
so their buttons no longer draw over the open lobby panel). UIKit gained `menuButton` touch
heights, `actionButtonPos`/`actionPanelX` (touch clears the thumbstick) and `isTouch`; HUD
buttons moved clear of each other. Combat: melee uses ONLY the held hotbar weapon/tool
(`CombatService.weaponOf` never scans the bag), empty/non-weapon slot = Fists punch; bow
crosshair lives in unscaled `RAXCombatAim` (DisplayOrder 5) and shows ONLY on PC InSession,
alive, not building, pointer inside the viewport, while a ranged weapon (`CombatConfig.Ranged`)
is held; it never shows in the lobby/touch/build/death. Pointer, charge bar and hit marker use
`GetMouseLocation() - GuiService:GetGuiInset()` (fixes the 58 px top-bar offset); `aimRay` still
uses raw GetMouseLocation + `ViewportPointToRay` (matches `WorldToViewportPoint`). `CombatAnim`
holds the bow in the left hand (`toolHandOf`) and `SWING_POSES.Draw` was re-solved against the
R15 joint anchors (left arm forward with an upright bow, right hand to the cheek). Studio Play
verified: fresh lobby menu, no stale always-on CombatFeedback UI, modal layering, crosshair only
with HuntingBow + at the pointer, charge bar under the pointer, hit marker on the pointer,
V build mode hides it, real mouse hold/release draws and fires (`BowState`, `RangedShot`, arrow),
empty-hand click = punch, WoodAxe click = WoodAxe swing, bow selected never bounces to a melee
weapon, synthetic tutorial payload card/pointer/panel render in lobby and in session.

Gathering attack pass (20 Dec 2026; stylua + selene clean on touched files, `lune run tests/run`
136 passed, release_check passes, VERIFIED in Studio Play; luau-lsp not run — no globalTypes
definitions present): tree / rock gathering now happens through a normal weapon swing with the
matching tool held. `CombatHUD` world click classifies the node under the pointer: `Tree` /
`PineTree` / `Rock` go through `AttackRequest` (so the held axe / pickaxe plays its normal attack
swing), every other resource node still fires `GatherRequest` (gather swing, direct-to-bag yield).
`CombatService.resolveSwing` calls `ResourceService.AttackNode(player, root, look, reach, arc)`
when no player/monster was hit, before structure damage; `AttackNode` finds the nearest
non-depleted physical node in the swing arc, applies the gather cooldown, validates the held
tool/tier (sends the same `GatherFeedback` reasons: `HoldTool`, `NeedAxe`, `NeedPickaxe`), and
runs the shared `applyNodeHit` (wood / stone only accumulate pending yield; depleting spawns the
physical drop; others pay directly). `ResourceService.gatherAttempt` reuses the extracted
`nodeTool` + `applyNodeHit`. Also fixed the earlier wrong note: `aimRay` in `CombatHUD` and the
cursor rays in `BuildController` / `WorldHealthUI` now subtract `GuiService:GetGuiInset()` like
the pointer overlay — without it clicks resolved ~58 px above the pointer and could miss the
node (hit Terrain instead). Studio Play verified: WoodAxe click on Tree = swing (`SWING WoodAxe`)
+ `NodeHit` 100->75->50->25->0 + `Drop_Wood_1` (Wood x12) + E prompt pickup adds to bag; same
for WoodPickaxe on Rock (`Drop_Stone_2`, Stone x15); WoodPickaxe on Tree = `HoldTool` feedback
and tree health unchanged; Claim Flag (non-weapon) click on Bush = `GatherFeedback ok Fiber x2`
directly; no console errors.

UI fantasy pass (20 Dec 2026; `stylua --check src` clean, selene 0 errors on touched files (pre-existing
warnings only), `lune run tests/run` 136 passed, tutorial_math 101, tutorial_service 87,
release_check passes; VERIFIED in Studio Play, no client log errors; luau-lsp not run — no definitions):
`UIKit` is now a midnight-indigo / arcane-blue / antique-gold fantasy theme (palette values
`COLOR_PANEL` 16,23,43, `COLOR_CARD` 26,36,62, `COLOR_ARCANE`, `COLOR_VIOLET`, parchment text) with
`FONT_DISPLAY`/`FONT_TITLE` = `Enum.Font.GrenzeGotisch` (body stays GothamMedium). New helpers:
`glassBody(frame)` (white base + vertical indigo UIGradient on normal frames; **skipped on CanvasGroup**
because a UIGradient on a CanvasGroup tints its whole composited texture dark — canvas panels keep a flat
COLOR_PANEL body), `plaque(button)` (dark glass + gloss + gold rim for action buttons); `goldGradient`
and `gradient` reuse an existing UIGradient instead of stacking a second one; `goldStroke` carries a
polished metal gradient; `ornate` adds a slim top `ChromeSheen`; `panel`/`gilded`/`panelChrome` use
`glassBody`; `tabBar` active tab is gold gradient with dark text. `menuButton` is now a 122-wide glass
plaque with a gold rune seal (first letter or optional 6th arg) + "Label" child (text updates must
target the Label, see AllianceUI), hover/press tweens rim/tint/scale (no BackgroundColor3 tween).
Restyled HUDs: `RankHUD` (level seal crest + tier name + XP bar + coin pill), `SurvivalHUD` (dark glass
vitals plaque with colored gradient bars + gloss buttons), `PhaseHUD` (moon/sun medallion, gothic day/night
title, bright timer), `CompassHUD` (faded-end ribbon, gold diamond needle, bold white-blue letters),
`InventoryUI` (gilded shelf, slot key/qty chips, rarity strip, gloss), `EmoteBar` (key-seal chips),
`BuildUI`/`CraftingUI`/`BaseUI` toggles + Inventory bag button via `plaque`, `CombatHUD` touch Heavy /
Attack are gold-rimmed gradient medallions, `LobbyUI` hint pill glass/gold wider. `UIKit.actionPanelX`
desktop is 236 so Craft/Build panels no longer cover SurvivalHUD. `ShopUI` card gradients moved from the
card CanvasGroup onto a `CardBg` frame (child text/art no longer darkened) and the discounted "dari N
Coins" line moved up to clear the buy pill. All existing UI panels inherit the new theme through UIKit.

Station/lobby panels + shared menu layer pass (20 Dec 2026; `stylua --check src` clean, `selene src`
0 errors (pre-existing warnings), `lune run tests/run` 136 passed, `release_check.py` passes;
VERIFIED in Studio Play; luau-lsp not run — globalTypes.d.luau absent): every stall/station/lobby panel
is now a centered plain Frame (not edge-pinned, not CanvasGroup so the preview ViewportFrame renders):
`UIKit.stationPanel(gui, opts)` builds a centered panel + `panelChrome` + top-right close button with
`UISizeConstraint` and a scale/dim open-close; used by ShopUI, MissionUI, ClassUI, AchievementUI,
ReportUI, AdminUI; AllianceUI has the same centered treatment. `UIKit.closeButton` is now a readable
ASCII gold `X` (`Enum.Font.GothamBold`, TextSize 22, 44-px touch size derived from the ScreenGui's
UIScale via `touchHeight`, `Activated` instead of `MouseButton1Click`); `stationPanel` reuses it and
TutorialUI's close matches. `ShopUI` rewritten as the centered shop: left ShopPreview stage (~31%
width), right scrolling tabs/cards, 2-column grid when the list is under 760 wide, compact portrait
hides the preview (0.94x0.92). `LockerUI` rewritten to mirror the Shop (stage + tabs Skin/Gelar/Efek/
Emote, `CardBg` rarity gradient, DIPAKAI ribbon, COBA preview, PAKAI/LEPAS/BELUM DIMILIKI pills,
2-column threshold 720, compact fallback); card art shared in new `CosmeticArt.luau` (`rgb`,
`smallLabel`, `draw`). `ShopUI`/`LockerUI` kept the existing server routes and cosmetics API
unchanged. Mission/Class/Badges/Report/Admin/Alliance lists got a 4 px top pad so titles/headers clear
the gothic flourishes; AdminUI's labels were reparented to the list (previously placed on the panel)
and dead `Tutup` buttons were removed now that every panel has the X. Shared menu toggle layer: every
`UIKit.menuButton` now parents into one `PlayerGui/RAXMenu` ScreenGui at `DisplayOrder = 8`,
`ZIndexBehavior.Sibling`, `applyScale`; menu toggles are above HUDs (<=7) but below every panel
ScreenGui (9) and the lobby modal (10), fixing the third-column toggles drawing over panel headers and
close buttons and the own-toggle staying over its own panel. AllianceUI and DailyRewardUI ScreenGuis
were set to `DisplayOrder = 9` / Sibling (Alliance was 0/Global); panels that want to sit above menus
must use DisplayOrder 9 + Sibling, and `RAXMenu` is the only place toggles should live. Verified in
Studio Play: Shop, Locker, Mission, Class, Badges, Report, Admin, Alliance, Daily, Profile, Papan
Legenda all open centered with working X, toggles remain clickable behind panels, Locker/Shop preview,
cards, COBA and PAKAI/LEPAS work, closed state returns true; no client log errors. Not in this pass:
new art/icons, English Locale strings, mobile/portrait playtest beyond the compact layout branch.

Boss monsters + Alpha Beast (rules of 24 Dec 2026, owner decision): `GameConfig.Monsters.Boss`: nights 5, 10, 15, ...; appears in the Arena, then attacks
the bases in turns (fewest visits first), nearest player first, walls only when in the way; 1500 HP, +50% per kill; one that survives returns on the next boss night with the HP it had left; no loot bag: every allied player
gets `AlphaBlade` or `AlphaFang` (-> `AlphaArmor`) directly, split half and half (`LootMath.SplitReward`, client `RewardUI`). Rules: `docs/BOSS_MONSTERS.md`; `updateBoss` in
MonsterService (own spawn, outside population / budget / far cull, leaves at Night Ending), `MonsterDef.Boss/SeeksUnseen/StaggerImmune`,
signal `MonsterService.BossEvent` -> RaidService -> remote `BossAlert` -> RaidUI banner. MonsterAnim plays tracks on Bone rigs too;
missing Idle = rest pose, missing Death = procedural fall on a clone. Monster template roots now get CanQuery = true at spawn (arrows
are raycasts and passed through them before). How to add a boss, asset ids, clip conversion: `docs/BOSS_MONSTERS.md`.

Monster rigs (23 Dec 2026, verified in Studio Play): Wild Boar, Feral Lynx (replaced NightStalker everywhere, same numbers) and the new Goblin
are low-poly Bone rigs made in Blender, plus Idle / Hurt / Death for Alpha Beast (HP 2000). Night mix = `Monsters.Population.HostileMix` via
`MonsterMath.PickMix` (fills the most under-represented kind). `MonsterDef.Animations` gained optional Run / Charge / Leap; patrols walk at
`PatrolSpeedFactor`; bodies stay `CorpseSeconds`. Hunter's detection bonus covers every non-boss night monster. Pipeline: `docs/MONSTER_RIGS.md`.

Combat, group AI and loot (23 Dec 2026, verified in Studio Play with ONE player; several players not tested): IK poses (`WeaponPoses`),
real arrow projectiles (`Systems/Projectiles`, remotes `RangedShot` / `RangedHit`), new tool / weapon / chest meshes (`PropMeshBuilder`),
`HeldItem` player attribute, `ChestService` + `LootConfig` + `LootMath`, tools as monster loot. Monsters reconsider their target
(`MonsterMath.AggroScore`: distance, decaying damage threat, crowding), at most `Group.MaxAttackers` strike one player while the rest circle,
lynx hits and runs. Alpha Beast: Scale 1.5, cleave, Slam, 2500 HP +75% per extra player. Guide: `docs/COMBAT_AND_LOOT.md`, `docs/BOSS_MONSTERS.md`.

Gathering and resource models (23 Dec 2026, verified in Studio Play with ONE player): trees / rocks = normal swing with the matching tool held,
hits per tier 8/4/2 and 10/5/3 (`ResourceConfig.HitsFor`), same yield for every tier; other nodes = one E / touch prompt (`GatherRequest` has no
client caller any more). Node effects in `ResourceController`, sounds in `WorldSound`, fantasy meshes via `PropMeshBuilder.installResource`.
World billboards: `AlwaysOnTop = true` did not draw in the Studio playtest captures; node bars use a camera-facing `StudsOffset` instead. Guide:
`docs/COMBAT_AND_LOOT.md`.

Armor, recipes, HUD (23 Dec 2026, verified in Studio Play with ONE player, desktop + simulated iPhone 14): `ArmorConfig` (wood / stone / iron), `ArmorService`,
`RecipeConfig` rewritten (20 recipes, `Hide`, `IronSpear`), `tests/recipe_config`, remote `EquipFromBag`, all scenery trees choppable, prompts above models
(`Systems/PromptAnchor`). New HUD / bag / crafting / build UI on `HudKit` + `ItemIcon` + `IconService`; the per-panel toasts and `UIKit.actionButtonPos` are gone.
`UIKit.FONT_TITLE` is Merriweather now (the gothic font only for big titles). Guide: `docs/COMBAT_AND_LOOT.md`.

District mode and new island (23 Dec 2026): 24 players, 12 themed districts, teams of 1-4, map 1500 x 1500. Rules, files, how to rebuild the map and the release
list: `docs/DISTRICTS.md`. This REPLACES earlier notes on: spawning at the Gathering Point, Claim Flag / claiming a base, respawn and DeathScreenUI, invited alliances,
Capture Points, Flee for any group, Recruitment and Surrender (code kept, `Enabled = false`), and the island part of `WorldBuilder` (now `IslandBuilder`;
`WorldBuilder` only has `buildLobby`). HP 0 = `DownService`, never a Roblox death. Base damage by players or monsters only in Raid Active.

Simpler HUD, compass faces, new guide (23 Dec 2026, played in Studio: PC, simulated iPhone 14, 3-player test): `MenuHUD` places every menu button (replaces the
`RAXMenu` / `menuPos` notes above), `TeamTrackService` + `CompassHUD` teammate faces, `GuidePointer` + rewritten `TutorialUI`, remote `TutorialReplay` (practice, never
pays). `UIKit.isTouch()` is fixed at start. Guide: `docs/HUD_AND_GUIDE.md`.

Easy building, crafting table only (24 Dec 2026, played in Studio: PC + simulated iPhone 14, ONE player): `BuildController` / `BuildUI` rewritten (self-snapping ghost, hold to
place, 11-tile bar, R / X / V; replaces the tabs and Q / E notes above), looser floor / stairs rules, wood-only basic costs, crafting only through the E prompt of a Crafting Table
(every team gets one; no Craft button or C key; no "Hand" recipes), scrap by hand, iron tools need the stone tool, lobby counts to 24. Pointer rays must NOT subtract the GUI inset
(earlier notes above are wrong). Guide: `docs/HUD_AND_GUIDE.md` (Build mode).

New lobby and lobby UI (24 Dec 2026, played in Studio: PC + simulated iPhone 14, ONE player): Blender-made plaza with dragon gate, `LobbyDresser` / `LobbyKitBuilder` (tools),
`LobbyBuilder` reduced to the working parts, `LobbyAmbience` (light, motion, signs, music), dock of 3D menu pictures, `LobbyUI` / `RankHUD` / `DailyRewardUI` rewritten, one font
(Builder Sans, sentence case). REPLACES every earlier note on guild-plaza, the graybox lobby, the gothic / Merriweather fonts, corner ornaments and the rune seal of `menuButton`.
Guide: `docs/LOBBY.md`.

Solo free revive + Solo Mode (24 Dec 2026, played in Studio with ONE player; the live match-server path not tested): `GameConfig.Down.SoloFreeRevives` (solo groups only,
per session). Second lobby circle `SoloZone` = Solo Mode (`Systems/MatchMode`, `GameConfig.SoloMode`, `SoloModeUI`, board `SoloSurvival`). Rules: `docs/DISTRICTS.md`.

Controller support (24 Dec 2026, played in Studio with the Controller Emulator, ONE player; no real controller tested): `PadInput` (mapping, button names, open panels) and
`GamepadController`. New keys / panels must be added there too. Guide: `docs/HUD_AND_GUIDE.md` (Controller).

Two languages everywhere (24 Dec 2026, seen in Studio in both languages, ONE player): configs no longer hold texts, all of them are in `Locale`; world text goes through
`Systems/WorldText`. Run `lune run tests/locale` after adding a text. Guide: `docs/HUD_AND_GUIDE.md` (Texts and languages).

Owner decisions (24 Dec 2026): matches keep no night limit and no higher player minimum; board `MostNights` (nights in one match, team members too, not Solo Mode);
a downed player may be carried without limit while in the server, one who left cannot be picked up and vanishes when put down; the castle stays empty; the Medkit
(`ShopConfig.ReviveId`, a Revive Now token, R$ 10) is the only paid item that is not a cosmetic. Products: `docs/ROBUX_PRODUCTS.md`. The Medkit model stands beside
the patient during a revive.

Down menu, broken items (24 Dec 2026, played in Studio with ONE player; watching a real teammate and the live teleport not tested): `DownMenuService` = watch the own team
(attribute `Spectating`, `AddReplicationFocus`) and return to the lobby with most friends / players (`LobbyPick`, MemoryStore `Lobbies_v1`); `ItemBrokenUI` + remote
`ItemBroken`; melee reaches at most `Combat.MeleeVerticalReach` up or down. Rules: `docs/DISTRICTS.md`.

Dragon bosses (25 Dec 2026, NOT active): code, numbers, texts and effect meshes are in; models, clips and sounds are not uploaded, so the four dragons are not in
`Boss.Roster` yet. Attacks + VFX played in Studio on graybox bodies, ONE player. Remaining steps: `docs/BOSS_MONSTERS.md` ("Naga").

Top Spender board (25 Dec 2026, Lune-tested, panel seen in Studio with example rows; no real purchase tested): `PlayerProgression.robuxSpent`, added only by `ShopService.countSpend`
after `PurchaseGranted` (key `Spend:<PurchaseId>`, never blocks a purchase). Roblox's own Friends / Global list: `docs/LEADERBOARD_CREATOR_HUB.md`.
