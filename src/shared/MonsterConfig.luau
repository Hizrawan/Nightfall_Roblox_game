--!strict
-- Monster and wildlife data (GDD Bab 11, 24.1). One record per archetype; MonsterService reads
-- everything from here, so adding an archetype (Base Brute, Phase 3) is data plus a model.
-- HP, damage, speed, detection and leash are the GDD 11.1 starting values. Everything else
-- (ranges, timers, drops, zone weights) is PROPOSED and tuned by playtest.
-- Global tunables (budget, spawn rules, tick rate) live in GameConfig.Monsters.

export type Aggression = "Neutral" | "Hostile" | "Territorial"

export type DropSpec = {
	ItemId: string,
	Min: number,
	Max: number,
	Chance: number, -- 0..1
}

-- AnimationIds of a rig that has real joints (Motor6D or Bone; see tools/MonsterRigInstaller). Every id
-- left at 0 means "not authored yet": without Idle, Walk and Run, MonsterAnim falls back to the
-- procedural clone; a missing Idle holds the rest pose, a missing Death plays the procedural fall.
export type MonsterAnimations = {
	Idle: number,
	Walk: number,
	Run: number?, -- at more than a walking pace
	Charge: number?, -- replaces Run while chasing a player
	Attack: number,
	Leap: number?, -- replaces Attack when the monster arrives running
	Slam: number?, -- the area attack (MonsterDef.Slam)
	Hurt: number,
	Death: number,
}

-- Area attack: a telegraphed blow that hits every player around the monster.
export type SlamSpec = {
	Radius: number, -- studs from the root
	Damage: number,
	Windup: number, -- seconds between the warning ring and the hit
	Recover: number, -- seconds after the hit before it moves again
	Cooldown: number, -- with two or more players in reach
	SoloCooldown: number, -- with only one player in reach
	Push: number, -- studs/s players in reach are thrown away with
}

export type MonsterDef = {
	Id: string,
	Boss: boolean?, -- spawned by GameConfig.Monsters.Boss, outside the normal population and budget
	SeeksUnseen: boolean?, -- hunts by radius alone: starts a chase without line of sight
	StaggerImmune: boolean?, -- hits never interrupt its wind-up or push it
	Scale: number?, -- size of the model compared with the template (default 1)
	CleaveDegrees: number?, -- a normal swing hits everybody in this cone, not only the target
	Slam: SlamSpec?,
	HitAndRun: boolean?, -- backs off after a hit and circles until it can strike again
	Kind: "Animal" | "Monster", -- Animal = daytime wildlife, Monster = night monster
	Aggression: Aggression, -- Neutral only fights when provoked or approached too closely

	-- GDD 11.1
	MaxHealth: number,
	Damage: number,
	Speed: number, -- Humanoid.WalkSpeed
	Detection: number, -- studs
	Leash: number, -- studs from home before the monster gives up and returns

	AttackRange: number, -- studs, root to root
	AttackCooldown: number,
	AttackWindup: number, -- seconds between starting a swing and the hit check (lets players dodge)
	HitRadius: number, -- extra reach granted to players hitting this monster's body (studs)
	ProvokeRadius: number, -- Neutral/Territorial: a player this close starts a fight (Territorial needs line of sight)
	EnrageRadius: number?, -- Territorial only: a player this close charges instantly (no Detect wait)
	ReactionTime: number, -- Detect state delay before the first chase step
	LoseSightSeconds: number, -- Chase gives up this long after the target was last seen
	LoseRangeFactor: number, -- Chase also gives up beyond Detection * factor
	SearchSeconds: number,
	IdleMin: number,
	IdleMax: number,
	PatrolRadius: number, -- studs around home
	RegenFraction: number, -- share of max HP regained per second while returning home

	AvoidsLight: boolean, -- GDD 11 [PROPOSED]: will not target players standing in campfire light
	Zones: { [string]: number }, -- WorldConfig zone Kind -> spawn weight (0..1)
	Drops: { DropSpec },

	-- Graybox model used when ServerStorage.MonsterModels has no model named like the Id.
	Size: Vector3,
	Color: Color3,
	Material: Enum.Material,
	AccentColor: Color3?, -- eyes / snout
	AgentRadius: number,
	AgentHeight: number,
	AgentCanJump: boolean,

	-- AnimationIds for a jointed rig; nil or all-zero = procedural fallback (MonsterAnim).
	Animations: MonsterAnimations?,
}

