--!strict
-- BaseController: client side of base claiming (GDD Bab 9.1). Keeps the latest BaseInfoPayload
-- for the local player's group, relays results to the UI and sends requests. Decides nothing:
-- the server validates the claim and every permission change.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

local current: Types.BaseInfoPayload? = nil

local claimRemote: RemoteEvent? = nil
local permissionRemote: RemoteEvent? = nil

local BaseController = {}

-- Fires (payload: BaseUpdatedPayload) whenever the group's base changes.
BaseController.Updated = Signal.new()
-- Fires (payload: BaseResultPayload) for every server answer to a claim / permission request.
BaseController.Result = Signal.new()

function BaseController.GetBase(): Types.BaseInfoPayload?
	return current
end

function BaseController.DescribeResult(payload: Types.BaseResultPayload): string
	if payload.ok then
		return Locale.get(
			if payload.action == "Claim" then "base.claimed" else "base.permissionSet"
		)
	end
	local key = "base.err." .. (payload.reason or "Unknown")
	local text = Locale.get(key)
	if text == key then
		text = Locale.get("base.err.Unknown")
	end
	return text
end

function BaseController.DescribeRelease(reason: string?): string
	local key = "base.released." .. (reason or "Unknown")
	local text = Locale.get(key)
	if text == key then
		text = Locale.get("base.released.Unknown")
	end
	return text
end

function BaseController.Start()
	claimRemote = Remotes.get("ClaimBaseRequest")
	permissionRemote = Remotes.get("SetBasePermission")

	Remotes.get("BaseUpdated").OnClientEvent:Connect(function(payload: Types.BaseUpdatedPayload)
		current = payload.base
		BaseController.Updated:Fire(payload)
	end)
	Remotes.get("BaseResult").OnClientEvent:Connect(function(payload: Types.BaseResultPayload)
		BaseController.Result:Fire(payload)
	end)
end

function BaseController.Claim()
	if claimRemote then
		claimRemote:FireServer()
	end
end

function BaseController.SetPermission(userId: number, level: string)
	if permissionRemote then
		permissionRemote:FireServer(userId, level)
	end
end

-- A new session wipes every base.
function BaseController.Clear()
	current = nil
end

return BaseController
