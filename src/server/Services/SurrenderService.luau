--!strict
-- SurrenderService (M15, GDD 13.3, 19.3.16): a Surrender Victory is recorded when every ACTIVE
-- original member of one group has chosen Join on the SAME winning group. One conquered group is
-- enough; the session goes on. Rules:
--   * Active = an original member who is online, or who disconnected less than
--     Surrender.DisconnectGraceSeconds ago. A member who rejected or has not been defeated yet is
--     active and blocks the victory; a member offline longer than the grace does not.
--   * Original members come from the roster snapshot RecruitmentService takes at the first offer,
--     so a group that lost members (or was split) still counts correctly. Players recruited later
--     are not original members and never matter here.
--   * Joins split between two different winners do not count.
--   * A one-player group surrenders with its single Join.
-- The base of the conquered group is Released by the Join itself (GDD 8.5, BaseService).
-- VictoryService records "Surrender" for the winner group's current members; the winner and the
-- conquered group names are broadcast to everybody as a banner (RecruitmentOffer, kind "Surrender").
-- SessionService commands this service (SetOpen / Reset).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local Services = ServerScriptService.Services
local GroupService = require(Services.GroupService)
local RecruitmentService = require(Services.RecruitmentService)
local VictoryService = require(Services.VictoryService)

local CONFIG = GameConfig.Surrender

type Choice = { choice: Types.RecruitmentChoice, winnerGroupId: string }
type Target = {
	name: string,
	original: { number },
	choices: { [number]: Choice },
	done: boolean,
}

local SurrenderService = {}

-- Fires (winnerGroupId: string, targetName: string, playerIds: { number }) after a Surrender Victory.
SurrenderService.Surrendered = Signal.new()

local targets: { [string]: Target } = {} -- conquered group id -> tracking
local disconnectedAt: { [number]: number } = {} -- UserId -> os.clock
local open = false
local remote: RemoteEvent

local function isActive(userId: number): boolean
	if Players:GetPlayerByUserId(userId) then
		return true
	end
	local since = disconnectedAt[userId]
	return since ~= nil and os.clock() - since < CONFIG.DisconnectGraceSeconds
end

function SurrenderService.EvaluateSurrender(targetGroupId: string)
	local target = targets[targetGroupId]
	if not open or not target or target.done then
		return
	end
	local winnerId: string? = nil
	for _, userId in target.original do
		local entry = target.choices[userId]
		if entry and entry.choice == "Join" then
			if winnerId ~= nil and winnerId ~= entry.winnerGroupId then
				return -- joins split between different winners
			end
			winnerId = entry.winnerGroupId
		elseif isActive(userId) then
			return -- an active member has not joined
		end
	end
	if not winnerId then
		return
	end
	local winner = GroupService.GetGroupById(winnerId)
	if not winner then
		return
	end

	target.done = true
	local playerIds = table.clone(winner.members)
	VictoryService.Record("Surrender", playerIds)
	SurrenderService.Surrendered:Fire(winnerId, target.name, playerIds)
	remote:FireAllClients(
		{ kind = "Surrender", groupName = winner.name, targetName = target.name } :: Types.RecruitmentPayload
	)
end

local function onResolved(record: Types.RecruitmentRecord, original: { number }, name: string)
	if not open or not table.find(original, record.victimId) then
		return -- only original members of the conquered group count
	end
	local target = targets[record.fromGroupId]
	if not target then
		target = { name = name, original = original, choices = {}, done = false }
		targets[record.fromGroupId] = target
	end
	target.choices[record.victimId] = { choice = record.choice, winnerGroupId = record.toGroupId }
	SurrenderService.EvaluateSurrender(record.fromGroupId)
end

function SurrenderService.Init()
	remote = Remotes.get("RecruitmentOffer")
end

function SurrenderService.Start()
	RecruitmentService.Resolved:Connect(onResolved)
	Players.PlayerRemoving:Connect(function(player: Player)
		if open then
			disconnectedAt[player.UserId] = os.clock()
		end
	end)
	Players.PlayerAdded:Connect(function(player: Player)
		disconnectedAt[player.UserId] = nil
	end)
	-- A member who stays offline past the grace stops blocking, so re-check periodically.
	while true do
		task.wait(CONFIG.CheckSeconds)
		if open then
			local ids: { string } = {}
			for groupId in targets do
				table.insert(ids, groupId)
			end
			for _, groupId in ids do
				SurrenderService.EvaluateSurrender(groupId)
			end
		end
	end
end

function SurrenderService.SetOpen(isOpen: boolean)
	open = isOpen
end

function SurrenderService.Reset()
	open = false
	table.clear(targets)
	table.clear(disconnectedAt)
end

return SurrenderService
