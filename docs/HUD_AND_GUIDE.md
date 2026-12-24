# HUD, compass and beginner guide

## HUD
- `MenuHUD` is the only place that positions menu buttons (`PLACES` table: lobby bar, lobby menu, session menu, side). A panel only calls
  `UIKit.menuButton(parent, text, key)`; a new key needs a row in `PLACES`. Key M opens the menu.
- `HudKit.Buttons[name]` holds the HUD buttons the guide can point at (`Slot1..5`, `BuildButton`, `Food`, `Water`, `Bandage`).
- Touch: `UIKit.isTouch()` is decided once at start from `PreferredInput`. `UIKit.placeByJump` puts Attack, Heavy and Run around the Roblox
  jump button. Bag / Build are one row at `HudKit.TOUCH_TOP`, under the guide card and its Skip button.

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
