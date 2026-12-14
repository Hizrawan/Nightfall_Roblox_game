--!strict
-- World layout data for the island (GDD Bab 3). Single source of truth for zone positions:
-- the Studio graybox builder reads it to generate geometry, and runtime systems
-- (SpawnService, resource nodes, safe-zone checks) read it for zone queries.
-- Positions are on the XZ plane, origin at the island centre. Every record carries an
-- IslandId so multi-island support only means adding data (GDD Bab 3).

local GameConfig = require(script.Parent.GameConfig)

export type ZoneKind =
	"GatheringPoint"
	| "Beach"
	| "Forest"
	| "RockyHighlands"
	| "Ruins"
	| "Shipwreck"
	| "ExtractionPoint"
	| "CapturePoint"

export type Zone = {
	Id: string,
	Kind: ZoneKind,
	Center: Vector2, -- X, Z
	Radius: number,
	Phase: number, -- 1 = MVP, 2 = Phase 2, 3 = Phase 3 (GDD Bab 3.2)
	Safe: boolean, -- no PvP / damage
	NoBuild: boolean,
	Resources: { string },
	Risk: string,
	Elevation: number?, -- terrain bump height in studs (graybox)
	FlattenHeight: number?, -- forced ground height in studs (graybox)
	Material: Enum.Material?, -- terrain material inside the zone (graybox)
	Color: Color3, -- graybox marker colour
}

local WorldConfig = {}

WorldConfig.IslandId = GameConfig.World.DefaultIslandId
WorldConfig.Size = 1024 -- studs per side, PROPOSED (GDD Bab 3.3)
WorldConfig.IslandRadius = 430
WorldConfig.SeaLevel = 0

-- Separate pre-game lobby: a floating platform far from the island, so players never see or
-- reach the world before the session starts. The session teleports them to the island's
-- Gathering Point zone. Built by LobbyBuilder (WorldBuilder.buildLobby or at server start).
WorldConfig.Lobby = table.freeze({
	Center = Vector3.new(3000, 300, 0), -- centre of the platform surface
	PlatformSize = 120, -- studs per side
	WallHeight = 14,
	-- The Gathering Point box: the lobby GUI (Solo/Team, Start) only opens while the player stands
	-- inside it. Offset is from Center on the platform surface; the box sits on the floor.
	ZoneOffset = Vector3.new(0, 0, -34),
	ZoneSize = Vector3.new(26, 12, 26),
	ZoneExitMargin = 6, -- studs in front of the box (towards the spawn pad) where Close/Leave drop you
	-- Phase 2 Bab 9: docking points ("titik tempel") for the meta-game stations, in a row behind the spawn pad.
	-- LobbyBuilder makes one tagged part per entry now, even if the feature does not exist yet, so the lobby never
	-- has to be rebuilt. Offsets are from Center. Only stations whose milestone exists get a ProximityPrompt.
	Stations = table.freeze({
		{
			Id = "MissionBoard",
			Name = "Mission Board",
			Offset = Vector3.new(-42, 0, 30),
			Milestone = "L5",
		},
		{
			Id = "LeaderboardWall",
			Name = "Leaderboard",
			Offset = Vector3.new(-28, 0, 30),
			Milestone = "L6",
		},
		{ Id = "Locker", Name = "Locker", Offset = Vector3.new(-14, 0, 30), Milestone = "L7" },
		{ Id = "ShopKiosk", Name = "Shop", Offset = Vector3.new(0, 0, 30), Milestone = "L8" },
		{
			Id = "TutorialPortal",
			Name = "Tutorial",
			Offset = Vector3.new(14, 0, 30),
			Milestone = "L9",
		},
		{ Id = "ClassStation", Name = "Class", Offset = Vector3.new(28, 0, 30), Milestone = "L12" },
	}),
})

-- Initial spawn points: a ring along the beach (GDD Bab 3.2, Beach = initial spawn).
-- The builder drops points that would land in water and pulls them inland instead.
WorldConfig.SpawnZones = table.freeze({
	Count = 12,
	RingRadius = 370,
	ArcCenterDeg = 90, -- 90 = towards +Z (south)
	ArcSpanDeg = 90,
	ZoneRadius = 16,
})

