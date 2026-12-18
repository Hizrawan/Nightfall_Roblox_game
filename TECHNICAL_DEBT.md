# TECHNICAL DEBT - Nightfall (Roblox)

Findings from the static audit (commit `40266dc`, 18 Dec 2026). No source file was changed. Severity is
about impact on the game, not effort to fix it.

| Severity | Definition |
|---|---|
| CRITICAL | The game cannot deliver a core promised experience, or a player can be harmed (money/data) now. |
| HIGH | Real data loss, a broken system, or a release blocker that always happens. |
| MEDIUM | Correctness or performance problem under specific conditions, or a strong risk that is not proven. |
| LOW | Minor correctness, maintainability or polish issue. |

Existing documents are referenced, not repeated: the DataStore findings below were first described in
`docs/AUDIT_KEAMANAN.md` (16 Dec 2026) and I re-verified them against the current code.

---

## CRITICAL

### TD-01 - PvP damage is always blocked ("Teammate")

- **Severity:** CRITICAL
- **Location:** `src/server/Services/CombatService.luau:331-345`; `src/server/Services/GroupService.luau:588-602`; `src/shared/Types.luau:18`
- **Evidence:**
  ```lua
  -- GroupService.GetRelation returns exactly: "Self" | "Team" | "Alliance" | "Hostile"
  local relation = GroupService.GetRelation(attacker, target)
  local friendlyFire = (relation == "Team" and ...Team) or (relation == "Alliance" and ...Alliance)
  if relation ~= "Enemy" and relation ~= "Neutral" and not friendlyFire then
      blocked = "Teammate"
  ```
  `GetRelation` never returns `"Enemy"` or `"Neutral"` (`Types.Relation = "Self" | "Team" | "Alliance" | "Hostile"`),
  so a Hostile target falls into the `blocked = "Teammate"` branch. The attacker sees
  `combat.blocked.Teammate` and the hit is discarded.
- **Impact (cascade):** no PvP damage at all -> `PlayerKilled` never has cause `"Player"` -> `RecruitmentService`
  never offers Join/Reject -> `SurrenderService` can never record a Surrender victory; PvP loot, the
  "Players Defeated" statistic and its leaderboard can never move; defenders cannot kill a CTF flag carrier.
  The CTF and Flee paths still work, but the whole social/PvP half of the game is unreachable.
- **Why it was not caught:** there is no test for CombatService; `tests/run.luau` only tests
  `CombatMath.InArc`, and no Studio playtest of PvP is recorded.
- **Fix:** compare against the real relation, e.g.
  `local hostile = relation == "Hostile"`, and block only when `not hostile and not friendlyFire`.
  Keep Alliance friendly-fire governed by `GameConfig.Social.FriendlyFire`.
- **Verification:** Studio, two clients in different groups outside a safe zone: melee and bow hits must
  reduce the other player's health, show Hurt/Kill, drop loot on death, and offer Join/Reject.

---

## HIGH

### TD-02 - Overlapping DataStore saves can roll back Coins/XP/items (SEC-01, SEC-04)

- **Severity:** HIGH
- **Location:** `src/server/Services/ProgressionService.luau:214-305`, `src/server/Services/CosmeticService.luau:236-322`
- **Evidence:** both `save()` functions wait at most `FlushTimeoutSeconds` (25 s) for `entry.saving` and then
  continue anyway, set `entry.saving = true` a second time and launch a second `UpdateAsync` with an older
  snapshot. The `UpdateAsync` callback only checks the session lock (`ProgressionData.CheckLock`, which answers
  `"Own"` for any lock with the same `serverId`) - it has no revision/version check. Whichever `UpdateAsync`
  commits last wins, even if its snapshot is older. `entry.saving = false` is set by the first save that
  finishes, opening the door to a third writer.
- **Impact:** Coins/XP/classes/missions/`appliedRewardIds` can roll back; a cosmetic item saved in the other
  store can stay owned while its Coin payment is rolled back (free items); a Robux item can be lost after
  `PurchaseGranted`. Requires a save slower than 25 s (DataStore throttling/outage or retry backoff).
- **Status:** unchanged since `docs/AUDIT_KEAMANAN.md` (git confirms only a formatting change in ShopService).
- **Fix:** single-flight writer per entry (never fall through after the timeout), plus a monotonic revision
  stored in the record and checked in the `UpdateAsync` callback. Clear `entry.saving` only by the writer that
  set it. Reproduce with a fake DataStore that delays `UpdateAsync` past the timeout.

