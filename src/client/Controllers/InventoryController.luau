--!strict
-- InventoryController: read-only mirror of the server inventory (GDD Bab 6.4 "Authority").
-- The server sends full snapshots; nothing here changes items.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

local state: Types.InventoryPayload =
	{ capacity = 0, slots = {}, hotbar = {}, selected = 0, armor = false }

local InventoryController = {}

-- Fires (payload: InventoryPayload) whenever the server sends a new snapshot.
InventoryController.Changed = Signal.new()

function InventoryController.GetState(): Types.InventoryPayload
	return state
end

function InventoryController.Start()
	local changedRemote = Remotes.get("InventoryChanged")
	local requestRemote = Remotes.get("RequestInventory")

	changedRemote.OnClientEvent:Connect(function(payload: Types.InventoryPayload)
		state = payload
		InventoryController.Changed:Fire(payload)
	end)

	-- Listener is connected: ask for the current snapshot.
	requestRemote:FireServer()
end

return InventoryController
