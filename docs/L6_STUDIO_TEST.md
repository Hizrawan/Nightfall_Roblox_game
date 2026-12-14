# L6 Leaderboard: Studio test list

Not covered by the Lune tests (they use fake DataStores). Enable Game Settings > Security > "Enable Studio Access to API Services".
Use `GameConfig.Dev` (MinPlayers 1) so a solo session counts for the session boards.

1. **Wall**: in the lobby the `LeaderboardWall` part shows a SurfaceGui that changes board every ~12 s; facing the spawn pad (text readable, not mirrored).
   Its prompt "Lihat papan" opens the panel. The "Papan" button (next to "Misi") opens it as well; opening another panel closes it.
2. **Empty state**: with fresh stores every tab says "Belum ada data." and the footer is not an error. No warnings in Output.
3. **All-time**: play until XP / a night survived is saved, wait for the first scan (~45 s after joining) or leave: Total XP / Malam Bertahan show you.
   Check in Creator Hub > Data Stores > Ordered that `Leaderboard_RankXP_v1` (scope global) has your UserId.
4. **Weekly XP**: gain XP, the Mingguan tab grows within a few minutes and shows "Reset dalam hh:mm:ss"; the scope in Creator Hub is `w<number>`.
5. **Longest Survival**: start a session, gather/build/hit for > 1 minute, finish or leave: a record appears. Stand AFK for 2+ minutes: the time stops counting.
6. **Flee**: win a Solo Extraction (solo board) and a Group Flee with 2 players (team board shows the team name and members). A slower second run changes nothing.
7. **Mobile**: Device Emulator, buttons >= 44 px, the tab strip scrolls sideways, the panel does not cover the Start button.
8. **Budget**: with 2 Studio clients play a full session; Output has no "DataStore request was added to queue" warnings.
9. **Store down**: disable API access, restart: the panel says "Papan belum tersedia", the game keeps working, nothing errors.
10. **Exclude**: command bar `require(game.ServerScriptService.Services.LeaderboardService).Exclude(<yourUserId>)`: you vanish from every board.
