# P3.5 Advanced Building — Studio Test Report / Checklist

Status: implemented, type-checked with `luau-lsp` (no new diagnostics in the P3.5 files),
`stylua` clean on touched files, `selene` clean on touched files, pure rule/geometry tests pass
(`lune run tests/building_config` — 293 checks; `lune run tests/run` — 120 checks).
**NOT YET RUN IN STUDIO.** Fill the result column (PASS / FAIL + note) during the Studio pass.

## Config spec (source of truth)

| Area | Where | Notes |
|---|---|---|
| Grid, layers, thicknesses, reach, limits | `GameConfig.Building` | `GridSize 8`, `WallHeight` = storey `8`, `MaxLayers 4` (layers 0..3), `MaxVerticalReach 16`, `FloorThickness 0.8`, `RefundFraction 0.5`, `ReleaseDecayFraction 0.25`, rate limits |
| Piece costs / HP / categories / order | `BuildingConfig.PIECES`, `ORDER`, `CATEGORIES` | 14 pieces (StorageChest deferred until StorageService); all costs/HP `[PROPOSED]` editable in one table |
| Slot keys | `BuildingConfig` | `Foundation F:0:gx:gz`, `Floor U:layer:gx:gz`, `Roof R:layer:gx:gz`, `Edge E:layer:gx:gz:axis`, `Fixture X:layer:gx:gz` (one per cell per layer) |
| Vertical math | `BuildingConfig` | Foundation top = `levelY(0)`; upper Floor layer L top = `foundationY + L*Story`; Roof underside = `levelY + Story`; `LayerFor`: Foundation -> 0, Floor -> aim+1, others -> aim |
| Support / collapse rules | `BuildingConfig.CheckRules` + `BuildingService.isSupported` | Floor L>=2 needs Floor L-1; Floor/Roof need edge piece on layer below; Stairs/Ramp need own cell open above + landing Floor L+1 in `Dir` + landing edge free; edge placement blocks stair landing edge; Watchtower blocks floors 1..2, roofs 0..1, fixtures 1..2 of its cell; Ladder needs walkable L and L+1 beside edge |
| Defense tunables | `GameConfig.Defense` | Turret `Range 42`, `Damage 14`, `Cooldown 0.9`, `MaxAmmo 24`, `AmmoItem "Arrow"`, `StartAmmo 0`, `ActiveOnlyDuringRaid true`, `MuzzleHeight 4.2`, `AimFollow 0.6`, `LoadReach 14`, `LoadRateLimit 4/2`; Trap `Radius 4.6`, `VerticalTolerance 4.5`, `Damage 12`, `Cooldown 1.4`; Torch `LightRange 22`, `LightBrightness 2` |
| Remotes | `Remotes.luau` | `PlacePieceRequest(pieceType, position, layer?, dir?)`, `DemolishPiece(pieceId)`, `BuildResult` (actions `Place/Demolish/Door/LoadAmmo`), `PieceStateChanged`, `TurretShot(origin, target)` S->C (tracer only) |
| Locale | `Locale.luau` id + en | all `build.*` / `piece.*` / `build.err.*` / `build.cat.*` / `turret.load` keys exist in both tables (checked) |

## Studio setup

1. Sync with Rojo and open the place; confirm `ServerStorage.BuildingModels` has all 14 templates
   (installed previously by `PropModelInstaller.installAll()`), especially `Floor` (falls back to
   scaled `Foundation`), `Stairs`, `Ramp`, `Ladder`, `Fence`, `Window`, `SpikeTrap`, `TorchPost`,
   `Watchtower`, `Turret`.
2. Play in Studio (multi-client test: 2–4 clients, `GameConfig.Dev.MinPlayers = 1`).
3. Dev kit gives `Wood 60+120`, `Stone 30+40`, `Fiber 20+30`, `Scrap 6` and `Arrow 20`; one Turret
   costs `Wood 16, Stone 8, Scrap 6`. Claim a base with the starter Claim Flag first (N key).
4. Open build menu with **V** or the Build button. Check tab/category layout, scroll list, cost
   colours (red = cannot afford), status line and Demolish button.

## Checklist

