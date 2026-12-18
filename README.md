# RAX: Raid Acquire and Extract

Multiplayer survival, open-world PvP, base building and extraction game for Roblox,
built with [Rojo](https://rojo.space). The design source of truth is
[`docs/NIGHTFALL_GDD_v1.md`](docs/NIGHTFALL_GDD_v1.md),
[`docs/NIGHTFALL_GDD_Phase2.md`](docs/NIGHTFALL_GDD_Phase2.md), and
[`docs/NIGHTFALL_GDD_Phase3.md`](docs/NIGHTFALL_GDD_Phase3.md). The DOCX files
are companion references; use the Markdown documents for current decisions.

## Development

1. Install the toolchain: `rokit install` (pins in `rokit.toml`)
2. Start syncing: `rojo serve`
3. In Roblox Studio, connect with the Rojo plugin.

Or install tools first with
`rokit init && rokit add rojo-rbx/rojo && rokit add UpliftGames/wally && rokit add Kampfkarren/selene && rokit add JohnnyMorganz/StyLua`.

## Studio settings Rojo does not sync

Set these once in the place (they are not scriptable properties):

- `Workspace.StreamingEnabled = true` (GDD Bab 3.3)
- Max players per server: 16-24 for MVP (GDD Bab 2, PROPOSED)

## World graybox (M1)

Zone layout lives in `src/shared/WorldConfig.luau`. To generate the island, connect Rojo, stay in
**edit mode**, open View > Command Bar and run:

```lua
require(game.ServerStorage.Tools.WorldBuilder).build()
```

It writes terrain plus zone markers, 12 beach `SpawnZone` parts and a `GatheringSpawn` under
`Workspace/World/Island01`, then save the place. Re-run with `build({ rebuild = true })` after
editing `WorldConfig` (this clears ALL terrain). Pass `maxPhase = 2` to also build Ruins, Shipwreck
and Extraction Point. The generated geometry is stored in the place file, not synced by Rojo.

## Pre-game lobby (separate from the island)

Players spawn on a walled platform far from the island (`WorldConfig.Lobby`) and pick Solo/Team.
Players inside the Gathering Point box can choose **Start now** (10 s countdown) or **Wait for 4**;
the latter begins the normal 30 s countdown as soon as four players are in the box. When anyone
enters the box, everyone in the lobby sees a prompt to join. The server counts characters in the
box; client-reported counts are never trusted. When the countdown ends, every server player is
teleported to the Gathering Point zone inside the world (`GameConfig.Spawn.InitialMode`, set it to
`"Beach"` for the old beach spawns). The platform is created at server start if missing. To save it
in the place file and remove the old in-world lobby spawn from an existing graybox, run in edit mode:

```lua
require(game.ServerStorage.Tools.WorldBuilder).buildLobby()
```

### Guild Plaza layout (180x180, up to 30 players)

The lobby is dressed as the **Guild Plaza** fantasy guild-town square (map method and build script
by fwjelaa (FWJ STUDIOS), make-map kit `guild-plaza`; the build script lives outside the repo in
`~/.config/opencode/skills/make-map/maps/guild-plaza/`). Lobby-local +Z points south toward the
16x16 `LobbySpawn` pad at z +74. A 20-wide path crosses lawn beds to the round market plaza and
its central fountain at (0, +20); six distinct station buildings ring the plaza at radius ~38:

| Station | Offset (x, z) | Yaw | Signboard |
|---|---|---|---|
| `ShopKiosk` | (38, 20) | -90 | SHOP |
| `Locker` | (-38, 20) | 90 | LOCKER |
| `MissionBoard` | (-24, -10) | 38.66 | MISSION BOARD |
| `LeaderboardWall` | (24, -10) | -38.66 | LEADERBOARD |
| `TutorialPortal` | (-24, 50) | 141.34 | TUTORIAL |
| `ClassStation` | (24, 50) | -141.34 | CLASS |

A 20-wide north avenue leads to the Gathering Court and the 34x34 `LobbyZone` box at z -58, backed
by the keep gate and two watchtowers; the Guild Hall (north-west) and open forge (north-east) frame
the court. 16-high glass walls close the platform at +/-90. Station sensor parts stay 8x6x2 at
`WorldConfig.Lobby.Stations`; each name is painted on a physical gold-framed wooden signboard built
into its station building (title only, no subtitle and no floating BillboardGui label). The map
only dresses the platform and never moves a contract: `WorldConfig.Lobby` / `LobbyBuilder` own the
platform, walls, `LobbySpawn`, `LobbyZone` and station parts/prompts. Outside sessions Lighting is
golden hour (`GameConfig.Visual.LobbyClockTime = 17.6`); the map adds local warm lights only (no
Lighting preset, no shadow lights).

The map is saved in the place file (Rojo does not sync it). After changing `WorldConfig.Lobby` or
`LobbyBuilder`, run `require(game.ServerStorage.Tools.WorldBuilder).buildLobby()` in edit mode and
save (it re-syncs platform, walls, spawn, zone and stations and removes legacy station BillboardGui
labels). To rebuild the Guild Plaza dressing, re-run the `guild-plaza` map build in edit mode
against the same layout contract, then save (Ctrl+S). `LobbyBuilder.ensure()` skips its old graybox
decor while `Workspace/Map_guild-plaza` exists.

## Testing the lobby (M3)

Build the graybox first (above), then Play. In Studio, pick Solo or create a team and test **Start
now** with one player. Use Test > Clients and Servers (2-4 players, Start) to test **Wait for 4**,
the join prompt on clients outside the box, leaving the box during a countdown, and teams.
Production values are `GameConfig.Lobby` (minimum 1; wait threshold 4; 10 s immediate and 30 s
wait-mode countdowns).

## Testing crafting (M5)

Press **C** (or the Craft button) during a session. Studio gives you test materials and tools. Craft a Workbench
(Hand), press Place, then stand within 12 studs of it to craft the Claim Flag. Set `GameConfig.Crafting.TimeScale = 0`
for instant crafts. The lobby panel only opens inside the blue Gathering Point box; if you already built the lobby in
edit mode, the box is added at runtime (or re-run `WorldBuilder.buildLobby()` to save it).

## Testing base claiming (M6)

In Studio you spawn with one Claim Flag (`GameConfig.Dev.GrantClaimFlag`; turn it off to test the full loop: craft a
Workbench, place it, craft the flag next to it). Walk to flat ground outside the Gathering Point, press **N**, then
**Claim in front of me**. A red flag and a faint radius ring appear. Try claiming again (refused), claiming near
a second player's base (needs 120 studs of distance), on the beach water, or in the Gathering Point. The owner
can cycle teammates between Builder / Access / No access in the same panel.

## Testing building (M7)

Claim a base first (see M6), then press **V** (or the Build button) and pick Foundation, Wall, Door or Roof. A green ghost
snaps to the 8x8 grid under the cursor; click to place. Walls and doors snap to the nearest cell edge and need a foundation on
one side, a roof needs a foundation plus a wall or door around it. Press Demolish and click a piece to remove it (half the
materials come back); removing a foundation collapses the walls and roof on it. Studio grants extra building materials
(`GameConfig.Dev.GrantBuildingMaterials`). Doors have an E prompt (Access level or higher; a Released base's doors open for
anyone). To test structure damage before combat exists, run in the server command bar during RaidActive:
`require(game.ServerScriptService.Services.BuildingService).DamagePiece("P1", 100, nil)`.
Costs, HP and every limit are in `src/shared/BuildingConfig.luau` and `GameConfig.Building`.

## Testing monsters (M10)

Start a session (graybox built first). Studio defaults: 1 player, so ~6 Wild Boars wander the Forest during Day and 2 Night
Stalkers appear from Night Preparation (they ramp up, full at Raid Active, walk away and vanish at Night Ending). To skip the wait,
shorten `GameConfig.Phases` or spawn one by hand in the server command bar:
`require(game.ServerScriptService.Services.MonsterService).DebugSpawn("NightStalker")` (25 studs in front of you; "WildBoar" works too).
Things to check: a stalker detects you (70 studs, line of sight), chases around trees/walls, swings with a short windup (step back to
dodge), gives up after losing sight and walks home; standing within 14 studs of a Campfire makes stalkers ignore you; boars ignore you
until you come within 10 studs or hit them; killing a boar drops a Food bag; dying to a monster drops your loot and gives no recruitment
choice; nothing walks into the Gathering Point. `GameConfig.Dev.MonsterScale` multiplies the population. Watch the Output for
"AI error" warnings (a faulty monster is removed, the loop keeps running).

## Testing the M17 screens

Die (any cause): a red tint, "You died", the cause and a respawn countdown appear until the new character spawns; after a PvP death the
Join / Reject panel shows below it. Press **O** (or the Objectives button, top right) in a session for the Flee / CTF / Surrender card list; take a
flag and the CTF card shows the carry and capture percentage. The strip under the phase timer is the compass: N/E/S/W plus [B] [C] [X] [F] with
distances. Any victory shows a banner to everybody. When the session ends (e.g. everybody fled, or shorten `GameConfig.Session`) the Victory
Summary lists the victories, your own results and the countdown to the lobby. To check phones use Studio > Test > Device (emulator) and look
at the M14-M17 panels first: they use `UIKit.applyScale`; the older panels were not adapted.

## Testing Night Report & stats (M16)

Optional but recommended: Game Settings > Security > **Enable Studio Access to API Services** (otherwise stats play as "not saved"; the
Night Report still works). Shorten `GameConfig.Phases` so a night passes quickly. When Night Ending finishes (the Day phase starts) every
player gets the **Night Report**: deaths split PvP / monsters / environment, monsters killed, bases raided and defended, escapes, players
defeated, resources gathered, your own row and, if the DataStore loaded, your permanent stats. Stop the test mid-night to see the
"session ended in the middle of this night" report. Stats are saved on leaving, every 5 minutes, at session end and on shutdown; rejoin to
check that Nights Survived, deaths and resources persisted. Config: `GameConfig.Stats`.

## Testing Recruitment & Surrender (M15)

Needs 2+ players in different groups with a base each. In Studio use `Test > Clients and Servers`. Player B kills player A with the Machete
(real PvP; a monster or fall never offers anything). A sees the Join / Reject panel with a 20 s countdown. **Join**: A moves into B's team
(respawn at B's base; A's old base passes ownership on or is Released if A was its last original member). **Reject** (or wait 20 s): a Solo
A loses the base claim, a Team member leaves the team and plays Solo. To get a Surrender Victory every original member of A's group
must be killed and choose Join on the same winner team (a Solo group needs just one). Kill the same victim again within the session or
within 10 minutes and nothing is offered. All numbers: `GameConfig.Recruitment` and `GameConfig.Surrender`.

## Testing Capture the Flag (M14)

Needs 2 players in different groups (Test > Clients and Servers), each with a claimed base (Studio gives a Claim Flag; claim
outside the Gathering Point and the island centre, which is the Capture Point). Shorten `GameConfig.Phases` so Raid Active comes
quickly. During Raid Active, player B walks to A's flag pole and holds **E** (Take flag): B is slowed, shows a marker and cannot
build. Kill B (**R**) to drop the flag: A walks over it to return it, or it goes home after 60 s. To capture, B carries the flag into
the orange Capture Point ring at the island centre for 3 s: B's group records a CTF victory, A's base is Released, A's team (if any)
becomes Solo players and gets a small kit. Flags also return home when the raid ends. All numbers: `GameConfig.CaptureFlag`.

## Testing resource gathering (M4)

Build the graybox first, then Play (Studio grants a stone axe and pickaxe, `GameConfig.Dev`). When the
session starts, nodes appear in the Forest (trees, bushes, fruit), Rocky Highlands (boulders, scrap) and
Beach (bushes, springs, scrap). Walk up and hold the prompt (E on keyboard). Trees and boulders can be
worked bare-handed at tier 0; a stone axe / pickaxe speeds them up and raises the yield. Scrap piles
still need a pickaxe, while bushes, fruit and springs work bare-handed. The bag opens with the Bag
button or the B key. Node counts, yields, respawn times and the soft cap are in
`src/shared/ResourceConfig.luau` and `GameConfig.Resources`.

## Testing survival (M8)

Start a session; Health, Food and Water bars appear on the left. Studio grants 5 Food and 5 Water. Press **F** to eat and **G** to
drink. Set `GameConfig.Dev.SurvivalTimeScale = 20` to watch the bars empty in under 2 minutes: at 0 you take damage, and above 50%
on both, health regenerates. After a death both stats return to 50.

## Testing combat (M9)

Use Test > Clients and Servers with 2 players in different groups, and walk out of the Gathering Point (safe zone). Press **R** to
attack (the best weapon in the hotbar is used automatically). Killing a player drops a loot bag with everything they carried; hold
**E** on it to take it. The victim respawns in their base (or the Gathering Point) with 10 s protection. Leaving within 30 s of a
fight also drops the bag. Wall and door damage only works during Raid Active. Weapon numbers are in `src/shared/CombatConfig.luau`.

## Structure (GDD Bab 19.2)

| Repo path | Roblox location | Purpose |
| --- | --- | --- |
| `src/shared` | ReplicatedStorage/Shared | Types, GameConfig, pure utilities (no secrets) |
| `src/server/Bootstrap` | ServerScriptService/Bootstrap | `Main` script, the only server entry point |
| `src/server/Services` | ServerScriptService/Services | `*Service` modules with `Init()` / `Start()` |
| `src/server/Systems` | ServerScriptService/Systems | AI, pathing, server utilities called by services |
| `src/client/Main.client.luau`, `src/client/Controllers` | StarterPlayerScripts | Input, UI, camera, audio; display and request only |

Created empty by the project file: `Workspace/World` (static), `Workspace/Runtime`
(dynamic, cleaned on Wipe), `ReplicatedStorage/Assets`, and
`ServerStorage/{ItemModels,BuildingModels,MonsterModels}`.
`ReplicatedStorage/Remotes` is created at runtime by the remote registry.

## Checks

- Format: `stylua src`
- Lint: `selene src`
- Build: `rojo build default.project.json -o build.rbxl`

## Testing & optimization (M18, first pass)

Pure-logic tests live in `tests/run.luau` (MonsterMath, SurvivalMath, CombatMath). Run outside Studio with Lune: `lune run tests/run`.
`TelemetryService` prints one `[Telemetry] {json}` line per event to the server log (GDD 24.3): a `perf` sample every
`GameConfig.Telemetry.SampleSeconds` (Heartbeat avg/max ms, Instance count, memory MB, players, average ping), `phase` changes and
`death` with cause. Search the log for `[Telemetry]`. Turn it off with `GameConfig.Telemetry.Enabled = false`.
Key change: the Base panel moved from **B** to **N** (B was bound twice: bag and base).
Studio checklist: `Test > Clients and Servers` with 2-4 clients. Play two full sessions in a row (the second must start clean: lighting,
monsters, flags, loot), watch `perf` lines during Raid Active with `GameConfig.Dev.MonsterScale = 3`, and note Output warnings
("AI error", "tick error").

## Release (M19)
`python3 scripts/release_check.py` runs static checks (strict header, service registration, remotes, Dev flag guards). The full checklist for
publishing and for the private beta is in `docs/RELEASE_CHECKLIST.md`. Bump `GameConfig.Release.Version` on every publish.

## Testing progression data (L1)

Pure tests and the service scenario tests run outside Studio with [Lune](https://lune-org.github.io/docs):

```
lune run tests/run
lune run tests/progression_service
```

In Studio, turn on Game Settings > Security > "Enable Studio Access to API Services", press Play and look for
`[ProgressionService]` warnings in the output (none expected). Then, in the server command bar:

```lua
local P = require(game.ServerScriptService.Services.ProgressionService)
local player = game.Players:GetPlayers()[1]
print(P.IsAvailable(player), P.Get(player))                  -- level 1, 0 coins for a new player
P.Mutate(player, function(d) d.coins += 100 end)             -- true
P.Flush(player)                                              -- true: saved
```

Stop and press Play again: `P.Get(player).coins` must still be 100 (Stop runs BindToClose, which saves and releases the lock). If
Play says the data is locked by another server, wait up to `GameConfig.Progression.LockStaleSeconds` (6 min) or let the
previous server finish closing. Without API access, set `GameConfig.Dev.ProgressionMemoryOnly = true` to get fresh data that is never saved.

## Testing rewards (L2)

```
lune run tests/run
lune run tests/progression_service
lune run tests/reward_service
```

In Studio (API access on, see above) play a short session (Dev.SessionDuration) with at least one player in a group and let it end:
the server output shows a `[Telemetry] {"event":"reward","source":"SessionEnd",...}` line per player. Then in the server command bar:

```lua
local R = require(game.ServerScriptService.Services.RewardService)
local P = require(game.ServerScriptService.Services.ProgressionService)
local player = game.Players:GetPlayers()[1]
print(R.Grant(player, { rewardId = "test1", source = "Mission", coins = 30 }).status)  -- Granted
print(R.Grant(player, { rewardId = "test1", source = "Mission", coins = 30 }).status)  -- Duplicate
print(P.Get(player).coins, #R.GetLog(player.UserId))
```

Stop and Play again: the coins are still there and `test1` is still a Duplicate (the id is saved with the balance).

## Live-ops and analytics (L11)

```
lune run tests/liveops_math
lune run tests/liveops_service
lune run tests/analytics_service
```

Double XP runs every Saturday and Sunday (WIB) by itself (`LiveOpsConfig.Events`). To change numbers or add an event without a new publish, run in the server command bar
(Studio needs API access):

```lua
local L = require(game.ServerScriptService.Services.LiveOpsService)
print(L.Publish({ ["Rewards.SessionEndCoins"] = 80 }, nil))
```

Only the numbers in `LiveOpsConfig.Tunables` can be overridden, each inside its range; an invalid record is refused. Metrics are `[Telemetry]` lines (`visit`, `metrics`, `tutorial_end`).
Checklist: `docs/L11_STUDIO_TEST.md`.

## Daily login reward and UI restyle (L13)

The daily login reward (GDD Phase 3 P3-14) is a 7-day [PROPOSED] track with a server-validated claim once per WIB day and
display-only mock reward cards (real Coins/XP are paid through `RewardService`, source `Daily`, reward id `Daily:<dayKey>`;
streak state is stored in `PlayerProgression.dailyReward`, no new DataStore). The whole UI uses the `UIKit` theme (dark
slate panels, gold bronze trim and ornaments, gold serif uppercase titles, dark cards, rarity pills, gold gradient primary
buttons, warm parchment text).

```
lune run tests/daily_reward_math
lune run tests/daily_reward_service
lune run tests/run
python3 scripts/release_check.py
```

In Studio (API access on) the "Hadiah" button at the top right opens the panel; it also opens automatically once per WIB day
while the reward is claimable. Closing the panel never claims or loses the reward. A claim pays only once per WIB day (a
second tap answers `AlreadyClaimed`) and a rejoin on the same day shows it already claimed. To preview other days or simulate a
day rollover without changing the OS clock, follow the `UtcOffsetHours` and command-bar steps in `docs/L13_STUDIO_TEST.md`
(remember to restore `UtcOffsetHours = 7`). Full checklist: `docs/L13_STUDIO_TEST.md`.

## 3D asset pack (Blender, realistic-fantasy props)

54 models (held tools, food/items, stations, resource nodes, building pieces + future pieces
like Stairs/Ramp/SpikeTrap/Watchtower/Turret) are generated from code in `art/blender/` and
exported as GLBs in `art/out/glb/` (13 MB total, textures embedded). To use them in Studio:
File > Import 3D a GLB into `ServerStorage/PropMeshes/<Id>`, then
`require(game.ServerStorage.Tools.PropModelInstaller).install("<Id>")` in Edit mode. Building,
resource, station, flag, loot and held-tool services clone the installed templates automatically
and keep their graybox when none is installed. Full list, wired-vs-future status and the Studio
verification checklist: `assets/README.md`. Rebuild everything with:

```
blender -b --factory-startup -P art/blender/build_nightfall.py -- "*" --sheet
```

