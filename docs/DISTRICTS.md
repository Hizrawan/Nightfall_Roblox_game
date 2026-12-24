# District mode (design, December 2026)

Decided by the user (D) or chosen while building (C, tunable).

- D: 24 players, 12 districts, one team per district, teams of 1-4, so at most 12 groups. The leader picks the district after Start; unpicked = random.
- D: map 1500 x 1500 after `art/Isometric Fantasy Island Battlefield Map.png`. The mountain castle is built but EMPTY for now (later: legendary loot).
- D: every district has its own theme; resources and chests are the same per district. C: 12 districts on one ring (radius 590), so all are equally far from the
  centre. C: the placeholder shop stands in the central arena, because "middle of the map" is also the only spot that is fair to all twelve.
- C: the team flag stands in the district from the start (no Claim Flag item).
- D: HP 0 = DOWN, not dead. A teammate with a medkit (`MedicalSupply`) revives; Revive Now costs Robux. Enemies can carry a downed player anywhere.
- D: leaving the game = down (a body stays). D: nobody of the team standing -> countdown (90 s) -> the team loses and goes to the lobby.
- D: flag brought to the enemy's own district = the flag's team loses at once. Possible only in Raid Active.
- D: only the LAST team can build the boat and escape = win. No session time limit. Longest stay (days) goes on the leaderboard.
- D: a boss opens the Alliance offer per team. Allied teams can not hurt each other, C: nor any base; teams that refuse can not hurt the boss and get no loot or stats.
  The Alliance button exists at night only.
- D: bases can be damaged by players and monsters only at night (Raid Active). PvP is allowed by day.
- D: Recruitment and Surrender are switched off (code kept).

## Where it lives

| What | File |
|---|---|
| Themes, angles, ring radius | `src/shared/DistrictConfig.luau` |
| Picking and home position | `DistrictService`, client `DistrictUI` |
| Teams left, losing | `MatchService`, client `MatchUI` |
| Down, revive, carry, body of a player who left | `DownService`, client `DownUI`, `GameConfig.Down` |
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

- Game Settings / Creator Hub: 24 players per server.
- Create the Developer Product "Revive Now" and put its id in `GameConfig.Down.ReviveProductId` (0 = button says "soon").
- Empty `GameConfig.Monsters.Boss.TestNights`.
- A beaten team waits in the lobby of the same server until the last team leaves; there is no time limit on that.
