--!strict
-- AllianceService (docs/DISTRICTS.md): a boss opens ONE alliance for the whole match. Every team is asked; any member
-- may answer for the team. Teams that joined cannot hurt each other or any base (player attribute `Allied`), and only
-- they can hurt the boss and get its reward. A team that leaves cannot come back for this boss. The boss dying or leaving
-- ends the alliance. With a single team left there is nobody to ask, so it is in automatically.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local GroupService = require(ServerScriptService.Services.GroupService)
local MonsterService = require(ServerScriptService.Services.MonsterService)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)

local AllianceService = {}

local open = false
local bossId: string? = nil
local answers: { [string]: "Joined" | "Declined" | "Left" } = {} -- groupId -> answer
local limiter = RateLimiter.new(6, 4)

local function joined(player: Player): boolean
	local group = GroupService.GetGroupOf(player)
	return bossId ~= nil and group ~= nil and answers[group.id] == "Joined"
end

local function refresh()
	local teams: { string } = {}
	for groupId, answer in answers do
		local group = GroupService.GetGroupById(groupId)
		if group and answer == "Joined" then
			table.insert(teams, group.name)
		end
	end
	table.sort(teams)
	for _, player in Players:GetPlayers() do
		local group = GroupService.GetGroupOf(player)
		player:SetAttribute("Allied", if joined(player) then true else nil)
		local payload: Types.AlliancePayload = {
			boss = if group then bossId else nil,
			answer = if group then answers[group.id] else nil,
			teams = teams,
		}
		Remotes.get("AllianceUpdated"):FireClient(player, payload)
	end
end

local function countGroups(): number
	local count = 0
	for _ in GroupService.GetGroups() do
		count += 1
	end
	return count
end

local function onBoss(event: string, defId: string)
	if not open or event == "Coming" or event == "Marching" then
		return -- nothing changes for the teams
	end
	table.clear(answers)
	if event == "Spawned" then
		bossId = defId
		if countGroups() == 1 then
			for groupId in GroupService.GetGroups() do
				answers[groupId] = "Joined"
			end
		end
	else
		bossId = nil
	end
	refresh()
end

local function respond(player: Player, accept: unknown)
	if type(accept) ~= "boolean" or not limiter:check(player) then
		return
	end
	local group = GroupService.GetGroupOf(player)
	if not bossId or not group or answers[group.id] == "Joined" or answers[group.id] == "Left" then
		return
	end
	answers[group.id] = if accept then "Joined" else "Declined"
	refresh()
end

local function leave(player: Player)
	local group = GroupService.GetGroupOf(player)
	if limiter:check(player) and group and joined(player) then
		answers[group.id] = "Left"
		refresh()
	end
end

function AllianceService.IsAllied(a: Player, b: Player): boolean
	return joined(a) and joined(b)
end

-- Kept for RecruitmentService (switched off): changing team already changes the answer that counts.
function AllianceService.LeaveAlliance(_player: Player)
	refresh()
end

function AllianceService.SetOpen(isOpen: boolean)
	open = isOpen
	if not isOpen then
		AllianceService.Reset()
	end
end

function AllianceService.Reset()
	bossId = nil
	table.clear(answers)
	refresh()
end

function AllianceService.Start()
	GroupService.SetAllianceResolver(AllianceService.IsAllied)
	MonsterService.SetBossGate(joined)
	MonsterService.BossEvent:Connect(onBoss)
	Remotes.get("AllianceRespond").OnServerEvent:Connect(respond)
	Remotes.get("AllianceLeave").OnServerEvent:Connect(leave)
	Players.PlayerAdded:Connect(function()
		task.delay(5, refresh) -- the answer of the team after a reconnect
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:clear(player)
	end)
end

return AllianceService
