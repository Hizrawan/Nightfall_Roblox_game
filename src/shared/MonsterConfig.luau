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

-- AnimationIds of a rig that has real joints (Motor6D; see tools/MonsterRigInstaller). Every id
-- left at 0 means "not authored yet": MonsterAnim then falls back to the procedural clone, so a
-- monster is never invisible or frozen just because its animations are missing.
export type MonsterAnimations = {
	Idle: number,
	Walk: number,
	Attack: number,
	Hurt: number,
	Death: number,
}

export type MonsterDef = {
	Id: string,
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
		AttackRange = 4.5,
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
		Zones = {
			Forest = 1,
			Beach = 0.5,
			RockyHighlands = 0.55,
			Ruins = 0.7,
			Shipwreck = 0.55,
			ExtractionPoint = 0.35,
			CapturePoint = 0.3,
			GatheringPoint = 0.15,
		},
		Drops = { { ItemId = "Food", Min = 2, Max = 3, Chance = 1 } },
		-- PLACEHOLDER: fill with uploaded AnimationIds once the rig is skinned (docs/MONSTER_ANIMATIONS.md).
		Animations = { Idle = 0, Walk = 0, Attack = 0, Hurt = 0, Death = 0 },
		Size = Vector3.new(2.4, 2.2, 4),
		Color = Color3.fromRGB(110, 78, 52),
		Material = Enum.Material.Fabric,
		AccentColor = Color3.fromRGB(230, 200, 190),
		AgentRadius = 2,
		AgentHeight = 3,
		AgentCanJump = true,
	},
	NightStalker = {
		Id = "NightStalker",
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
		-- Everywhere except the safe Gathering Point: stalkers hunt across the whole island.
		Zones = {
			Forest = 1,
			RockyHighlands = 1,
			Beach = 0.7,
			Ruins = 0.9,
			Shipwreck = 0.8,
			ExtractionPoint = 0.6,
			CapturePoint = 0.5,
		},
		Drops = {},
		-- PLACEHOLDER: fill with uploaded AnimationIds once the rig is skinned (docs/MONSTER_ANIMATIONS.md).
		Animations = { Idle = 0, Walk = 0, Attack = 0, Hurt = 0, Death = 0 },
		Size = Vector3.new(2.2, 5, 1.6),
		Color = Color3.fromRGB(28, 26, 38),
		Material = Enum.Material.Slate,
		AccentColor = Color3.fromRGB(255, 60, 60),
		AgentRadius = 2,
		AgentHeight = 5,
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
