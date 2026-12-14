--!strict
-- CombatService (GDD Bab 12, 19.3.11): server-side melee hit detection, damage, combat tag, kill
-- credit, death -> full loot, respawn protection and respawn spot. The client only says "swing".
-- `PlayerKilled` (victim, killer?, cause) fires on every death; killer is set only for a valid PvP
-- defeat (GDD 8.4), which RecruitmentService (M15) will use.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local CombatMath = require(ReplicatedStorage.Shared.CombatMath)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local BaseService = require(ServerScriptService.Services.BaseService)
local BuildingService = require(ServerScriptService.Services.BuildingService)
local GroupService = require(ServerScriptService.Services.GroupService)
local InventoryService = require(ServerScriptService.Services.InventoryService)
local LootService = require(ServerScriptService.Services.LootService)
local MonsterService = require(ServerScriptService.Services.MonsterService)
local SpawnService = require(ServerScriptService.Services.SpawnService)
local SurvivalService = require(ServerScriptService.Services.SurvivalService)
local GroundProbe = require(ServerScriptService.Systems.GroundProbe)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local Sight = require(ServerScriptService.Systems.Sight)

local CONFIG = GameConfig.Combat

type State = {
	nextSwing: number,
	protectedUntil: number,
	taggedUntil: number,
	lastDamager: number?, -- UserId of the last player who damaged this one
	lastDamageAt: number,
	lastMonsterHitAt: number, -- os.clock of the last monster hit (death cause for M16 stats)
	died: boolean, -- dead, or waiting for the respawn placement
	killerId: number?,
}

local states: { [number]: State } = {}
local open = false
local rng = Random.new()
local limiter = RateLimiter.new(CONFIG.RateLimit.Max, CONFIG.RateLimit.Window)
local attackRemote: RemoteEvent
local feedbackRemote: RemoteEvent
local deathRemote: RemoteEvent

local CombatService = {}

CombatService.PlayerKilled = Signal.new()
-- Fires (attacker: Player) when a swing really damaged a player or a monster (L6 counts it as activity). Not for
-- structures or air, so swinging at nothing can not look like play.
CombatService.DamageDealt = Signal.new()

local function stateOf(player: Player): State
	local existing = states[player.UserId]
	if existing then
		return existing
	end
	local created: State = {
		nextSwing = 0,
		protectedUntil = 0,
		taggedUntil = 0,
		lastDamageAt = 0,
		lastMonsterHitAt = 0,
		died = false,
	}
	states[player.UserId] = created
	return created
end

local function living(player: Player): (Humanoid?, BasePart?)
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") then
		return humanoid, root
	end
	return nil, nil
end

local function send(player: Player, payload: Types.CombatFeedbackPayload)
	feedbackRemote:FireClient(player, payload)
end

local function inSafeZone(position: Vector3): boolean
	local zone = WorldConfig.ZoneAt(position.X, position.Z)
	return zone ~= nil and zone.Safe
end

-- True if nothing solid (terrain, map or a placed structure) is between the two points.
local clearPath = Sight.Clear

-- Best weapon in the hotbar (the hotbar stands in for "in hand" until equipping exists).
local function weaponOf(player: Player): (CombatConfig.WeaponSpec, number?)
	local best = CombatConfig.Fists
	local slot: number? = nil
	for index, itemId in InventoryService.GetHotbarIds(player) do
		local spec = CombatConfig.Weapons[itemId]
		if spec and spec.Damage > best.Damage then
			best = spec
			slot = index
		end
	end
	return best, slot
end

local function findTarget(attacker: Player, root: BasePart, range: number): (Player?, BasePart?)
	local look = root.CFrame.LookVector
	local bestPlayer: Player? = nil
	local bestRoot: BasePart? = nil
	local bestDistance = range
	for _, other in Players:GetPlayers() do
		if other ~= attacker then
			local _, otherRoot = living(other)
			if otherRoot then
				local delta = otherRoot.Position - root.Position
				if
					delta.Magnitude <= bestDistance
					and CombatMath.InArc(look.X, look.Z, delta.X, delta.Z, CONFIG.AttackArcDegrees)
					and clearPath(root.Position, otherRoot.Position)
				then
					bestPlayer, bestRoot, bestDistance = other, otherRoot, delta.Magnitude
				end
			end
		end
	end
	return bestPlayer, bestRoot
