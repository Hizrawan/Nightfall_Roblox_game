--!strict
-- StoreName: Studio playtests use their own DataStores ("Studio_" + name), so a test never touches the data of
-- real players. Every GetDataStore / GetOrderedDataStore call goes through this.

local RunService = game:GetService("RunService")

local PREFIX = if RunService:IsStudio() then "Studio_" else ""

return function(name: string): string
	return PREFIX .. name
end
