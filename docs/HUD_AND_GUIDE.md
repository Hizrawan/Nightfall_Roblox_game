# HUD, compass and beginner guide

## HUD
- `MenuHUD` is the only place that positions menu buttons (`PLACES` table: lobby bar, lobby menu, session menu, side). A panel only calls
  `UIKit.menuButton(parent, text, key)`; a new key needs a row in `PLACES`. Key M opens the menu.
- `HudKit.Buttons[name]` holds the HUD buttons the guide can point at (`Slot1..5`, `BuildButton`, `Food`, `Water`, `Bandage`).
- Touch: `UIKit.isTouch()` is decided once at start from `PreferredInput`. `UIKit.placeByJump` puts Attack, Heavy and Run around the Roblox
  jump button. Bag / Build are one row at `HudKit.TOUCH_TOP`, under the guide card and its Skip button.
- Menu > "Stuck?" (match only, `UnstuckService`): stand still for 5 s, then back to a free spot in the own base; 2 min cooldown. Refused while down,
  carrying a flag or a person, or after a fight. Numbers: `GameConfig.Unstuck`.

## Compass
`TeamTrackService` sends each team member, once per second, the positions of their OWN teammates only (remote `TeamPositions`), also the body of
a teammate who left. `CompassHUD` draws the avatar face with the distance: at the faded edge when behind, grey with a red ring when down.

## Guide
- Steps and reward: `TutorialConfig` / `TutorialService` (server). Advice text and what to point at: `TutorialUI`. Beam, sparkles, button arrow
  and confetti: `GuidePointer` (`World`, `Button`, `Celebrate`).
- Skip needs two taps. `TutorialReplay` (no arguments) runs a finished or skipped guide again as practice: it pays, saves and announces nothing.
- To see it with an account that already finished it: Menu > Guide > "Play the guide again".

# Build mode

V or the Build button. One bar of 11 pictures (`BuildingConfig.Bar`) takes the place of the hotbar row (`HudKit.setRow`). Pick with 1-9, 0, -;
click places, holding keeps placing, R turns stairs / turrets, X removes, V ends. Phone: Place (hold) and Turn beside the jump button, aim with the
middle of the screen; the bar scrolls sideways between the thumbs.

- **The ghost finds the spot** (`BuildController.search`): all slots near the pointer are scored by distance, the first that passes the rules wins
  (`GameConfig.Building.SnapDistance`; while holding `HoldSnapDistance`, so a still pointer does not spray walls). Blue = fits, red = the line above says why.
- **One Floor tile** is a foundation on the ground and an upper floor in a house. Foundations take the height of their neighbours (`FoundationTop`).
- An upper floor needs a wall below, stairs that arrive there, or one such floor beside it (`FloorHeld`). Stairs need no floor on top first.
- Basic pieces cost only Wood. New pieces pop up with dust and a knock for everybody near (`PlacedAt` attribute).
- `GetMouseLocation` + `ViewportPointToRay` both include the top bar. Do NOT subtract `GetGuiInset` (that aimed 58 px too high).

## Controller (gamepad)

`PadInput.luau` holds the whole mapping (`MAP`), the button names and the list of open panels; `GamepadController.luau` decides which set works now.
Built on the Input Action System: one `InputContext` per situation, made on the client in `ReplicatedStorage/RAXInputs`.

| Situation | Buttons |
|---|---|
| Always | Select = menu |
| Match | R2 attack (hold = draw the bow), L2 heavy, L3 run until standing still, L1 / R1 tool, B bag (or put a carried player down), D-pad: up build, left eat, right drink, down bandage |
| Medic class | R3 bandage a teammate (R3 stays the camera zoom for everybody else) |
| Building | R2 place (hold = keep placing), L2 turn, L1 / R1 piece, Y remove, B done |
| Panel | stick / D-pad choose, A press, B close |
| Lobby | D-pad left / up / right = emotes |
| Down | Y = Revive now, X = watch the team / back, L1 / R1 = other teammate, B twice = return to lobby |

A = jump, X and Y = prompts, right stick = camera are left to Roblox.

- Aim: no pointer, so attacks use the same help as touch (nearest target in front of the camera) and building uses the middle of the screen.
- A new action: add it to `MAP`, then `PadInput.on("Name", pressed, released?)` in the controller that owns it.
- One panel at a time: a panel calls `UIState.set("panel", NAME)` when it opens, hides itself when another name comes, and
  calls `UIState.track(NAME, frame)` once. The panels of the two lobby circles come back when the other panel closes.
- A new panel: `UIKit.closeButton` / `stationPanel` register it. Without them call `PadInput.addPanel({ frame, close })`; `passive = true` for a message
  that must not stop the player from walking.
- Texts that name a key need a `<key>.pad` text in `Locale` (guide texts write `{Action}` where the button name goes).
- Test without a controller: Studio > Emulation > Controller, then click the buttons on the picture. Moving the mouse switches the game back to mouse
  mode, so the first click after a move only wakes the controller up inside panels.

## Texts and languages

- Every text players see is in `Locale.luau`, in Indonesian and English. The language follows the Roblox account.
  The configs (missions, classes, badges, cosmetics, boards) hold no texts, only ids and numbers.
- Keys: `mission.<Id>.name/.text`, `badge.<Id>.name/.text`, `class.<Id>.role`, `class.<Id>.<level>`, `cosmetic.<Id>`,
  `board.<Id>.title/.hint`. `%d` in a mission or badge text is its Target / Goal. Class texts repeat the numbers of
  `ClassConfig`: change both.
- "How to get it" of a cosmetic is worked out from the reward tables (`CosmeticArt.hint`).
- Text in the world (signs, boards, titles, prompts) comes from the server, which does not know the language: use
  `Systems/WorldText`, the client `WorldText` translates it.
- Only the admin panel stays Indonesian. Kick and ban texts show both languages.
- `lune run tests/locale` fails when a text is missing in one language or a config id has no text.

### Start, skip and the mission card

- On the island a new player first gets a choice: "Start the guide" or "Skip" (no answer for 20 s = the guide starts).
  Skip also stays on the small card (two taps) and on the How to Play page.
- When the guide is over, finished or skipped, the mission card says in three lines what the match is about
  (`guide.mission.*`, Solo Mode has its own `guide.mission.solo.*`). It closes with the button, B on a controller, or after 14 s.

### Touch buttons beside the jump button

`UIKit.placeByJump(button, gui, left, up, px)` keeps a button beside the real Roblox jump button (Attack, Heavy, Run, Place, Turn) and moves it when
the screen changes; on tablets it is 30 % larger. Never place a thumb button with fixed numbers.