### TD-03 - Player entries are discarded on `PlayerRemoving` even when the release save failed (SEC-03, SEC-05)

- **Severity:** HIGH
- **Location:** `ProgressionService.luau:334-347`, `CosmeticService.luau:440-455`, `PlayerStatsService.luau:209-221`
- **Evidence:** `task.spawn(function() save(userId, entry, true, true); if entries[userId] == entry then entries[userId] = nil end end)`.
  The entry is dropped after the save *returns*, but the result is ignored. A failed save (3 retries) or `LockLost`
  loses every change since the last successful save, and `BindToClose`/`FlushAll` can no longer retry because the
  entry is gone.
- **Impact:** up to ~2 minutes of Coins/XP/missions/purchases (and cosmetic items with receipts) can be lost
  permanently on a DataStore failure at the moment the player leaves.
- **Fix:** keep the entry in a "pending release" list until the save reports success, retry on the autosave loop and
  at `BindToClose`, and reuse that entry if the same player rejoins.

### TD-04 - A rejoin during an in-flight save creates a second writer (SEC-06)

- **Severity:** HIGH
- **Location:** `ProgressionService.luau:307-332`, `CosmeticService.luau:409-438`
- **Evidence:** `onPlayerAdded` waits for the previous entry at most `FlushTimeoutSeconds`; after that it creates a
  new entry and loads. The old release save and the new load both see `serverId` equal -> both think they own the
  lock. If the old save commits last it clears the lock, the new entry loses write access (`LockLost`) and the
  whole new visit is not saved.
- **Fix:** same single-flight/revision design as TD-02, and do not create a new entry while an old one is still
  releasing.

### TD-05 - Live-ops remote overrides cannot apply: GameConfig is deep-frozen

- **Severity:** HIGH (the feature silently does nothing in production; no data loss)
- **Location:** `src/server/Services/LiveOpsService.luau:72-76` (`writeTunable`), `src/shared/GameConfig.luau:9-17,626` (`deepFreeze`)
- **Evidence:** `writeTunable` does `section[key] = value` on `GameConfig`, but GameConfig is returned through
  `deepFreeze`, which calls `table.freeze` on every nested table. Writing to a frozen table throws in Luau. The
  throw is caught by the `pcall` around `applyRecord` in `Refresh`, so the server only logs
  "applying the config failed" and the override never takes effect.
- **Why tests pass:** `tests/liveops_service.luau` runs against the harness's mutable `server.config` table, which
  is never frozen - the production freeze is not reproduced.
- **Impact:** every entry of `LiveOpsConfig.Tunables` (SessionEndCoins, caps, Tutorial reward) can not be changed
  live; only built-in events (e.g. weekend double XP) work.
- **Fix (choose one):** keep GameConfig frozen and store overrides in LiveOpsService (read them through a
  `LiveOpsService.Tunable("Rewards.SessionEndCoins", fallback)` accessor everywhere), or make the overridable
  tables mutable (drop `deepFreeze` there). Add a test that freezes the config first.

### TD-06 - CI is red: formatting check fails

- **Severity:** HIGH for the pipeline (release blocker), LOW for the game
- **Location:** `src/tools/MonsterRigInstaller.luau:184`; `.github/workflows/ci.yml`
- **Evidence:** `stylua --check src` exits 1 with a diff (a trailing `;` on line 184). CI runs exactly this
  command, so the `lint` job fails on every push. (The tests folder also has formatting diffs, but CI does not
  check it.)
- **Fix:** run `stylua src` (or remove the semicolon) and commit.

### TD-07 - PlayerStatsService double-counts on overlapping saves and drops deltas on removal (SEC-07)

- **Severity:** HIGH for statistics integrity (not economy)
- **Location:** `src/server/Services/PlayerStatsService.luau:122-194, 196-221`
- **Evidence:** same timeout fall-through as TD-02; the `UpdateAsync` callback is *additive*
  (`counts[field] = (counts[field] or 0) + amount`) and `entry.delta` is only reduced after success, so two
  overlapping saves add the same delta twice. No session lock or revision. `onPlayerRemoving` drops the entry
  even if the save failed.
- **Impact:** inflated or lost lifetime stats (Night Report, All-Time leaderboards, achievements).
- **Fix:** single-flight writer; snapshot and zero the delta atomically before the yield, restore on failure.

### TD-08 - One failing client controller stops the rest of the client

