--!strict
-- MatchService (docs/DISTRICTS.md): which teams are still in the match. A team loses once (flag captured, or nobody
-- left standing for too long): its base is released, its bags stay on the ground and its members go to the lobby.
-- It never ends the session; SessionService listens to Defeated and Escaped.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local Services = ServerScriptService.Services
local BaseService = require(Services.BaseService)
local CombatService = require(Services.CombatService)
local GroupService = require(Services.GroupService)
local SpawnService = require(Services.SpawnService)

export type Reason = "Flag" | "Wiped"

local running = false
local total = 0

local MatchService = {}

-- Fires (group: GroupData, reason: Reason) while the group still exists, before its members are sent away.
MatchService.Defeating = Signal.new()
-- Fires (userIds: { number }, reason: Reason) after the team is gone.
MatchService.Defeated = Signal.new()

function MatchService.CountTeams(): number
	local count = 0
	for _ in GroupService.GetGroups() do
		count += 1
	end
	return count
end

function MatchService.IsLast(player: Player): boolean
	return running and MatchService.CountTeams() == 1 and GroupService.GetGroupOf(player) ~= nil
end

local function payload(): Types.MatchPayload
	return { running = running, teams = MatchService.CountTeams(), total = total }
end

local function broadcast(extra: Types.MatchDefeat?)
	local data = payload()
	data.defeat = extra
	Remotes.get("MatchUpdated"):FireAllClients(data)
end

function MatchService.SendSnapshot(player: Player)
	Remotes.get("MatchUpdated"):FireClient(player, payload())
end

-- `by` = name of the team that took the flag.
function MatchService.Defeat(group: Types.GroupData, reason: Reason, by: string?)
	if not running or GroupService.GetGroupById(group.id) ~= group then
		return
	end
	MatchService.Defeating:Fire(group, reason)
	local members = table.clone(group.members)
	local name = group.name
	local online = GroupService.GetMemberPlayers(group)
	for _, player in online do
		CombatService.DropBag(player)
	end
	if group.baseId then
		BaseService.ReleaseBase(group.baseId, "Defeated")
	end
	GroupService.Disband(group)
	for _, player in online do
		SpawnService.SendToLobby(player)
	end
	MatchService.Defeated:Fire(members, reason)
	broadcast({ team = name, reason = reason, by = by, userIds = members })
end

function MatchService.SetOpen(open: boolean)
	running = open
	total = MatchService.CountTeams()
	broadcast()
end

-- A team that joined after the start.
function MatchService.TeamJoined()
	total += 1
	broadcast()
end

function MatchService.Reset()
	running = false
	total = 0
	broadcast()
end

function MatchService.Start()
	Players.PlayerAdded:Connect(function(player: Player)
		task.delay(3, MatchService.SendSnapshot, player)
	end)
end

return MatchService
