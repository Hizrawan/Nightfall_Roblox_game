--!strict
-- RecruitmentService (M15, GDD 8.2-8.4, 19.3.17): after a valid PvP defeat the victim chooses
--   Join   - move into the killer's group (respawn at that team's base), or
--   Reject - lose the old base claim and play Solo (config RejectLeavesGroup).
-- Valid defeat = CombatService.PlayerKilled with cause "Player" (killer alive, hit within the
-- credit window, not a teammate) and a Hostile / Alliance relation. Monsters and the environment
-- never recruit (GDD 8.1). Anti-abuse (GDD 8.4): no answer = Reject after OfferSeconds, a victim
-- is offered a choice once per CooldownSeconds, a killer-victim pair only once per session, and
-- Join is refused when the killer's team is full.
-- Every resolved offer fires `Resolved(record, fromOriginalMembers, fromGroupName)`; SurrenderService
-- listens to it. The client only sends "Join" / "Reject"; everything else is decided here.
-- SessionService commands this service (SetOpen / Reset).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local Services = ServerScriptService.Services
local AllianceService = require(Services.AllianceService)
local BaseService = require(Services.BaseService)
local CombatService = require(Services.CombatService)
local GroupService = require(Services.GroupService)
local SpawnService = require(Services.SpawnService)

local CONFIG = GameConfig.Recruitment
local CAPACITY = GameConfig.Social.TeamCapacity

type Offer = {
	victim: Player,
	killerId: number,
	killerGroupId: string,
	fromGroupId: string,
	fromName: string,
	fromOriginal: { number }, -- snapshot: the group may be gone by the time they answer
	expiresAt: number, -- os.clock
	token: number,
}

local RecruitmentService = {}

-- Fires (record: Types.RecruitmentRecord, fromOriginal: { number }, fromName: string).
RecruitmentService.Resolved = Signal.new()

local pending: { [number]: Offer } = {} -- victim UserId -> offer
local cooldownUntil: { [number]: number } = {} -- victim UserId -> os.clock
local usedPairs: { [string]: boolean } = {}
local open = false
local nextToken = 0
local offerRemote: RemoteEvent
local chooseRemote: RemoteEvent
local limiter = RateLimiter.new(CONFIG.RateLimit.Max, CONFIG.RateLimit.Window)

local function living(player: Player): boolean
	local character = player.Character
	if not character then
		return false
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil
		and humanoid.Health > 0
		and character:FindFirstChild("HumanoidRootPart") ~= nil
end

local function send(player: Player, payload: Types.RecruitmentPayload)
	offerRemote:FireClient(player, payload)
end

-- Applies the choice. Returns (true, nil) once it took effect, or (false, reasonCode) when the
-- choice cannot be carried out (the offer then stays pending, except for "GroupGone").
local function apply(offer: Offer, choice: Types.RecruitmentChoice): (boolean, string?)
	local victim = offer.victim
	local current = GroupService.GetGroupOf(victim)

	if choice == "Join" then
		local target = GroupService.GetGroupById(offer.killerGroupId)
		if not target then
			return false, "GroupGone"
		end
		if current and current.id == target.id then
			return false, "AlreadyInGroup"
		end
		if #target.members >= CAPACITY then
			return false, "GroupFull"
		end
		if current then
			-- Ownership / Release of the base they leave (GDD 8.3, 8.5), before the move.
			BaseService.HandleMemberDeparture(current, victim, true)
		end
		local ok, reason = GroupService.Recruit(victim, target.id)
		if not ok then
			return false, reason
		end
		AllianceService.LeaveAlliance(victim)
		BaseService.HandleMemberArrival(target, victim)
		return true, nil
	end

	-- Reject
	if current and CONFIG.RejectLeavesGroup then
		if #current.members <= 1 then
			local base = BaseService.GetBaseOf(current)
			if base then
				BaseService.ReleaseBase(base.id, "Rejected")
			end
		else
			BaseService.HandleMemberDeparture(current, victim, true)
			GroupService.DetachToSolo(victim)
		end
	end
	return true, nil
end