- **Severity:** HIGH (one bad controller can blank most of the UI, no server-side equivalent)
- **Location:** `src/client/Main.client.luau:60-76`
- **Evidence:** the client does `require(moduleScript)` and `init()` without `pcall`, unlike `Main.server.luau`
  which isolates require and Init failures. A throw in `require` aborts the whole `Main` script, so no later
  controller is loaded.
- **Fix:** wrap require/Init in `pcall` per controller and warn (keep the client running), like the server.

### TD-09 - Sprint and attack touch buttons overlap

- **Severity:** HIGH for touch users (an action is hidden), LOW on PC
- **Location:** `src/client/Controllers/MoveController.luau:87-90`, `src/client/Controllers/CombatHUD.luau:147-150`
- **Evidence:** both are anchored `(1,1)` at the bottom-right: sprint `UDim2.new(1,-14,1,-150)` size 76x76,
  attack `UDim2.new(1,-24,1,-150)` size 72x72, both in ScreenGuis with `DisplayOrder = 4`. They cover each
  other; which one is clickable depends on GUI draw order.
- **Fix:** give each its own offset (e.g. stack them, or put sprint above attack).

### TD-10 - Nothing in the game has been verified in a real runtime

- **Severity:** HIGH (project risk, not a code defect)
- **Location:** whole project; see `CLAUDE.md` and `README.md` test sections
- **Evidence:** every milestone document says "written, not run in Studio" (M2-M17, L1-L13); only the 3D asset
  install is recorded as Studio-verified. The tests that exist are Lune-only and were not run in this audit
  environment either. There is no recorded full-session playtest.
- **Impact:** unknown runtime failures can hide in any of the 92 "IMPLEMENTED BUT UNVERIFIED" features; the PvP
  bug (TD-01) is exactly the kind of defect a first playtest finds.
- **Fix:** run the Studio checklist (`docs/RELEASE_CHECKLIST.md`, `docs/L*_STUDIO_TEST.md`) on a multi-client
  test, starting with the full core loop and two sessions in a row.

---

## MEDIUM

### TD-11 - Cross-store purchase rollback (SEC-02)

- **Severity:** MEDIUM (a consequence of TD-02)
- **Location:** `src/server/Services/ShopService.luau:229-281`
- Coins are debited in `PlayerProgression_v1` while the item is saved in `PlayerCosmetics_v1`; if the Coin save
  rolls back but the item save succeeded, the player owns the item without paying. Fixing TD-02 closes it; an
  extra check that `Shop:<itemId>` really is stored after a successful purchase would harden it.

### TD-12 - The test suite is not green (documented stale failure)

- **Severity:** MEDIUM
- **Location:** `tests/run.luau:34`
- `check("animals only by day", MonsterMath.AnimalTarget("RaidActive", 4, 2, 1, 12) == 0)` contradicts the
  current design (`MonsterMath.AnimalTarget` keeps 25% of animals during RaidActive, see its comment).
  The project notes record 117 passed / 1 failed. Either update the test or the design.

### TD-13 - No automated tests for the core gameplay services

- **Severity:** MEDIUM
- **Location:** `tests/`
- 22 test files cover pure math and meta services (progression, reward, shop, moderation, missions, class,
  daily reward...). There is no scenario test for Combat, Resource, Building, Base, Monster, CaptureFlag,
  Extraction, Group, Inventory, Spawn or Session - the systems that make the game playable. TD-01 is a direct
  consequence of this gap.

### TD-14 - Server-created prompt text is not localized per player

- **Severity:** MEDIUM (mixed languages for Indonesian players)
- **Location:** `LootService.luau:191-197`, `CaptureFlagService.luau:168-182`, `ExtractionService.luau:187-191`,
  `Systems/LobbyBuilder.luau:191-198`
- `ProximityPrompt` text is set on the server with `Locale.get`, which reads the *server* locale (normally
  English) - or with hard-coded text ("Flee", "Buka shop"). Only prompts carrying `ActionKey`/`NameKey`
  (resource nodes, doors) are rewritten by the client in the player's locale.

### TD-15 - Duplicate and dead configuration

- **Severity:** MEDIUM (drift risk)
- **Location:** `src/shared/GameConfig.luau`
- `Social.AllianceCapacity / AllianceMinMembers / AllianceInviteExpiry / AllianceDisconnectGrace` are unused;
  `AllianceService` reads the duplicated `GameConfig.Alliance.*` values instead. Two sources can drift.
