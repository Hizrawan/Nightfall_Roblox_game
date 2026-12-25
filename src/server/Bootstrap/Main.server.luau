--!strict
-- RAX server entry point. The only server entry Script.
-- Two-phase bootstrap (GDD Bab 19.3): Init() creates state without touching other
-- services, then Start() connects events and begins running.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)

local Services = ServerScriptService:WaitForChild("Services")

-- Remotes must exist before any service Init() fetches them.
Remotes.createAll()

type Service = {
	Init: (() -> ())?,
	Start: (() -> ())?,
}

-- Explicit load order. Lower-level services (Inventory, Group, Session) come first and
-- must never require higher-level ones; upward communication goes through signals.
-- Add each new service module name here as its milestone lands.
local SERVICE_ORDER: { string } = {
	"PhaseService",
	"MovementService", -- sprint + stamina (P3.6); owns WalkSpeed with Systems/MoveSpeed, no other service
	"GroupService",
	"DistrictService", -- uses Group; who lives where
	"SpawnService",
	"InventoryService",
	"IconService", -- copies item and building models to the client for the UI icons
	"ArmorService", -- shows the worn armor on the character; reads the Armor attribute
	"ResourceService", -- uses Group and Inventory
	"CraftingService", -- uses Group and Inventory
	"StationService", -- uses Group and Inventory; creates the stations CraftingService looks for
	"BaseService", -- uses Group and Inventory; owns claims and permissions
	"BuildingService", -- uses Base, Group, Inventory and Phase; owns every placed piece
	"SurvivalService", -- uses Inventory; hunger, thirst and eating
	"LootService", -- uses Inventory
	"ChestService", -- uses Loot, Group and Phase; loot chests around the island
	"MonsterService", -- uses Phase, Group, Base and Loot; combat registers itself as its damage bridge
	"CombatService", -- uses Group, Inventory, Loot, Base, Building, Spawn and Survival
	"RaidService", -- uses Monster and Phase
	"DefenseService", -- P3.5: turrets and spike traps; uses Building, Monster and Phase
	"AllianceService", -- uses Group and Monster; the boss alliance, registers the relation resolver
	"MatchService", -- uses Base, Combat, Group and Spawn; which teams are still in
	"VictoryService",
	"ExtractionService", -- uses Group, Inventory, Match, Spawn and Victory; the escape boat
	"CaptureFlagService", -- uses Base, Combat, Group, Inventory, Phase and Victory; flags of active bases
	"PlayerStatsService", -- DataStore only; permanent counters
	"ProgressionService", -- DataStore only (L1); meta-game data with a session lock. Meta services (L2+) load after it
	"NightRecordService", -- uses Base, Building, Combat, Group, Monster, Phase, PlayerStats, Resource and Victory
	"SessionService", -- commands Phase, Group, Spawn, Inventory and Resource, so it loads last
	"LobbyTravelService", -- uses Session; opening a lobby menu brings the player to its stall
	"TelemetryService", -- observer only (M18): perf samples + phase/death log; reads Phase, Combat, Session
	"LiveOpsService", -- L11: events + remote config; own DataStore (LiveOps_v1); RewardService asks it for multipliers, so it loads before
	"RewardService", -- uses Group, Progression, Session, Telemetry (L2); the only service that pays Coins and XP
	"DailyRewardService", -- L13 / P3-14: daily login reward; listens to ProgressionService and RemoteEvents, pays through RewardService
	"RankService", -- L3: XP sources and level rewards; listens only
	"AchievementService", -- L4: listens only
	"MissionService", -- L5: listens only; uses Building, Crafting, Group, Monster, NightRecord, Progression, Resource, Reward, Session, Victory
	"OnceMissionService", -- one-time missions; own DataStore (Referrals_v1); uses Progression and Reward
	"CosmeticService", -- L7: listens only; own DataStore (PlayerCosmetics_v1); uses Progression, Reward, Session; applies loadouts to characters
	"LeaderboardService", -- L6: listens only; reads PlayerStats and Progression, writes OrderedDataStores; uses Combat, Crafting, Group, Phase, Resource, Reward, Session, Victory, Building
	"ShopService", -- L8: lobby shop; no DataStore of its own; uses Cosmetic, Progression, Session and Telemetry; owns the game's only ProcessReceipt
	"DownService", -- down, revive, carry; uses Combat, District, Group, Inventory, Match, Progression, Session, Shop and Spawn
	"UnstuckService", -- uses Combat and Session; the way out for a stuck player
	"DownMenuService", -- uses Down, Group and Match; watch the team or return to a lobby while down
	"GliderService", -- uses Inventory; the wings from a storm feather
	"TeamTrackService", -- uses Down, Group and Session; tells a team where its members are (compass)
	"ClassService", -- L12: classes; uses Inventory, Progression, Session, Shop and Telemetry; core services read it through Systems/ClassModifiers
	"TutorialService", -- L9: listens only; uses Progression, Reward, Cosmetic, Session, Resource, Crafting, Base, Building, Monster, NightRecord and Telemetry
	"AnalyticsService", -- L11: listens only; log metrics (retention, sources, shop funnel, level distribution); reads Progression, Reward, Shop, Tutorial, Telemetry
	"ModerationService", -- L10: reports + admin tools; own DataStore (Moderation_v1); commands Leaderboard and Reward, reads Shop; nothing calls it
}

local loaded: { { name: string, service: Service } } = {}

for _, name in SERVICE_ORDER do
	local moduleScript = Services:FindFirstChild(name)
	if moduleScript and moduleScript:IsA("ModuleScript") then
		local ok, result = pcall(require, moduleScript)
		if ok then
			table.insert(loaded, { name = name, service = result :: Service })
		else
			warn(`[RAX] service "{name}" failed to load: {result}`)
		end
	else
		warn(`[RAX] service module "{name}" not found in ServerScriptService.Services`)
	end
end

local failed: { [string]: boolean } = {}
for _, entry in loaded do
	local init = entry.service.Init
	if init then
		local ok, err = pcall(init)
		if not ok then
			failed[entry.name] = true
			warn(`[RAX] {entry.name}.Init failed (Start skipped): {err}`)
		end
	end
end

for _, entry in loaded do
	local start = entry.service.Start
	if start and not failed[entry.name] then
		task.spawn(start)
	end
end
if next(failed) then
	warn("[RAX] BOOT INCOMPLETE: some services failed, see the warnings above")
end

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
print(
	`[RAX] server started ({#loaded} services) v{GameConfig.Release.Version} {GameConfig.Release.Channel}`
		.. (if game:GetService("RunService"):IsStudio() then " [Studio: Dev flags active]" else "")
)
