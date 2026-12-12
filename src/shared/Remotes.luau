--!strict
-- Remote registry. One RemoteEvent per action (GDD Bab 19.2); no generic remotes.
-- The server creates every remote once at boot (Remotes.createAll); both sides
-- fetch them by typed name with Remotes.get.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

export type RemoteName =
	"SessionStateChanged"
	| "PhaseChanged"
	| "RequestSessionState"
	| "LobbyStatusChanged"
	| "GroupPlaySolo"
	| "GroupCreate"
	| "GroupJoin"
	| "GroupLeave"
	| "GroupKick"
	| "GroupSetLock"
	| "GroupListUpdated"
	| "GroupResult"
	| "InventoryChanged"
	| "RequestInventory"
	| "GatherFeedback"
	| "LobbyStartRequest"

-- Add new remotes here (S->C notifications and C->S requests).
local REMOTE_NAMES: { RemoteName } = {
	"SessionStateChanged", -- S->C: session state + id
	"PhaseChanged", -- S->C: PhaseState
	"RequestSessionState", -- C->S: ask for a full snapshot (late join / controller start)
	"LobbyStatusChanged", -- S->C: player count, min players, countdown end
	"GroupPlaySolo", -- C->S: play as Solo
	"GroupCreate", -- C->S: (name: string) create a Permanent Team
	"GroupJoin", -- C->S: (groupId: string)
	"GroupLeave", -- C->S: leave current group
	"GroupKick", -- C->S: (userId: number) leader only
	"GroupSetLock", -- C->S: (locked: boolean) leader only
	"GroupListUpdated", -- S->C: GroupListPayload
	"GroupResult", -- S->C: GroupResultPayload
	"InventoryChanged", -- S->C: InventoryPayload (full snapshot, small enough for MVP)
	"RequestInventory", -- C->S: ask for the inventory snapshot (controller start)
	"GatherFeedback", -- S->C: GatherFeedbackPayload
	"LobbyStartRequest", -- C->S: press the Start button (starts the lobby countdown)
}

local FOLDER_NAME = "Remotes"

local Remotes = {}

function Remotes.createAll()
	assert(RunService:IsServer(), "Remotes.createAll is server-only")

	local existing = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	local folder: Instance
	if existing then
		folder = existing
	else
		local created = Instance.new("Folder")
		created.Name = FOLDER_NAME
		created.Parent = ReplicatedStorage
		folder = created
	end

	for _, name in REMOTE_NAMES do
		if not folder:FindFirstChild(name) then
			local remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = folder
		end
	end
end

function Remotes.get(name: RemoteName): RemoteEvent
	local folder = ReplicatedStorage:WaitForChild(FOLDER_NAME)
	local remote = folder:WaitForChild(name)
	assert(remote:IsA("RemoteEvent"), `Remote "{name}" is not a RemoteEvent`)
	return remote
end

return Remotes
