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
	PlatformSize = 180, -- studs per side: room for up to 30 players (open plaza, wide paths, large Gathering Point)
	WallHeight = 16,
	-- The Gathering Point box: the lobby GUI (Solo/Team, Start) only opens while the player stands
	-- inside it. Offset is from Center on the platform surface; the box sits on the floor.
	-- Enlarged north court in front of the keep gate, wide enough for a full 30-player server.
	ZoneOffset = Vector3.new(0, 0, -58),
	ZoneSize = Vector3.new(34, 12, 34),
	ZoneExitMargin = 6, -- studs in front of the box (towards the spawn pad) where Close/Leave drop you
	-- Spawn pad on the south edge facing the plaza (16x16 so 30 players do not stack on one tile).
	SpawnOffset = Vector3.new(0, 0, 74),
	SpawnSize = Vector3.new(16, 1, 16),
	-- Phase 2 Bab 9: docking points ("titik tempel") for the meta-game stations. Since the market
	-- square restyle they stand in a ring around the central plaza (radius 38 around local 0, +20)
	-- instead of a row. LobbyBuilder makes one tagged part per entry now, even if the feature does
	-- not exist yet, so the lobby never has to be rebuilt. Offsets are from Center; Yaw (degrees)
	-- turns each station's front (local +Z) toward the market square centre. Only stations whose
	-- milestone exists get a ProximityPrompt.
	Stations = table.freeze({
		{
			Id = "MissionBoard",
			Name = "Mission Board",
			Offset = Vector3.new(-24, 0, -10),
			Yaw = 38.66,
			Milestone = "L5",
		},
		{
			Id = "Locker",
			Name = "Locker",
			Offset = Vector3.new(-38, 0, 20),
			Yaw = 90,
			Milestone = "L7",
		},
		{
			Id = "ShopKiosk",
			Name = "Shop",
			Offset = Vector3.new(38, 0, 20),
			Yaw = -90,
			Milestone = "L8",
		},
		{
			Id = "TutorialPortal",
			Name = "Tutorial",
			Offset = Vector3.new(-24, 0, 50),
			Yaw = 141.34,
			Milestone = "L9",
		},
		{
			Id = "ClassStation",
			Name = "Class",
			Offset = Vector3.new(24, 0, 50),
			Yaw = -141.34,
			Milestone = "L12",
		},
	}),
	-- Grand leaderboard monument (the "Papan Legenda"): a stepped stone wall relic that moved
	-- back into the pocket where the old LeaderboardWall stall stood (there is no leaderboard
	-- station any more). It carries the categories listed in GameConfig.Leaderboard.MonumentBoards
	-- in order (left to right seen from the plaza). Offset is the wall centreline from the
	-- platform centre (market square centre is local (0, +20)); LookAt is the local point the
	-- boards face (the market fountain), so the relic is turned as one piece. Scale fits the
	-- single-row wall into the stall pocket without touching the north avenue, market disc or
	-- Shop; it is applied to all geometry and to the board GUI pixel density. Built by
	-- LobbyBuilder.ensureLeaderboardMonument; LeaderboardService writes the rows into the
	-- boards' SurfaceGuis (parts tagged `LeaderboardBoard`, attribute BoardId). BoardWidth/Height
	-- are unscaled studs; BoardGap is the pilaster space between boards.
	LeaderboardMonument = table.freeze({
		Offset = Vector3.new(31, 0, -12),
		LookAt = Vector3.new(0, 0, 20),
		Scale = 0.68,
		BoardWidth = 11,
		BoardHeight = 13.5,
		BoardGap = 1.6,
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
