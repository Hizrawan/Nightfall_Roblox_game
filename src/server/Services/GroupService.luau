--!strict
-- GroupService (GDD Bab 4, 5, 19.3.3): Solo/Team groups, roster, leader, capacity, lock and
-- the Self/Team/Alliance/Hostile relation. Every player is in at most one Group; Solo is a
-- Group of one. Formation actions are only valid while the formation gate is open, which
-- SessionService opens in Lobby and closes otherwise (this service is lower-level and never
-- requires SessionService).
-- Remote handlers follow the ladder: type -> rate limit -> state -> rules -> execute.
-- Not yet handled: leader transfer on mid-session disconnect (membership is kept for the
-- reconnect grace period, a later milestone).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local TextService = game:GetService("TextService")

local DistrictMath = require(ReplicatedStorage.Shared.DistrictMath)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)

local groups: { [string]: Types.GroupData } = {}
local playerGroup: { [number]: string } = {}
local nextGroupNumber = 0
local formationOpen = true
local groupLimit = GameConfig.Social.MaxGroups
local broadcastQueued = false
local allianceResolver: ((a: Player, b: Player) -> boolean)? = nil

local listRemote: RemoteEvent
local resultRemote: RemoteEvent

local playSoloLimiter = RateLimiter.new(4, 5)
local createLimiter = RateLimiter.new(3, 10)
local joinLimiter = RateLimiter.new(6, 5)
local leaveLimiter = RateLimiter.new(4, 5)
local kickLimiter = RateLimiter.new(6, 5)
local lockLimiter = RateLimiter.new(6, 5)
local allLimiters =
	{ playSoloLimiter, createLimiter, joinLimiter, leaveLimiter, kickLimiter, lockLimiter }

local GroupService = {}

-- Fires () after any change to groups or membership.
GroupService.GroupsChanged = Signal.new()

local function nameOf(userId: number): string
	local player = Players:GetPlayerByUserId(userId)
	return if player then player.DisplayName else "Player"
end

local function buildTeams(): { Types.GroupSummary }
	local teams: { Types.GroupSummary } = {}
	for _, group in groups do
		if group.kind == "Team" then
			table.insert(teams, {
				id = group.id,
				name = group.name,
				leaderName = nameOf(group.leaderId),
				memberCount = #group.members,
				capacity = GameConfig.Social.TeamCapacity,
				locked = group.locked,
			})
		end
	end
	table.sort(teams, function(a: Types.GroupSummary, b: Types.GroupSummary)
		return (tonumber(string.sub(a.id, 2)) or 0) < (tonumber(string.sub(b.id, 2)) or 0)
	end)
	return teams
end

local function buildMine(player: Player): Types.MyGroupInfo?
	local groupId = playerGroup[player.UserId]
	local group = if groupId then groups[groupId] else nil
	if not group then
		return nil
	end
	local members: { Types.GroupMemberInfo } = {}
	for _, userId in group.members do
		table.insert(members, { userId = userId, name = nameOf(userId) })
	end
	return {
		id = group.id,
		name = group.name,
		kind = group.kind,
		leaderId = group.leaderId,
		locked = group.locked,
		members = members,
	}
end

local function sendList(player: Player, teams: { Types.GroupSummary })
	local payload: Types.GroupListPayload = {
		teams = teams,
		mine = buildMine(player),
		formationOpen = formationOpen,
	}
	listRemote:FireClient(player, payload)
end

-- Coalesces bursts of changes into one broadcast per frame.
local function queueBroadcast()
	if broadcastQueued then
		return
	end
	broadcastQueued = true
	task.defer(function()
		broadcastQueued = false
		local teams = buildTeams()
		for _, player in Players:GetPlayers() do
			sendList(player, teams)
		end
	end)
end

local function changed()
	queueBroadcast()
	GroupService.GroupsChanged:Fire()
end

local function respond(player: Player, action: string, ok: boolean, reason: string?)
	local payload: Types.GroupResultPayload = { action = action, ok = ok, reason = reason }
	resultRemote:FireClient(player, payload)
end

