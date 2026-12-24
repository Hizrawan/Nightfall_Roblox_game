--!strict
-- Resource node data (GDD Bab 6.3, 24.1 "Resource drop: per node/tier"). This is the derived
-- config module the GDD allows next to GameConfig: it holds the tables keyed by node type,
-- which need explicit types. Scalar tunables (cooldowns, distances, caps) stay in
-- GameConfig.Resources. All values are PROPOSED and tuned by playtest.

local MINUTE = 60

export type NodeSpec = {
	NodeType: string,
	ItemId: string, -- item granted
	MaxHealth: number,
	Yield: number, -- items the whole node is worth, whatever the tool
	ToolClass: string?, -- nil = bare hands allowed; otherwise the matching tool must be HELD (ResourceService)
	MinTier: number, -- minimum tool tier of the HELD tool; 0 = any tier of that class works
	Respawn: number, -- seconds, before jitter (GDD: tree 5, rock 7, bush 3 min)
	BreakSeconds: number, -- how long the break plays (tree falling, rock bursting) before the loot appears
	HitRadius: number, -- studs from the middle to the surface a tool strikes (chips fly from there)
}

export type TierSpec = {
	Power: number, -- node health removed per hit
}

local NODES: { [string]: NodeSpec } = {
	-- ToolClass nodes (Tree, Rock) need the matching tool HELD in the hand; MinTier 0
	-- only means any tier of that class counts. The first Wood / Stone therefore comes from
	-- GameConfig.StarterKit (otherwise the StoneAxe / StonePickaxe recipes would deadlock).
	Tree = {
		NodeType = "Tree",
		ItemId = "Wood",
		MaxHealth = 100,
		Yield = 12,
		ToolClass = "Axe",
		MinTier = 0,
		Respawn = 5 * MINUTE,
		BreakSeconds = 1.5,
		HitRadius = 1.3,
	},
	Rock = {
		NodeType = "Rock",
		ItemId = "Stone",
		MaxHealth = 120,
		Yield = 16,
		ToolClass = "Pickaxe",
		MinTier = 0,
		Respawn = 7 * MINUTE,
		BreakSeconds = 0.6,
		HitRadius = 2.5,
	},
	Bush = {
		NodeType = "Bush",
		ItemId = "Fiber",
		MaxHealth = 40,
		Yield = 4,
		ToolClass = nil,
		MinTier = 0,
		Respawn = 3 * MINUTE,
		BreakSeconds = 0.45,
		HitRadius = 1,
	},
	-- GDD 6.3 lists only Fiber and Water for bare hands; picking fruit (6.2 "buah") by hand is
	-- an addition so Food exists before hunting lands. Set ToolClass to restrict it.
	BerryBush = {
		NodeType = "BerryBush",
		ItemId = "Food",
		MaxHealth = 40,
		Yield = 3,
		ToolClass = nil,
		MinTier = 0,
		Respawn = 3 * MINUTE,
		BreakSeconds = 0.45,
		HitRadius = 1,
	},
	ScrapPile = {
		NodeType = "ScrapPile",
		ItemId = "Scrap",
		MaxHealth = 80,
		Yield = 6,
		-- By hand, like everything that is not a tree or a rock. Iron tools still come after stone ones: their recipes
		-- take the stone tool (RecipeConfig).
		ToolClass = nil,
		MinTier = 0,
		Respawn = 5 * MINUTE,
		BreakSeconds = 0.45,
		HitRadius = 1.5,
	},
	FuelDrum = {
		NodeType = "FuelDrum",
		ItemId = "Fuel",
		MaxHealth = 60,
		Yield = 3,
		ToolClass = nil,
		MinTier = 0,
		Respawn = 7 * MINUTE,
		BreakSeconds = 0.45,
		HitRadius = 1,
	},
	RadioCrate = {
		NodeType = "RadioCrate",
		ItemId = "RadioPart",
		MaxHealth = 60,
		Yield = 3,
		ToolClass = nil,
		MinTier = 0,
		Respawn = 7 * MINUTE,
		BreakSeconds = 0.45,
		HitRadius = 1,
	},
	MedCrate = {
		NodeType = "MedCrate",
		ItemId = "MedicalSupply",
		MaxHealth = 60,
		Yield = 3,
		ToolClass = nil,
		MinTier = 0,
		Respawn = 7 * MINUTE,
		BreakSeconds = 0.45,
		HitRadius = 1,
	},
	WaterSpring = {
		NodeType = "WaterSpring",
		ItemId = "Water",
		MaxHealth = 60,
		Yield = 3,
		ToolClass = nil,
		MinTier = 0,
		Respawn = 2 * MINUTE,
		BreakSeconds = 0.45,
		HitRadius = 1,
	},
}

-- A better tool does not give more, it is FASTER: hits to fell a tree / break a rock are 8 / 10 with wood,
-- 4 / 5 with stone and 2 / 3 with iron. Tier 0 is bare hands (never used on trees and rocks). PROPOSED.
local TIERS: { [number]: TierSpec } = {
	[0] = { Power = 10 },
	[1] = { Power = 13 },
	[2] = { Power = 25 },
	[3] = { Power = 50 },
}

-- Nodes per zone KIND (WorldConfig) when a session starts, so all twelve districts and their wilds are worth exactly the
-- same; tests/district_math checks that. The count is also the cap: depleted nodes grow back in place (GDD 6.3).
-- District = everything for a start, Wild = the way to the middle, Arena = the parts worth fighting for.
local ZONE_NODES: { [string]: { [string]: number } } = {
	District = {
		Tree = 10,
		Rock = 6,
		Bush = 5,
		BerryBush = 3,
		WaterSpring = 2,
		ScrapPile = 2,
		MedCrate = 1,
	},
	Wild = {
		Tree = 7,
		Rock = 5,
		Bush = 3,
		BerryBush = 2,
		WaterSpring = 1,
		ScrapPile = 2,
		FuelDrum = 1,
	},
	Arena = { ScrapPile = 6, FuelDrum = 4, MedCrate = 5, RadioCrate = 6 },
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

-- Swings a tool of `tier` needs for a full node.
function ResourceConfig.HitsFor(nodeType: string, tier: number): number
	return math.ceil(NODES[nodeType].MaxHealth / TIERS[tier].Power)
end

return ResourceConfig
