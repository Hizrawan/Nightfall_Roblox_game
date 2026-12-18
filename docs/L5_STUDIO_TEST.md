# L5 Missions: Studio test list

Not covered by the Lune tests (they use mocks). Run in Studio with `GameConfig.Dev` (MinPlayers 1). Enable
Game Settings > Security > "Enable Studio Access to API Services", otherwise progression is "not available" and no mission works.

1. **Lobby**: under `Workspace/World/Lobby/Stations` there are 6 sensor parts (MissionBoard, LeaderboardWall, Locker, ShopKiosk,
   TutorialPortal, ClassStation), each framed by its themed building in `Workspace/Map_guild-plaza` and labelled by a physical
   signboard on the station (no floating BillboardGui). Only the Mission Board has a prompt. If the lobby was saved in the place
   file before L5, run `WorldBuilder.buildLobby()` (or start the game: SpawnService calls `LobbyBuilder.ensure()`).
2. **Board**: walk to the Mission Board, press the prompt: the panel opens. The "Misi" button also opens it. Opening the Badge panel closes it.
3. **Draw**: 3 daily (Easy/Medium/Hard) + 3 weekly cards, reset countdowns count down. Check on a phone emulator (Device Emulator):
   buttons >= 44 px, panel does not cover the lobby Start button.
4. **Events** (start a session): gather Wood/Stone/Fiber, craft Stone Axe + Pickaxe + Machete (3 different), place 10 pieces on a claimed base,
   kill a Night Stalker (`MonsterService.DebugSpawn("NightStalker")`), survive a night, win a Flee. Each moves the matching card; the toast
   "Misi selesai" appears once; the red dot shows on the Misi button.
5. **Outside a session** (lobby): gathering is impossible, but confirm nothing moves after a session ends and you are back in the lobby.
6. **Claim**: Klaim pays the Coins shown (check RankHUD / `ProgressionController.Get()`), the card turns "Diklaim". Double-tap fast: paid once.
7. **Reroll**: "Ganti (1x)" swaps an unfinished daily for another of the same difficulty; the button disappears for the day.
8. **Session end**: finish a session, the weekly "Selesaikan 3 sesi" moves by 1 and survives a rejoin immediately (no 2 min wait).
9. **Reset**: change the PC clock / use `os.time` override is not possible in Studio, so instead edit your saved `missions.dayKey` down by 1
   (via a Studio command bar `ProgressionService.Mutate`) and rejoin: unfinished cards are replaced, finished-unclaimed ones show "(periode lalu)".
10. **Rejoin**: leave and rejoin: missions, progress and claimed flags are unchanged; Coins unchanged.
11. **Output window**: no warnings from MissionService / ProgressionService / RewardService.