local function addGroup(kind: "Solo" | "Team", name: string, leader: Player): Types.GroupData
	nextGroupNumber += 1
	local group: Types.GroupData = {
		id = `G{nextGroupNumber}`,
		kind = kind,
		name = name,
		leaderId = leader.UserId,
		members = { leader.UserId },
		originalMembers = {},
		locked = false,
		baseId = nil,
		allianceId = nil,
	}
	groups[group.id] = group
	playerGroup[leader.UserId] = group.id
	return group
end

-- Removes a member; the oldest remaining member becomes leader; empty groups are deleted.
local function removeMember(userId: number)
	local groupId = playerGroup[userId]
	playerGroup[userId] = nil
	local group = if groupId then groups[groupId] else nil
	if not group then
		return
	end
	local index = table.find(group.members, userId)
	if index then
		table.remove(group.members, index)
	end
	if #group.members == 0 then
		groups[group.id] = nil
	elseif group.leaderId == userId then
		group.leaderId = group.members[1]
	end
end

-- Solo players and teams alike: every group needs its own district.
local function countGroups(): number
	local count = 0
	for _ in groups do
		count += 1
	end
	return count
end

-- Trims, collapses whitespace and checks length/characters. Returns nil if invalid.
local function sanitizeName(raw: string): string?
	if #raw > 100 then
		return nil
	end
	local trimmed = string.match(raw, "^%s*(.-)%s*$")
	if not trimmed then
		return nil
	end
	local collapsed = string.gsub(trimmed, "%s+", " ")
	if string.find(collapsed, "%c") then
		return nil
	end
	local length = utf8.len(collapsed)
	if
		not length
		or length < GameConfig.Social.TeamNameMinLength
		or length > GameConfig.Social.TeamNameMaxLength
	then
		return nil
	end
	return collapsed
end

-- Async: yields. Team names are visible to everyone, so use the broadcast-safe filter.
local function filterName(name: string, player: Player): string?
	local ok, result = pcall(function()
		return TextService:FilterStringAsync(name, player.UserId)
	end)
	if not ok then
		-- Studio without filter access: accept the name so local testing still works.
		return if RunService:IsStudio() then name else nil
	end
	local filterResult = result :: TextFilterResult
	local okText, text = pcall(function()
		return filterResult:GetNonChatStringForBroadcastAsync()
	end)
	if not okText then
		return nil
	end
	return text :: string
end

function GroupService.Init()
	listRemote = Remotes.get("GroupListUpdated")
	resultRemote = Remotes.get("GroupResult")
end

function GroupService.Start()
	local playSoloRemote = Remotes.get("GroupPlaySolo")
	local createRemote = Remotes.get("GroupCreate")
	local joinRemote = Remotes.get("GroupJoin")
	local leaveRemote = Remotes.get("GroupLeave")
	local kickRemote = Remotes.get("GroupKick")
	local lockRemote = Remotes.get("GroupSetLock")

	playSoloRemote.OnServerEvent:Connect(function(player: Player)
		if not playSoloLimiter:check(player) then
			return
		end
		respond(player, "PlaySolo", GroupService.CreateSolo(player))
	end)

	createRemote.OnServerEvent:Connect(function(player: Player, rawName: unknown)
		if typeof(rawName) ~= "string" then
			return
		end
		if not createLimiter:check(player) then
			return
		end
		-- Cheap rejections before the async filter call.
		if not formationOpen then
			respond(player, "CreateTeam", false, "FormationClosed")
			return
		end
		if playerGroup[player.UserId] then
			respond(player, "CreateTeam", false, "AlreadyInGroup")
			return
		end
		local name = sanitizeName(rawName)
		if not name then
			respond(player, "CreateTeam", false, "InvalidName")
			return
		end
		local filtered = filterName(name, player)
		if not filtered then
			respond(player, "CreateTeam", false, "InvalidName")
			return
		end
		if player.Parent == nil then
			return
		end
		-- State may have changed while yielding; CreateTeam re-validates everything.
		respond(player, "CreateTeam", GroupService.CreateTeam(player, filtered))
	end)

	joinRemote.OnServerEvent:Connect(function(player: Player, groupId: unknown)
		if typeof(groupId) ~= "string" or #groupId > 12 then
			return
		end
		if not joinLimiter:check(player) then
			return
		end
		respond(player, "JoinGroup", GroupService.JoinGroup(player, groupId))
	end)

	leaveRemote.OnServerEvent:Connect(function(player: Player)
		if not leaveLimiter:check(player) then
			return
		end
		respond(player, "LeaveGroup", GroupService.LeaveGroup(player))
	end)

	kickRemote.OnServerEvent:Connect(function(player: Player, targetUserId: unknown)
		if typeof(targetUserId) ~= "number" then
			return
		end
		if targetUserId ~= targetUserId or targetUserId % 1 ~= 0 or targetUserId <= 0 then
			return
		end
		if not kickLimiter:check(player) then
			return
		end
		respond(player, "KickMember", GroupService.KickMember(player, targetUserId))
	end)

	lockRemote.OnServerEvent:Connect(function(player: Player, locked: unknown)
		if typeof(locked) ~= "boolean" then
			return
		end
		if not lockLimiter:check(player) then
			return
		end
		respond(player, "SetLock", GroupService.SetLocked(player, locked))
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		for _, limiter in allLimiters do
			limiter:clear(player)
		end
		-- In the lobby a leaving player frees their slot. Mid-session the membership is kept
		-- for the reconnect grace period (later milestone).
		if formationOpen and playerGroup[player.UserId] then
			removeMember(player.UserId)
			changed()
		end
	end)
