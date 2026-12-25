--!strict
-- RobuxPrices: what THIS player pays for a Developer Product. Roblox sets the price per region (managed pricing in the
-- Creator Dashboard), so the number is asked from Roblox on the client and never written in a config. Display only: the
-- purchase prompt is Roblox's own.

local MarketplaceService = game:GetService("MarketplaceService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local TRIES = 3
local FRESH_SECONDS = 300 -- a price changed in the dashboard shows up after this long
local RETRY_SECONDS = 15 -- after a failed request

local RobuxPrices = {}

-- Fires when a price became known or changed.
RobuxPrices.Changed = Signal.new()

local prices: { [number]: number } = {}
local askAgainAt: { [number]: number } = {}

local function ask(productId: number)
	askAgainAt[productId] = math.huge -- one request at a time
	task.spawn(function()
		for try = 1, TRIES do
			local ok, info = pcall(function(): any
				return MarketplaceService:GetProductInfoAsync(productId, Enum.InfoType.Product)
			end)
			local price = if ok and type(info) == "table" then info.PriceInRobux else nil
			if type(price) == "number" then
				askAgainAt[productId] = os.clock() + FRESH_SECONDS
				if prices[productId] ~= price then
					prices[productId] = price
					RobuxPrices.Changed:Fire()
				end
				return
			end
			task.wait(try * 2)
		end
		askAgainAt[productId] = os.clock() + RETRY_SECONDS
	end)
end

-- "R$ 6", or "R$ ..." until Roblox has answered (listen to Changed).
function RobuxPrices.Text(productId: number): string
	if productId > 0 and os.clock() >= (askAgainAt[productId] or 0) then
		ask(productId)
	end
	local price = prices[productId]
	return if price then `R$ {price}` else "R$ ..."
end

return RobuxPrices
