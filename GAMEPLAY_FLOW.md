# GAMEPLAY FLOW - Nightfall (Roblox)

Reconstructed from the code (not from the GDD). Static audit only: no Studio session was run, so "works"
below means "the code path is complete and consistent by inspection", not "verified in game".
File references are to `src/server/Services` unless stated otherwise.

---

## 1. The actual player journey

```mermaid
flowchart TD
    A[Join server] --> B[Spawn at LobbySpawn<br/>lobby platform, 3000 studs away]
    B --> C{Walk into the<br/>Gathering Point box?}
    C -- no --> C
    C -- yes --> D[LobbyUI opens]
    D --> E{Choose Solo or Team}
    E --> F[Press Start now<br/>or Wait for 4]
    F --> G{Server validates<br/>group + inside box}
    G -- refused --> D
    G -- accepted --> H[Countdown 10 s / 30 s]
    H --> I[Starting:<br/>unassigned become Solo,<br/>groups locked]
    I --> J[Teleport to Gathering Point ring]
    J --> K[InSession:<br/>Day → NightPreparation → RaidActive → NightEnding]
    K --> L[Gather resources]
    K --> M[Craft / place stations]
    K --> N[Claim base / build]
    K --> O[Fight monsters / wildlife]
    K --> P[Survive hunger, thirst, night]
    M --> Q[Craft Claim Flag]
    Q --> N
    L --> M
    O --> R[Loot bags]
    R --> S{Bag full?}
    S -- no --> R
    K --> T[Capture the flag<br/>during RaidActive]
    K --> U[Flee via Extraction terminal]
    O --> V[Player dies]
    V --> W[Drop all loot<br/>respawn at base / Gathering Point<br/>10 s protection]
    W --> K
    K --> X[Any PvP defeat]
    X --> Y[Recruitment Join/Reject]
    Y --> Z[Surrender check]
    T --> AA[Victory recorded]
    U --> AA
    Z --> AA
    K --> AB[Session timer ends<br/>90-120 min / 30 min Studio]
    AA --> AB
    AB --> AC[Ending: systems close,<br/>Victory Summary sent]
    AC --> AD[Wipe after 30 s:<br/>Runtime cleared, groups reset,<br/>everyone re-spawns in the lobby]
    AD --> B
```

Legend: every box is a code path that exists. The **PvP branch (`X -> Y -> Z`) is unreachable** because PvP
damage is blocked (see section 4).

---

## 2. Step table

| # | Step | State / trigger | Works? | Gaps and notes |
|---|---|---|---|---|
| 1 | Join | `Players.PlayerAdded` | Code complete | Spawn depends on `LobbyBuilder.ensure()` having run at boot. |
| 2 | Lobby | `SessionService` state `Lobby` | Code complete | `LobbyUI` only opens inside the box; a hint banner shows outside. |
| 3 | Group choice | `GroupService` remotes | Code complete | Formation is lobby-only; 4 per team, 12 teams cap. |
| 4 | Start | `LobbyStartRequest` | Code complete | One player starts for everybody (GDD P3-02 says server-wide, still a design decision). |
| 5 | Countdown | `task.delay` with token | Code complete | Cancels if the box loses players. |
| 6 | Teleport | `SpawnService.AllocateInitialSpawns` | Code complete | Players are pivoted (not respawned) into the world. |
| 7 | Session | `PhaseService.Begin` | Code complete | Day 1.5 min / night 3 min in the shipped config. |
| 8 | Gather | `ResourceService` prompts | Code complete | Needs the held tool; the starter kit supplies it. |
| 9 | Craft | `CraftingService` | Code complete | One craft at a time; re-checked at completion. |
| 10 | Base | `BaseService` | Code complete | One base per group; leader-only claim. |
| 11 | Build | `BuildingService` | Code complete | Foundation/Wall/Door/Roof only. |
| 12 | Survive | `SurvivalService` | Code complete | Hunger/thirst decay, damage at 0, regen. |
| 13 | Combat PvE | `CombatService` / `MonsterService` | Code complete | Monsters attack, players kill, loot drops. |
| 14 | Combat PvP | `CombatService` | **BROKEN** | Hostile hits answered as "Teammate". |
| 15 | Death | `Humanoid.Died` | Code complete | Full loot drop; respawn with protection. |
| 16 | Recruitment | `RecruitmentService` | **Unreachable** | Needs a PvP defeat (step 14). |
| 17 | Surrender | `SurrenderService` | **Unreachable** | Needs Join choices (step 16). |
| 18 | Capture the flag | `CaptureFlagService` | Code complete | Reachable without PvP; defenders can only use monsters/environment against the carrier. |
| 19 | Flee / extraction | `ExtractionService` | Code complete | Loot is cleared; only XP/victory remains. |
| 20 | Session end | `SessionService.End` | Code complete | Timeout or manual; victories do not end it. |
| 21 | Summary | `VictoryService.SendSummary` | Code complete | Sent before `Ended`. |
| 22 | Wipe | `SessionService.Wipe` | Code complete | Runtime cleared, all players reloaded into the lobby. |

---

## 3. Sub-flows

### 3.1 Death and respawn

