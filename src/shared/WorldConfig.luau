--!strict
-- World layout data for the island (docs/DISTRICTS.md). Single source of truth for zone positions:
-- the Studio map builder reads it to generate geometry, and runtime systems
-- (SpawnService, resource nodes, safe-zone checks) read it for zone queries.
-- Positions are on the XZ plane, origin at the island centre. Every record carries an
-- IslandId so multi-island support only means adding data (GDD Bab 3).

local DistrictConfig = require(script.Parent.DistrictConfig)
local GameConfig = require(script.Parent.GameConfig)

export type ZoneKind = "District" | "Wild" | "Arena" | "Castle" | "Dock"

export type Zone = {
	Id: string,
	Kind: ZoneKind,
	Center: Vector2, -- X, Z
	Radius: number,
	Inner: number?, -- resources and chests stay outside this inner circle
	Phase: number,
	Safe: boolean, -- no PvP / damage
	NoBuild: boolean,
	Color: Color3,
	District: number?, -- DistrictConfig index this ground belongs to (look only)
}

local WorldConfig = {}

WorldConfig.IslandId = GameConfig.World.DefaultIslandId
WorldConfig.Size = 1500 -- studs per side
WorldConfig.IslandRadius = 715
WorldConfig.SeaLevel = 0

-- Separate pre-game lobby: a floating platform far from the island, so players never see or
-- reach the world before the session starts. The session teleports them to the island's
-- Gathering Point zone. Built by LobbyBuilder (WorldBuilder.buildLobby or at server start).
WorldConfig.Lobby = table.freeze({
	Center = Vector3.new(3000, 300, 0), -- centre of the platform surface
	WallRadius = 85, -- ring of invisible walls just inside the balustrade
	PlatformSize = 180, -- studs per side: room for up to 30 players (open plaza, wide paths, large Gathering Point)
	WallHeight = 16,
	-- The Gathering Point box: the lobby GUI (Solo/Team, Start) only opens while the player stands
	-- inside it. Offset is from Center on the platform surface; the box sits on the floor.
	-- Enlarged north court in front of the keep gate, wide enough for a full 30-player server.
	ZoneOffset = Vector3.new(0, 0, -53), -- in front of the dragon gate
	ZoneSize = Vector3.new(34, 12, 34),
	-- Solo Mode circle, west of the big one (GameConfig.SoloMode).
	SoloZoneOffset = Vector3.new(-39, 0, -57),
	SoloZoneSize = Vector3.new(18, 12, 18),
	ZoneExitMargin = 6, -- studs in front of the box (towards the spawn pad) where Close/Leave drop you
	-- Spawn pad on the south edge facing the plaza (16x16 so 30 players do not stack on one tile).
	SpawnOffset = Vector3.new(0, 0, 70),
	SpawnSize = Vector3.new(16, 1, 16),
	-- Docking points of the meta stations, in a ring round the D20 dais; the floor mesh has a path to each one.
	-- Offset is where the building stands, Yaw turns its front (local +Z) to the centre. LobbyBuilder makes the
	-- sensor part with the prompt, src/tools/LobbyDresser.luau puts the building there.
	Stations = table.freeze({
		{
			Id = "MissionBoard",
			Name = "Mission Board",
			Offset = Vector3.new(-44.1, 0, -34.5),
			Yaw = 52,
			Milestone = "L5",
		},
		{
			Id = "Locker",
			Name = "Locker",
			Offset = Vector3.new(-55.5, 0, 7.8),
			Yaw = 98,
			Milestone = "L7",
		},
		{
			Id = "ShopKiosk",
			Name = "Shop",
			Offset = Vector3.new(55.5, 0, 7.8),
			Yaw = -98,
			Milestone = "L8",
		},
		{
			Id = "TutorialPortal",
			Name = "Tutorial",
			Offset = Vector3.new(-38.8, 0, 43.1),
			Yaw = 138,
			Milestone = "L9",
		},
		{
			Id = "ClassStation",
			Name = "Class",
			Offset = Vector3.new(38.8, 0, 43.1),
			Yaw = -138,
			Milestone = "L12",
		},
	}),
	-- Menu button -> where the player stands while it is open (LobbyTravelService): a station id, or "Leaderboard" for the
	-- wall. A menu without a building of its own uses the one that fits best.
	MenuStalls = table.freeze({
		Shop = "ShopKiosk",
		Locker = "Locker",
		Profile = "Locker",
		Class = "ClassStation",
		Mission = "MissionBoard",
		Daily = "MissionBoard",
		Tutorial = "TutorialPortal",
		Leaderboard = "Leaderboard",
		Rank = "Leaderboard",
		Badge = "Leaderboard",
	} :: { [string]: string }),
	-- The "Papan Legenda" wall. Offset = wall centreline, LookAt = what the boards face, Scale = applied to the whole
	-- wall. LobbyBuilder makes the boards (tag `LeaderboardBoard`), LeaderboardService writes the rows and
	-- LobbyDresser places the stone wall around them. BoardWidth / Height / Gap are unscaled studs.
	LeaderboardMonument = table.freeze({
		Offset = Vector3.new(44.4, 0, -37.3),
		LookAt = Vector3.new(0, 0, 0),
		Scale = 0.68,
		BoardWidth = 11,
		BoardHeight = 13.5,
		BoardGap = 1.6,
	}),
})

-- Zones. Everything that decides a match is mirrored around the centre: each district has its own patch of wilds between
-- itself and the middle, and the middle is equally far from all twelve (docs/DISTRICTS.md).
local ZONES: { Zone } = {
	{
		Id = "Arena",
		Kind = "Arena",
		Center = Vector2.zero,
		Radius = 120,
		Phase = 1,
		Safe = false,
		NoBuild = true,
		Color = Color3.fromRGB(240, 170, 50),
	},
	-- Scenery only for now; meant for legendary loot later.
	{
		Id = "Castle",
		Kind = "Castle",
		Center = Vector2.new(0, -560),
		Radius = 120,
		Phase = 1,
		Safe = false,
		NoBuild = true,
		Color = Color3.fromRGB(190, 60, 60),
	},
	-- Where the last team builds its boat.
	{
		Id = "Dock",
		Kind = "Dock",
		Center = Vector2.new(0, 610),
		Radius = 62,
		Phase = 1,
		Safe = false,
		NoBuild = true,
		Color = Color3.fromRGB(80, 170, 220),
	},
}

local WILD_RING = 335
for _, district in DistrictConfig.List do
	local color = Color3.fromRGB(district.Color[1], district.Color[2], district.Color[3])
	table.insert(ZONES, {
		Id = district.Id,
		Kind = "District",
		Center = Vector2.new(DistrictConfig.Point(district.Angle, DistrictConfig.Ring)),
		Radius = DistrictConfig.Radius,
		Inner = DistrictConfig.Core,
		Phase = 1,
		Safe = false,
		NoBuild = false,
		Color = color,
		District = district.Index,
	})
	table.insert(ZONES, {
		Id = `Wild{district.Index}`,
		Kind = "Wild",
		Center = Vector2.new(DistrictConfig.Point(district.Angle, WILD_RING)),
		Radius = 64,
		Phase = 1,
		Safe = false,
		NoBuild = false,
		Color = color,
		District = district.Index,
	})
end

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
