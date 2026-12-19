--!strict
-- Resource node data (GDD Bab 6.3, 24.1 "Resource drop: per node/tier"). This is the derived
-- config module the GDD allows next to GameConfig: it holds the tables keyed by node type,
-- which need explicit types. Scalar tunables (cooldowns, distances, caps) stay in
-- GameConfig.Resources. All values are PROPOSED and tuned by playtest.

local MINUTE = 60

export type NodeSpec = {
	NodeType: string,
	ItemId: string, -- item granted per hit
	MaxHealth: number,
	BaseYield: number, -- items per hit before the tool tier multiplier
	ToolClass: string?, -- nil = bare hands allowed; otherwise the matching tool must be HELD (ResourceService)
	MinTier: number, -- minimum tool tier of the HELD tool; 0 = any tier of that class works
	Respawn: number, -- seconds, before jitter (GDD: tree 5, rock 7, bush 3 min)
}

export type TierSpec = {
	Power: number, -- node health removed per hit
	YieldMultiplier: number,
}

local NODES: { [string]: NodeSpec } = {
	-- ToolClass nodes (Tree, Rock, ScrapPile) need the matching tool HELD in the hand; MinTier 0
	-- only means any tier of that class counts. The first Wood / Stone therefore comes from
	-- GameConfig.StarterKit (otherwise the StoneAxe / StonePickaxe recipes would deadlock).
	Tree = {
		NodeType = "Tree",
		ItemId = "Wood",
		MaxHealth = 100,
		BaseYield = 2,
		ToolClass = "Axe",
		MinTier = 0,
		Respawn = 5 * MINUTE,
	},
	Rock = {
		NodeType = "Rock",
		ItemId = "Stone",
		MaxHealth = 120,
		BaseYield = 2,
		ToolClass = "Pickaxe",
		MinTier = 0,
		Respawn = 7 * MINUTE,
	},
	Bush = {
		NodeType = "Bush",
		ItemId = "Fiber",
		MaxHealth = 40,
		BaseYield = 2,
		ToolClass = nil,
		MinTier = 0,
		Respawn = 3 * MINUTE,
	},
	-- GDD 6.3 lists only Fiber and Water for bare hands; picking fruit (6.2 "buah") by hand is
	-- an addition so Food exists before hunting lands. Set ToolClass to restrict it.
	BerryBush = {
		NodeType = "BerryBush",
		ItemId = "Food",
		MaxHealth = 40,
		BaseYield = 1,
		ToolClass = nil,
		MinTier = 0,
		Respawn = 3 * MINUTE,
	},
	ScrapPile = {
		NodeType = "ScrapPile",
		ItemId = "Scrap",
		MaxHealth = 80,
		BaseYield = 1,
		ToolClass = "Pickaxe",
		-- Lv2 gate: Scrap is the metal for the Lv3 Iron tools, so it first needs a Stone
		-- Pickaxe held. That closes the loop Wood (Lv1) -> Stone (Lv2) -> Scrap -> Iron (Lv3).
		MinTier = 2,
		Respawn = 5 * MINUTE,
	},
	FuelDrum = {
		NodeType = "FuelDrum",
		ItemId = "Fuel",
		MaxHealth = 60,
		BaseYield = 1,
		ToolClass = nil,
		MinTier = 0,
		Respawn = 7 * MINUTE,
	},
	RadioCrate = {
		NodeType = "RadioCrate",
		ItemId = "RadioPart",
		MaxHealth = 60,
		BaseYield = 1,
		ToolClass = nil,
		MinTier = 0,
		Respawn = 7 * MINUTE,
	},
	MedCrate = {
		NodeType = "MedCrate",
		ItemId = "MedicalSupply",
		MaxHealth = 60,
		BaseYield = 1,
		ToolClass = nil,
		MinTier = 0,
		Respawn = 7 * MINUTE,
	},
	WaterSpring = {
		NodeType = "WaterSpring",
		ItemId = "Water",
		MaxHealth = 60,
		BaseYield = 1,
		ToolClass = nil,
		MinTier = 0,
		Respawn = 2 * MINUTE,
	},
}

-- Tier 0 is bare hands. Higher tier = fewer hits and more items per hit (GDD 6.3).
-- Lv1 Wood (1.5x), Lv2 Stone/Rock (2x), Lv3 Iron/Metal (2.75x) -- all PROPOSED.
local TIERS: { [number]: TierSpec } = {
	[0] = { Power = 20, YieldMultiplier = 1 },
	[1] = { Power = 25, YieldMultiplier = 1.5 },
	[2] = { Power = 35, YieldMultiplier = 2 },
	[3] = { Power = 50, YieldMultiplier = 2.75 },
}

-- Nodes spawned per zone id when a session starts. The count is also the active cap for the
-- zone: depleted nodes respawn in place, so the world never grows past it (GDD 6.3).
local ZONE_NODES: { [string]: { [string]: number } } = {
	Beach = { Bush = 8, WaterSpring = 4, ScrapPile = 6 },
	Forest = { Tree = 40, Bush = 15, BerryBush = 12 },
	RockyHighlands = { Rock = 30, ScrapPile = 8 },
	Shipwreck = { ScrapPile = 10, FuelDrum = 8 },
	Ruins = { RadioCrate = 6, MedCrate = 6 }, -- Phase 2 zone: only spawns if the graybox includes it
}

for _, spec in NODES do
	table.freeze(spec)
end
for _, tier in TIERS do
	table.freeze(tier)
end
for _, counts in ZONE_NODES do
	table.freeze(counts)
end
table.freeze(NODES)
table.freeze(TIERS)
table.freeze(ZONE_NODES)

local ResourceConfig = {}

ResourceConfig.Nodes = NODES
ResourceConfig.Tiers = TIERS
ResourceConfig.ZoneNodes = ZONE_NODES

function ResourceConfig.GetNode(nodeType: string): NodeSpec?
	return NODES[nodeType]
end

function ResourceConfig.GetTier(tier: number): TierSpec?
	return TIERS[tier]
end

return ResourceConfig
