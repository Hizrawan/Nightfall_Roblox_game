# Raptor Lizard: removed from the active monsters

To use it, put these back and add it to `Population.HostileMix` or to `Monsters.Boss.Roster` (see `docs/RAPTOR_LIZARD.md`, `docs/BOSS_MONSTERS.md`).

```lua
-- MonsterConfig, DEFS
	-- RAX Raptor Lizard: skinned Blender rig (docs/RAPTOR_LIZARD.md), ~25 studs long / 15 tall.
	-- Not part of populate() yet (see GameConfig.Monsters.Population.HostileMix); spawn
	-- it on purpose in Studio via the debug spawn helper (docs/RAPTOR_LIZARD.md), or add it to the
	-- population mix when tuned.
	RaptorLizard = {
		Id = "RaptorLizard",
		Kind = "Monster",
		Aggression = "Hostile",
		MaxHealth = 240,
		Damage = 26,
		Speed = 24,
		Detection = 85,
		Leash = 170,
		AttackRange = 10,
		AttackCooldown = 1.6,
		AttackWindup = 0.55,
		HitRadius = 4,
		ProvokeRadius = 0,
		ReactionTime = 0.45,
		LoseSightSeconds = 5,
		LoseRangeFactor = 1.5,
		SearchSeconds = 7,
		IdleMin = 2,
		IdleMax = 5,
		PatrolRadius = 30,
		RegenFraction = 0.05,
		AvoidsLight = false,
		Zones = { District = 0.6, Wild = 0.9, Arena = 0.4, Castle = 0.7, Dock = 0.3 },
		Drops = { { ItemId = "Food", Min = 3, Max = 5, Chance = 1 } },
		-- PLACEHOLDER: upload the 12 clips in RaptorLizard.fbx and fill the ids (docs/RAPTOR_LIZARD.md).
		Animations = { Idle = 0, Walk = 0, Attack = 0, Hurt = 0, Death = 0 },
		Size = Vector3.new(7.4, 14.9, 24.9),
		Color = Color3.fromRGB(72, 78, 88),
		Material = Enum.Material.Slate,
		AccentColor = Color3.fromRGB(176, 36, 44),
		AgentRadius = 4,
		AgentHeight = 15,
		AgentCanJump = true,
	},
-- SoundConfig, next to the other monsters
	RaptorLizard = { Attack = sound(9125473031, 1.3), Death = sound(9125478389, 1.8, 0.08) },
-- GameConfig.Raid.BreachDamage
RaptorLizard = 16
-- Locale: Indonesian, English
["monster.RaptorLizard"] = "Kadal Raptor",
["monster.RaptorLizard"] = "Raptor Lizard",
```
