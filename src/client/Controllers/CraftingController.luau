--!strict
-- CraftingController: client side of crafting (GDD Bab 6.5, 19.3.9). It relays the server's
-- CraftResult / StationResult to the UI, keeps the running craft for the progress bar, and sends
-- requests. It decides nothing: the server checks materials, station distance and capacity.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

export type ActiveCraft = { recipeId: string, startedAt: number, duration: number }

local active: ActiveCraft? = nil

local requestRemote: RemoteEvent? = nil
local cancelRemote: RemoteEvent? = nil
local placeRemote: RemoteEvent? = nil

local CraftingController = {}

-- Fires (payload: CraftResultPayload) for every server answer about a craft.
CraftingController.Result = Signal.new()
-- Fires (payload: StationResultPayload) for every server answer about placing a station.
CraftingController.StationFeedback = Signal.new()

function CraftingController.GetActive(): ActiveCraft?
	return active
end

-- Human-readable line for a craft payload that is a failure.
function CraftingController.DescribeFailure(payload: Types.CraftResultPayload): string
	local key = "craft.err." .. (payload.reason or "Unknown")
	local text = Locale.get(key)
	if text == key then
		text = Locale.get("craft.err.Unknown")
	end
	return text
end

function CraftingController.DescribeStation(payload: Types.StationResultPayload): string
	if payload.ok then
		return Locale.format("station.placed", Locale.get("item." .. (payload.itemId or "")))
	end
	local key = "station.err." .. (payload.reason or "Unknown")
	local text = Locale.get(key)
	if text == key then
		text = Locale.get("station.err.Unknown")
	end
	return text
end

function CraftingController.Start()
	requestRemote = Remotes.get("CraftRequest")
	cancelRemote = Remotes.get("CraftCancel")
	placeRemote = Remotes.get("PlaceStation")

	Remotes.get("CraftResult").OnClientEvent:Connect(function(payload: Types.CraftResultPayload)
		if payload.event == "Started" then
			active = {
				recipeId = payload.recipeId or "",
				startedAt = payload.startedAt or workspace:GetServerTimeNow(),
				duration = payload.duration or 0,
			}
		elseif not (payload.event == "Failed" and payload.reason == "Busy") then
			-- "Busy" is the answer to a second request while a craft is still running.
			active = nil
		end
		CraftingController.Result:Fire(payload)
	end)

	Remotes.get("StationResult").OnClientEvent:Connect(function(payload: Types.StationResultPayload)
		CraftingController.StationFeedback:Fire(payload)
	end)
end

function CraftingController.Craft(recipeId: string)
	if requestRemote then
		requestRemote:FireServer(recipeId)
	end
end

function CraftingController.Cancel()
	if cancelRemote then
		cancelRemote:FireServer()
	end
end

function CraftingController.PlaceStation(itemId: string)
	if placeRemote then
		placeRemote:FireServer(itemId)
	end
end

-- A new session wipes everything: forget a craft that can no longer finish.
function CraftingController.Clear()
	active = nil
end

return CraftingController
