# L7 Cosmetic Inventory dan Locker: Studio test list

Not covered by the Lune tests (they use fake DataStores and no Instances). Enable Game Settings > Security >
"Enable Studio Access to API Services" (or set `GameConfig.Dev.CosmeticsMemoryOnly = true` to test without saving).
To get items quickly, run in the command bar while a player is in the server:
`local C = require(game.ServerScriptService.Services.CosmeticService); local p = game.Players:GetPlayers()[1]; for _, id in {"SkinRaider","TagWarden","TrailEmber","EmoteCheer","EmotePoint"} do print(id, C.Grant(p, id, "Studio")) end`

1. **Station**: the lobby `Locker` part has a prompt "Buka locker"; the "Locker" button (next to "Papan") opens the same panel; opening another panel closes it.
2. **Tabs**: Skin / Gelar / Efek / Emote list every item; owned first, locked items show how to get them and have no button. Starter items (Survivor, Melambai) are owned on a new account.
3. **Equip**: Pakai on a skin recolours the character at once (head, torso, arms, legs); Lepas restores the original colours. Nametag appears as a small title above the head and sits under the display name (tune `Cosmetics.NametagOffset` if it overlaps). Effect shows a semi-transparent trail while walking.
4. **Emotes**: equip up to 3 (4th is refused with "Slot emote penuh"); the EmoteBar shows them with Z / X / Y; the animation plays (CHECK the four AnimationIds in `CosmeticConfig`), a second client sees it, walking cancels it, spamming does nothing inside 2 s.
5. **Respawn**: die / reset in the lobby and in a session: skin, title and trail come back after the character loads.
6. **Lobby only**: start a session; while in the world open the panel, Pakai says "Loadout hanya bisa diubah di lobby". A late joiner (spectator) in the lobby can edit.
7. **Persistence**: grant an item, equip it, Stop; Creator Hub > Data Stores shows `PlayerCosmetics_v1` / `Player_<id>`; Play again: item and loadout are back. Wipe / session end does not remove anything.
8. **Entitlements**: raise level through `ProgressionService.Mutate` (or play): at level 5 / 10 / 20 the matching emote / title / trail appears within seconds; an achievement unlocks its title.
9. **Visibility**: with every skin / effect equipped, the player is still clearly visible at night (GDD 8.1). If any skin is hard to see, change its colours in `CosmeticConfig`.
10. **Store down**: disable API access, restart: the panel says "Kosmetik belum tersedia kali ini.", the game keeps working, nothing errors and nothing is written.
11. **Two clients**: both see each other's skin, title, trail and emotes.
