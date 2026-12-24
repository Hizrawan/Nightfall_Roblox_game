--!strict
-- GroupController: mirrors the server's group list / lobby status and sends group requests.
-- It holds no authority: every action is validated by GroupService on the server, and the
-- UI always renders what the server last said.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

local groupList: Types.GroupListPayload = { teams = {}, mine = nil, formationOpen = true }
local lobbyStatus: Types.LobbyStatusPayload = {
	playerCount = 0,
	minPlayers = GameConfig.Lobby.MinPlayers,
	playersInZone = 0,
	waitForPlayers = GameConfig.Lobby.WaitForPlayers,
	circleFull = false,
	waitingForPlayers = false,
	countdownEndsAt = nil,
	countdownMode = nil,
}

local playSoloRemote: RemoteEvent? = nil
local createRemote: RemoteEvent? = nil
local joinRemote: RemoteEvent? = nil
local leaveRemote: RemoteEvent? = nil
local kickRemote: RemoteEvent? = nil
local lockRemote: RemoteEvent? = nil
local startRemote: RemoteEvent? = nil
local exitZoneRemote: RemoteEvent? = nil

local GroupController = {}

-- Fires (payload: GroupListPayload) when the group list or own group changes.
GroupController.Updated = Signal.new()
-- Fires (payload: GroupResultPayload) with the server's answer to an action.
GroupController.Result = Signal.new()
-- Fires (payload: LobbyStatusPayload) when lobby occupancy or start status changes.
GroupController.LobbyChanged = Signal.new()

function GroupController.GetState(): Types.GroupListPayload
	return groupList
end

function GroupController.GetLobbyStatus(): Types.LobbyStatusPayload
	return lobbyStatus
end

function GroupController.Start()
	local listRemote = Remotes.get("GroupListUpdated")
	local resultRemote = Remotes.get("GroupResult")
	local lobbyRemote = Remotes.get("LobbyStatusChanged")
	playSoloRemote = Remotes.get("GroupPlaySolo")
	createRemote = Remotes.get("GroupCreate")
	joinRemote = Remotes.get("GroupJoin")
	leaveRemote = Remotes.get("GroupLeave")
	kickRemote = Remotes.get("GroupKick")
	lockRemote = Remotes.get("GroupSetLock")
	startRemote = Remotes.get("LobbyStartRequest")
	exitZoneRemote = Remotes.get("LobbyZoneExit")

	listRemote.OnClientEvent:Connect(function(payload: Types.GroupListPayload)
		groupList = payload
		GroupController.Updated:Fire(payload)
	end)
	resultRemote.OnClientEvent:Connect(function(payload: Types.GroupResultPayload)
		GroupController.Result:Fire(payload)
	end)
	lobbyRemote.OnClientEvent:Connect(function(payload: Types.LobbyStatusPayload)
		lobbyStatus = payload
		GroupController.LobbyChanged:Fire(payload)
	end)
	-- Controllers start concurrently, so ask for our own snapshot now that the listeners
	-- exist (the server answers with session, phase, lobby status and group list).
	Remotes.get("RequestSessionState"):FireServer()
end

function GroupController.PlaySolo()
	if playSoloRemote then
		playSoloRemote:FireServer()
	end
end

function GroupController.CreateTeam(name: string)
	if createRemote then
		createRemote:FireServer(name)
	end
end

function GroupController.Join(groupId: string)
	if joinRemote then
		joinRemote:FireServer(groupId)
	end
end

function GroupController.Leave()
	if leaveRemote then
		leaveRemote:FireServer()
	end
end

function GroupController.Kick(userId: number)
	if kickRemote then
		kickRemote:FireServer(userId)
	end
end

function GroupController.SetLock(locked: boolean)
	if lockRemote then
		lockRemote:FireServer(locked)
	end
end

-- Start choice is an intent; the server checks the player's zone and group.
function GroupController.StartSession(mode: Types.LobbyStartMode)
	if startRemote then
		startRemote:FireServer(mode)
	end
end

-- Close / Leave in the lobby GUI: asks the server to walk the player out of the Gathering Point box.
function GroupController.ExitLobbyZone()
	if exitZoneRemote then
		exitZoneRemote:FireServer()
	end
end

return GroupController
