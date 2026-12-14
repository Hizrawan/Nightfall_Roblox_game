--!strict
-- ProgressionController (L1): keeps the player's own meta-game snapshot (coins, level, xp, missions...)
-- that the server pushes through `ProgressionUpdated`. No screen yet: the rank and coin HUD (L2/L3),
-- the mission board (L5) and the shop (L8) read it through `Get()` / `Changed` or UIState "progression".
-- Display data only; the server decides every value.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ProgressionData = require(ReplicatedStorage.Shared.ProgressionData)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local UIState = require(script.Parent.UIState)

local ProgressionController = {}

-- Fires (payload: ProgressionData.ProgressionPayload) on every update from the server.
ProgressionController.Changed = Signal.new()

local state: ProgressionData.ProgressionPayload? = nil

-- nil until the first snapshot arrives; `available = false` means the server could not load the
-- data (progression features stay hidden and nothing is saved).
function ProgressionController.Get(): ProgressionData.ProgressionPayload?
	return state
end

function ProgressionController.Start()
	local updatedRemote = Remotes.get("ProgressionUpdated")
	local requestRemote = Remotes.get("RequestProgression")

	updatedRemote.OnClientEvent:Connect(function(payload: ProgressionData.ProgressionPayload)
		state = payload
		UIState.set("progression", payload)
		ProgressionController.Changed:Fire(payload)
	end)

	requestRemote:FireServer()
end

return ProgressionController