local ZONES: { Zone } = {
	{
		Id = "GatheringPoint",
		Kind = "GatheringPoint",
		Center = Vector2.new(0, 230),
		Radius = 60,
		Phase = 1,
		Safe = true,
		NoBuild = true,
		Resources = {},
		Risk = "None",
		FlattenHeight = 8,
		Material = Enum.Material.Concrete,
		Color = Color3.fromRGB(190, 190, 205),
	},
	{
		Id = "Beach",
		Kind = "Beach",
		Center = Vector2.new(0, 360),
		Radius = 120,
		Phase = 1,
		Safe = false,
		NoBuild = false,
		Resources = { "Water", "Fiber", "Scrap" },
		Risk = "Low",
		Color = Color3.fromRGB(240, 220, 130),
	},
	{
		Id = "Forest",
		Kind = "Forest",
		Center = Vector2.new(-220, -60),
		Radius = 170,
		Phase = 1,
		Safe = false,
		NoBuild = false,
		Resources = { "Wood", "Food", "Fiber" },
		Risk = "Medium",
		Material = Enum.Material.LeafyGrass,
		Color = Color3.fromRGB(70, 160, 80),
	},
	{
		Id = "RockyHighlands",
		Kind = "RockyHighlands",
		Center = Vector2.new(200, -170),
		Radius = 150,
		Phase = 1,
		Safe = false,
		NoBuild = false,
		Resources = { "Stone", "Scrap" },
		Risk = "Medium",
		Elevation = 45,
		Material = Enum.Material.Rock,
		Color = Color3.fromRGB(140, 140, 150),
	},
	{
		Id = "Ruins",
		Kind = "Ruins",
		Center = Vector2.new(230, 100),
		Radius = 90,
		Phase = 2,
		Safe = false,
		NoBuild = false,
		Resources = { "RadioParts", "MedicalSupplies" },
		Risk = "High (PvP hot zone)",
		Color = Color3.fromRGB(200, 90, 90),
	},
	{
		Id = "Shipwreck",
		Kind = "Shipwreck",
		Center = Vector2.new(-230, 290),
		Radius = 70,
		Phase = 2,
		Safe = false,
		NoBuild = false,
		Resources = { "Fuel", "Scrap" },
		Risk = "Medium-High",
		Color = Color3.fromRGB(230, 150, 70),
	},
	{
		Id = "ExtractionPoint",
		Kind = "ExtractionPoint",
		Center = Vector2.new(-60, -330),
		Radius = 40,
		Phase = 2,
		Safe = false,
		NoBuild = true,
		Resources = {},
		Risk = "Main conflict point",
		FlattenHeight = 6,
		Color = Color3.fromRGB(200, 80, 220),
	},
	{
		Id = "CapturePoint1",
		Kind = "CapturePoint",
		Center = Vector2.new(0, 0),
		Radius = 28,
		Phase = 2,
		Safe = false,
		NoBuild = true,
		Resources = {},
		Risk = "Neutral flag drop-off",
		Color = Color3.fromRGB(240, 170, 50),
	},
}

for _, zone in ZONES do
	table.freeze(zone)
end
table.freeze(ZONES)
WorldConfig.Zones = ZONES

function WorldConfig.GetZone(id: string): Zone?
	for _, zone in WorldConfig.Zones do
		if zone.Id == id then
			return zone
		end
	end
	return nil
end

-- Zone containing the XZ position (smallest radius wins where zones overlap).
function WorldConfig.ZoneAt(x: number, z: number): Zone?
	local best: Zone? = nil
	for _, zone in WorldConfig.Zones do
		local dx = x - zone.Center.X
		local dz = z - zone.Center.Y
		if dx * dx + dz * dz <= zone.Radius * zone.Radius then
			if not best or zone.Radius < best.Radius then
				best = zone
			end
		end
	end
	return best
end

return WorldConfig