end

-- Swing at a wall or door straight ahead. BuildingService only accepts damage during Raid Active.
local function hitStructure(player: Player, root: BasePart, spec: CombatConfig.WeaponSpec): boolean
	local runtime = workspace:FindFirstChild("Runtime")
	local structures = if runtime then runtime:FindFirstChild("Structures") else nil
	if not structures then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { structures }
	local result = workspace:Raycast(root.Position, root.CFrame.LookVector * spec.Range, params)
	local hit: Instance? = if result then result.Instance else nil
	while hit and hit:GetAttribute("PieceId") == nil do
		hit = hit.Parent
	end
	if not hit then
		return false
	end
	local group = GroupService.GetGroupOf(player)
	if group and hit:GetAttribute("OwnerGroupId") == group.id then
		return false
	end
	local damage = spec.Damage * GameConfig.Building.MeleeStructureMultiplier
	local ok = BuildingService.DamagePiece(hit:GetAttribute("PieceId") :: string, damage, player)
	if ok then
		send(player, { kind = "Hit", amount = math.ceil(damage) })
	end
	return ok
end

-- A swing that lands on a monster. Safe zones block it like PvP (no sniping from the safe zone).
local function hitMonster(
	player: Player,
	spec: CombatConfig.WeaponSpec,
	slot: number?,
	hit: MonsterService.Hit
)
	local _, root = living(player)
	if not root then
		return
	end
	if inSafeZone(root.Position) then
		send(player, { kind = "Blocked", reason = "SafeZone" })
		return
	end
	local applied, killed = MonsterService.Damage(hit.id, spec.Damage, player)
	if not applied then
		return
	end
	if slot then
		InventoryService.WearHotbar(player, slot, spec.Wear)
	end
	send(player, { kind = "Hit", amount = spec.Damage, monster = hit.defId })
	if killed then
		send(player, { kind = "Kill", monster = hit.defId })
	end
end

local function attack(player: Player)
	if not open then
		return
	end
	local _, root = living(player)
	if not root or GroupService.GetGroupOf(player) == nil then
		return
	end
	local state = stateOf(player)
	local now = os.clock()
	if state.died or now < state.nextSwing then
		return
	end
	local spec, slot = weaponOf(player)
	state.nextSwing = now + spec.Cooldown
	Remotes.get("SwingAnimation")
		:FireAllClients(player, if slot then InventoryService.GetHotbarIds(player)[slot] else nil)

	-- Attacking gives up respawn protection (GDD 12.2).
	if state.protectedUntil > now then
		state.protectedUntil = 0
		local shield = (player.Character :: Model):FindFirstChildOfClass("ForceField")
		if shield then
			shield:Destroy()
		end
	end

	local target, targetRoot = findTarget(player, root, spec.Range)

	-- Monsters and wildlife: the nearer of the closest monster and the closest player is hit.
	local monsterHit = MonsterService.FindHit(
		root.Position,
		root.CFrame.LookVector,
		spec.Range,
		CONFIG.AttackArcDegrees
	)
	if monsterHit then
		local playerDistance = if targetRoot
			then (targetRoot.Position - root.Position).Magnitude
			else math.huge
		if monsterHit.distance <= playerDistance then
			hitMonster(player, spec, slot, monsterHit)
			CombatService.DamageDealt:Fire(player)
			return
		end
	end

	if not target or not targetRoot then
		if hitStructure(player, root, spec) and slot then
			InventoryService.WearHotbar(player, slot, spec.Wear)
		end
		return
	end

	local targetState = stateOf(target)
	local relation = GroupService.GetRelation(player, target)
	local blocked: string? = nil
	if relation == "Team" and not GameConfig.Social.FriendlyFire.Team then
		blocked = "Teammate"
	elseif relation == "Alliance" and not GameConfig.Social.FriendlyFire.Alliance then
		blocked = "Teammate"
	elseif inSafeZone(root.Position) or inSafeZone(targetRoot.Position) then
		blocked = "SafeZone"
	elseif targetState.protectedUntil > now then
		blocked = "Protected"
	end
	if blocked then
		send(player, { kind = "Blocked", reason = blocked })
		return
	end

	local humanoid = living(target)
	if not humanoid then
		return
	end
	targetState.lastDamager = player.UserId
	targetState.lastDamageAt = now
	targetState.taggedUntil = now + CONFIG.CombatTagDuration
	state.taggedUntil = now + CONFIG.CombatTagDuration
	humanoid.Health -= spec.Damage
	if slot then
		InventoryService.WearHotbar(player, slot, spec.Wear)
	end
	send(player, { kind = "Hit", amount = spec.Damage, name = target.DisplayName })
	send(target, { kind = "Hurt", amount = spec.Damage, name = player.DisplayName })
	CombatService.DamageDealt:Fire(player)
