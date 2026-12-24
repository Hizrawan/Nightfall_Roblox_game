--!strict
-- MatchServer: public servers are lobbies that never close; every match runs in its own reserved server of the same
-- place, so new players always land in a lobby and nobody can enter a match that has started.
--   lobby server: Send(players, groups) writes the roster to MemoryStore and teleports them together
--   match server: LoadRoster() reads it; ReturnToLobby(players) sends players back to a public server
--   lobby list: every lobby server lists its players in MemoryStore, so ReturnToBestLobby can pick one
--   rejoin: the match server keeps a short-lived record per player still in the match; a lobby server reads it
-- Studio and private (VIP) servers are neither: the match runs in place there.

local HttpService = game:GetService("HttpService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local LobbyPick = require(ReplicatedStorage.Shared.LobbyPick)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local CONFIG = GameConfig.MatchServer

export type RosterGroup = {
	name: string,
	kind: "Solo" | "Team",
	leaderId: number,
	members: { number },
}
export type Roster = { groups: { RosterGroup }, startedBy: string?, solo: boolean? } -- solo: Solo Mode

local active = CONFIG.Enabled and (not RunService:IsStudio() or GameConfig.Dev.TestMatchServers)
local rosters = MemoryStoreService:GetHashMap("MatchRosters_v1")
local rejoins = MemoryStoreService:GetHashMap("MatchRejoin_v1")
local lobbies = MemoryStoreService:GetSortedMap("Lobbies_v1") -- JobId -> players, sorted by how many
local retries: { [number]: number } = {}

-- Studio teleports open a new test server but leave PrivateServerId empty, so with Dev.TestMatchServers the id is
-- handed over through MemoryStore (Studio has its own, live servers never see it).
local STUDIO_KEY = "StudioNextMatch"
local serverId = game.PrivateServerId
if active and RunService:IsStudio() then
	pcall(function()
		serverId = rosters:GetAsync(STUDIO_KEY) or ""
		rosters:RemoveAsync(STUDIO_KEY)
	end)
end

local MatchServer = {}

MatchServer.IsLobby = active and serverId == ""
MatchServer.IsMatch = active and serverId ~= "" and game.PrivateServerOwnerId == 0

-- Fires (player: Player) when a teleport finally failed and the player is still here.
MatchServer.Failed = Signal.new()

local function try(what: string, call: () -> any): (boolean, any)
	local result: any = nil
	for attempt = 1, CONFIG.TeleportAttempts do
		local ok, value = pcall(call)
		if ok then
			return true, value
		end
		result = value
		if attempt < CONFIG.TeleportAttempts then
			task.wait(1)
		end
	end
	warn(`[MatchServer] {what} failed: {tostring(result)}`)
	return false, nil
end

local function present(players: { Player }): { Player }
	local out: { Player } = {}
	for _, player in players do
		if player.Parent == Players then
			table.insert(out, player)
		end
	end
	return out
end

local function toReserved(players: { Player }, id: string): boolean
	if RunService:IsStudio() then
		pcall(rosters.SetAsync, rosters, STUDIO_KEY, id, 60)
	end
	local ok = try("teleport to match", function()
		local here = present(players)
		if #here > 0 then
			local options = Instance.new("TeleportOptions")
			options.ReservedServerId = id
			TeleportService:TeleportAsync(game.PlaceId, here, options)
		end
		return nil
	end)
	return ok
end

-- Lobby server. Yields. The roster lives in MemoryStore because teleport data can be read and changed by the client.
function MatchServer.Send(players: { Player }, groups: { RosterGroup }, solo: boolean?): boolean
	local id = HttpService:GenerateGUID(false)
	local roster: Roster = { groups = groups, solo = solo }
	local saved = try("save roster", function()
		return rosters:SetAsync(id, roster, CONFIG.RosterSeconds)
	end)
	return saved and toReserved(players, id)
end

-- Match server. Yields. nil: nobody sent a match here, or it already ran in an older copy of this server.
function MatchServer.LoadRoster(): Roster?
	local ok, claimed = try("load roster", function()
		return rosters:UpdateAsync(serverId, function(value: any)
			if type(value) ~= "table" or (value.startedBy and value.startedBy ~= game.JobId) then
				return nil
			end
			value.startedBy = game.JobId
			return value
		end, CONFIG.RosterSeconds)
	end)
	return if ok then claimed else nil
end

-- Match server. Players still in the match may come back after a disconnect.
function MatchServer.KeepRejoin(userIds: { number })
	for _, userId in userIds do
		task.spawn(pcall, function()
			rejoins:SetAsync(tostring(userId), { id = serverId }, CONFIG.RejoinSeconds)
		end)
	end
end

function MatchServer.DropRejoin(userIds: { number })
	for _, userId in userIds do
		task.spawn(pcall, function()
			rejoins:RemoveAsync(tostring(userId))
		end)
	end
end

-- Lobby server. Yields. The match this player dropped out of, while it still runs.
function MatchServer.FindRejoin(player: Player): string?
	local ok, value = pcall(function()
		return rejoins:GetAsync(tostring(player.UserId))
	end)
	return if ok and type(value) == "table" and type(value.id) == "string" then value.id else nil
end

function MatchServer.Rejoin(player: Player, id: string): boolean
	return toReserved({ player }, id)
end

-- Match server. Yields. Without a server id Roblox matchmaking picks a public server (never a reserved one).
function MatchServer.ReturnToLobby(players: { Player }): boolean
	local here = present(players)
	if #here > 0 then
		return (
			try("return to lobby", function()
				TeleportService:TeleportAsync(game.PlaceId, present(players))
				return nil
			end)
		)
	end
	return true
end

local function friendsOf(userId: number): { [number]: boolean }
	local friends: { [number]: boolean } = {}
	pcall(function()
		local pages = Players:GetFriendsAsync(userId)
		while true do
			for _, friend in pages:GetCurrentPage() do
				friends[friend.Id] = true
			end
			if pages.IsFinished then
				break
			end
			pages:AdvanceToNextPageAsync()
		end
	end)
	return friends
end

-- Match server. Yields. The lobby with the most friends of this player, else the one with the most players; when the
-- list is empty or that lobby can not be entered, Roblox picks one. false = the player is still here.
function MatchServer.ReturnToBestLobby(player: Player): boolean
	local listed: { LobbyPick.Lobby } = {}
	local ok, items = pcall(lobbies.GetRangeAsync, lobbies, Enum.SortDirection.Descending, 200)
	if ok then
		for _, item in items :: { any } do
			local value = item.value
			if type(value) == "table" and type(value.players) == "table" then
				table.insert(listed, { id = item.key, players = value.players, max = value.max })
			end
		end
	else
		warn(`[MatchServer] lobby list failed: {tostring(items)}`)
	end
	local best = if #listed > 0 then LobbyPick.Best(listed, friendsOf(player.UserId)) else nil
	if best and player.Parent == Players then
		local sent = pcall(function()
			local options = Instance.new("TeleportOptions")
			options.ServerInstanceId = best
			TeleportService:TeleportAsync(game.PlaceId, { player }, options)
		end)
		if sent then
			return true
		end
	end
	return MatchServer.ReturnToLobby({ player })
end

local function listLobby()
	while true do
		local ids: { number } = {}
		for _, player in Players:GetPlayers() do
			table.insert(ids, player.UserId)
		end
		pcall(
			lobbies.SetAsync,
			lobbies,
			game.JobId,
			{ players = ids, max = Players.MaxPlayers },
			CONFIG.LobbyListSeconds * 3,
			#ids
		)
		task.wait(CONFIG.LobbyListSeconds)
	end
end

if MatchServer.IsLobby and game.JobId ~= "" then
	task.spawn(listLobby)
	game:BindToClose(function()
		pcall(lobbies.RemoveAsync, lobbies, game.JobId)
	end)
end

if active then
	TeleportService.TeleportInitFailed:Connect(
		function(
			player: Player,
			result: Enum.TeleportResult,
			message: string,
			placeId: number,
			options: Instance?
		)
			local count = (retries[player.UserId] or 0) + 1
			retries[player.UserId] = count
			warn(`[MatchServer] teleport of {player.Name} failed ({result.Name}): {message}`)
			if count > 3 then
				retries[player.UserId] = nil
				MatchServer.Failed:Fire(player)
				return
			end
			task.wait(if result == Enum.TeleportResult.Flooded then 15 else 2)
			if player.Parent == Players then
				local again = options
				if again and again:IsA("TeleportOptions") and again.ServerInstanceId ~= "" then
					again = nil -- that lobby is full or closed by now: let Roblox pick one
				end
				local ok = pcall(function()
					TeleportService:TeleportAsync(placeId, { player }, again :: any)
				end)
				if not ok then
					retries[player.UserId] = nil
					MatchServer.Failed:Fire(player)
				end
			end
		end
	)
	Players.PlayerRemoving:Connect(function(player: Player)
		retries[player.UserId] = nil
	end)
end
workspace:SetAttribute("MatchServer", MatchServer.IsMatch)

return MatchServer
