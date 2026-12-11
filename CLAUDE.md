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
Next: verify M2 in Studio, then M1 world graybox, M3 player formation (GroupService).
Lifecycle hooks are `Init`/`Start`; GDD "Start()" on Session/Phase is `BeginSession()`/`Begin()` to avoid the clash.
New remotes: add the name to `Remotes.luau` (typed `RemoteName`), never create them ad hoc.
