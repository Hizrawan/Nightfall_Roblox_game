--!strict
-- AllianceService (M12, GDD 4.2/4.4/19.3.4): temporary alliances between players of different
-- groups. One alliance per player. Base, storage and inventory are never shared.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local GroupService = require(ServerScriptService.Services.GroupService)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)

local CONFIG = GameConfig.Alliance

type Alliance = { [number]: string } -- UserId -> name

local AllianceService = {}

local open = false
local allianceOf: { [number]: Alliance } = {}
local invites: { [number]: { [number]: number } } = {} -- target -> sender -> expiresAt
local cooldown: { [string]: number } = {}
local limiter = RateLimiter.new(8, 5)

local function count(alliance: Alliance): number
	local n = 0
	for _ in alliance do
		n += 1
	end
	return n
end

local function send(userId: number, notice: string?)
	local player = Players:GetPlayerByUserId(userId)
	if not player then
		return
	end
	local allies, pending = {}, {}
	for id, name in allianceOf[userId] or {} do
		if id ~= userId then
			table.insert(allies, { userId = id, name = name })
		end
	end
	for senderId, expiresAt in invites[userId] or {} do
		local sender = Players:GetPlayerByUserId(senderId)
		if sender and expiresAt > os.clock() then
			table.insert(pending, { userId = senderId, name = sender.DisplayName })
		end
	end
	Remotes.get("AllianceUpdated")
		:FireClient(player, { allies = allies, invites = pending, notice = notice })
end

local function broadcast(alliance: Alliance, notice: string?)
	for id in alliance do
		send(id, notice)
	end
end

local function remove(userId: number)
	local alliance = allianceOf[userId]
	if not alliance then
		return
	end
	alliance[userId] = nil
	allianceOf[userId] = nil
	send(userId, "Left")
	if count(alliance) < 2 then
		for id in alliance do
			allianceOf[id] = nil
			send(id, "Disbanded")
		end
	else
		broadcast(alliance, "MemberLeft")
	end
end

-- Rules checked both at invite and at accept time.
local function blocked(sender: Player, target: Player): string?
	if not open then
		return "Closed"
	end
	local relation = GroupService.GetRelation(sender, target)
	if relation ~= "Hostile" then
		return "AlreadyFriendly"
	end
	if allianceOf[target.UserId] then
		return "TargetAllied"
	end
	local mine = allianceOf[sender.UserId]
	if mine and count(mine) >= CONFIG.MaxMembers then
		return "Full"
	end
	return nil
end

local function invite(sender: Player, targetId: unknown)
	if type(targetId) ~= "number" or not limiter:check(sender) then
		return
	end
	local target = Players:GetPlayerByUserId(targetId)
	if not target then
		return
	end
	local reason = blocked(sender, target)
	local key = `{sender.UserId}:{targetId}`
	if not reason and (cooldown[key] or 0) > os.clock() then
		reason = "Cooldown"
	end
	if reason then
		send(sender.UserId, reason)
		return
	end
	cooldown[key] = os.clock() + CONFIG.InviteCooldown
	local list = invites[targetId] or {}
	invites[targetId] = list
	list[sender.UserId] = os.clock() + CONFIG.InviteSeconds
	send(targetId)
	send(sender.UserId, "Sent")
	task.delay(CONFIG.InviteSeconds, send, targetId)
end

local function respondTo(target: Player, senderId: unknown, accept: unknown)
	if type(senderId) ~= "number" or type(accept) ~= "boolean" or not limiter:check(target) then
		return
	end
	local list = invites[target.UserId]
	local expiresAt = if list then list[senderId] else nil
	if not list or not expiresAt then
		return
	end
	list[senderId] = nil
	local sender = Players:GetPlayerByUserId(senderId)
	if not accept or not sender or expiresAt <= os.clock() then
		send(target.UserId)
		return
	end
	local reason = blocked(sender, target)
	if reason then
		send(target.UserId, reason)
		return
	end
	local alliance = allianceOf[senderId] or { [senderId] = sender.DisplayName }
	alliance[target.UserId] = target.DisplayName
	allianceOf[senderId] = alliance
	allianceOf[target.UserId] = alliance
	broadcast(alliance, "Joined")
end

function AllianceService.IsAllied(a: Player, b: Player): boolean
	local alliance = allianceOf[a.UserId]
	return alliance ~= nil and alliance == allianceOf[b.UserId]
end

-- A player who changes team through Recruitment leaves their alliance (M15).
function AllianceService.LeaveAlliance(player: Player)
	remove(player.UserId)
end

function AllianceService.SetOpen(isOpen: boolean)
	open = isOpen
end

function AllianceService.Reset()
	local old = allianceOf
	allianceOf, invites, cooldown = {}, {}, {}
	for userId in old do
		send(userId)
	end
end

function AllianceService.Start()
	GroupService.SetAllianceResolver(AllianceService.IsAllied)
	Remotes.get("AllianceInvite").OnServerEvent:Connect(invite)
	Remotes.get("AllianceRespond").OnServerEvent:Connect(respondTo)
	Remotes.get("AllianceLeave").OnServerEvent:Connect(function(player: Player)
		if limiter:check(player) then
			remove(player.UserId)
		end
	end)
	Players.PlayerAdded:Connect(function(player)
		task.delay(5, send, player.UserId) -- restore the roster after a reconnect
	end)
	Players.PlayerRemoving:Connect(function(player)
		limiter:clear(player)
		invites[player.UserId] = nil
		local userId = player.UserId
		local alliance = allianceOf[userId]
		task.delay(CONFIG.DisconnectGrace, function()
			if allianceOf[userId] == alliance and not Players:GetPlayerByUserId(userId) then
				remove(userId)
			end
		end)
	end)
end

return AllianceService
