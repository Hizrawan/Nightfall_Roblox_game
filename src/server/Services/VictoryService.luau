--!strict
-- VictoryService (GDD 13.4, 19.3.19): records victories of this session. Never ends the session.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

export type Victory = { type: string, playerIds: { number }, sessionTime: number }

local VictoryService = {}
VictoryService.Recorded = Signal.new() -- (victory) for M16 stats

local records: { Victory } = {}

function VictoryService.Record(kind: string, playerIds: { number })
	local victory = { type = kind, playerIds = playerIds, sessionTime = workspace:GetServerTimeNow() }
	table.insert(records, victory)
	VictoryService.Recorded:Fire(victory)
end

function VictoryService.Reset()
	table.clear(records)
end

return VictoryService
