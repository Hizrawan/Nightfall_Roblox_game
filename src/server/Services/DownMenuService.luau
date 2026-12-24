--!strict
-- DownMenuService: what a downed player can choose besides waiting (docs/DISTRICTS.md).
--   Watch the team: the camera follows a teammate who is in the server. Only the own team, only while down; the server
--     loads the area around that teammate for this player (StreamingEnabled) and says who is watched through the player
--     attribute "Spectating".
--   Return to lobby: leaves the match for the lobby server with the most friends, else the most players. It counts as
--     leaving: the body stays, and the lobby offers the way back while the match runs.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local MatchServer = require(ServerScriptService.Systems.MatchServer)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local Services = ServerScriptService.Services
local DownService = require(Services.DownService)
local GroupService = require(Services.GroupService)
local MatchService = require(Services.MatchService)

local CHECK_SECONDS = 0.25

type Watch = { target: Player, focus: BasePart? }

local watching: { [Player]: Watch } = {}
local watchLimiter = RateLimiter.new(12, 4)
local leaveLimiter = RateLimiter.new(2, 4)

local DownMenuService = {}

local function setFocus(player: Player, watch: Watch, part: BasePart?)
	if watch.focus == part then
		return
	end
	if watch.focus then
		player:RemoveReplicationFocus(watch.focus)
	end
	watch.focus = part
	if part then
		player:AddReplicationFocus(part)
	end
end

local function stop(player: Player)
	local watch = watching[player]
	if watch then
		watching[player] = nil
		player:SetAttribute("Spectating", nil)
		setFocus(player, watch, nil)
	end
end

local function mayWatch(player: Player, target: Player): boolean
	local group = GroupService.GetGroupOf(player)
	return player ~= target
		and target.Parent == Players
		and group ~= nil
		and group == GroupService.GetGroupOf(target)
		and DownService.IsDown(player)
end

local function follow(player: Player, watch: Watch)
	local character = watch.target.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	setFocus(player, watch, if root and root:IsA("BasePart") then root else nil)
end

local function onWatch(player: Player, userId: unknown)
	if not watchLimiter:check(player) then
		return
	end
	local target = if type(userId) == "number" and userId == userId
		then Players:GetPlayerByUserId(userId)
		else nil
	if not target or not mayWatch(player, target) then
		stop(player)
		return
	end
	local watch: Watch = watching[player] or { target = target, focus = nil }
	watch.target = target
	watching[player] = watch
	follow(player, watch)
	player:SetAttribute("Spectating", target.UserId)
end

local function leaveFailed(player: Player)
	if player.Parent == Players and player:GetAttribute("LeavingMatch") == true then
		player:SetAttribute("LeavingMatch", nil)
		Remotes.get("DownNotice"):FireClient(player, "LeaveFailed")
	end
end

local function onLeave(player: Player)
	if
		not leaveLimiter:check(player)
		or not DownService.IsDown(player)
		or player:GetAttribute("LeavingMatch") == true
	then
		return
	end
	if MatchServer.IsMatch then
		player:SetAttribute("LeavingMatch", true)
		if not MatchServer.ReturnToBestLobby(player) then
			leaveFailed(player)
		end
		return
	end
	-- Studio and private servers have the lobby in the same server. A solo player gives up and stands there at once;
	-- a team member can not leave the team behind without another server to go to.
	local group = GroupService.GetGroupOf(player)
	if group and group.kind == "Solo" then
		MatchService.Defeat(group, "Wiped")
	else
		Remotes.get("DownNotice"):FireClient(player, "LeaveLive")
	end
end

function DownMenuService.Start()
	Remotes.get("SpectateTeam").OnServerEvent:Connect(onWatch)
	Remotes.get("DownLeave").OnServerEvent:Connect(onLeave)
	MatchServer.Failed:Connect(leaveFailed)
	Players.PlayerRemoving:Connect(function(player: Player)
		watching[player] = nil
		watchLimiter:clear(player)
		leaveLimiter:clear(player)
	end)
	while true do
		task.wait(CHECK_SECONDS)
		for player, watch in table.clone(watching) do
			if mayWatch(player, watch.target) then
				follow(player, watch) -- a new character after a respawn
			else
				stop(player)
			end
		end
	end
end

return DownMenuService
