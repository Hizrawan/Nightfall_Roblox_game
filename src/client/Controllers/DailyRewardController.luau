--!strict
-- DailyRewardController (L13 / GDD Phase 3 P3-14): keeps today's daily login reward state pushed by
-- the server through DailyRewardUpdated and exposes the two intents (request snapshot, claim).
-- Display only: the server re-checks the WIB day, the payment and the streak on every claim.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DailyRewardMath = require(ReplicatedStorage.Shared.DailyRewardMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local UIState = require(script.Parent.UIState)

local DailyRewardController = {}

-- Fires (payload: DailyRewardMath.Payload) on every update from the server.
DailyRewardController.Changed = Signal.new()
-- Fires (result: DailyRewardMath.ResultPayload) when the server answers a claim.
DailyRewardController.Result = Signal.new()

local state: DailyRewardMath.Payload? = nil
local receivedAt = 0 -- workspace:GetServerTimeNow() when `state` arrived (for the reset countdown)
local pending = false
local requestRemote: RemoteEvent
local claimRemote: RemoteEvent

function DailyRewardController.Get(): DailyRewardMath.Payload?
	return state
end

function DailyRewardController.IsPending(): boolean
	return pending
end

-- Seconds until the WIB day boundary (00:00 WIB), counted from the server's own reset value.
function DailyRewardController.SecondsToReset(): number
	if not state then
		return 0
	end
	local elapsed = math.max(0, workspace:GetServerTimeNow() - receivedAt)
	return math.max(0, state.resetInSeconds - elapsed)
end

-- Ask the server for a fresh snapshot (harmless; rate limited server-side).
function DailyRewardController.Request()
	if requestRemote then
		requestRemote:FireServer()
	end
end

-- Ask to claim today's reward. Returns false while a claim is already on its way.
function DailyRewardController.Claim(): boolean
	if pending or not claimRemote then
		return false
	end
	pending = true
	claimRemote:FireServer()
	-- If the server never answers (rate limit / dead link), release the button again.
	task.delay(6, function()
		if pending then
			pending = false
			DailyRewardController.Result:Fire({ ok = false, code = "Timeout" })
		end
	end)
	return true
end

function DailyRewardController.Start()
	local updatedRemote = Remotes.get("DailyRewardUpdated")
	local resultRemote = Remotes.get("DailyRewardResult")
	requestRemote = Remotes.get("RequestDailyReward")
	claimRemote = Remotes.get("DailyRewardClaim")

	updatedRemote.OnClientEvent:Connect(function(payload: DailyRewardMath.Payload)
		if type(payload) ~= "table" then
			return
		end
		state = payload
		receivedAt = workspace:GetServerTimeNow()
		pending = false
		UIState.set("dailyReward", payload)
		DailyRewardController.Changed:Fire(payload)
	end)

	resultRemote.OnClientEvent:Connect(function(result: DailyRewardMath.ResultPayload)
		if type(result) ~= "table" then
			return
		end
		pending = false
		DailyRewardController.Result:Fire(result)
	end)

	requestRemote:FireServer()
end

return DailyRewardController