```
die (any cause) -> CombatService.onDied
  -> dropLoot (whole inventory into a LootBag at the body)
  -> DeathInfo (cause, killer, respawnAt) -> DeathScreenUI countdown
  -> PlayerKilled(victim, killer?, cause)
  -> Roblox respawn (Players.RespawnTime)
  -> SpawnService.onCharacterAdded -> CombatService.respawnSpot
       own base, else Gathering Point, away from enemies
  -> 10 s protection + ForceField
```

Gap: a PvP death never happens today, so the Join/Reject panel never appears.

### 3.2 Late join

```
join while InSession
  -> fled player -> spectator
  -> grouped player (reconnect) -> place only them, keep group/base
  -> ungrouped and day <= LateJoin.LastDay -> ForceSolo + spawn + starter kit
  -> otherwise spectator until the wipe
```

Gap: there is no reconnect grace window; a disconnected group member is kept in the group forever for
this session (base release logic decides separately).

### 3.3 Flee (extraction)

```
activate terminal in ExtractionPoint zone
  -> pool the cost from every team/alliance member in the zone
  -> run: members must stay in the zone (10 s leave grace)
  -> success: inventory cleared, player sent to lobby, Victory "Flee" (XP)
  -> failure: run aborted, 50% of the spent items dropped at the terminal, 3 min cooldown
```

Gaps: no loot retention (the genre's main promise), no extraction reward beyond XP, the other members
pay without consenting, and a run can still finish during the 30 s `Ending` window because the tick loop
does not check whether the service is still open.

### 3.4 Capture the flag

```
RaidActive + another group has a base
  -> hold E at their flag pole -> carried (speed x0.75, banner, marker, no building/claiming)
  -> die/leave/raid end/safe zone/water/OOB -> dropped or returned
  -> stand in CapturePoint1 for 3 s -> "CTF" victory
       -> target base Released, target team split into Solo groups, small kit
```

This path is independent of PvP damage, so it is reachable today (though defending the flag by killing the
carrier is not possible for players).

### 3.5 Recruitment / Surrender (designed, unreachable)

```
PvP defeat (cause "Player") -> RecruitmentOffer (Join / Reject)
  -> Join: move to killer's group, base rules, respawn at the new base
  -> Reject: leave the team / release the base
  -> SurrenderService: when every active original member joined the same winner -> "Surrender" victory
```

Blocked at the first arrow by the PvP relation bug.

### 3.6 Session end

```
timeout (or command) -> Ending
  -> every service closes, NightRecord partial report, Victory Summary
  -> Ended signal -> SessionEnd Coins, session XP, mission "session finished", flushes
  -> 30 s later Wipe -> Runtime cleared -> groups reset -> everyone re-spawns in the lobby
```

---

## 4. Disconnected systems (individually implemented, not connected end-to-end)

| System | Why it is disconnected |
|---|---|
| Recruitment (M15) | Only fires on a PvP kill; PvP damage is blocked, so no kill ever has cause "Player". |
| Surrender (M15) | Depends on Recruitment Join choices. |
| PvP loot ("kill a player, take their bag") | PvP kills are impossible; loot still drops on monster/environment deaths. |
| Leaderboard "Players Defeated" | Fed by PvP defeats. |
| Extraction economy | Loot is cleared on extraction and the session inventory is never saved, so extracting has no material reward. |
| Monster HP bars / alerts | Health attributes exist on the server; no client reads them for monsters. |
| CaptureFlag / Surrender signals | `CaptureFlagService.Captured` and `SurrenderService.Surrendered` have no listeners. |
| Base offline protection | A base is released as soon as no original member is online; there is no reconnect grace (also blocks raid protection). |
| Body carry / revive | Only a design note in the Phase 3 GDD, no code. |

---

## 5. Missing transitions and flow risks

1. **PvP** (critical): the loop from "fight another group" to "defeat / recruit / surrender / loot them" is cut.
2. **Extraction reward**: the loop from "risk a run, extract" to "keep something" is cut (XP only).
3. **Reconnect**: a player who drops mid-session has no grace window; their base may release immediately and
   their group membership persists without them.
4. **Lobby -> world consent**: pressing Start moves every player in the server, including players outside the
   box who did not choose (documented as a decision, still a flow risk).
5. **Spectators**: late joiners and fled players stay in the lobby with no in-world camera or clear status
   beyond a banner.
6. **No main menu / settings / leave-session flow**: joining and leaving are handled by Roblox, not by the game.

---

## 6. Intended vs actual loop

| Intended (GDD pitch) | Actual today |
|---|---|
| Spawn, group up, enter the raid | Yes |
| Explore, gather, craft, build, claim | Yes (unverified in runtime) |
| Hunt monsters, get loot | Yes (unverified in runtime) |
| Fight other players | **Blocked** |
| Defeat / recruit / surrender | **Unreachable** |
| Extract with your loot | Extraction works, **loot is not kept** |
| Progress permanently | Yes: XP/levels/Coins/classes/cosmetics (unverified in runtime) |

The game is a working *PvE survival extraction* in code, with the *PvP alliance/recruitment* half of the
design present but unreachable.
