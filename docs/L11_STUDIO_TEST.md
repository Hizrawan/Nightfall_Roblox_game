# L11 Studio test: live-ops events, remote config and analytics

Automated tests already cover the logic (`lune run tests/liveops_math`, `tests/liveops_service`, `tests/analytics_service`,
plus `tests/reward_service` and `tests/run` for the shared pieces). This list checks what Lune cannot: the real DataStore,
MessagingService and the log in a real server.

## Setup
1. Game Settings > Security > **Enable Studio Access to API Services**.
2. Rojo sync, Play (one player is enough). Output at boot: no `[LiveOpsService]` or `[AnalyticsService]` warnings.

## Weekend double XP (built-in schedule)
1. On a Saturday or Sunday (WIB), or after temporarily setting the Studio clock / changing `LiveOpsConfig.Events[1].Window.Weekdays` to today's weekday:
   server command bar `print(require(game.ServerScriptService.Services.LiveOpsService).GetActiveEvents())` lists `WeekendDoubleXp`.
2. Earn XP in a session (craft something, kill a monster). Each `[Telemetry] {"event":"reward",...}` line shows `xp` = 2 x the normal value
   for the `Xp*` sources, and the Mission / RankUp / Achievement lines are unchanged.
3. On a weekday the same actions pay the normal amount, `GetActiveEvents()` is `{}`.

## Remote config
4. In the server command bar publish an override and an event:
   ```lua
   local L = require(game.ServerScriptService.Services.LiveOpsService)
   print(L.Publish({ ["Rewards.SessionEndCoins"] = 80 }, nil))   -- true
   print(game.ReplicatedStorage.Shared.GameConfig and require(game.ReplicatedStorage.Shared.GameConfig).Rewards.SessionEndCoins) -- 80
   ```
   End a session: the `SessionEnd` reward is 80 Coins.
5. `L.Publish({ ["Rewards.SessionEndCoins"] = 99999 }, nil)` returns `false` and a reason; nothing changes.
6. Creator Hub > Data Stores > `LiveOps_v1` > key `Config`: the record is there (`schemaVersion` 1). Delete the key: within `RefreshSeconds` (5 min) or after
   another `Publish`, the value returns to 50.
7. Two servers (Test > Clients and Servers is ONE server; use a live test place): publish on server 1, server 2 applies it within seconds (MessagingService).
8. Edit the record by hand in Creator Hub with a wrong value (a string for a number): the Output shows `rejected config entries` and the old value stays.

## Analytics lines
9. Join: `[Telemetry] {"event":"visit","retention":"new",...}`. Leave and rejoin the same day: `new` again (same account, day 0).
   To check day 1 / day 7: in Creator Hub edit `PlayerProgression_v1` > `Player_<id>` > `firstSeenAt` to now minus 1 (or 7) days (WIB calendar days), rejoin: `d1` / `d7`.
10. Open the shop, buy something, claim a mission, finish a session: one `{"event":"metrics",...}` line with `coinsBySource`, `missionsClaimed`, `shopViewers`,
    `shopBuyers`, `purchases`, `spend` and `levels`. The next line starts from zero.
11. Finish or skip the Panduan: `{"event":"tutorial_end","how":"Finished"|"Skipped"}`.

## Known checks
- `LiveOps_v1` only appears after the first `Publish`.
- `PlayerProgression_v1` records gain a `firstSeenAt` field on the next visit; older records keep working.
