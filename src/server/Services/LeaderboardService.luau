--!strict
-- LeaderboardService (lobby hub): global top-10 boards kept in OrderedDataStores:
--   Nights survived, Escapes, Players defeated (from PlayerLifetimeStats) and Mission stars.
-- Only the server writes: after a durable save of a player's stats / profile it queues the new
-- TOTAL for each board (never a delta), and one write is made every WriteIntervalSeconds so the
-- DataStore budget is respected. Boards are fetched on request and cached CacheSeconds; a failed
-- read answers `available = false` and the client shows "could not be loaded".
-- Remote: LeaderboardRequest (C->S, boardId) -> LeaderboardData (S->C). Rate limited.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local ShopConfig = require(ReplicatedStorage.Shared.ShopConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local Services = ServerScriptService.Services
local PlayerProfileService = require(Services.PlayerProfileService)
local PlayerStatsService = require(Services.PlayerStatsService)

local CONFIG = ShopConfig.Leaderboard

type Cache = { entries: { Types.LeaderboardEntry }, available: boolean, fetchedAt: number }
type Write = { boardId: string, userId: number, value: number }

local LeaderboardService = {}

local stores: { [string]: OrderedDataStore } = {}
local caches: { [string]: Cache } = {}
local fetching: { [string]: boolean } = {}
local names: { [number]: string } = {}
local lastPushed: { [string]: number } = {} -- "<board>:<userId>" -> value already queued / written
local queue: { Write } = {}
local remote: RemoteEvent
local dataRemote: RemoteEvent
local limiter = RateLimiter.new(6, 10)

local function storeOf(board: ShopConfig.BoardDef): OrderedDataStore?
	local existing = stores[board.Id]
	if existing then
		return existing
	end
	local ok, result = pcall(function()
		return DataStoreService:GetOrderedDataStore(board.Store)
	end)
	if ok then
		stores[board.Id] = result
		return result
	end
	warn("[LeaderboardService] OrderedDataStore unavailable: " .. tostring(result))
	return nil
end

local function nameOf(userId: number): string
	local cached = names[userId]
	if cached then
		return cached
	end
	local player = Players:GetPlayerByUserId(userId)
	if player then
		names[userId] = player.DisplayName
		return player.DisplayName
	end
	local ok, result = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	local name = if ok and type(result) == "string" then result else "Player"
	names[userId] = name
	return name
end

-- Queues the player's new total for one board (only if it grew).
local function push(boardId: string, userId: number, value: number)
	local key = `{boardId}:{userId}`
	local floorValue = math.floor(value)
	if floorValue <= 0 or floorValue <= (lastPushed[key] or 0) then
		return
	end
	lastPushed[key] = floorValue
	table.insert(queue, { boardId = boardId, userId = userId, value = floorValue })
end

local function fetch(boardId: string): Cache
	local board = ShopConfig.GetBoard(boardId)
	local cache = caches[boardId]
	if cache and os.clock() - cache.fetchedAt < CONFIG.CacheSeconds then
		return cache
	end
	if fetching[boardId] then
		-- Somebody is already reading this board: wait for it instead of reading twice.
		local waited = 0
		while fetching[boardId] and waited < 10 do
			task.wait(0.2)
			waited += 0.2
		end
		return caches[boardId] or { entries = {}, available = false, fetchedAt = 0 }
	end
	fetching[boardId] = true
	local result: Cache = { entries = {}, available = false, fetchedAt = os.clock() }
	local dataStore = if board then storeOf(board) else nil
	if dataStore then
		local ok, pages = pcall(function()
			return dataStore:GetSortedAsync(false, CONFIG.Entries)
		end)
		if ok then
			local okPage, page = pcall(function()
				return pages:GetCurrentPage()
			end)
			if okPage then
				result.available = true
				for rank, item in page do
					local userId = tonumber(item.key)
					if userId and type(item.value) == "number" then
						table.insert(result.entries, {
							rank = rank,
							userId = userId,
							name = nameOf(userId),
							score = item.value,
						})
					end
				end
			end
		end
	end
	if result.available or not cache then
		caches[boardId] = result
	else
		result = cache -- keep the last good board if this read failed
	end
	fetching[boardId] = nil
	return result
end

function LeaderboardService.Init()
	dataRemote = Remotes.get("LeaderboardData")
	remote = Remotes.get("LeaderboardRequest")
end

function LeaderboardService.Start()
	PlayerStatsService.Saved:Connect(function(userId: number, totals: { [string]: number })
		for _, board in ShopConfig.Boards do
			if board.Field ~= "stars" then
				push(board.Id, userId, totals[board.Field] or 0)
			end
		end
	end)
	PlayerProfileService.Saved:Connect(function(userId: number, stars: number)
		push("stars", userId, stars)
	end)

	remote.OnServerEvent:Connect(function(player: Player, boardId: unknown)
		if typeof(boardId) ~= "string" or #boardId > 24 or not ShopConfig.GetBoard(boardId) then
			return
		end
		if not limiter:check(player) then
			return
		end
		local cache = fetch(boardId)
		local payload: Types.LeaderboardPayload = {
			board = boardId,
			entries = cache.entries,
			available = cache.available,
			updatedAt = workspace:GetServerTimeNow(),
		}
		dataRemote:FireClient(player, payload)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:clear(player)
	end)

	-- One OrderedDataStore write at a time, spread out.
	while true do
		task.wait(CONFIG.WriteIntervalSeconds)
		local item = table.remove(queue, 1)
		if item then
			local board = ShopConfig.GetBoard(item.boardId)
			local dataStore = if board then storeOf(board) else nil
			if dataStore then
				local ok, err = pcall(function()
					dataStore:SetAsync(tostring(item.userId), item.value)
				end)
				if not ok then
					warn("[LeaderboardService] write failed: " .. tostring(err))
					lastPushed[`{item.boardId}:{item.userId}`] = nil -- let a later save retry
				end
			end
		end
	end
end

return LeaderboardService
