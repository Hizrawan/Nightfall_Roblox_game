--!strict
-- Studio-only: builds the separate pre-game lobby in EDIT mode, so it is saved in the place file (Rojo does not sync
-- it). The island is built by IslandBuilder.
--
--   require(game.ServerStorage.Tools.WorldBuilder).buildLobby()

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local LobbyBuilder = require(ServerScriptService.Systems.LobbyBuilder)

local WorldBuilder = {}

function WorldBuilder.buildLobby(): boolean
	assert(not RunService:IsRunning(), "WorldBuilder runs in edit mode only")
	ChangeHistoryService:SetWaypoint("Before RAX lobby")
	LobbyBuilder.ensure()
	ChangeHistoryService:SetWaypoint("RAX lobby built")
	print("[WorldBuilder] lobby ready. Save the place (Ctrl+S).")
	return true
end

return WorldBuilder