-- Closes the offer with `choice`; returns false if it could not be applied.
local function finish(
	offer: Offer,
	choice: Types.RecruitmentChoice,
	timedOut: boolean
): (boolean, string?)
	local victim = offer.victim
	local ok, reason = apply(offer, choice)
	if not ok then
		if reason ~= "GroupGone" then
			return false, reason
		end
		-- The conqueror's team no longer exists: the offer ends as a Reject.
		choice, timedOut = "Reject", false
		apply(offer, "Reject")
	end

	pending[victim.UserId] = nil
	cooldownUntil[victim.UserId] = os.clock() + CONFIG.CooldownSeconds

	local group = GroupService.GetGroupOf(victim)
	local record: Types.RecruitmentRecord = {
		victimId = victim.UserId,
		killerId = offer.killerId,
		fromGroupId = offer.fromGroupId,
		toGroupId = offer.killerGroupId,
		choice = choice,
		timedOut = timedOut,
		at = workspace:GetServerTimeNow(),
	}
	local result = if choice == "Join"
		then "Join"
		elseif timedOut then "Timeout"
		elseif reason == "GroupGone" then "GroupGone"
		else "Reject"
	send(victim, {
		kind = "Closed",
		result = result,
		groupName = if choice == "Join" and group then group.name else nil,
		reason = reason,
	})
	RecruitmentService.Resolved:Fire(record, offer.fromOriginal, offer.fromName)

	-- A living player who joined was already respawned at their old spot: move them to the base.
	if choice == "Join" and living(victim) then
		local spot = CombatService.PickBaseSpot(victim)
		if spot then
			task.spawn(SpawnService.Teleport, victim, spot)
		end
	end
	return true, nil
end

local function onDefeated(victim: Player, killer: Player?, cause: string)
	if not open or not CONFIG.Enabled or cause ~= "Player" or not killer or killer == victim then
		return
	end
	local victimId = victim.UserId
	if pending[victimId] or (cooldownUntil[victimId] or 0) > os.clock() then
		return
	end
	local pairKey = `{killer.UserId}:{victimId}`
	if CONFIG.OncePerPair and usedPairs[pairKey] then
		return
	end
	local victimGroup = GroupService.GetGroupOf(victim)
	local killerGroup = GroupService.GetGroupOf(killer)
	if not victimGroup or not killerGroup or victimGroup.id == killerGroup.id then
		return
	end
	local relation = GroupService.GetRelation(killer, victim)
	if relation ~= "Hostile" and relation ~= "Alliance" then
		return
	end

	usedPairs[pairKey] = true
	nextToken += 1
	local offer: Offer = {
		victim = victim,
		killerId = killer.UserId,
		killerGroupId = killerGroup.id,
		fromGroupId = victimGroup.id,
		fromName = victimGroup.name,
		fromOriginal = table.clone(victimGroup.originalMembers),
		expiresAt = os.clock() + CONFIG.OfferSeconds,
		token = nextToken,
	}
	pending[victimId] = offer
	send(victim, {
		kind = "Offer",
		killerName = killer.DisplayName,
		groupName = killerGroup.name,
		groupSize = #killerGroup.members,
		capacity = CAPACITY,
		canJoin = #killerGroup.members < CAPACITY,
		leavesGroup = CONFIG.RejectLeavesGroup,
		expiresAt = workspace:GetServerTimeNow() + CONFIG.OfferSeconds,
	})
	local token = offer.token
	task.delay(CONFIG.OfferSeconds, function()
		local current = pending[victimId]
		if current and current.token == token then
			finish(current, "Reject", true)
		end
	end)
end

-- The player's answer. Returns (true, nil) or (false, reasonCode); the reason is also sent to them.
function RecruitmentService.Choose(player: Player, choice: string): (boolean, string?)
	local offer = pending[player.UserId]
	if not open or not offer then
		return false, "NoOffer"
	end
	if os.clock() >= offer.expiresAt then
		return false, "Expired"
	end
	if choice ~= "Join" and choice ~= "Reject" then
		return false, "InvalidChoice"
	end
	return finish(offer, choice, false)
end

function RecruitmentService.Init()
	offerRemote = Remotes.get("RecruitmentOffer")
	chooseRemote = Remotes.get("RecruitmentChoose")
end

function RecruitmentService.Start()
	CombatService.PlayerKilled:Connect(onDefeated)
	chooseRemote.OnServerEvent:Connect(function(player: Player, choice: unknown)
		if typeof(choice) ~= "string" or #choice > 8 or not limiter:check(player) then
			return
		end
		local ok, reason = RecruitmentService.Choose(player, choice)
		if not ok then
			send(player, { kind = "Error", reason = reason })
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		pending[player.UserId] = nil
		limiter:clear(player)
	end)
end

function RecruitmentService.SetOpen(isOpen: boolean)
	open = isOpen
	if not isOpen then
		for userId, offer in pending do
			send(offer.victim, { kind = "Closed", result = "Reject", reason = "SessionEnd" })
			pending[userId] = nil
		end
	end
end

function RecruitmentService.Reset()
	open = false
	table.clear(pending)
	table.clear(cooldownUntil)
	table.clear(usedPairs)
end

return RecruitmentService
