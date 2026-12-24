# District mode (design, December 2026)

Decided by the user (D) or chosen while building (C, tunable).

- D: 24 players, 12 districts, one team per district, teams of 1-4, so at most 12 groups. The leader picks the district after Start; unpicked = random.
- D: the start circle holds one match: 24 players and 12 groups, first come first served, a team needs room for all its members (`DistrictMath.Admit`). Who does not
  fit is walked out until the others have left for their match. Players without a group are put together at random. The lobby server itself may be bigger (60).
- D: map 1500 x 1500 after `art/Isometric Fantasy Island Battlefield Map.png`. The mountain castle is built but EMPTY for now (later: legendary loot).
- D: every district has its own theme; resources and chests are the same per district. C: 12 districts on one ring (radius 590), so all are equally far from the
  centre. C: the placeholder shop stands in the central arena, because "middle of the map" is also the only spot that is fair to all twelve.
- C: the team flag stands in the district from the start (no Claim Flag item).
- D: HP 0 = DOWN, not dead. A teammate with a medkit (`MedicalSupply`) revives; Revive Now costs Robux; only a SOLO player gets one free per session (`GameConfig.Down.SoloFreeRevives`), a team gets none. Enemies can carry a downed player anywhere.
- D: a downed player can watch the own team, never enemies (`DownMenuService`), or return to a lobby on another server: most friends first, else most players
  (`LobbyPick`). C: returning counts as leaving, so the body stays and the lobby offers the way back. In Studio / private servers only a solo player can (gives up).
- D: leaving the game = down (a body stays). D: nobody of the team standing -> countdown (90 s) -> the team loses and goes to the lobby.
- D: flag brought to the enemy's own district = the flag's team loses at once. Possible only in Raid Active.
- D: only the LAST team can build the boat and escape = win. No session time limit. Longest stay (days) goes on the leaderboard.
- D: a boss opens the Alliance offer per team. Allied teams can not hurt each other, C: nor any base; teams that refuse can not hurt the boss and get no loot or stats.
  The Alliance button exists at night only.
- D: bases can be damaged by players and monsters only at night (Raid Active). PvP is allowed by day.
- D: Recruitment and Surrender are switched off (code in `archive/recruitment`).

## Solo Mode (second circle in the lobby)

One player alone on an island of their own. `GameConfig.SoloMode` holds the numbers (all C), `Systems/MatchMode.IsSolo()` tells
every service, clients read the Workspace attribute `SoloMode`.

| | Versus Teams | Solo Mode |
|---|---|---|
| Start | big blue circle, countdown, up to 12 groups | small green circle (`SoloZone`), at once |
| Boat | last team only | after `BoatAfterNights` nights |
| Night monsters | fixed strength | HP and damage grow every night (`MonsterPowerPerNight`) |
| Coins and XP of capped sources | full | `RewardMultiplier`; missions, achievements and rank-ups stay full |
| Boards | Most Nights, Longest Survival, Fastest Flee | `SoloSurvival` only; an escape does not count as a career escape |

The free revive of a solo player applies in both. Live: `SessionService.StartSolo` sends the player to an own match server. In Studio
and private servers the match runs in place, so it is refused while anybody else is on the server.

## Losing the connection

Team member: down at once, as before. Solo player (`GameConfig.Down.SoloAwaySeconds`, 3 min): who left standing and not in a fight stands up
again at the same spot with the same health, no free revive used. Left while down or in a fight, or picked up by an enemy meanwhile = down with the
normal `WipeSeconds`. In a live Solo Mode match the server closes when its only player leaves, so that match can still be lost.

## Where it lives

| What | File |
|---|---|
| Themes, angles, ring radius | `src/shared/DistrictConfig.luau` |
| Picking and home position | `DistrictService`, client `DistrictUI` |
| Solo Mode | `MatchMode`, `SessionService.StartSolo`, client `SoloModeUI`, circle in `LobbyDresser` / `LobbyBuilder` |
| Teams left, losing | `MatchService`, client `MatchUI` |
| Down, revive, carry, body of a player who left | `DownService`, client `DownUI`, `GameConfig.Down` |
| Watch the team, return to a lobby | `DownMenuService`, `MatchServer.ReturnToBestLobby`, client `DownUI` |
| Truce during a boss | `AllianceService`, client `AllianceUI` |
| Boat | `ExtractionService`, `GameConfig.Extraction` |
| Effects (down, revive, boss) | client `MatchFx`, meshes in `ReplicatedStorage.Assets.Fx` |
| Flag | `CaptureFlagService` |

## Rebuilding the map

The map is saved in the place file, not by Rojo. In edit mode, then Ctrl+S:

```lua
require(game.ServerStorage.Tools.PropMeshBuilder).installKit() -- uploads missing models, ServerStorage.MapKit_Island
require(game.ServerStorage.Tools.PropMeshBuilder).installFx() -- effect meshes
require(game.ServerStorage.Tools.IslandBuilder).build() -- terrain and scenery; "terrain" or "scenery" for one half
```

- Models and the clips `Match_*` are in `art/blender/map/RAX_Map.blend` (scenes `RAX_Map`, `RAX_Match`), exported to
  `src/tools/PropMeshes/Map_*.json` and `src/tools/MatchClips.json`.
- `MatchClipBuilder.uploadAll()` uploads the clips; put the ids in `src/shared/MatchAnimConfig.luau`. The carry offset
  (`GameConfig.Down.CarryOffset`) belongs to the pose of `Carried`: change them together.
- The island from before December 2026 is kept in `ServerStorage.OldIsland`.
- What matters for a match is placed once and turned to all twelve districts, so they stay equal. Theme = looks only.

## Before release

- Game Settings / Creator Hub: 24 or more players per server (lobby size).
- Create the Developer Product "Revive Now" and put its id in `GameConfig.Down.ReviveProductId` (0 = button and shop say "soon"), see `docs/ROBUX_PRODUCTS.md`.

- A beaten team waits in the lobby of the same server until the last team leaves; there is no time limit on that.

Night light: `GameConfig.Visual.Night` (applied by `LobbyAmbience`, client only). Raise `Ambient` / `ExposureCompensation` if monsters are hard to see.

Grass under floors: `Systems/GroundCover` turns the terrain under a foundation into Ground and hides small plants in the cell; both come back when the foundation is gone.