### A. Placement / layers / ghost
| # | Check | Expected | Result |
|---|---|---|---|
| A1 | Place Foundations on flat ground | Ghost green, cost deducted, piece appears; second piece on same cell -> `Occupied` toast | |
| A2 | Aim at a Foundation with `Floor` selected | Ghost appears one storey up (`Layer 2` in status); needs a Wall/Door/Window/Fence on layer 0 around that cell, otherwise red `NeedWall` | |
| A3 | Place Walls on layer 0, then Floor layer 1 | Floor sits on top of walls with no gap; upper floor top is 8 studs above foundation top | |
| A4 | Aim at the new Floor and place `Floor` again | Ghost at layer 2 (needs wall on layer 1, and Floor layer 1 under it) | |
| A5 | Layer limit | Trying to place above `MaxLayers` (layer 4+) shows `TooHigh` | |
| A6 | Vertical reach | Standing on ground and aiming at a floor > 16 studs above -> `TooFar`; standing near it -> accepted | |
| A7 | Wall/Door/Window/Fence on layer 1 | Sits on layer-1 floor, no skirt gap below? (Template skirt hangs 2 studs into layer 0, verify visually) | |
| A8 | Quick consecutive clicks / two clients placing same slot | Only one succeeds; other gets `Occupied`; no double charge, no duplicate piece | |
| A9 | No base / permission / outside radius / safe zone | Refused with matching `build.err.*` reason; toast + ghost red | |
| A10 | Carry flag while building | Refused `CarryingFlag` | |
| A11 | Non-Builder teammate | Place and Demolish refused `NoPermission`; doors/ammo loading follow base Access rules | |
| A12 | `MaxPiecesPerBase` | On reaching 400 pieces -> `LimitReached` | |
| A13 | Make Windows, Doors, Fences, Ladder available in Access/Defense tabs | Correct tab, costs, names, descriptions, no missing Locale text (id + en) | |

### B. Stairs / Ramp / Ladder traversal
| # | Check | Expected | Result |
|---|---|---|---|
| B1 | Place Stairs on lower cell facing landing cell | Needs `Floor` layer L+1 in neighbor cell in the chosen Dir; otherwise `NeedUpperFloor`; if landing edge has a wall/door/window/fence -> `Blocked`; Q/E rotates ghost + preview | |
| B2 | Template orientation | Stairs mesh low end at the back (`-Z` relative to `Dir`? model should rise toward the landing cell / `Dir 0 = +Z`), steps climb to the landing floor; WalkCollider matches mesh | |
| B3 | Walk up and down the Stairs | Character smoothly climbs from ground to layer 1 and back at normal walk speed; no snag on steps; invisible collider blocks walking underneath (under-stair space solid — note if undesirable) | |
| B4 | Place a Wall/Door/Window/Fence on a Stair landing edge | Refused `Blocked` while Stairs exists (server and client ghost); after Stairs demolished, edge becomes buildable | |
| B5 | Ramp placement / orientation | Template scaled to 8-stud rise (height x2, length stays one cell) matches collider/landing; Ramp walk collider visible if graybox, template mesh if installed | |
| B6 | Walk up/down Ramp and Stairs with multiple avatars | R15 default + any larger avatar can climb; no fall-through at the seam between ramp top and landing Floor | |
| B7 | Try placing Stairs/Ramp in a cell that already has Floor layer L+1 or a Roof on layer L | Refused `Blocked` (stairwell stays open) | |
| B8 | Ladder between Foundation and layer-1 Floor | Placed on edge beside a Foundation and an upper Floor; visual mesh is non-collidable, invisible TrussPart `Climb` is climbable from both sides/directions; climb to layer 1 and back | |
| B9 | Ladder without upper floor | Refused `NeedUpperFloor`; on top layer `TooHigh` | |
| B10 | Stairs/Ramp traversal from both directions | Walk up from ground and walk off landing toward stairs/ramp; no orphan collision after demolish | |

### C. Support / collapse / demolish
| # | Check | Expected | Result |
|---|---|---|---|
| C1 | Demolish a Wall carrying a Floor | Floor (and anything above/on it) collapses with `Collapsed` toast; no floating pieces or colliders | |
| C2 | Demolish lower Floor under layer-2 Floor | Layer-2 Floor and everything above collapses (new rule: Floor L>=2 requires Floor L-1) | |
| C3 | Demolish Foundation (or destroy it during raid) | Every Floor/Edge/Roof/Fixture/Stairs piece on that cell cascades; nothing orphaned | |
| C4 | Demolish landing Floor of Stairs/Ramp | Stairs/Ramp collapses | |
| C5 | Demolish Ladder's upper Floor | Ladder collapses | |
| C6 | Demolish Watchtower / Fixture support | Correct cascade; Floors/Roofs supported elsewhere stay standing | |
| C7 | Demolish refund | Refund fraction of actually paid cost (check after class BuildCostReduction discount: refunds paid amount) | |
| C8 | Destroy with Raid damage (`DamagePiece` via stalkers) | Piece takes damage only in Raid Active; destruction cascades; `PieceStateChanged` toasts | |
| C9 | Base Released / claimed again | Pieces decay 25% max HP; new owner adopts standing pieces inside claim radius; attrs BaseId/OwnerGroupId update | |
| C10 | Demolish door open / stairs under player | No leftover ProximityPrompt, highlight or collider; `CollectionService` tag removed | |

