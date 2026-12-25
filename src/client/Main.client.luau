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
	"SoloModeUI", -- the Solo Mode circle: what is different, start button
	"ServerMoveUI", -- moving between lobby and match servers, return to a running match
	"WorldText", -- signs, boards and prompts in the player's language
	"LobbyAmbience", -- light, moving props, signs and music of the lobby
	"PhaseHUD",
	"InventoryController",
	"ResourceController",
	"InventoryUI",
	"ItemBrokenUI", -- "your axe broke", top centre
	"CraftingController",
	"CraftingUI",
	"BaseController",
	"BaseUI",
	"BuildController",
	"BuildUI",
	"GliderController", -- the storm glider
	"SurvivalHUD",
	"MoveController", -- sprint (Shift / touch button); needs UIKit only
	"CombatHUD",
	"MonsterAnim", -- monster visuals; CombatAnim forwards monster events to it
	"WorldHealthUI", -- overhead health bars: resource nodes, monsters, players
	"CombatAnim",
	"RaidUI",
	"RewardUI", -- "You got this!" after a boss
	"ExtractionUI",
	"CaptureFlagUI",
	"NightReportUI",
	"DownUI", -- being down, reviving, carrying
	"UnstuckUI", -- "Stuck?" in the match menu
	"MatchUI", -- teams left, defeat
	"MatchFx", -- effects: down, revive, boss arrival
	"DragonFx", -- effects of the dragon bosses (MonsterAnim plays them)
	"DistrictUI", -- the map where team leaders pick a district
	"VictoryUI",
	"ObjectiveUI",
	"CompassHUD",
	"AllianceUI",
	"ProgressionController",
	"DailyRewardController",
	"DailyRewardUI",
	"RankHUD",
	"RankUI", -- own tier, the road of tiers, ways to earn XP, rewards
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
	"MenuHUD", -- places the menu buttons of all the panels above
	"GamepadController", -- which controller buttons work now, selection inside panels
	-- "UIController",
}

local loaded: { { name: string, controller: Controller } } = {}

-- Each controller is isolated: one module that fails to require or Init must not take the rest of
-- the client UI down with it.
for _, name in CONTROLLER_ORDER do
	local moduleScript = Controllers:FindFirstChild(name)
	if moduleScript and moduleScript:IsA("ModuleScript") then
		local ok, result = pcall(require, moduleScript)
		if ok and type(result) == "table" then
			table.insert(loaded, { name = name, controller = result :: Controller })
		else
			warn(`[RAX] controller "{name}" failed to load: {tostring(result)}`)
		end
	else
		warn(`[RAX] controller module "{name}" not found in Controllers`)
	end
end

for _, entry in loaded do
	local init = entry.controller.Init
	if init then
		local ok, err = pcall(init)
		if not ok then
			warn(`[RAX] controller "{entry.name}" Init failed: {tostring(err)}`)
		end
	end
end

for _, entry in loaded do
	local start = entry.controller.Start
	if start then
		task.spawn(function()
			local ok, err = pcall(start)
			if not ok then
				warn(`[RAX] controller "{entry.name}" Start failed: {tostring(err)}`)
			end
		end)
	end
end

print(`[RAX] client started ({#loaded} controllers)`)
