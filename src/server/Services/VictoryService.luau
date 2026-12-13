--!strict
-- VictoryService (GDD 13.4, 19.3.19): records the victories of this session, announces each one to
-- everybody (VictoryAnnounced) and sends the Victory Summary when the session ends
-- (VictorySummary, M17). It never ends the session.
-- Names are stored when the victory happens so the summary still reads right after players leave.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local GroupService = require(ServerScriptService.Services.GroupService)
local PhaseService = require(ServerScriptService.Services.PhaseService)

export type Victory = {
	type: string,
	playerIds: { number },
	sessionTime: number,
	night: number,
	winnerName: string,
	targetName: string?,
	playerNames: { string },
}

local VictoryService = {}
VictoryService.Recorded = Signal.new() -- (victory) used by NightRecordService (stats)

local records: { Victory } = {}
local announceRemote: RemoteEvent
local summaryRemote: RemoteEvent

local function toEntry(victory: Victory): Types.VictoryEntry
	return {
		type = victory.type,
		winnerName = victory.winnerName,
		targetName = victory.targetName,
		playerIds = victory.playerIds,
		playerNames = victory.playerNames,
		night = victory.night,
	}
end

-- `info.winnerName` defaults to the name of the first online winner's group.
function VictoryService.Record(
	kind: string,
	playerIds: { number },
	info: { winnerName: string?, targetName: string? }?
)
	local names: { string } = {}
	local groupName: string? = nil
	for _, userId in playerIds do
		local player = Players:GetPlayerByUserId(userId)
		if player then
			table.insert(names, player.DisplayName)
			if not groupName then
				local group = GroupService.GetGroupOf(player)
				groupName = if group then group.name else player.DisplayName
			end
		end
	end
	local phase = PhaseService.GetPhase()
	local victory: Victory = {
		type = kind,
		playerIds = playerIds,
		sessionTime = workspace:GetServerTimeNow(),
		night = if phase then phase.night else 0,
		winnerName = (info and info.winnerName) or groupName or "?",
		targetName = if info then info.targetName else nil,
		playerNames = names,
	}
	table.insert(records, victory)
	VictoryService.Recorded:Fire(victory)
	announceRemote:FireAllClients(toEntry(victory))
end

function VictoryService.GetSummary(): { Types.VictoryEntry }
	local list: { Types.VictoryEntry } = {}
	for _, victory in records do
		table.insert(list, toEntry(victory))
	end
	return list
end

-- Sends the Victory Summary to every player. `personal` supplies the per-player night totals.
function VictoryService.SendSummary(
	reason: string,
	duration: number,
	personal: (
		Player
	) -> { nightsSurvived: number, kills: number, deaths: number }
)
	local entries = VictoryService.GetSummary()
	local phase = PhaseService.GetPhase()
	local nights = if phase then phase.night else 0
	for _, player in Players:GetPlayers() do
		local won: { string } = {}
		for _, victory in records do
			if table.find(victory.playerIds, player.UserId) then
				table.insert(won, victory.type)
			end
		end
		local totals = personal(player)
		local payload: Types.VictorySummaryPayload = {
			reason = reason,
			duration = duration,
			nights = nights,
			victories = entries,
			mine = {
				victories = won,
				nightsSurvived = totals.nightsSurvived,
				kills = totals.kills,
				deaths = totals.deaths,
			},
		}
		summaryRemote:FireClient(player, payload)
	end
end

function VictoryService.Init()
	announceRemote = Remotes.get("VictoryAnnounced")
	summaryRemote = Remotes.get("VictorySummary")
end

function VictoryService.Reset()
	table.clear(records)
end

return VictoryService
