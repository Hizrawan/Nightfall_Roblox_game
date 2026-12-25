--!strict
-- ShopController (L8): keeps the shop snapshot the server pushes (`ShopUpdated`: offers with the SERVER's prices,
-- Featured flags, seconds to the next rotation) and sends purchase requests. Display only: the server picks the
-- currency and price, checks ownership and the lobby, and answers on `ShopResult`.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local ShopMath = require(ReplicatedStorage.Shared.ShopMath)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local ShopController = {}

-- Fires (payload: ShopMath.ShopPayload) on every snapshot.
ShopController.Changed = Signal.new()
-- Fires (result: ShopMath.ResultPayload) with every answer / granted Robux purchase.
ShopController.Result = Signal.new()

local state: ShopMath.ShopPayload? = nil
local receivedAt = 0
local purchaseRemote: RemoteEvent
local requestRemote: RemoteEvent

function ShopController.Get(): ShopMath.ShopPayload?
	return state
end

-- Seconds until the Featured slot rotates, counted down locally from the last snapshot.
function ShopController.SecondsToRotation(): number
	local current = state
	if not current then
		return 0
	end
	return math.max(0, math.floor(current.secondsToRotation - (os.clock() - receivedAt)))
end

-- payWith: "Robux" for the Robux price of an offer that has both, nil for its own currency.
function ShopController.Purchase(itemId: string, payWith: string?)
	purchaseRemote:FireServer(itemId, payWith)
end

function ShopController.Refresh()
	requestRemote:FireServer()
end

function ShopController.Start()
	purchaseRemote = Remotes.get("ShopPurchase")
	requestRemote = Remotes.get("RequestShop")
	Remotes.get("ShopUpdated").OnClientEvent:Connect(function(payload: ShopMath.ShopPayload)
		if type(payload) ~= "table" or type(payload.offers) ~= "table" then
			return
		end
		state = payload
		receivedAt = os.clock()
		ShopController.Changed:Fire(payload)
	end)
	Remotes.get("ShopResult").OnClientEvent:Connect(function(result: ShopMath.ResultPayload)
		if type(result) == "table" then
			ShopController.Result:Fire(result)
		end
	end)
	requestRemote:FireServer()
end

return ShopController