end

-- Full loot: empties the inventory into a bag on the ground under the character.
local function dropLoot(player: Player)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local position: Vector3? = nil
	if root and root:IsA("BasePart") then
		local at = root.Position
		local ground = GroundProbe.CastOnStructures(at.X, at.Z, at.Y + 2)
			or GroundProbe.Cast(at.X, at.Z)
		position = if ground then ground.Position else nil
	end
	if not position then
		-- Fell off the map: leave the bag at the Gathering Point instead of losing it.
		local zone = WorldConfig.GetZone("GatheringPoint")
		local centre = if zone then zone.Center else Vector2.zero
		local ground = GroundProbe.Cast(centre.X, centre.Y)
		position = if ground then ground.Position else Vector3.new(centre.X, 10, centre.Y)
	end
	LootService.Drop(position :: Vector3, InventoryService.TakeAll(player))
end

local function onDied(player: Player)
	if not open or GroupService.GetGroupOf(player) == nil then
		return
	end
	local state = stateOf(player)
	if state.died then
		return
	end
	state.died = true

	local killer: Player? = nil
	local damager = state.lastDamager
	if damager and os.clock() - state.lastDamageAt <= GameConfig.Combat.KillCreditWindow then
		local candidate = Players:GetPlayerByUserId(damager)
		if
			candidate
			and living(candidate)
			and GroupService.GetRelation(candidate, player) ~= "Team"
		then
			killer = candidate
		end
	end
	state.killerId = if killer then killer.UserId else nil
	state.lastDamager = nil
	state.taggedUntil = 0

	dropLoot(player)
	if killer then
		send(killer, { kind = "Kill", name = player.DisplayName })
	end
	-- cause: "Player" (valid PvP defeat), "Monster" (a monster hit within the last few seconds, GDD
	-- 8.1: no recruitment) or "Environment". M16 splits the death counters with it.
	local cause = "Environment"
	if killer then
		cause = "Player"
	elseif os.clock() - state.lastMonsterHitAt <= CONFIG.MonsterDeathWindow then
		cause = "Monster"
	end
	deathRemote:FireClient(player, {
		cause = cause,
		killerName = if killer then killer.DisplayName else nil,
		respawnAt = workspace:GetServerTimeNow() + Players.RespawnTime,
	} :: Types.DeathInfoPayload)
	CombatService.PlayerKilled:Fire(player, killer, cause)
end

-- Distance from `point` to the closest player who is hostile to `player` (or was the killer).
local function enemyDistance(player: Player, point: Vector3, killerId: number?): number
	local nearest = math.huge
	for _, other in Players:GetPlayers() do
		if other ~= player and GroupService.GetGroupOf(other) then
			if other.UserId == killerId or GroupService.GetRelation(player, other) == "Hostile" then
				local _, root = living(other)
				if root then
					local delta = root.Position - point
					nearest = math.min(nearest, Vector3.new(delta.X, 0, delta.Z).Magnitude)
				end
			end
		end
	end
	return nearest
end

-- Random point in the group's base (or the Gathering Point) far enough from enemies; if none
-- qualifies, the candidate farthest from them.
local function pickSpot(player: Player, killerId: number?): Vector3?
	local group = GroupService.GetGroupOf(player)
	if not group then
		return nil
	end
	local centre: Vector3
	local radius: number
	local base = BaseService.GetBaseOf(group)
	if base then
		centre, radius = base.claimPosition, base.claimRadius * 0.6
	else
		local zone = WorldConfig.GetZone("GatheringPoint")
		if not zone then
			return nil
		end
		centre = Vector3.new(zone.Center.X, 0, zone.Center.Y)
		radius = zone.Radius * 0.7
	end
	local best = centre
	local bestDistance = -1
	for _ = 1, CONFIG.RespawnCandidates do
		local angle = rng:NextNumber(0, math.pi * 2)
		local r = radius * math.sqrt(rng:NextNumber())
		local point = centre + Vector3.new(math.cos(angle) * r, 0, math.sin(angle) * r)
		if GroundProbe.Cast(point.X, point.Z) then
			local distance = enemyDistance(player, point, killerId)
			if distance >= CONFIG.RespawnMinEnemyDistance then
				return point
			end
			if distance > bestDistance then
				best, bestDistance = point, distance
			end
		end
	end
	return best