- `Session.MinDuration` is never read (sessions always run to `MaxDuration`).
- `Spawn.RespawnTimer` is never read (Roblox's default respawn time is used).
- `CaptureFlag.BaseWalkSpeed` and `Movement.BaseWalkSpeed` duplicate the same 16.

### TD-16 - All resource nodes are spawned in a single frame

- **Severity:** MEDIUM (join hitch)
- **Location:** `ResourceService.luau:532-579`
- ~150 configured nodes (each a model with several parts, plus prompts) are created in one loop inside
  `BeginSession`. Consider spreading them over a few frames or pre-warming.

### TD-17 - Action animations are broadcast to every client

- **Severity:** MEDIUM (bandwidth grows with players)
- **Location:** `src/server/Systems/ActionAnim.luau:34-51`
- Every gather/craft/build/hurt/death animation is `FireAllClients` regardless of distance. At 16-24 players this
  is a lot of traffic for effects nobody can see. Consider a radius filter (the client already has the data to
  ignore far events).

### TD-18 - Foundation placement scans every tagged instance

- **Severity:** MEDIUM (CPU when bases and nodes exist)
- **Location:** `BuildingService.luau:173-189`
- `blockedByObstacle` loops `CollectionService:GetTagged` over all resource nodes and stations for every
  foundation placement. Use a spatial index or per-cell cache.

### TD-19 - Alliance billboards are rebuilt every 2 s

- **Severity:** MEDIUM (UI churn; noted in the project's own M18 notes)
- **Location:** `src/client/Controllers/AllianceUI.luau:125-130`
- Rebuild only on `AllianceUpdated` / character change instead of a 2 s loop.

### TD-20 - CraftingUI rebuilds the whole panel

- **Severity:** MEDIUM
- **Location:** `src/client/Controllers/CraftingUI.luau` (rebuild debounced 0.1 s)
- A full rebuild on every inventory change is O(recipes x slots) per change; a retained-mode update of the changed labels would remove it.

### TD-21 - The empty Health script may not replace Roblox's default regen

- **Severity:** MEDIUM (needs Studio confirmation)
- **Location:** `src/character/Health.server.luau`, `default.project.json`
- The project adds a **Script** named `Health` to StarterCharacterScripts. Roblox's default health script is a
  **LocalScript**; if the engine keeps its own instance, default regeneration still runs alongside
  `SurvivalService`'s regen. Verify in Play mode which scripts the character has.

### TD-22 - An extraction run can finish during the Ending window

- **Severity:** MEDIUM
- **Location:** `ExtractionService.luau:136-171, 198-203`
- `SessionService.End` calls `ExtractionService.SetOpen(false)` but `tick()` does not check `open`; a run that
  was active can still succeed during the 30 s `Ending`, recording a Flee victory **after** `VictorySummary`
  was sent, and sending players to the lobby. Add `if not open then ... end` (abort or freeze the run) in `tick`.

### TD-23 - Own demolition is counted as a raid in the Night Record

- **Severity:** MEDIUM (stats only)
- **Location:** `NightRecordService.luau:249-258`, `BuildingService.DestroyPiece`
- A collapsed piece carries reason `"Collapsed"`, not `"Demolished"`, so demolishing your own foundation marks the base as "raided" for the night.

### TD-24 - The AdminList check in `release_check.py` is fooled by its own example

- **Severity:** MEDIUM (release check gives false confidence)
- **Location:** `scripts/release_check.py:88-90`, `src/server/Systems/AdminList.luau:6-8`
- The regex finds the example `UserIds = { 123456789, 987654321 }` in the comment before the real empty list, so no warning is printed even though nobody is an admin. Strip comments or match the assignment only.

### TD-25 - README instructions are stale

- **Severity:** MEDIUM (misleads testers)
- **Location:** `README.md` "Testing resource gathering", "Testing combat", "Testing monsters"
- It says trees/rocks can be gathered bare-handed and that Studio grants an axe/pickaxe - the code now requires the matching tool to be **held** and grants a StarterKit to everyone. It says **R** attacks; PC now uses left click.

### TD-26 - A class receipt can be retried forever

- **Severity:** MEDIUM
- **Location:** `ClassService.luau:221-259`
- If the receipt arrives when the player's rank or level no longer matches the gate, `outcome` stays `"Wait"` and the handler returns `false` (NotProcessedYet) forever. Roblox keeps redelivering the receipt; the player paid and never gets the level. Answer `PurchaseGranted` with a stored receipt (or refund) when the purchase can never be applied.

### TD-27 - Session-end flush ordering race

- **Severity:** MEDIUM
- **Location:** `RewardService.luau:274-289`, `RankService.luau:129-136`, `MissionService.luau:412-427`
- All three listen to `SessionService.Ended` and each spawns `ProgressionService.FlushAll`. RewardService's listener runs first and its flush can snapshot the data *before* RankService grants the session XP; if the first save is slow, the second flush falls into the overlap of TD-02. One owner should grant all end-of-session rewards and flush once afterwards.

### TD-28 - Memory growth in long-lived servers

- **Severity:** MEDIUM
- `RankService.counts` (`RankService.luau:25`) is never cleared (keys include the session id).
- `CombatService.states` (`CombatService.luau:47`) is not cleared on `PlayerRemoving` (only at wipe).
- `MovementService.runners` is not cleared at session end (stamina carries into the next session).
  Small, but a server that runs for days keeps growing.

### TD-29 - Gamepad sprint is claimed but not implemented

- **Severity:** MEDIUM (mobile/controller audit item)
- **Location:** `MoveController.luau:1-4, 56-69`
- The header says "keyboard/gamepad", the code only handles LeftShift/RightShift (plus a touch button).

---

## LOW

| ID | Finding | Location | Note |
|---|---|---|---|
| TD-30 | An arrow is consumed even if the shot never resolves | `CombatService.luau:534-570` | Ammo is removed before the wind-up; a death or session close in between loses the arrow. |
| TD-31 | No player-side map boundary | `WorldConfig`, `GameConfig.CaptureFlag` | Flags and monsters have out-of-bounds rules, players do not (only Roblox's falling-parts height). |
| TD-32 | `LootService` assumes `Workspace/Runtime` exists | `LootService.luau:37-47` | The `:: Instance` cast errors if the folder is missing; it exists in the Rojo project. |
| TD-33 | Dead signals `CaptureFlagService.Captured` and `SurrenderService.Surrendered` have no listeners | `CaptureFlagService.luau:64`, `SurrenderService.luau:42` | Documented as M16 hooks; M16 used `VictoryService.Recorded` instead. Remove or wire them. |
| TD-34 | AdminList is empty | `src/server/Systems/AdminList.luau` | Expected until configured; the boot warning is the only indication. |
| TD-35 | Robux product ids are 0 | `ShopConfig.luau`, `ClassConfig.luau` | `release_check.py` warns for 2 shop offers; the 15 class products have no warning. |
| TD-36 | Style bible is an empty scaffold | `docs/style-bible/` | No approved visual reference yet. |
| TD-37 | `build.rbxl` is a stale local artifact | repository root | Ignored by git; do not ship or trust it (it predates most milestones and has no world). |
| TD-38 | Session data fields are mostly never filled | `SessionService.luau:495-506`, `Types.SessionData` | `players`, `alliances`, `bases`, `victories` stay empty; the record is not the source of truth. |
| TD-39 | Reward-id pruning can drop a still-needed shop key | `ProgressionService.luau:241-242`, `ProgressionData.PruneRewardIds` | After 300 newer reward ids, `Shop:<itemId>` may be pruned; crash recovery then can not see it. Unlikely, but raising `MaxAppliedRewardIds` or protecting `Shop:` keys would remove it. |
| TD-40 | No settings menu, no audio, no key rebinding | client | See FEATURE_INVENTORY categories I and J. |

---

## Architecture that should NOT be changed

The audit also found structural strengths worth protecting:

- **Server authority everywhere:** every remote is an intent; positions, damage, prices, rewards and saves are
  decided on the server (`CombatService`, `BuildingService`, `ShopService`, `RewardService`, ...).
- **No dependency cycles:** 140 modules, 629 require edges, 0 cycles (checked programmatically).
- **Layering rule holds:** low-level services (Inventory, Group, Spawn, Loot, Survival, Resource) never require
  higher-level ones; upward communication uses signals; meta services only listen.
- **One remote registry, one remote per action:** 97 named RemoteEvents, 0 RemoteFunctions, no generic
  "DoAction" remote; every name is used on both sides.
- **One economy door:** only `RewardService.Grant` adds Coins/XP (revoke only through `RewardService.Revoke`),
  with idempotency keys stored in the same commit as the balance.
- **One ProcessReceipt:** set only in `ShopService`.
- **Every file `--!strict`**, and `release_check.py` passes (0 errors, 2 warnings) on the current tree.
