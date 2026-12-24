# Lobby

A floating fantasy plaza: dragon gate with a portal (north), D20 fountain (centre), five stations, the leaderboard wall, floating isles.
Semi-realistic but stylized. All models were made in Blender for this game.

## Where things are
| What | Where |
|---|---|
| Blender source, exports | `art/blender/lobby/` (`RAX_Lobby.blend`: scenes `RAX_Lobby`, `RAX_MenuIcons`) |
| Uploaded meshes (place file) | `ServerStorage.LobbyKit`, `ServerStorage.MenuIcons` |
| Placing the models | `src/tools/LobbyDresser.luau` -> `Workspace/World/Lobby/Map` (saved in the place, Rojo does not sync it) |
| Working parts (floor, walls, spawn, magic circle, station prompts, boards) | `src/server/Systems/LobbyBuilder.luau`, positions in `WorldConfig.Lobby`; rebuilt at every server start |
| Circle signs: a stone arch with a board at the entrance of each start circle (blue = Versus Teams, green = Solo Mode) | `LobbyDresser`; texts `lobby.circle.*` in `Locale` |
| Light, moving props, sign language, music | `src/client/Controllers/LobbyAmbience.luau` (client only, while the camera is within 600 studs) |
| Old lobby (backup) | `ServerStorage.OldLobby` |

## Change something
- Move or add props: edit `LobbyDresser`, then in Studio (Edit): `require(game.ServerStorage.Tools.LobbyDresser).build()` and Ctrl+S.
- New mesh: export a GLB with one object `X_<Model>` per material, `python3 art/blender/lobby/glb_to_luau.py <glb> src/tools`,
  `require(game.ServerStorage.Tools.LobbyKitBuilder).install()`, then delete `src/tools/LobbyMeshData`. Menu pictures (`Icon<MenuKey>`, front facing
  -Y in Blender): `.install(nil, false, 240, "MenuIcons")`; `IconService` copies them to the clients.
- Motion: tag `LobbyMotion` on a model with attributes `SpinX/Y/Z` (degrees per second), `Bob`, `BobSeconds`, `Orbit`.
- Signs: tag `LobbySign` on a TextLabel with attribute `Key` (Locale key).
- Music: `GameConfig.Visual.LobbyMusic` (played in order) and `LobbyMusicVolume`. The player can switch it off in the Menu (not saved).

## UI style
- One font family (Builder Sans), sentence case, no all-caps titles. Hierarchy by size and weight. Everything comes from `UIKit`
  (`FONT_*`, `flourishTitle`, `stationPanel`, `primaryButton`); do not name a font in a panel.
- One ornament per panel: the gold thread on the top edge (`UIKit.ornate`). One gold button per view = the next step.
- Menu buttons: dock of pictures in the lobby, rows with a picture in the Menu list (`MenuHUD.PLACES`).
