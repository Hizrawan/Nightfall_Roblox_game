--!strict
-- RAX client entry point. Controllers only display state and request actions;
-- the server decides every outcome.

local Controllers = script.Parent:WaitForChild("Controllers")

type Controller = {
	Init: (() -> ())?,
	Start: (() -> ())?,
}

-- Explicit load order. Add each controller module name here as it is created.
local CONTROLLER_ORDER: { string } = {
	"PhaseController",
	"GroupController",
	"LobbyUI",
	"PhaseHUD",
	"InventoryController",
	"ResourceController",
	"InventoryUI",
	"CraftingController",
	"CraftingUI",
	"BaseController",
	"BaseUI",
	"BuildController",
	"BuildUI",
	"SurvivalHUD",
	"MoveController", -- sprint (Shift / touch button); needs UIKit only
	"CombatHUD",
	"MonsterAnim", -- monster visuals; CombatAnim forwards monster events to it
	"WorldHealthUI", -- overhead health bars: resource nodes, monsters, players
	"CombatAnim",
	"RaidUI",
	"ExtractionUI",
	"CaptureFlagUI",
	"RecruitmentUI",
	"NightReportUI",
	"DeathScreenUI",
	"VictoryUI",
	"ObjectiveUI",
	"CompassHUD",
	"AllianceUI",
	"ProgressionController",
	"DailyRewardController",
	"DailyRewardUI",
	"RankHUD",
	"AchievementUI",
	"MissionUI",
	"LeaderboardUI", -- "Papan Legenda" full panel over the physical boards on the lobby relic
	"CosmeticController",
	"LockerUI",
	"ProfileUI", -- Profil: coins, badge, streak, title + assets (shortcuts into the Locker)
	"EmoteBar",
	"ShopController",
	"ShopUI",
	"ClassController",
	"ClassUI",
	"ScoutMarkers",
	"TutorialUI",
	"ReportUI",
	"AdminUI",
	-- "InputController",
	-- "UIController",
}

local loaded: { { name: string, controller: Controller } } = {}

for _, name in CONTROLLER_ORDER do
	local moduleScript = Controllers:FindFirstChild(name)
	if moduleScript and moduleScript:IsA("ModuleScript") then
		table.insert(loaded, { name = name, controller = require(moduleScript) :: Controller })
	else
		warn(`[RAX] controller module "{name}" not found in Controllers`)
	end
end

for _, entry in loaded do
	local init = entry.controller.Init
	if init then
		init()
	end
end

for _, entry in loaded do
	local start = entry.controller.Start
	if start then
		task.spawn(start)
	end
end

print(`[RAX] client started ({#loaded} controllers)`)