end

-- Opened by SessionService in Lobby, closed in every other state.
function GroupService.SetFormationOpen(open: boolean)
	if formationOpen == open then
		return
	end
	formationOpen = open
	queueBroadcast()
end

-- A lobby server holds the groups of several matches at once (SessionService checks the limit per match).
function GroupService.SetGroupLimit(limit: number)
	groupLimit = limit
end

-- Match server: rebuilds a group the lobby server sent, with the members who are here. nil if nobody is.
function GroupService.Restore(
	name: string,
	kind: "Solo" | "Team",
	leaderId: number,
	members: { number }
): string?
	local here: { Player } = {}
	for _, userId in members do
		local player = Players:GetPlayerByUserId(userId)
		if player and not playerGroup[userId] then
			table.insert(here, if userId == leaderId then 1 else #here + 1, player)
		end
	end
	if #here == 0 then
		return nil
	end
	local group = addGroup(kind, name, here[1])
	for index = 2, #here do
		table.insert(group.members, here[index].UserId)
		playerGroup[here[index].UserId] = group.id
	end
	changed()
	return group.id
end

-- Match server: a member who arrived after the start joins the team they were sent with.
function GroupService.AddLate(player: Player, groupId: string): boolean
	local group = groups[groupId]
	if
		not group
		or playerGroup[player.UserId]
		or #group.members >= GameConfig.Social.TeamCapacity
	then
		return false
	end
	table.insert(group.members, player.UserId)
	table.insert(group.originalMembers, player.UserId)
	playerGroup[player.UserId] = groupId
	changed()
	return true
end

-- Registered by AllianceService later so GetRelation can return "Alliance".
function GroupService.SetAllianceResolver(resolver: (a: Player, b: Player) -> boolean)
	allianceResolver = resolver
end

function GroupService.CreateSolo(player: Player): (boolean, string?)
	if not formationOpen then
		return false, "FormationClosed"
	end
	if playerGroup[player.UserId] then
		return false, "AlreadyInGroup"
	end
	if countGroups() >= groupLimit then
		return false, "TooManyTeams"
	end
	addGroup("Solo", player.DisplayName, player)
	changed()
	return true, nil
end

-- Bypasses the formation gate: auto-solo at session start and late join.
function GroupService.ForceSolo(player: Player): Types.GroupData
	local existingId = playerGroup[player.UserId]
	local existing = if existingId then groups[existingId] else nil
	if existing then
		return existing
	end
	local group = addGroup("Solo", player.DisplayName, player)
	group.locked = true
	group.originalMembers = { player.UserId }
	changed()
	return group
end

-- Breaks a group into one locked Solo group per member (CTF defeat, GDD 13.2). A Solo group is
-- returned unchanged. Bypasses the formation gate. Returns the groups the members now belong to.
function GroupService.SplitToSolos(group: Types.GroupData): { Types.GroupData }
	if group.kind == "Solo" then
		return { group }
	end
	local result: { Types.GroupData } = {}
	local memberIds = table.clone(group.members)
	for _, userId in memberIds do
		removeMember(userId)
	end
	for _, userId in memberIds do
		local player = Players:GetPlayerByUserId(userId)
		if player then
			local solo = addGroup("Solo", player.DisplayName, player)
			solo.locked = true
			solo.originalMembers = { userId }
			table.insert(result, solo)
		end
	end
	changed()
	return result
end

-- Recruitment Join (GDD 8.2): moves a defeated player into the winner's group. Bypasses the
-- formation gate and the lock but not the capacity. A Solo winner becomes a Team. The player is
-- not added to originalMembers (those are the session-start roster for base / Surrender rules).
function GroupService.Recruit(player: Player, targetGroupId: string): (boolean, string?)
	local target = groups[targetGroupId]
	if not target then
		return false, "GroupNotFound"
	end
	if playerGroup[player.UserId] == targetGroupId then
		return false, "AlreadyInGroup"
	end
	if #target.members >= GameConfig.Social.TeamCapacity then
		return false, "GroupFull"
	end
	removeMember(player.UserId)
	table.insert(target.members, player.UserId)
	playerGroup[player.UserId] = target.id
	if target.kind == "Solo" then
		target.kind = "Team"
	end
	changed()
	return true, nil
end

-- Recruitment Reject (GDD 8.2): a Team member leaves the team and plays as a locked Solo.
-- A group of one is returned unchanged.
function GroupService.DetachToSolo(player: Player): Types.GroupData?
	local currentId = playerGroup[player.UserId]
	local current = if currentId then groups[currentId] else nil
	if not current then
		return nil
	end
	if current.kind == "Solo" or #current.members <= 1 then
		return current
	end
	removeMember(player.UserId)
	local solo = addGroup("Solo", player.DisplayName, player)
	solo.locked = true
	solo.originalMembers = { player.UserId }
	changed()
	return solo
end

-- `name` must already be filtered (the remote handler does that).
function GroupService.CreateTeam(player: Player, name: string): (boolean, string?)
	if not formationOpen then
		return false, "FormationClosed"
	end
	if playerGroup[player.UserId] then
		return false, "AlreadyInGroup"
	end
	if countGroups() >= groupLimit then
		return false, "TooManyTeams"
	end
	addGroup("Team", name, player)
	changed()
	return true, nil
end

function GroupService.JoinGroup(player: Player, groupId: string): (boolean, string?)
	if not formationOpen then
		return false, "FormationClosed"
	end
	if playerGroup[player.UserId] then
		return false, "AlreadyInGroup"
	end
	local group = groups[groupId]
	if not group or group.kind ~= "Team" then
		return false, "GroupNotFound"
	end
	if group.locked then
		return false, "GroupLocked"
	end
	-- No yields between this check and the insert, so two players racing for the last
	-- slot are processed in order and the second is rejected.
	if #group.members >= GameConfig.Social.TeamCapacity then
		return false, "GroupFull"
	end
	table.insert(group.members, player.UserId)
	playerGroup[player.UserId] = group.id
	changed()
	return true, nil
end

function GroupService.LeaveGroup(player: Player): (boolean, string?)
	if not formationOpen then
		return false, "FormationClosed"
	end
	if not playerGroup[player.UserId] then
		return false, "NoGroup"
	end
	removeMember(player.UserId)
	changed()
	return true, nil
end

function GroupService.KickMember(leader: Player, targetUserId: number): (boolean, string?)
	if not formationOpen then
		return false, "FormationClosed"
	end
	local group = GroupService.GetGroupOf(leader)
	if not group then
		return false, "NoGroup"
	end
	if group.leaderId ~= leader.UserId then
		return false, "NotLeader"
	end
	if targetUserId == leader.UserId then
		return false, "CannotKickSelf"
	end
	if not table.find(group.members, targetUserId) then
		return false, "TargetNotMember"
	end
	removeMember(targetUserId)
	local target = Players:GetPlayerByUserId(targetUserId)
	if target then
		respond(target, "Kicked", false, "Kicked")
	end
	changed()
	return true, nil
end

function GroupService.SetLocked(leader: Player, locked: boolean): (boolean, string?)
	if not formationOpen then
		return false, "FormationClosed"
	end
	local group = GroupService.GetGroupOf(leader)
	if not group then
		return false, "NoGroup"
	end
	if group.leaderId ~= leader.UserId then
		return false, "NotLeader"
	end
	group.locked = locked
	changed()
	return true, nil
end

function GroupService.TransferLeader(leader: Player, targetUserId: number): (boolean, string?)
	if not formationOpen then
		return false, "FormationClosed"
	end
	local group = GroupService.GetGroupOf(leader)
	if not group then
		return false, "NoGroup"
	end
	if group.leaderId ~= leader.UserId then
		return false, "NotLeader"
	end
	if not table.find(group.members, targetUserId) then
		return false, "TargetNotMember"
	end
	group.leaderId = targetUserId
	changed()
	return true, nil
end

-- Called at session start: locks every group and records the original roster
-- (used later by base ownership and Surrender rules).
function GroupService.LockAll()
	for _, group in groups do
		group.locked = true
		group.originalMembers = table.clone(group.members)
	end
	changed()
end

-- Players who never chose play Solo while there are districts left, otherwise they are put together in teams.
-- Who ends up together is random. `free` = groups that may still be made (a lobby server knows how many fit in the match).
-- Returns the players who did not fit; they wait in the lobby.
function GroupService.AssignUnassigned(players: { Player }, free: number?): { Player }
	local ids: { number } = {}
	local byId: { [number]: Player } = {}
	for _, player in players do
		if not playerGroup[player.UserId] then
			table.insert(ids, player.UserId)
			byId[player.UserId] = player
		end
	end
	Random.new():Shuffle(ids)
	local made, left = DistrictMath.Distribute(
		ids,
		math.max(0, free or groupLimit - countGroups()),
		GameConfig.Social.TeamCapacity
	)
	for _, members in made do
		local leader = byId[members[1]]
		local group = addGroup(if #members == 1 then "Solo" else "Team", leader.DisplayName, leader)
		for index = 2, #members do
			table.insert(group.members, members[index])
			playerGroup[members[index]] = group.id
		end
	end
	local waiting: { Player } = {}
	for _, userId in left do
		table.insert(waiting, byId[userId])
	end
	changed()
	return waiting
end

-- Removes a team that lost the match (MatchService).
function GroupService.Disband(group: Types.GroupData)
	for _, userId in group.members do
		playerGroup[userId] = nil
	end
	groups[group.id] = nil
	changed()
end

function GroupService.GetGroupOf(player: Player): Types.GroupData?
	local groupId = playerGroup[player.UserId]
	return if groupId then groups[groupId] else nil
end

function GroupService.GetGroupById(groupId: string): Types.GroupData?
	return groups[groupId]
end

function GroupService.GetGroups(): { [string]: Types.GroupData }
	return groups
end

-- Online Player objects of a group's current members.
function GroupService.GetMemberPlayers(group: Types.GroupData): { Player }
	local result: { Player } = {}
	for _, userId in group.members do
		local player = Players:GetPlayerByUserId(userId)
		if player then
			table.insert(result, player)
		end
	end
	return result
end

-- The single source of truth for relations; other systems must call this, not copy the logic.
function GroupService.GetRelation(a: Player, b: Player): Types.Relation
	if a == b then
		return "Self"
	end
	local groupA = GroupService.GetGroupOf(a)
	local groupB = GroupService.GetGroupOf(b)
	if groupA and groupB and groupA.id == groupB.id then
		return "Team"
	end
	local resolver = allianceResolver
	if resolver and resolver(a, b) then
		return "Alliance"
	end
	return "Hostile"
end

function GroupService.SendSnapshot(player: Player)
	sendList(player, buildTeams())
end

-- Clears every group (identity of the `groups` table is preserved for holders of it).
function GroupService.Reset()
	table.clear(groups)
	table.clear(playerGroup)
	nextGroupNumber = 0
	queueBroadcast()
end

return GroupService