end

local function respawnSpot(player: Player): Vector3?
	local state = states[player.UserId]
	if not state or not state.died then
		return nil
	end
	return pickSpot(player, state.killerId)
end

-- A spot in the player's current base (or the Gathering Point) away from enemies. Used when a
-- living player changes team (Recruitment Join).
function CombatService.PickBaseSpot(player: Player): Vector3?
	return pickSpot(player, nil)
end

local function onCharacterAdded(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return
	end
	humanoid.Died:Connect(function()
		onDied(player)
	end)
	local state = states[player.UserId]
	if open and state and state.died then
		state.protectedUntil = os.clock() + CONFIG.RespawnProtection
		local shield = Instance.new("ForceField")
		shield.Parent = character
		task.delay(CONFIG.RespawnProtection, shield.Destroy, shield)
		-- Cleared a moment later so SpawnService can still read the death for placement.
		task.defer(function()
			state.died = false
		end)
	end
end

local function watch(player: Player)
	player.CharacterAdded:Connect(function(character: Model)
		onCharacterAdded(player, character)
	end)
	if player.Character then
		task.spawn(onCharacterAdded, player, player.Character)
	end
end

-- True if monsters may target this player right now.
function CombatService.IsTargetable(player: Player): boolean
	if not open then
		return false
	end
	local _, root = living(player)
	if not root or GroupService.GetGroupOf(player) == nil then
		return false
	end
	local state = stateOf(player)
	return not state.died and state.protectedUntil <= os.clock() and not inSafeZone(root.Position)
end

-- Non-player damage source (monsters). One rule set for every source: respawn protection and safe
-- zones apply. A monster landing the killing blow clears PvP kill credit (GDD 8.1: no recruitment).
-- Returns false if the player cannot be hurt right now.
function CombatService.DamagePlayer(player: Player, amount: number, source: string): boolean
	if not CombatService.IsTargetable(player) then
		return false
	end
	local humanoid = living(player)
	if not humanoid then
		return false
	end
	local state = stateOf(player)
	state.lastMonsterHitAt = os.clock()
	if humanoid.Health - amount <= 0 then
		state.lastDamager = nil
	end
	humanoid.Health -= amount
	send(player, { kind = "Hurt", amount = amount, monster = source })
	return true
end

function CombatService.Init()
	attackRemote = Remotes.get("AttackRequest")
	feedbackRemote = Remotes.get("CombatFeedback")
	deathRemote = Remotes.get("DeathInfo")
end

function CombatService.Start()
	-- Takes no arguments: rate limit here, everything else is decided from server state.
	attackRemote.OnServerEvent:Connect(function(player: Player)
		if limiter:check(player) then
			attack(player)
		end
	end)
	SpawnService.SetRespawnResolver(respawnSpot)
	MonsterService.SetBridge({
		DamagePlayer = CombatService.DamagePlayer,
		IsTargetable = CombatService.IsTargetable,
	})
	-- Starving after a fight is an environment death, not a PvP kill (GDD 8.4).
	SurvivalService.Damaged:Connect(function(player: Player)
		local state = states[player.UserId]
		if state then
			state.lastDamager = nil
		end
	end)
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:clear(player)
		local state = states[player.UserId]
		-- Combat logging: leaving while tagged still drops everything (GDD 12.2).
		if open and state and not state.died and state.taggedUntil > os.clock() then
			state.taggedUntil = 0
			state.lastDamager = nil
			dropLoot(player)
		end
	end)
end

function CombatService.SetOpen(isOpen: boolean)
	open = isOpen
end

function CombatService.Reset()
	open = false
	table.clear(states)
end

return CombatService
