# L10 Studio test: moderation and admin tools

Automated tests already cover the logic (`lune run tests/moderation_math`, `tests/moderation_service`, `tests/reward_service`).
This list checks what Lune cannot: real remotes, the two panels, Roblox's ban API and the real DataStore.

## Setup
1. Game Settings > Security > **Enable Studio Access to API Services** (needed for the DataStore).
2. Rojo sync. Fill `src/server/Systems/AdminList.luau` with your UserId for the live-server test (step 9). In Studio every tester is an admin (`GameConfig.Dev.StudioAdmin`).
3. Test > Clients and Servers, 3 players (A = you, B, C).

## Reports (any player)
1. As B press **Lapor**: the list shows A and C (not B). Pick C, pick "Curang", **Kirim**: "Laporan terkirim". Output shows a `[Telemetry] {"event":"report",...}` line.
2. Send the same report again: "sudah melaporkan". Another category on C: accepted. Send a third quickly: "Tunggu sebentar" (cooldown 20 s).
3. Send 5 accepted reports in one session: the 6th says "Batas laporan".
4. Let A, B and C each report the same player (needs a 4th client, or lower `ReportAlertReporters` to 2): the admin sees the yellow "!" notice.
5. Nobody was kicked or banned by any of this.

## Admin panel
6. As A press **Admin**. Tap a player to fill the UserId. Cycle the reason / duration buttons.
7. **Kick** (tap twice) C: C is removed with the Indonesian message. Kick yourself: "Tidak bisa menarget dirimu sendiri".
8. **Beri Coins** 100 to B: B's coin balance rises (check `ProgressionController.Get()` or the Rewards log). **Cabut Coins** 30 (two taps): balance -30. Amount 0 / 5000: refused.
9. **Lihat: Actions** shows the kick, grant and revoke with your name; **Lihat: Rewards** shows `+100c` then `-30c`; **Lihat: Reports** shows the reports. Stop and restart the test: Actions / Reports still list the old entries (DataStore).

## Ban (needs a real place, not only Studio)
10. With your UserId in AdminList, publish and join a live server with a second account. Ban it with "Day1": it is removed at once and cannot rejoin. **Cabut ban** lets it rejoin.
11. Open Creator Hub > Moderation to confirm the ban is listed with the private reason (code | admin | date).
12. A player who is not in AdminList: the Admin button never appears; `RequestAdmin` gets no answer.

## Leaderboards
13. Earn a score on a board (or use an existing one), then **Keluarkan dari semua papan** for that account: it disappears from the lobby wall / panel after the next refresh (<= 2 min).
14. Restart the server: the account is still off the boards and the Output shows no burst of removals.
15. **Kembalikan ke papan**: the account's all-time scores return within one write interval (5 min); weekly and session records stay gone.

## Known checks
- `Moderation_v1` appears in the DataStore list with keys `State` and `Log`.
- Output at boot: no `[ModerationService] ModerationConfig:` warnings.
