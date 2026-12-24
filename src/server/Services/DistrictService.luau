--!strict
-- DistrictService (docs/DISTRICTS.md): which team lives in which district. SessionService calls Choose() between the
-- lobby countdown and the teleport: every group leader may pick a free district on the map (DistrictPick), first come
-- first served; whoever did not pick gets a random free one. Nothing here moves players.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local DistrictConfig = require(ReplicatedStorage.Shared.DistrictConfig)
local DistrictMath = require(ReplicatedStorage.Shared.DistrictMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local GroupService = require(ServerScriptService.Services.GroupService)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local GroundProbe = require(ServerScriptService.Systems.GroundProbe)

local TOTAL = #DistrictConfig.List

local picks: { [string]: number } = {} -- groupId -> district index
local endsAt: number? = nil
local rng = Random.new()
local limiter = RateLimiter.new(6, 3)

local DistrictService = {}

local function roll(n: number): number
	return rng:NextInteger(1, n)
end

local function ownerOf(index: number): string?
	for groupId, taken in picks do
		if taken == index then
			return groupId
		end
	end
	return nil
end

local function send(player: Player)
	local mine = GroupService.GetGroupOf(player)
	local districts: { Types.DistrictSlot } = {}
	for index = 1, TOTAL do
		local groupId = ownerOf(index)
		local group = if groupId then GroupService.GetGroupById(groupId) else nil
		table.insert(districts, { index = index, takenBy = if group then group.name else nil })
	end
	local payload: Types.DistrictPayload = {
		endsAt = endsAt,
		districts = districts,
		mine = if mine then picks[mine.id] else nil,
		canPick = mine ~= nil and mine.leaderId == player.UserId and endsAt ~= nil,
	}
	Remotes.get("DistrictUpdated"):FireClient(player, payload)
end

local function broadcast()
	for _, player in Players:GetPlayers() do
		send(player)
	end
end

local function pick(player: Player, index: unknown)
	if type(index) ~= "number" or not limiter:check(player) or not DistrictConfig.Get(index) then
		return
	end
	local group = GroupService.GetGroupOf(player)
	if not endsAt or not group or group.leaderId ~= player.UserId then
		return
	end
	if ownerOf(index) == nil then
		picks[group.id] = index
	end
	broadcast() -- also tells a player who came too late that the district is gone
end

local function missing(): boolean
	for groupId, group in GroupService.GetGroups() do
		if not picks[groupId] and Players:GetPlayerByUserId(group.leaderId) then
			return true
		end
	end
	return false
end

-- Yields until every leader has picked or `seconds` have passed, then fills the rest.
function DistrictService.Choose(seconds: number)
	table.clear(picks)
	local stop = workspace:GetServerTimeNow() + seconds
	endsAt = stop
	broadcast()
	while missing() and workspace:GetServerTimeNow() < stop do
		task.wait(0.2)
	end
	endsAt = nil
	local ids: { string } = {}
	for groupId in GroupService.GetGroups() do
		table.insert(ids, groupId)
	end
	picks = DistrictMath.Assign(ids, picks, TOTAL, roll)
	broadcast()
end

-- A district for a group that joined after the start; nil when all are taken.
function DistrictService.AssignLate(groupId: string): number?
	local ids: { string } = {}
	for id in picks do
		table.insert(ids, id)
	end
	table.insert(ids, groupId)
	picks = DistrictMath.Assign(ids, picks, TOTAL, roll)
	broadcast()
	return picks[groupId]
end

function DistrictService.HasFree(): boolean
	for index = 1, TOTAL do
		if ownerOf(index) == nil then
			return true
		end
	end
	return false
end

function DistrictService.GetDistrict(groupId: string): DistrictConfig.District?
	return DistrictConfig.Get(picks[groupId])
end

-- The flag spot of a group's district, on the ground.
function DistrictService.GetHome(groupId: string): Vector3?
	local district = DistrictService.GetDistrict(groupId)
	if not district then
		return nil
	end
	local x, z = DistrictConfig.Point(district.Angle, DistrictConfig.Ring)
	local ground = GroundProbe.Cast(x, z)
	return if ground then ground.Position else Vector3.new(x, 20, z)
end

function DistrictService.Start()
	Remotes.get("DistrictPick").OnServerEvent:Connect(pick)
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:clear(player)
	end)
end

function DistrictService.Reset()
	table.clear(picks)
	endsAt = nil
	broadcast()
end

return DistrictService
