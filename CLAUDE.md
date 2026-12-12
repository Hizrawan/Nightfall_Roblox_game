# Nightfall: project rules

Roblox game (Rojo, strict Luau). Design source of truth: `docs/NIGHTFALL_GDD_v1.md`
(Indonesian). Solo developer. Always verify Roblox API names against the Creator Hub.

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
- Persist ids, never Instance references. Only `PlayerLifetimeStats` goes to DataStore; session data is
  server memory and is wiped at session end. Dynamic Instances go under `Workspace/Runtime`.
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
built by `src/server/Systems/LobbyBuilder.luau`), a Start button (`LobbyStartRequest` remote ->
`SessionService.RequestStart`) begins a 30 s countdown, nothing auto-starts, and `SpawnService` teleports
groups to the in-world Gathering Point ring (`GameConfig.Spawn.InitialMode`; "Beach" keeps the old arc).
Players placed in the world respawn at the Gathering Point until M9 respawn points exist. This changes GDD
Bab 5 (lobby was the in-world Gathering Point, spawn on the beach): record it in the GDD when confirmed.
Lobby GUI (unverified in Studio): `LobbyUI` opens only while the local character is inside the Gathering Point box
(part tagged `LobbyZone`, built by `LobbyBuilder`, size/offset in `WorldConfig.Lobby`). Walking out, Close, or Leave hides
it; Close/Leave fire `LobbyZoneExit` and `SessionService.ExitLobbyZone` walks the player to `LobbyBuilder.GetExitCFrame()`.
Start needs a chosen group: `SessionService.RequestStart(player)` returns `NeedGroup` otherwise (button disabled too).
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
Next: verify M1-M6 in Studio, then M7 (building system).
Zone/spawn geometry carries tags (Zone, SafeZone, NoBuildZone, ResourceZone, SpawnZone, LobbySpawn) and
an `IslandId` attribute; graybox parts have CanQuery=false so ground raycasts ignore them.
Lifecycle hooks are `Init`/`Start`; GDD "Start()" on Session/Phase is `BeginSession()`/`Begin()` to avoid the clash.
New remotes: add the name to `Remotes.luau` (typed `RemoteName`), never create them ad hoc.
