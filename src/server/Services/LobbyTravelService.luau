--!strict
-- LobbyTravelService: a menu opened in the lobby puts the player in front of its stall. The client only names the menu; the
-- place comes from WorldConfig.Lobby.MenuStalls. Refused outside the lobby, inside a start circle (it would drop the player
-- out of a team that is about to leave) and while moving to a match server.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local MatchServer = require(ServerScriptService.Systems.MatchServer)
local MoveGuard = require(ServerScriptService.Systems.MoveGuard)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local SessionService = require(ServerScriptService.Services.SessionService)

local STAND = 12 -- studs in front of the building
local SPREAD = 3 -- to both sides, so that players do not stand inside each other
local ROOT_HEIGHT = 3.2
local NEAR = 9 -- already there: do not move
local LOBBY_RADIUS = 160

local LobbyTravelService = {}

local limiter = RateLimiter.new(6, 5)
local random = Random.new()

-- The place in front of a stall, looking at it. nil = no such stall.
local function placeOf(stall: string): CFrame?
	local lobby = WorldConfig.Lobby
	local front: CFrame? = nil
	if stall == "Leaderboard" then
		local wall = lobby.LeaderboardMonument
		local at = lobby.Center + wall.Offset
		local target = lobby.Center + wall.LookAt
		front = CFrame.lookAt(at, Vector3.new(target.X, at.Y, target.Z))
			* CFrame.Angles(0, math.pi, 0)
	else
		for _, spec in lobby.Stations do
			if spec.Id == stall then
				front = CFrame.new(lobby.Center + spec.Offset)
					* CFrame.Angles(0, math.rad(spec.Yaw or 0), 0)
			end
		end
	end
	return if front then front * CFrame.new(0, ROOT_HEIGHT, STAND) else nil
end

local function inside(position: Vector3, offset: Vector3, size: Vector3): boolean
	local delta = position - (WorldConfig.Lobby.Center + offset)
	return math.abs(delta.X) <= size.X / 2 and math.abs(delta.Z) <= size.Z / 2
end

local function travel(player: Player, menu: any)
	if type(menu) ~= "string" or #menu > 24 or not limiter:check(player) then
		return
	end
	local lobby = WorldConfig.Lobby
	local stall = lobby.MenuStalls[menu]
	local place = if stall then placeOf(stall) else nil
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if
		not place
		or not character
		or not humanoid
		or humanoid.Health <= 0
		or not root
		or not root:IsA("BasePart")
		or SessionService.GetState() ~= "Lobby"
		or MatchServer.IsMatch
		or player:GetAttribute("MovingToMatch") == true
		or (root.Position - lobby.Center).Magnitude > LOBBY_RADIUS
		or inside(root.Position, lobby.ZoneOffset, lobby.ZoneSize)
		or inside(root.Position, lobby.SoloZoneOffset, lobby.SoloZoneSize)
	then
		return
	end
	if (root.Position - place.Position).Magnitude <= NEAR then
		return
	end
	humanoid.Sit = false
	MoveGuard.Allow(player)
	root.AssemblyLinearVelocity = Vector3.zero
	character:PivotTo(place * CFrame.new(random:NextNumber(-SPREAD, SPREAD), 0, 0))
end

function LobbyTravelService.Start()
	Remotes.get("LobbyTravel").OnServerEvent:Connect(travel)
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:clear(player)
	end)
end

return LobbyTravelService
