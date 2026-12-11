# Nightfall

Multiplayer survival, open-world PvP, base building and extraction game for Roblox,
built with [Rojo](https://rojo.space). The design source of truth is
[`docs/NIGHTFALL_GDD_v1.docx`](docs/NIGHTFALL_GDD_v1.docx) (text copy: `docs/NIGHTFALL_GDD_v1.md`).

## Development

1. Install the toolchain: `rokit install` (pins in `rokit.toml`)
2. Start syncing: `rojo serve`
3. In Roblox Studio, connect with the Rojo plugin.

Or install tools first with
`rokit init && rokit add rojo-rbx/rojo && rokit add UpliftGames/wally && rokit add Kampfkarren/selene && rokit add JohnnyMorganz/StyLua`.

## Studio settings Rojo does not sync

Set these once in the place (they are not scriptable properties):

- `Workspace.StreamingEnabled = true` (GDD Bab 3.3)
- Max players per server: 16-24 for MVP (GDD Bab 2, PROPOSED)

## Structure (GDD Bab 19.2)

| Repo path | Roblox location | Purpose |
| --- | --- | --- |
| `src/shared` | ReplicatedStorage/Shared | Types, GameConfig, pure utilities (no secrets) |
| `src/server/Bootstrap` | ServerScriptService/Bootstrap | `Main` script, the only server entry point |
| `src/server/Services` | ServerScriptService/Services | `*Service` modules with `Init()` / `Start()` |
| `src/server/Systems` | ServerScriptService/Systems | AI, pathing, server utilities called by services |
| `src/client/Main.client.luau`, `src/client/Controllers` | StarterPlayerScripts | Input, UI, camera, audio; display and request only |

Created empty by the project file: `Workspace/World` (static), `Workspace/Runtime`
(dynamic, cleaned on Wipe), `ReplicatedStorage/Assets`, and
`ServerStorage/{ItemModels,BuildingModels,MonsterModels}`.
`ReplicatedStorage/Remotes` is created at runtime by the remote registry.

## Checks

- Format: `stylua src`
- Lint: `selene src`
- Build: `rojo build default.project.json -o build.rbxl`
