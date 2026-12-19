# Kenney animations — what we use, what we skip, and how they are wired

Source: `assets/Animation/*.fbx` (the same files exist again in
`assets/Animated Characters Bundle/Animations/` — duplicate copies of one pack; keep either).
The `Animated Characters Survivors / Protagonists / Retro` packs each add only
`idle/jump/run` on the same rig family.

## The catch first

These FBXs do **not** animate a Roblox character as-is. Verified in Blender (5.3, headless):
each file contains one armature named `Root` with Kenney's own IK bone names
(`Hips, Spine, Chest, UpperChest, Neck, Head, LeftArm, LeftForeArm, ...`) plus one action.
Roblox R15/R6 rigs use different joints (`LowerTorso, UpperTorso, LeftUpperArm, ...`), so each
used clip was **retargeted onto an R15 rig and uploaded as a Roblox Animation** (ids below).
`src/shared/KenneyAnimConfig.luau` holds one entry per clip; `CombatAnim.playKenney` plays it
through the Animator at Action priority, time-stretched to the exact frame the server resolved
the action, falling back to the procedural poses if the id is empty or the character is R6
(the uploaded clips are R15 KeyframeSequences).

Durations were measured from the FBX actions in Blender (frame range / 30 fps).

## Used (retargeted R15, uploaded, wired in KenneyAnimConfig)

| File | Duration | Asset id | Plays for |
|---|---|---|---|
| `attack.fbx` | 1.00 s | `102868345085135` | Melee swings with a weapon (Slash/Chop/Mine/Thrust) |
| `punch.fbx` | 0.80 s | `76514795693997` | Bare-fist swings |
| `shoot.fbx` | 1.07 s | `138740351604874` | HuntingBow release (Draw style) |
| `death.fbx` | 0.73 s | `84241443149958` | Player death |
| `interactStanding.fbx` | 1.07 s | `130879134305543` | Interact + Extraction terminal actions |
| `interactGround.fbx` | 2.03 s | `81358344845301` | Bare-hand gathering + loot pickup (bent down; tool gathering keeps the Chop/Mine poses so the held tool stays aligned) |

Uploaded as `Nightfall_Kenney_<Clip>` Animation assets (owner user 11577025626) through
Studio's `AssetService:CreateAssetAsync` from `KeyframeSequence`s.

## Not used, on purpose

| File | Duration | Why not |
|---|---|---|
| `idle.fbx`, `walk.fbx`, `run.fbx`, `jump.fbx` | 1.07 / 1.07 / 0.53 / 0.40 s | Roblox's default `Animate` locomotion already covers these and scales with WalkSpeed/sprint. Replacing the core locomotion set risks foot-sliding and breaks every tool-carry blend; revisit only if a custom character rig is adopted. |
| `crouch.fbx`, `crouchIdle.fbx`, `crouchWalk.fbx` | 0.33 / 0.80 / 1.07 s | The game has no crouch/stealth mechanic. |
| `kick.fbx` | 0.80 s | No kick attack exists (melee is punch/weapon swings); candidate if a kick is ever added. |
| `racingIdle.fbx`, `racingLeft.fbx`, `racingRight.fbx` | 1.07 / 0.53 / 0.53 s | Driving poses; the game has no vehicles. |

## How the clips were retargeted (reproducible)

1. In Blender, open `assets/Animation/Source/<name>.blend`, sample every frame at 30 fps
   (`0..action_end`; the .blend's scene fps may say 24 but Kenney's action timing is 30 fps).
   For each mapped Kenney bone take the world rotation `R0` at rest (`bone.matrix_local`) and
   `R(t)` at each frame (`pose_bone.matrix`) in Roblox axes (X right, Y up, Z back).
2. Map joints: `Hips`→`LowerTorso`, `UpperChest`→`UpperTorso`, `Head`→`Head`,
   `Left/RightArm`→`Left/RightUpperArm`, `Left/RightForeArm`→`Left/RightLowerArm`,
   `Left/RightHand`→`Left/RightHand`, `Left/RightUpLeg`→`Left/RightUpperLeg`,
   `Left/RightLeg`→`Left/RightLowerLeg`, `Left/RightFoot`→`Left/RightFoot`.
3. Retarget each part as `Q(t) = R(t)·R0⁻¹·C0`. `C0` is a constant rest alignment built from
   the R15 rest limb direction and the Kenney rest limb direction plus a secondary front/up
   axis, so the Kenney T-pose maps to the R15 T-pose and limb world directions match exactly
   (`max_dir_error = 0` over every sampled frame).
4. Pose `Motor6D.Transform` per joint = `Q_parent⁻¹·Q_child` (pure rotation); the root joint
   `LowerTorso` also carries root motion from the Kenney `Hips` head displacement converted
   to Roblox axes and scaled by `2.0 / rest_hip_height` (≈1.61, R15 hip joint height).
5. Bake one linear keyframe per source frame (30 fps) into a `KeyframeSequence` with a
   `HumanoidRootPart` root pose (weight 0, identity) and 15 R15 part poses, Priority Action,
   Loop false. Uploaded via `AssetService:CreateAssetAsync(kfs, Enum.AssetType.Animation,
   {CreatorId=11577025626, CreatorType=User})` in Studio Edit mode (no API key needed) — a
   first request can time out, retry succeeds. The returned id is pasted into `AnimationId` in
   `KenneyAnimConfig.luau`.

**Studio Play check (19 Dec 2026, place v198):** all six uploaded assets resolve through
`AnimationClipProvider:GetAnimationClipAsync` with their measured lengths; a weapon swing plays
`Kenney_Attack` (Action priority, weight 1) and a bow shot plays `Kenney_Shoot`. The first
upload needed a couple of retries before Roblox finished processing the asset (a fresh upload
can briefly report length 0), then behaved normally.

## Future clips

Same recipe; if an R6 variant is ever wanted, bake R6 KeyframeSequences with the R6 joint
names/C0 rotations from `make-anim/kit/rigs.py` and pick by `rigNameOf` in `playKenney`.
Priority order for extra clips: `kick` (needs a kick attack), then `interactGround` updates.