local DEFS: { [string]: MonsterDef } = {
	WildBoar = {
		Id = "WildBoar",
		Kind = "Animal",
		-- Territorial: ignores players at range, but charges the moment it SEES one inside
		-- ProvokeRadius (line of sight required), or instantly inside EnrageRadius. Like a
		-- real territorial boar: approach = charge, and it keeps charging until it loses you.
		Aggression = "Territorial",
		MaxHealth = 60,
		Damage = 12,
		Speed = 16,
		Detection = 32,
		Leash = 90,
		AttackRange = 5.5, -- the snout is ~4.5 studs in front of the root
		AttackCooldown = 1.5,
		AttackWindup = 0.4,
		HitRadius = 1.5,
		ProvokeRadius = 26,
		EnrageRadius = 12,
		ReactionTime = 0.15,
		LoseSightSeconds = 5,
		LoseRangeFactor = 1.6,
		SearchSeconds = 5,
		IdleMin = 3,
		IdleMax = 8,
		PatrolRadius = 20,
		RegenFraction = 0.05,
		AvoidsLight = false,
		-- Spread across the island: densest in the Forest, present nearly everywhere else.
		Zones = { District = 0.7, Wild = 1, Arena = 0.3, Castle = 0.4, Dock = 0.3 },
		Drops = {
			{ ItemId = "Food", Min = 2, Max = 3, Chance = 1 },
			{ ItemId = "Hide", Min = 1, Max = 2, Chance = 1 },
		},
		-- Clips: src/tools/MonsterClips/WildBoar.json (docs/MONSTER_RIGS.md).
		Animations = {
			Idle = 111780662146717,
			Walk = 88999517330561,
			Run = 87585000703248,
			Charge = 94308030182954,
			Attack = 84696875916758,
			Hurt = 85770939368040,
			Death = 74454433434270,
		},
		Size = Vector3.new(2.4, 2.2, 4),
		Color = Color3.fromRGB(110, 78, 52),
		Material = Enum.Material.Fabric,
		AccentColor = Color3.fromRGB(230, 200, 190),
		AgentRadius = 2,
		AgentHeight = 3,
		AgentCanJump = true,
	},
	-- Common night monster (replaced the Night Stalker, same GDD 11.1 numbers).
	FeralLynx = {
		Id = "FeralLynx",
		HitAndRun = true,
		Kind = "Monster",
		Aggression = "Hostile",
		MaxHealth = 120,
		Damage = 18,
		Speed = 20,
		Detection = 70,
		Leash = 150,
		AttackRange = 5.5,
		AttackCooldown = 1.2,
		AttackWindup = 0.35,
		HitRadius = 1.2,
		ProvokeRadius = 0,
		ReactionTime = 0.5,
		LoseSightSeconds = 4,
		LoseRangeFactor = 1.4,
		SearchSeconds = 6,
		IdleMin = 1,
		IdleMax = 3,
		PatrolRadius = 25,
		RegenFraction = 0.05,
		AvoidsLight = true,
		-- Everywhere except the safe Gathering Point: lynxes hunt across the whole island.
		Zones = { District = 0.7, Wild = 1, Arena = 0.8, Castle = 0.8, Dock = 0.6 },
		Drops = {
			{ ItemId = "Food", Min = 1, Max = 2, Chance = 0.6 },
			{ ItemId = "Hide", Min = 1, Max = 1, Chance = 0.6 },
		},
		-- Clips: src/tools/MonsterClips/FeralLynx.json (docs/MONSTER_RIGS.md).
		Animations = {
			Idle = 100185550803940,
			Walk = 93648250174376,
			Run = 115547696610638,
			Attack = 110149870091085,
			Leap = 90327267624703,
			Hurt = 83656174746094,
			Death = 111264923395778,
		},
		Size = Vector3.new(2.2, 3.4, 5),
		Color = Color3.fromRGB(192, 138, 82),
		Material = Enum.Material.Fabric,
		AccentColor = Color3.fromRGB(255, 194, 26),
		AgentRadius = 2,
		AgentHeight = 4,
		AgentCanJump = true,
	},
	-- Common night monster next to the lynx: weaker and slower, but its spear reaches farther. PROPOSED.
	Goblin = {
		Id = "Goblin",
		Kind = "Monster",
		Aggression = "Hostile",
		MaxHealth = 90,
		Damage = 15,
		Speed = 18,
		Detection = 65,
		Leash = 150,
		AttackRange = 6.5,
		AttackCooldown = 1.4,
		AttackWindup = 0.4,
		HitRadius = 1.2,
		ProvokeRadius = 0,
		ReactionTime = 0.5,
		LoseSightSeconds = 4,
		LoseRangeFactor = 1.4,
		SearchSeconds = 6,
		IdleMin = 1,
		IdleMax = 3,
		PatrolRadius = 25,
		RegenFraction = 0.05,
		AvoidsLight = true,
		-- Everywhere except the safe Gathering Point: goblins hunt across the whole island.
		Zones = { District = 0.7, Wild = 1, Arena = 0.8, Castle = 0.8, Dock = 0.6 },
		-- Goblins carry what they stole: every tool level can drop, higher levels rarely.
		Drops = {
			{ ItemId = "Arrow", Min = 2, Max = 5, Chance = 0.35 },
			{ ItemId = "Scrap", Min = 1, Max = 2, Chance = 0.35 },
			{ ItemId = "WoodenSpear", Min = 1, Max = 1, Chance = 0.1 },
			{ ItemId = "WoodAxe", Min = 1, Max = 1, Chance = 0.08 },
			{ ItemId = "WoodPickaxe", Min = 1, Max = 1, Chance = 0.08 },
			{ ItemId = "WoodArmor", Min = 1, Max = 1, Chance = 0.06 },
			{ ItemId = "StoneAxe", Min = 1, Max = 1, Chance = 0.05 },
			{ ItemId = "StonePickaxe", Min = 1, Max = 1, Chance = 0.05 },
			{ ItemId = "IronAxe", Min = 1, Max = 1, Chance = 0.015 },
			{ ItemId = "IronPickaxe", Min = 1, Max = 1, Chance = 0.015 },
		},
		-- Clips: src/tools/MonsterClips/Goblin.json (docs/MONSTER_RIGS.md).
		Animations = {
			Idle = 86015365640680,
			Walk = 100471883063944,
			Run = 115720567180788,
			Attack = 75613297907402,
			Hurt = 74489316679681,
			Death = 126731760545625,
		},
		Size = Vector3.new(2, 4.4, 1.6),
		Color = Color3.fromRGB(124, 148, 72),
		Material = Enum.Material.Fabric,
		AccentColor = Color3.fromRGB(255, 106, 20),
		AgentRadius = 2,
		AgentHeight = 5,
		AgentCanJump = true,
	},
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
	-- First boss: skinned (Bone) rig in ServerStorage.MonsterModels, ~23 studs long / 11 tall.
	-- When it appears is GameConfig.Monsters.Boss. All numbers PROPOSED.
	AlphaBeast = {
		Id = "AlphaBeast",
		Boss = true,
		SeeksUnseen = true,
		StaggerImmune = true,
		Kind = "Monster",
		Aggression = "Hostile",
		Scale = 1.5, -- ~34 studs long / 16 tall
		CleaveDegrees = 130,
		Slam = {
			Radius = 26,
			Damage = 30,
			Windup = 1.1, -- the paws land at 1.1 s in AlphaBeast_Slam
			Recover = 0.6,
			Cooldown = 8,
			SoloCooldown = 14,
			Push = 55,
		},
		MaxHealth = 2500, -- for one player; Boss.HealthPerExtraPlayer scales it
		Damage = 35,
		Speed = 22,
		Detection = 220,
		Leash = 500,
		AttackRange = 18, -- root to root: the muzzle is already ~12 studs in front of the root
		AttackCooldown = 1.4,
		AttackWindup = 0.6, -- the paw lands at 0.53-0.67 s in AlphaBeast_AttackSwipe
		HitRadius = 3, -- on top of the distance to its body box
		ProvokeRadius = 0,
		ReactionTime = 0.6,
		LoseSightSeconds = 15,
		LoseRangeFactor = 1.5,
		SearchSeconds = 6,
		IdleMin = 1,
		IdleMax = 3,
		PatrolRadius = 40,
		RegenFraction = 0.02,
		AvoidsLight = false,
		Zones = { District = 1, Wild = 1, Arena = 1, Castle = 1, Dock = 1 },
		Drops = {
			{ ItemId = "Food", Min = 6, Max = 10, Chance = 1 },
			{ ItemId = "Scrap", Min = 8, Max = 12, Chance = 1 },
			{ ItemId = "Hide", Min = 6, Max = 8, Chance = 1 },
			{ ItemId = "MedicalSupply", Min = 2, Max = 3, Chance = 1 },
			{ ItemId = "IronArmor", Min = 1, Max = 1, Chance = 0.5 },
			{ ItemId = "IronAxe", Min = 1, Max = 1, Chance = 0.6 },
			{ ItemId = "IronPickaxe", Min = 1, Max = 1, Chance = 0.6 },
			{ ItemId = "Machete", Min = 1, Max = 1, Chance = 0.5 },
			{ ItemId = "Arrow", Min = 10, Max = 20, Chance = 1 },
		},
		-- Sources: ServerStorage.AlphaBeast_Animations and src/tools/MonsterClips/AlphaBeast.json.
		Animations = {
			Idle = 71961530845435,
			Walk = 0, -- the Run clip, slowed down
			Run = 117353288508427,
			Attack = 109193600919468, -- AlphaBeast_AttackSwipe
			Slam = 115959599999829,
			Hurt = 140164854122020,
			Death = 75685433766941,
		},
		Size = Vector3.new(7, 7, 14),
		Color = Color3.fromRGB(60, 52, 58),
		Material = Enum.Material.Slate,
		AccentColor = Color3.fromRGB(255, 60, 60),
		AgentRadius = 6,
		AgentHeight = 14,
		AgentCanJump = true,
	},
}

for _, def in DEFS do
	table.freeze(def.Zones)
	for _, drop in def.Drops do
		table.freeze(drop)
	end
	table.freeze(def.Drops)
	table.freeze(def)
end
table.freeze(DEFS)

local MonsterConfig = {}

MonsterConfig.Defs = DEFS

function MonsterConfig.Get(id: string): MonsterDef?
	return DEFS[id]
end

return MonsterConfig
