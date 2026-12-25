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
	Fly: number?, -- loop while the boss is on its way (attribute Flying)
	TakeOff: number?,
	Land: number?, -- also the entrance, followed by Roar
	Roar: number?,
	Hurt: number,
	Death: number,
}

-- Area attack: a telegraphed blow that hits every player around the monster.
export type SlamSpec = {
	Radius: number, -- studs from the root, all around (0 = only Front)
	Front: { Range: number, Degrees: number }?, -- also everything in this cone in front of it
	Ticks: number?, -- how often it hits (default 1), Damage and Push are per hit
	TickSeconds: number?,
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
	Element: string?, -- "Fire" | "Earth" | "Wind" | "Water": the effects in shared/DragonFx (dragons)
	EntranceSeconds: number?, -- it lands and roars this long before it moves
	CorpseSeconds: number?, -- instead of GameConfig.Monsters.CorpseSeconds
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
	Reward: { Weapon: string, Trophy: string }?, -- boss: one of the two for every allied player, no loot bag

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

-- The four dragons share one skeleton, so one set of clips (src/tools/MonsterClips/Dragon.json, docs/BOSS_MONSTERS.md);
-- only the area attack has its own clip per element. All numbers PROPOSED.
local DRAGON_CLIPS = {
	Idle = 133722865872880,
	Walk = 77644728210681,
	Run = 81496740557941,
	Fly = 138746494025421,
	TakeOff = 100974227282288,
	Land = 85619344611601,
	Roar = 97380853124690,
	Attack = 120938853955347, -- Attack1_Claw
	Hurt = 74451041236811,
	Death = 124852469111131,
}

-- The model is 42 studs long. At this scale it is 69: twice the Alpha Beast. The reach of its attacks grows with the body
-- (the numbers in DEFS are for scale 1), and so do the effects (client DragonFx).
local DRAGON_SCALE = 1.62
local function scaled(studs: number): number
	return math.floor(studs * DRAGON_SCALE + 0.5)
end

-- One of the two for every allied player, shared like the Alpha Beast's (LootMath.SplitReward).
local DRAGON_REWARDS = {
	Fire = { Weapon = "EmberBlade", Trophy = "EmberScale" },
	Water = { Weapon = "WaveTrident", Trophy = "DragonPearl" },
	Earth = { Weapon = "QuakeHammer", Trophy = "StoneCore" },
	Wind = { Weapon = "StormBow", Trophy = "StormFeather" },
} :: { [string]: { Weapon: string, Trophy: string } }

local function dragon(
	element: string,
	speed: number,
	slam: SlamSpec,
	slamClip: number,
	color: Color3,
	glow: Color3
): MonsterDef
	local animations: any = table.clone(DRAGON_CLIPS)
	animations.Slam = slamClip
	local area = table.clone(slam)
	area.Radius = scaled(slam.Radius)
	local front = slam.Front
	if front then
		area.Front = { Range = scaled(front.Range), Degrees = front.Degrees }
	end
	return {
		Id = element .. "Dragon",
		Element = element,
		Boss = true,
		Scale = DRAGON_SCALE,
		SeeksUnseen = true,
		StaggerImmune = true,
		Kind = "Monster",
		Aggression = "Hostile",
		CleaveDegrees = 130,
		Slam = area,
		EntranceSeconds = 4.4, -- Land 1.33 s + Roar 3 s
		CorpseSeconds = 4.5, -- the Death clip takes 2.7 s
		MaxHealth = 1500, -- same rule for every boss: GameConfig.Monsters.Boss
		Damage = 35,
		Speed = speed,
		Detection = 220,
		Leash = 160,
		AttackRange = scaled(18),
		AttackCooldown = 1.6,
		AttackWindup = 0.6, -- the claw lands on frame 18 of Attack1_Claw
		HitRadius = 3,
		ProvokeRadius = 0,
		ReactionTime = 0.6,
		LoseSightSeconds = 15,
		LoseRangeFactor = 1.5,
		SearchSeconds = 6,
		IdleMin = 1,
		IdleMax = 3,
		PatrolRadius = 40,
		RegenFraction = 0,
		AvoidsLight = false,
		Zones = { District = 1, Wild = 1, Arena = 1, Castle = 1, Dock = 1 },
		Reward = DRAGON_REWARDS[element],
		Drops = {},
		Animations = animations,
		Size = Vector3.new(8, 10, 18),
		Color = color,
		Material = Enum.Material.Slate,
		AccentColor = glow,
		AgentRadius = 8,
		AgentHeight = 22,
		AgentCanJump = true,
	}
end

local DEFS: { [string]: MonsterDef } = {
	-- The hit times below follow the Blender clips (30 fps, art/blender/monsters/dragons/README.md).
	FireDragon = dragon("Fire", 22, { -- a stream of fire that sweeps over the ground in front
		Radius = 0,
		Front = { Range = 48, Degrees = 60 },
		Damage = 14,
		Windup = 1.3,
		Ticks = 3,
		TickSeconds = 0.6,
		Recover = 0.9,
		Cooldown = 8,
		SoloCooldown = 14,
		Push = 0,
	}, 78377404159705, Color3.fromRGB(59, 32, 38), Color3.fromRGB(255, 122, 28)),
	EarthDragon = dragon("Earth", 19, { -- a quake around it and a line of rock spikes in front
		Radius = 26,
		Front = { Range = 46, Degrees = 34 },
		Damage = 34,
		Windup = 1.1,
		Recover = 1.6,
		Cooldown = 8,
		SoloCooldown = 14,
		Push = 50,
	}, 96054828231677, Color3.fromRGB(102, 82, 63), Color3.fromRGB(255, 176, 64)),
	WindDragon = dragon("Wind", 26, { -- a tornado around itself
		Radius = 28,
		Damage = 13,
		Windup = 0.85,
		Ticks = 3,
		TickSeconds = 0.6,
		Recover = 1.2,
		Cooldown = 8,
		SoloCooldown = 14,
		Push = 35,
	}, 72879184019161, Color3.fromRGB(88, 90, 136), Color3.fromRGB(140, 255, 240)),
	WaterDragon = dragon("Water", 22, { -- a water jet, then a tidal wave
		Radius = 0,
		Front = { Range = 56, Degrees = 44 },
		Damage = 19,
		Windup = 1.4,
		Ticks = 2,
		TickSeconds = 0.7,
		Recover = 1.3,
		Cooldown = 8,
		SoloCooldown = 14,
		Push = 60,
	}, 123045456667417, Color3.fromRGB(22, 58, 146), Color3.fromRGB(96, 208, 255)),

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
		MaxHealth = 1500, -- the first boss of a match (about 35 full arrows); later ones: GameConfig.Monsters.Boss
		Damage = 35,
		Speed = 22,
		Detection = 220,
		Leash = 160, -- its ground: players farther from its home (the Arena) are left alone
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
		RegenFraction = 0, -- wounds stay: a boss that survives returns with the HP it had left
		AvoidsLight = false,
		Zones = { District = 1, Wild = 1, Arena = 1, Castle = 1, Dock = 1 },
		-- No loot bag: every allied player gets one of these two (LootMath.SplitReward).
		Reward = { Weapon = "AlphaBlade", Trophy = "AlphaFang" },
		Drops = {},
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