### D. Defense: Turret, SpikeTrap, TorchPost, Watchtower
| # | Check | Expected | Result |
|---|---|---|---|
| D1 | Turret placement + Q/E direction | Barrel/template points along `Dir`; ghost box matches; template is rotated 180° in code (check barrel faces target, not away) | |
| D2 | Load arrows via Turret prompt | Prompt text localized (`Isi amunisi panah` / `Load arrows`); loads up to `MaxAmmo` from bag Arrows; Ammo attribute/model updated; toast `Amunisi turret diisi.`; no Arrows -> `MissingMaterials`; full -> `AmmoFull`; too far -> `TooFar`; non-Access -> `NoPermission` | |
| D3 | Turret with 0 ammo during Raid Active | No shots, no tracer, no damage; head may track | |
| D4 | Turret loaded during Day / Night Preparation | Does NOT fire (ActiveOnlyDuringRaid) | |
| D5 | Turret during Raid Active with loaded ammo and hostile monster in range + LOS | Fires at `Cooldown`; one Arrow consumed per accepted shot; tracer from muzzle to monster; head turns toward target; monster takes configured damage; never targets players/wildlife/fled spectators | |
| D6 | Turret LOS | Own model never blocks its shot (`Sight.ClearIgnoring` test: put a small part/wall? Own turret sits inside model); a wall between turret and monster blocks the shot until monster comes around/breaches | |
| D7 | SpikeTrap | Monsters on the trap's own floor take damage with cooldown; monsters on the storey below/above are NOT hit; players/wildlife are never hurt; trap needs support to stay | |
| D8 | TorchPost light | Glow Neon + PointLight; night stalkers avoid lit area around TorchPost (MonsterService light cache within `CacheSeconds`); destroying torch removes protection after cache refresh; no light after wipe | |
| D9 | Watchtower | Needs Foundation; blocks Floor 1..2, Roof 0..1, Fixture 1..2 in its cell; cannot be built on upper floor / in blocked cell; same permissions/cost/HP/demolish rules; check tower mesh doesn't visually clip surrounding tiles | |
| D10 | Simultaneous defense during raid | Turret/trap ticks 5 Hz (`TickSeconds 0.2`) without errors in output; `DefenseService.Reset` on wipe clears states; performance with several turrets/traps | |

### E. UI / input / mobile / cleanup
| # | Check | Expected | Result |
|---|---|---|---|
| E1 | Build panel layout (PC) | Tabs, scroll, status line, hint, toasts readable; no overlapping buttons; V toggles, E/Q rotates, click places | |
| E2 | Touch / mobile | Panel usable on phone/tablet (fixed-size panel not yet mobile-audited); touch tap places, Q/E only keyboard unless on-screen? Note any missing touch rotate control | |
| E3 | Click on UI does not place/demolish | GUI clicks are processed and do not trigger world placement | |
| E4 | Left-click combat vs build mode | While build mode active, CombatHUD attack click is suppressed; closing build mode restores combat click | |
| E5 | Ghost skips walls/roofs | Aiming at a wall/roof with Floor selected reaches the floor behind it (up to 10 skips); no ghost if nothing valid hit | |
| E6 | Language switch (id / en) | All new strings translated in both Locale tables; no raw keys shown | |
| E7 | Session end / wipe | All pieces removed, `Workspace/Runtime/Structures` gone, build mode off, tags/prompts cleaned, `DefenseService` state cleared, MonsterService torches cleared | |
| E8 | Performance | Record Play mode stats with a dense 2-storey base: Instance count under `Runtime/Structures`, Heartbeat/Render ms (`TelemetryService` log or MicroProfiler), server tick error count = 0 | |

## Known notes / placeholders to verify or tune

- **Template orientation**: `Stairs`/`Ramp` templates are authored to rise toward Roblox `+Z` (matches `Dir 0` and the smooth `WalkCollider`); `Turret` template barrel faces `-Z`, so `BuildingService` rotates it 180° at placement. If the Studio import yaw differs, set `Yaw` in `PropModelInstaller` for that asset and reinstall; do not change gameplay `Dir` conventions.
- **Ramp scaling**: template wedge is 4 studs high, 8 long; `scaleTemplateY(clone, 2)` doubles only Y (mesh rails may look slightly stretched). Verify visually.
- **Stairs/Ramp template collision**: all template parts are set non-collidable; an invisible smooth `WalkCollider` (visible for graybox ramp) carries the character. Stairs mesh stays a visual; check no foot snag or floating seam at the landing.
- **Floor template**: clones `Foundation` scaled to `FloorThickness` (0.8). If a dedicated `Floor` template is added later it is used automatically.
- **Watchtower** is a 20-stud decorative/defensive tower occupying its cell layers; it does not create walkable interior floors or a special climb path yet.
- **StorageChest** is intentionally not a piece until `StorageService` exists. Repair tool/remote is still deferred (M7 note).
- **Turret balance**: all defense numbers are `[PROPOSED]`; first Studio pass should record damage/cooldown/range/ammo feel and whether turrets should be capped per base.
- **Trap** only affects hostile `Kind == "Monster"` entries (never players or wildlife); check whether friendly fire/base raid interplay is needed later.
- **Build panel mobile audit** and touch Q/E rotate remain open (same status as earlier panels).
