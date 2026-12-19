--!strict
-- MonsterService (GDD Bab 11, 19.3.12-13): night monsters (Night Stalker) and daytime wildlife
-- (Wild Boar) share one AI engine. NOTE: the GDD's separate AnimalService is folded in here,
-- because both run the same state machine (Idle -> Patrol -> Detect -> Chase -> Attack -> Search
-- -> Return, plus Despawn for GDD 11.4); only the archetype data differs (MonsterConfig).
--
-- * One central loop at GameConfig.Monsters.TickRate; monsters are updated in alternating batches.
-- * Server-only: model physics belong to the server (SetNetworkOwner(nil)), HP is kept here
--   (not in Humanoid.Health), every hit check runs on the server.
-- * Damage to players goes through the bridge CombatService registers (SetBridge), so armor,
--   respawn protection and safe zones apply to every damage source (GDD 11.3). MonsterService
--   never requires CombatService; CombatService requires this module for player -> monster hits.
-- * Population follows the phase (PhaseService): Day = wildlife, Night Preparation ramps night
--   monsters up, Raid Active full, Night Ending walks them away and removes them.
-- M11 adds wall/door breaching (tryBreach). Not yet: Base Brute (Phase 3), animations, sounds, HP bars, ranged.

local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local CombatMath = require(ReplicatedStorage.Shared.CombatMath)
local ClassMath = require(ReplicatedStorage.Shared.ClassMath)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local MonsterMath = require(ReplicatedStorage.Shared.MonsterMath)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local BaseService = require(ServerScriptService.Services.BaseService)
local BuildingService = require(ServerScriptService.Services.BuildingService)
local GroupService = require(ServerScriptService.Services.GroupService)
local LootService = require(ServerScriptService.Services.LootService)
local ClassModifiers = require(ServerScriptService.Systems.ClassModifiers)
local ActionAnim = require(ServerScriptService.Systems.ActionAnim)
local PhaseService = require(ServerScriptService.Services.PhaseService)
local GroundProbe = require(ServerScriptService.Systems.GroundProbe)
local Sight = require(ServerScriptService.Systems.Sight)

local CONFIG = GameConfig.Monsters
local TAG = "Monster"
local EYE_HEIGHT = Vector3.new(0, 1.5, 0)

type MonsterDef = MonsterConfig.MonsterDef
type State = "Idle" | "Patrol" | "Detect" | "Chase" | "Attack" | "Search" | "Return" | "Despawn"

export type Bridge = {
	-- Applies `amount` damage to a player; false if the player cannot be hurt right now.
	DamagePlayer: (player: Player, amount: number, source: string) -> boolean,
	-- True if monsters may target this player (alive, in a group, not protected, not in a safe zone).
	IsTargetable: (player: Player) -> boolean,
}

export type Hit = { id: number, defId: string, distance: number }

type Monster = {
	id: number,
	def: MonsterDef,
	model: Model,
	root: BasePart,
	humanoid: Humanoid,
	alive: boolean,
	hp: number,
	home: Vector3,
	state: State,
	stateSince: number,
	stateUntil: number,
	targetId: number?,
	lastSeen: Vector3?,
	lastSeenAt: number,
	threat: { [number]: number },
	lastAttacker: number?,
	nextAttack: number,
	staggerUntil: number, -- stunned until this os.clock (heavy hits interrupt attacks / movement)
	hitAt: number?,
	lastUpdate: number,
	goal: Vector3?, -- where the monster is currently heading (patrol point, last seen spot, home...)
	waypoints: { PathWaypoint }?,
	waypointIndex: number,
	pathGoal: Vector3?,
	pathAt: number,
	pathBusy: boolean,
	pathToken: number,
	pathFailures: number,
	stuckPos: Vector3,
	stuckSince: number,
	stuckCount: number,
	fleeGoal: Vector3?,
	pinned: boolean, -- Studio DebugSpawn: exempt from population control
}

type PlayerInfo = {
	player: Player,
	userId: number,
	root: BasePart,
	position: Vector3,
	targetable: boolean,
}

local rng = Random.new()
local monsters: { Monster } = {}
local byId: { [number]: Monster } = {}
local counts: { [string]: number } = { Monster = 0, Animal = 0 }
local pool: { [string]: { Model } } = {}
local nextId = 0
local open = false
local loopToken = 0
local pathsInFlight = 0
local pathEpoch = 0 -- bumped by clearAll so stale path tasks do not touch the counter
local bridge: Bridge? = nil

local snapshot: { PlayerInfo } = {}
local playerById: { [number]: PlayerInfo } = {}
local campfires: { Vector3 } = {}
local torches: { Vector3 } = {} -- P3.5 TorchPost pieces (also light monsters avoid)
local campfiresAt = 0
local nextHostileSpawn = 0
local nextAnimalSpawn = 0
local nextDespawn = 0

local MonsterService = {}

-- Fires (defId: string, killer: Player?, position: Vector3) when a monster is killed. M16 counts
-- monsterKills from this.
MonsterService.MonsterKilled = Signal.new()

--------------------------------------------------------------------------------------------------
-- Helpers
--------------------------------------------------------------------------------------------------

local function flat(vector: Vector3): Vector3
	return Vector3.new(vector.X, 0, vector.Z)
end

local function flatDistance(a: Vector3, b: Vector3): number
	return MonsterMath.FlatDistance(a.X, a.Z, b.X, b.Z)
end

local function popScale(): number
	if RunService:IsStudio() then
		return GameConfig.Dev.MonsterScale
	end
	return 1
end

local function getFolder(): Folder
	local runtime = workspace:FindFirstChild("Runtime")
	if not runtime then
		local created = Instance.new("Folder")
		created.Name = "Runtime"
		created.Parent = workspace
		runtime = created
	end
	local folder = (runtime :: Instance):FindFirstChild("Monsters")
	if not folder then
		local created = Instance.new("Folder")
		created.Name = "Monsters"
		created.Parent = runtime
		return created
	end
	return folder :: Folder
end

local function inSafeZone(position: Vector3): boolean
	local zone = WorldConfig.ZoneAt(position.X, position.Z)
	return zone ~= nil and zone.Safe
end

local function isLit(position: Vector3): boolean
	if not CONFIG.Light.Enabled then
		return false
	end
	local radius = CONFIG.Light.Radius
	for _, fire in campfires do
		if (fire - position).Magnitude <= radius then
			return true
		end
	end
	local torchRadius = GameConfig.Defense.Torch.LightRange
	for _, torch in torches do
		if (torch - position).Magnitude <= torchRadius then
			return true
		end
	end
	return false
end

local function refreshCampfires(t: number)
	if t - campfiresAt < CONFIG.Light.CacheSeconds then
		return
	end
	campfiresAt = t
	table.clear(campfires)
	for _, station in CollectionService:GetTagged("CraftingStation") do
		if station:GetAttribute("StationType") == "Campfire" and station:IsA("Model") then
			table.insert(campfires, station:GetPivot().Position)
		end
	end
	table.clear(torches)
	for _, torch in CollectionService:GetTagged("TorchPost") do
		if torch:IsA("Model") then
			table.insert(torches, torch:GetPivot().Position)
		end
	end
end

local function refreshPlayers()
	table.clear(snapshot)
	table.clear(playerById)
	local activeBridge = bridge
	for _, player in Players:GetPlayers() do
		if GroupService.GetGroupOf(player) ~= nil then
			local character = player.Character
			local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
			local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
			if humanoid and humanoid.Health > 0 and root and root:IsA("BasePart") then
				local info: PlayerInfo = {
					player = player,
					userId = player.UserId,
					root = root,
					position = root.Position,
					targetable = activeBridge ~= nil and activeBridge.IsTargetable(player),
				}
				table.insert(snapshot, info)
				playerById[player.UserId] = info
			end
		end
	end
end

local function nearestPlayerDistance(position: Vector3): number
	local nearest = math.huge
	for _, info in snapshot do
		nearest = math.min(nearest, (info.position - position).Magnitude)
	end
	return nearest
end

local function setState(m: Monster, state: State, t: number, duration: number?)
	if m.state ~= state then
		m.state = state
		m.model:SetAttribute("State", state)
	end
	m.stateSince = t
	m.stateUntil = t + (duration or 0)
	m.hitAt = nil
	m.stuckCount = 0
	m.stuckSince = t
	m.stuckPos = m.root.Position
	if state == "Idle" or state == "Detect" or state == "Attack" then
		m.humanoid:MoveTo(m.root.Position)
	end
end

--------------------------------------------------------------------------------------------------
-- Model creation and pooling
--------------------------------------------------------------------------------------------------

local function buildGraybox(def: MonsterDef): Model
	local model = Instance.new("Model")
	model.Name = def.Id

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = def.Size
	root.Color = def.Color
	root.Material = def.Material
	root.TopSurface = Enum.SurfaceType.Smooth
	root.BottomSurface = Enum.SurfaceType.Smooth
	root.Parent = model
	model.PrimaryPart = root

	local accentColor = def.AccentColor
	if accentColor then
		-- Eyes (stalker) or snout (boar): a small part on the front face, welded to the body.
		local accent = Instance.new("Part")
		accent.Name = "Accent"
		accent.Size = Vector3.new(def.Size.X * 0.7, def.Size.Y * 0.12, 0.3)
		accent.Color = accentColor
		accent.Material = Enum.Material.Neon
		accent.CanCollide = false
		accent.CanQuery = false
		accent.CanTouch = false
		accent.Massless = true
		accent.CFrame = root.CFrame * CFrame.new(0, def.Size.Y * 0.25, -def.Size.Z / 2)
		accent.Parent = model
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = root
		weld.Part1 = accent
		weld.Parent = accent
	end

	local humanoid = Instance.new("Humanoid")
	humanoid.RigType = Enum.HumanoidRigType.R15
	-- Root-only rig: HipHeight 0 gives the floor-detection ray zero length, so the humanoid
	-- never leaves Freefall (no grip on slopes, jittery chasing). 0.5 keeps floor contact.
	humanoid.HipHeight = 0.5
	humanoid.WalkSpeed = def.Speed
	humanoid.UseJumpPower = true
	humanoid.JumpPower = 45
	humanoid.BreakJointsOnDeath = false
	humanoid.RequiresNeck = false
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	humanoid.Parent = model
	return model
end

-- A designer-made model in ServerStorage.MonsterModels (named like the archetype Id) wins over the
-- graybox. It needs a Humanoid and a HumanoidRootPart; otherwise the graybox is used.
local function buildModel(def: MonsterDef): Model
	local folder = ServerStorage:FindFirstChild("MonsterModels")
	local template = if folder then folder:FindFirstChild(def.Id) else nil
	if template and template:IsA("Model") then
		local root = template:FindFirstChild("HumanoidRootPart")
		local humanoid = template:FindFirstChildOfClass("Humanoid")
		if root and root:IsA("BasePart") and humanoid then
			local clone = template:Clone()
			clone.PrimaryPart = clone:FindFirstChild("HumanoidRootPart") :: BasePart
			local cloneHumanoid = clone:FindFirstChildOfClass("Humanoid") :: Humanoid
			cloneHumanoid.WalkSpeed = def.Speed
			cloneHumanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
			return clone
		end
		warn(`[RAX] MonsterModels.{def.Id} needs a Humanoid and HumanoidRootPart; using graybox`)
	end
	return buildGraybox(def)
end

local function acquireModel(def: MonsterDef): Model
	local available = pool[def.Id]
	if available and #available > 0 then
		return table.remove(available) :: Model
	end
	return buildModel(def)
end

local function releaseModel(m: Monster)
	local model = m.model
	if not model.Parent then
		return
	end
	model.Parent = nil
	local available = pool[m.def.Id]
	if not available then
		available = {}
		pool[m.def.Id] = available
	end
	if #available < CONFIG.PoolMax then
		table.insert(available, model)
	else
		model:Destroy()
	end
end

--------------------------------------------------------------------------------------------------
-- Lifecycle: spawn, remove, kill
--------------------------------------------------------------------------------------------------

local function removeMonster(m: Monster, destroy: boolean?, destroyDelay: number?)
	if not m.alive then
		return
	end
	m.alive = false
	m.pathToken += 1
	local index = table.find(monsters, m)
	if index then
		table.remove(monsters, index)
	end
	byId[m.id] = nil
	counts[m.def.Kind] -= 1
	CollectionService:RemoveTag(m.model, TAG)
	if destroy then
		if destroyDelay and destroyDelay > 0 then
			-- Presentation only: let clients play the death animation on the model before it goes.
			m.model:SetAttribute("State", "Dead")
			task.delay(destroyDelay, function()
				m.model:Destroy()
			end)
		else
			m.model:Destroy()
		end
	else
		releaseModel(m)
	end
end

local function spawnMonster(def: MonsterDef, position: Vector3, pinned: boolean?): Monster
	nextId += 1
	local t = os.clock()
	local model = acquireModel(def)
	local root = model.PrimaryPart :: BasePart
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid

	model.Name = `{def.Id}{nextId}`
	local ground = GroundProbe.Cast(position.X, position.Z)
	local y = if ground then ground.Position.Y else position.Y
	-- Rest the model's own bottom on the ground: def.Size is the graybox body, a designer rig
	-- (MonsterModels) can be much taller and would otherwise spawn buried or floating.
	-- GetBoundingBox returns (CFrame, Vector3): the second value IS the size, there is no .Size.
	local _, size = model:GetBoundingBox()
	model:PivotTo(CFrame.new(position.X, y + size.Y / 2 + 0.5, position.Z))
	-- A designer rig must be physics-driven: MoveTo cannot move an anchored root, and the
	-- monster would stand frozen forever. Force it (template authors: leave Anchored false).
	if root.Anchored then
		root.Anchored = false
		warn(
			`[MonsterService] {def.Id} template root was Anchored; unanchored so it can move (fix the template in ServerStorage.MonsterModels.{def.Id})`
		)
	end
	root.AssemblyLinearVelocity = Vector3.zero
	humanoid.WalkSpeed = def.Speed
	model:SetAttribute("MonsterId", nextId)
	model:SetAttribute("DefId", def.Id)
	model:SetAttribute("MaxHealth", def.MaxHealth)
	model:SetAttribute("Health", def.MaxHealth)
	model:SetAttribute("State", "Idle")
	model:SetAttribute("IslandId", WorldConfig.IslandId)

	local m: Monster = {
		id = nextId,
		def = def,
		model = model,
		root = root,
		humanoid = humanoid,
		alive = true,
		hp = def.MaxHealth,
		home = Vector3.new(position.X, y, position.Z),
		state = "Idle",
		stateSince = t,
		stateUntil = t + rng:NextNumber(def.IdleMin, def.IdleMax),
		lastSeenAt = 0,
		threat = {},
		nextAttack = 0,
		staggerUntil = 0,
		lastUpdate = t,
		waypointIndex = 1,
		pathAt = 0,
		pathBusy = false,
		pathToken = 0,
		pathFailures = 0,
		stuckPos = root.Position,
		stuckSince = t,
		stuckCount = 0,
		pinned = pinned == true,
	}
	table.insert(monsters, m)
	byId[m.id] = m
	counts[def.Kind] += 1
	CollectionService:AddTag(model, TAG)
	model.Parent = getFolder()
	-- Server physics: clients cannot move or lag-steer the NPC (GDD 11.3). Needs the part in the
	-- workspace and unanchored.
	pcall(function()
		root:SetNetworkOwner(nil)
	end)
	return m
end

local function dropLoot(m: Monster, killer: Player?)
	-- L12: Hunter gets more Food from what they kill.
	local foodBonus = if killer then ClassModifiers.Get(killer, "FoodDrop") else 0
	local items: { Types.ItemStack } = {}
	for _, drop in m.def.Drops do
		if rng:NextNumber() <= drop.Chance then
			local qty = rng:NextInteger(drop.Min, drop.Max)
			if drop.ItemId == "Food" and foodBonus > 0 then
				qty = ClassMath.RoundChance(qty * (1 + foodBonus), rng:NextNumber())
			end
			if qty > 0 then
				table.insert(items, { id = drop.ItemId, qty = qty })
			end
		end
	end
	if #items > 0 then
		local at = m.root.Position
		local ground = GroundProbe.Cast(at.X, at.Z)
		LootService.Drop(if ground then ground.Position else at, items)
	end
end

local function killMonster(m: Monster)
	if not m.alive then
		return
	end
	local killerId = m.lastAttacker
	local killer = if killerId then Players:GetPlayerByUserId(killerId) else nil
	local position = m.root.Position
	dropLoot(m, killer)
	ActionAnim.Monster(m.id, "MonsterDeath")
	removeMonster(m, true, 0.75) -- a killed monster is never reused: its model is gone, not pooled
	MonsterService.MonsterKilled:Fire(m.def.Id, killer, position)
end

-- Walk away, then disappear (GDD 11.4). Players who are far away see nothing.
local function startDespawn(m: Monster, t: number)
	if m.state == "Despawn" then
		return
	end
	local position = m.root.Position
	local awayFrom = position
	local nearest = math.huge
	for _, info in snapshot do
		local distance = (info.position - position).Magnitude
		if distance < nearest then
			nearest, awayFrom = distance, info.position
		end
	end
	local direction = flat(position - awayFrom)
	if direction.Magnitude < 0.1 then
		local angle = rng:NextNumber(0, math.pi * 2)
		direction = Vector3.new(math.cos(angle), 0, math.sin(angle))
	end
	m.targetId = nil
	m.waypoints = nil
	m.fleeGoal = position + direction.Unit * CONFIG.Despawn.WalkDistance
	setState(m, "Despawn", t, CONFIG.Despawn.WalkSeconds)
end

--------------------------------------------------------------------------------------------------
-- Movement
--------------------------------------------------------------------------------------------------

local function requestPath(m: Monster, goal: Vector3, t: number)
	if m.pathBusy or pathsInFlight >= CONFIG.Pathfinding.MaxConcurrent then
		return
	end
	m.pathBusy = true
	m.pathAt = t + CONFIG.Pathfinding.RepathInterval
	pathsInFlight += 1
	local token = m.pathToken
	local epoch = pathEpoch
	local origin = m.root.Position
	local def = m.def
	task.spawn(function()
		local path = PathfindingService:CreatePath({
			AgentRadius = def.AgentRadius,
			AgentHeight = def.AgentHeight,
			AgentCanJump = def.AgentCanJump,
			WaypointSpacing = 6,
		})
		local ok = pcall(function()
			path:ComputeAsync(origin, goal)
		end)
		if epoch == pathEpoch then
			pathsInFlight -= 1
		end
		m.pathBusy = false
		if not m.alive or token ~= m.pathToken then
			return
		end
		if ok and path.Status == Enum.PathStatus.Success then
			m.waypoints = path:GetWaypoints()
			m.waypointIndex = 2 -- waypoint 1 is the start position
			m.pathGoal = goal
			m.pathFailures = 0
		else
			m.waypoints = nil
			m.pathFailures += 1
		end
	end)
end

-- Heads towards `goal`: straight when close, along a computed path otherwise; falls back to a
-- direct Humanoid:MoveTo when no path exists (GDD 11.3).
local function moveToward(m: Monster, goal: Vector3, t: number)
	local pathing = CONFIG.Pathfinding
	local position = m.root.Position
	m.goal = goal

	if flatDistance(position, goal) < pathing.DirectDistance then
		m.waypoints = nil
		m.humanoid:MoveTo(goal)
		return
	end

	local pathGoal = m.pathGoal
	local stale = m.waypoints == nil
		or pathGoal == nil
		or (pathGoal - goal).Magnitude > pathing.RepathMoveDistance
	if stale and t >= m.pathAt then
		requestPath(m, goal, t)
	end

	local points = m.waypoints
	if points then
		local index = m.waypointIndex
		while
			index <= #points
			and flatDistance(position, points[index].Position) < pathing.WaypointReach
		do
			index += 1
		end
		m.waypointIndex = index
		local waypoint = points[index]
		if waypoint then
			if waypoint.Action == Enum.PathWaypointAction.Jump then
				m.humanoid.Jump = true
			end
			m.humanoid:MoveTo(waypoint.Position)
			return
		end
		m.waypoints = nil
	end
	m.humanoid:MoveTo(goal)
end

-- True once the monster has been stuck too often; it jumps and drops its path on the way.
local function checkStuck(m: Monster, t: number): boolean
	local pathing = CONFIG.Pathfinding
	if t - m.stuckSince < pathing.StuckSeconds then
		return false
	end
	local position = m.root.Position
	local moved = (position - m.stuckPos).Magnitude
	m.stuckSince = t
	m.stuckPos = position
	if moved >= pathing.StuckDistance then
		m.stuckCount = 0
		return false
	end
	m.stuckCount += 1
	m.humanoid.Jump = true
	m.waypoints = nil
	m.pathFailures += 1
	return m.stuckCount >= pathing.MaxStuck
end

local function face(m: Monster, point: Vector3)
	local position = m.root.Position
	local target = Vector3.new(point.X, position.Y, point.Z)
	if (target - position).Magnitude > 0.5 then
		m.root.CFrame = CFrame.lookAt(position, target)
	end
end

--------------------------------------------------------------------------------------------------
-- Perception
--------------------------------------------------------------------------------------------------

local function canTarget(m: Monster, info: PlayerInfo): boolean
	if not info.targetable then
		return false
	end
	if m.def.AvoidsLight and isLit(info.position) then
		return false
	end
	return true
end

-- L12: the Hunter class is noticed later by Night Stalkers. Losing a chase is unchanged.
local function detectionOf(def: any, userId: number): number
	local player = if def.Id == "NightStalker" then Players:GetPlayerByUserId(userId) else nil
	if not player then
		return def.Detection
	end
	return def.Detection * (1 - ClassModifiers.Get(player, "StalkerDetectReduction"))
end

-- Best candidate by distance and threat. Hostile senses by radius (sight is verified in
-- Detect); Territorial (the boar) additionally needs line of sight inside ProvokeRadius,
-- which is also where EnrageRadius short-circuits the Detect reaction.
local function acquireTarget(m: Monster, position: Vector3): PlayerInfo?
	local def = m.def
	local best: PlayerInfo? = nil
	local bestScore = math.huge
	for _, info in snapshot do
		if canTarget(m, info) then
			local distance = (info.position - position).Magnitude
			local threat = m.threat[info.userId] or 0
			local inRange: boolean
			if def.Aggression == "Hostile" then
				inRange = distance <= detectionOf(def, info.userId)
			elseif def.Aggression == "Territorial" then
				-- Saw you up close, you hit it, or you stumbled into its face: charge.
				inRange = (
					distance <= def.ProvokeRadius
					and Sight.Clear(position + EYE_HEIGHT, info.position + EYE_HEIGHT)
				) or (threat > 0 and distance <= def.Detection)
			else
				-- Neutral: only provoked (it was hit) or approached too closely.
				inRange = distance <= def.ProvokeRadius
					or (threat > 0 and distance <= def.Detection)
			end
			if inRange and flatDistance(info.position, m.home) <= def.Leash then
				local score = MonsterMath.TargetScore(distance, threat, CONFIG.ThreatWeight)
				if score < bestScore then
					best, bestScore = info, score
				end
			end
		end
	end
	return best
end

local function sees(m: Monster, info: PlayerInfo): boolean
	return Sight.Clear(m.root.Position + EYE_HEIGHT, info.position + EYE_HEIGHT)
end

local function patrolPoint(m: Monster): Vector3
	for _ = 1, 6 do
		local angle = rng:NextNumber(0, math.pi * 2)
		local radius = m.def.PatrolRadius * math.sqrt(rng:NextNumber())
		local point = m.home + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
		if not inSafeZone(point) then
			return point
		end
	end
	return m.home
end

local function toReturn(m: Monster, t: number)
	m.targetId = nil
	m.waypoints = nil
	setState(m, "Return", t)
end

local function toSearch(m: Monster, t: number)
	m.targetId = nil
	m.waypoints = nil
	if m.lastSeen then
		setState(m, "Search", t, m.def.SearchSeconds)
	else
		toReturn(m, t)
	end
end

local function startDetect(m: Monster, info: PlayerInfo, t: number)
	m.targetId = info.userId
	-- Territorial enrage: inside EnrageRadius the boar charges instantly, no reaction pause.
	local enrage = m.def.EnrageRadius
	if
		m.def.Aggression == "Territorial"
		and enrage
		and (info.position - m.root.Position).Magnitude <= enrage
	then
		m.lastSeen = info.position
		m.lastSeenAt = t
		setState(m, "Chase", t)
		return
	end
	setState(m, "Detect", t, m.def.ReactionTime)
end

--------------------------------------------------------------------------------------------------
-- State handlers (GDD 11.2)
--------------------------------------------------------------------------------------------------

local HANDLERS: { [State]: (m: Monster, t: number, position: Vector3) -> () } = {}

HANDLERS.Idle = function(m, t, position)
	local info = acquireTarget(m, position)
	if info then
		startDetect(m, info, t)
	elseif t >= m.stateUntil then
		m.goal = patrolPoint(m)
		m.waypoints = nil
		setState(m, "Patrol", t, 12)
	end
end

HANDLERS.Patrol = function(m, t, position)
	local info = acquireTarget(m, position)
	if info then
		startDetect(m, info, t)
		return
	end
	local goal = m.goal
	if not goal or flatDistance(position, goal) < 4 or t >= m.stateUntil or checkStuck(m, t) then
		setState(m, "Idle", t, rng:NextNumber(m.def.IdleMin, m.def.IdleMax))
		return
	end
	moveToward(m, goal, t)
end

HANDLERS.Detect = function(m, t, position)
	local info = if m.targetId then playerById[m.targetId] else nil
	if not info or not canTarget(m, info) then
		m.targetId = nil
		setState(m, "Patrol", t, 12)
		m.goal = patrolPoint(m)
		return
	end
	face(m, info.position)
	if t < m.stateUntil then
		return
	end
	-- Verification: distance + line of sight + not a safe zone (targetable covers the zone).
	local distance = (info.position - position).Magnitude
	if distance <= detectionOf(m.def, info.userId) and sees(m, info) then
		m.lastSeen = info.position
		m.lastSeenAt = t
		setState(m, "Chase", t)
	else
		m.targetId = nil
		m.goal = patrolPoint(m)
		setState(m, "Patrol", t, 12)
	end
end

-- Raid breach (M11): a wall or door between the monster and its goal gets hit instead.
-- True while the monster is busy with a structure.
local function tryBreach(m: Monster, t: number, goal: Vector3): boolean
	local damage = (GameConfig.Raid.BreachDamage :: { [string]: number })[m.def.Id]
	local runtime = workspace:FindFirstChild("Runtime")
	local structures = if runtime then runtime:FindFirstChild("Structures") else nil
	if not damage or not structures or not PhaseService.IsRaidActive() then
		return false
	end
	local position = m.root.Position
	local direction = flat(goal - position)
	if direction.Magnitude < 0.1 then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { structures }
	local hit = workspace:Raycast(position, direction.Unit * (m.def.AttackRange + 2), params)
	local instance: Instance? = if hit then hit.Instance else nil
	while instance and instance ~= structures and instance:GetAttribute("PieceId") == nil do
		instance = instance.Parent
	end
	if not instance or instance == structures then
		return false
	end
	face(m, goal)
	m.humanoid:MoveTo(position)
	m.stuckSince = t
	m.stuckPos = position
	if t >= m.nextAttack then
		m.nextAttack = t + GameConfig.Raid.BreachCooldown
		ActionAnim.Monster(m.id, "MonsterAttack")
		BuildingService.DamagePiece(instance:GetAttribute("PieceId") :: string, damage, nil)
	end
	return true
end

HANDLERS.Chase = function(m, t, position)
	local def = m.def
	local info = if m.targetId then playerById[m.targetId] else nil
	if not info or not canTarget(m, info) then
		toSearch(m, t)
		return
	end
	if flatDistance(position, m.home) > def.Leash then
		toReturn(m, t)
		return
	end
	local distance = (info.position - position).Magnitude
	local visible = sees(m, info)
	if visible then
		m.lastSeen = info.position
		m.lastSeenAt = t
	end
	if not visible and tryBreach(m, t, info.position) then
		return
	end
	if
		(not visible and t - m.lastSeenAt > def.LoseSightSeconds)
		or distance > def.Detection * def.LoseRangeFactor
		or checkStuck(m, t)
	then
		toSearch(m, t)
		return
	end
	if visible and distance <= def.AttackRange then
		setState(m, "Attack", t)
		return
	end
	moveToward(m, info.position, t)
end

HANDLERS.Attack = function(m, t, position)
	local def = m.def
	local info = if m.targetId then playerById[m.targetId] else nil
	if not info or not canTarget(m, info) then
		toSearch(m, t)
		return
	end
	local distance = (info.position - position).Magnitude
	if distance > def.AttackRange * 1.25 then
		m.hitAt = nil
		setState(m, "Chase", t)
		return
	end
	face(m, info.position)
	local hitAt = m.hitAt
	if hitAt then
		if t >= hitAt then
			m.hitAt = nil
			m.nextAttack = t + def.AttackCooldown
			-- Re-check at the moment of the hit: a player who stepped away dodges the swing.
			if distance <= def.AttackRange * 1.3 then
				local activeBridge = bridge
				if activeBridge then
					activeBridge.DamagePlayer(info.player, def.Damage, def.Id)
				end
			end
		end
	elseif t >= m.nextAttack then
		m.hitAt = t + def.AttackWindup
		ActionAnim.Monster(m.id, "MonsterAttack")
	end
end

HANDLERS.Search = function(m, t, position)
	local info = acquireTarget(m, position)
	if info and sees(m, info) then
		startDetect(m, info, t)
		return
	end
	local goal = m.lastSeen
	if goal and tryBreach(m, t, goal) then
		return
	end
	if not goal or t >= m.stateUntil or flatDistance(position, goal) < 4 or checkStuck(m, t) then
		toReturn(m, t)
		return
	end
	moveToward(m, goal, t)
end

HANDLERS.Return = function(m, t, position)
	local def = m.def
	local homeDistance = flatDistance(position, m.home)
	-- Regains HP slowly on the way home.
	if m.hp < def.MaxHealth then
		local dt = math.max(t - m.lastUpdate, 0)
		m.hp = math.min(def.MaxHealth, m.hp + def.MaxHealth * def.RegenFraction * dt)
		m.model:SetAttribute("Health", math.floor(m.hp))
	end
	if homeDistance < 4 or checkStuck(m, t) then
		setState(m, "Idle", t, rng:NextNumber(def.IdleMin, def.IdleMax))
		return
	end
	-- New targets are ignored until it is almost home (or has walked long enough).
	if
		homeDistance <= CONFIG.ReturnResumeRadius
		or t - m.stateSince >= CONFIG.ReturnIgnoreSeconds
	then
		local info = acquireTarget(m, position)
		if info then
			startDetect(m, info, t)
			return
		end
	end
	moveToward(m, m.home, t)
end

HANDLERS.Despawn = function(m, t, position)
	if t >= m.stateUntil or nearestPlayerDistance(position) > CONFIG.Despawn.UnseenDistance then
		removeMonster(m)
		return
	end
	local goal = m.fleeGoal
	if goal then
		m.humanoid:MoveTo(goal)
	end
end

local function update(m: Monster, t: number)
	local position = m.root.Position
	if position.Y < CONFIG.Despawn.KillY then
		removeMonster(m, true)
		return
	end
	-- Never linger in a safe zone (Gathering Point): walk back out.
	if m.state ~= "Despawn" and m.state ~= "Return" and inSafeZone(position) then
		toReturn(m, t)
	end
	-- Staggered by a heavy hit: hold position (attack wind-up was already cleared in Damage).
	if t < m.staggerUntil and m.state ~= "Despawn" then
		m.humanoid:MoveTo(m.root.Position)
		m.lastUpdate = t
		return
	end
	HANDLERS[m.state](m, t, position)
	m.lastUpdate = t
end

--------------------------------------------------------------------------------------------------
-- Spawning
--------------------------------------------------------------------------------------------------

local function nearbyHostile(position: Vector3): number
	local total = 0
	for _, other in monsters do
		if
			other.def.Kind == "Monster"
			and (other.root.Position - position).Magnitude <= CONFIG.Budget.NearbyRadius
		then
			total += 1
		end
	end
	return total
end

-- Zone spawn weight for a kind; points outside every zone use the island-wide fallback so
-- monsters roam the whole map, not only zone discs.
local function zoneWeightFor(def: MonsterDef, kind: string?): number
	if kind then
		return def.Zones[kind] or 0
	end
	return CONFIG.Spawn.WildernessWeight
end

-- GDD 11.4: away from players (>= 60 studs) and out of their sight, outside safe zones and the
-- area around claimed bases, on dry land. Zone weight is an acceptance roll per point.
local function validSpawn(def: MonsterDef, point: Vector3): Vector3?
	local rules = CONFIG.Spawn
	local zone = WorldConfig.ZoneAt(point.X, point.Z)
	if zone and zone.Safe then
		return nil
	end
	local weight = zoneWeightFor(def, zone and zone.Kind or nil)
	if weight <= 0 or rng:NextNumber() > weight then
		return nil
	end
	local ground = GroundProbe.Cast(point.X, point.Z)
	if
		not ground
		or ground.Material == Enum.Material.Water
		or ground.Position.Y < WorldConfig.SeaLevel + rules.MinGroundHeight
	then
		return nil
	end
	local position = ground.Position
	-- Safe-zone margin, but the Gathering Point's campfire landmark is not a blocker part:
	-- only its central disc keeps monsters out, everything else is the normal zone rule.
	for _, other in WorldConfig.Zones do
		if other.Safe then
			local distance =
				MonsterMath.FlatDistance(position.X, position.Z, other.Center.X, other.Center.Y)
			local margin = if other.Id == "GatheringPoint"
				then 12
				else other.Radius + rules.NoSpawnMargin
			if other.Id ~= "GatheringPoint" and distance < margin then
				return nil
			end
			if other.Id == "GatheringPoint" and distance < margin then
				return nil
			end
		end
	end
	local margin = rules.NoSpawnMargin
	for _, offset in
		{
			Vector3.zero,
			Vector3.new(margin, 0, 0),
			Vector3.new(-margin, 0, 0),
			Vector3.new(0, 0, margin),
			Vector3.new(0, 0, -margin),
		}
	do
		if BaseService.GetBaseAt(position + offset) ~= nil then
			return nil
		end
	end
	for _, info in snapshot do
		local distance = (info.position - position).Magnitude
		if distance < rules.MinPlayerDistance then
			return nil
		end
		if
			distance < rules.SightCheckDistance
			and Sight.Clear(info.position + EYE_HEIGHT, position + EYE_HEIGHT)
		then
			return nil
		end
		if distance > CONFIG.Despawn.FarDistance then
			-- Housekeeping deletes anything beyond FarDistance within a second, so spawning here
			-- would only burn the population target on a monster nobody ever sees.
			return nil
		end
	end
	return position
end

local function trySpawnHostile(def: MonsterDef)
	if #snapshot == 0 then
		return
	end
	local rules = CONFIG.Spawn
	for _ = 1, rules.Attempts do
		local anchor = snapshot[rng:NextInteger(1, #snapshot)]
		local angle = rng:NextNumber(0, math.pi * 2)
		local radius = rng:NextNumber(rules.MinPlayerDistance, rules.MaxPlayerDistance)
		local point = anchor.position
			+ Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
		local position = validSpawn(def, point)
		if position and nearbyHostile(anchor.position) < CONFIG.Budget.PerPlayerNearby then
			spawnMonster(def, position)
			return
		end
	end
end

-- Distant ring spawn: far enough from a player to add pressure without being in their face, but
-- always inside Despawn.FarDistance (and past SightCheckDistance) so the monster is actually kept
-- instead of being culled one second after it spawned.
local function trySpawnWild(def: MonsterDef)
	if #snapshot == 0 then
		return
	end
	local rules = CONFIG.Spawn
	for _ = 1, rules.Attempts do
		local anchor = snapshot[rng:NextInteger(1, #snapshot)]
		local angle = rng:NextNumber(0, math.pi * 2)
		local radius = rng:NextNumber(rules.WildMinDistance, rules.WildMaxDistance)
		local point = anchor.position
			+ Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
		local position = validSpawn(def, point)
		if position then
			spawnMonster(def, position)
			return
		end
	end
end

local function trySpawnAnimal(def: MonsterDef)
	local zones: { WorldConfig.Zone } = {}
	local weights: { number } = {}
	for _, zone in WorldConfig.Zones do
		local weight = def.Zones[zone.Kind]
		if weight and weight > 0 and not zone.Safe then
			table.insert(zones, zone)
			table.insert(weights, weight)
		end
	end
	for _ = 1, CONFIG.Spawn.Attempts do
		local index = MonsterMath.PickWeighted(weights, rng:NextNumber())
		if not index then
			return
		end
		local zone = zones[index]
		local angle = rng:NextNumber(0, math.pi * 2)
		local radius = zone.Radius * math.sqrt(rng:NextNumber())
		local point = Vector3.new(
			zone.Center.X + math.cos(angle) * radius,
			0,
			zone.Center.Y + math.sin(angle) * radius
		)
		local position = validSpawn(def, point)
		if position then
			spawnMonster(def, position)
			return
		end
	end
	-- Fallback: anywhere on the island, so boars are not confined to zone discs.
	trySpawnWild(def)
end

-- Gradual despawn of the monster that is least in the way: not fighting, farthest from players.
local function despawnOne(kind: "Monster" | "Animal", t: number)
	local best: Monster? = nil
	local bestScore = -math.huge
	for _, m in monsters do
		if m.def.Kind == kind and m.state ~= "Despawn" and not m.pinned then
			local busy = m.state == "Chase" or m.state == "Attack" or m.state == "Detect"
			local score = nearestPlayerDistance(m.root.Position) - (if busy then 1000 else 0)
			if score > bestScore then
				best, bestScore = m, score
			end
		end
	end
	if best then
		startDespawn(best, t)
	end
end

local function populate(t: number)
	local phase = PhaseService.GetPhase()
	local scale = popScale()
	local players = #snapshot
	local hostileTarget = 0
	local animalTarget = 0
	if phase then
		local progress = (workspace:GetServerTimeNow() - phase.startedAt)
			/ math.max(phase.duration, 1)
		local pop = CONFIG.Population
		local fraction = MonsterMath.HostileFraction(phase.name, progress, pop.PrepFraction)
		hostileTarget = math.min(
			CONFIG.Budget.Hostile,
			math.floor(
				MonsterMath.HostileTarget(
					fraction,
					players,
					phase.night,
					pop.StalkersPerPlayer,
					pop.NightGrowth,
					CONFIG.Budget.Hostile
				)
						* scale
					+ 0.5
			)
		)
		animalTarget = math.min(
			CONFIG.Budget.Animals,
			math.floor(
				MonsterMath.AnimalTarget(
					phase.name,
					players,
					pop.BoarsBase,
					pop.BoarsPerPlayer,
					CONFIG.Budget.Animals
				)
						* scale
					+ 0.5
			)
		)
	end

	local stalker = MonsterConfig.Defs.NightStalker
	local boar = MonsterConfig.Defs.WildBoar
	local rules = CONFIG.Spawn

	-- Monsters already walking away no longer count towards the population. A monster that is
	-- farther from every player than Despawn.FarDistance does not count either: housekeeping
	-- deletes it within a second, so letting it satisfy the target would starve the spawns the
	-- players can actually see.
	local activeHostile, activeAnimal = 0, 0
	for _, m in monsters do
		if
			m.state ~= "Despawn"
			and not m.pinned
			and nearestPlayerDistance(m.root.Position) <= CONFIG.Despawn.FarDistance
		then
			if m.def.Kind == "Monster" then
				activeHostile += 1
			else
				activeAnimal += 1
			end
		end
	end

	if activeHostile < hostileTarget and counts.Monster < CONFIG.Budget.Hostile then
		if t >= nextHostileSpawn then
			nextHostileSpawn = t + rules.HostileInterval
			-- Half the pressure spawns in the outer ring (180-280 studs), half in the close ring.
			if rng:NextNumber() < 0.5 then
				trySpawnWild(stalker)
			else
				trySpawnHostile(stalker)
			end
		end
	end
	if activeAnimal < animalTarget and counts.Animal < CONFIG.Budget.Animals then
		if t >= nextAnimalSpawn then
			nextAnimalSpawn = t + rules.AnimalInterval
			trySpawnAnimal(boar)
		end
	end
	if t >= nextDespawn and (activeHostile > hostileTarget or activeAnimal > animalTarget) then
		nextDespawn = t + 1 / CONFIG.Despawn.PerSecond
		if activeHostile > hostileTarget then
			despawnOne("Monster", t)
		end
		if activeAnimal > animalTarget then
			despawnOne("Animal", t)
		end
	end
end

--------------------------------------------------------------------------------------------------
-- Loop
--------------------------------------------------------------------------------------------------

local function tickAll(tick: number)
	local t = os.clock()
	refreshPlayers()
	local rate = CONFIG.TickRate
	-- Once a second: housekeeping, population control, far monsters.
	if tick % rate == 0 then
		refreshCampfires(t)
		populate(t)
		for index = #monsters, 1, -1 do
			local m = monsters[index]
			if nearestPlayerDistance(m.root.Position) > CONFIG.Despawn.FarDistance then
				removeMonster(m)
			end
		end
	end

	local batches = math.max(CONFIG.Batches, 1)
	-- Iterate backwards: update() may remove the monster it is working on.
	for index = #monsters, 1, -1 do
		local m = monsters[index]
		if m and (m.id + tick) % batches == 0 then
			local ok, err = pcall(update, m, t)
			if not ok then
				warn(`[RAX] monster {m.def.Id}#{m.id} AI error in {m.state}: {err}`)
				removeMonster(m, true)
			end
		end
	end
end

local function startLoop()
	loopToken += 1
	local token = loopToken
	task.spawn(function()
		local tick = 0
		while open and token == loopToken do
			task.wait(1 / CONFIG.TickRate)
			tick += 1
			local ok, err = pcall(tickAll, tick)
			if not ok then
				warn(`[RAX] MonsterService tick error: {err}`)
			end
		end
	end)
end

local function clearAll()
	for index = #monsters, 1, -1 do
		removeMonster(monsters[index], true)
	end
	for _, models in pool do
		for _, model in models do
			model:Destroy()
		end
	end
	table.clear(pool)
	table.clear(monsters)
	table.clear(byId)
	counts.Monster = 0
	counts.Animal = 0
	pathsInFlight = 0
	pathEpoch += 1
	table.clear(snapshot)
	table.clear(playerById)
	table.clear(campfires)
	table.clear(torches)
	campfiresAt = 0
end

--------------------------------------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------------------------------------

function MonsterService.Init() end

function MonsterService.Start()
	-- Day start: allow wildlife to repopulate straight away.
	PhaseService.PhaseChanged:Connect(function(phase: Types.PhaseState)
		nextAnimalSpawn = 0
		nextHostileSpawn = 0
		nextDespawn = 0
		if phase.name == "RaidActive" then
			print(`[RAX] night {phase.night}: monsters active`)
		end
	end)
end

-- CombatService registers how monsters hurt players (see Bridge). Without a bridge monsters never
-- target anyone.
function MonsterService.SetBridge(newBridge: Bridge)
	bridge = newBridge
end

function MonsterService.SetOpen(isOpen: boolean)
	if isOpen == open then
		return
	end
	open = isOpen
	if isOpen then
		nextHostileSpawn = 0
		nextAnimalSpawn = 0
		nextDespawn = 0
		startLoop()
	else
		loopToken += 1
		clearAll()
	end
end

function MonsterService.Reset()
	open = false
	loopToken += 1
	clearAll()
end

-- Closest monster inside the swing: range (plus the body's reach), the attack arc and line of sight.
function MonsterService.FindHit(
	origin: Vector3,
	look: Vector3,
	range: number,
	arcDegrees: number
): Hit?
	local best: Hit? = nil
	for _, m in monsters do
		if m.alive then
			local delta = m.root.Position - origin
			local distance = delta.Magnitude
			if
				distance <= range + m.def.HitRadius
				and (best == nil or distance < best.distance)
				and CombatMath.InArc(look.X, look.Z, delta.X, delta.Z, arcDegrees)
				and Sight.Clear(origin, m.root.Position)
			then
				best = { id = m.id, defId = m.def.Id, distance = distance }
			end
		end
	end
	return best
end

-- Returns (applied, killed). The attacker becomes a threat and the monster turns on them.
-- `stagger` (optional, seconds) interrupts an attack wind-up, stops movement briefly and nudges
-- the monster away from the attacker (heavy hits / combo finishers from CombatService).
function MonsterService.Damage(
	id: number,
	amount: number,
	attacker: Player?,
	stagger: number?
): (boolean, boolean)
	local m = byId[id]
	if not m or not m.alive or amount <= 0 then
		return false, false
	end
	m.hp -= amount
	m.model:SetAttribute("Health", math.max(0, math.floor(m.hp)))
	if attacker then
		m.threat[attacker.UserId] = (m.threat[attacker.UserId] or 0) + amount
		m.lastAttacker = attacker.UserId
	end
	if m.hp <= 0 then
		killMonster(m)
		return true, true
	end
	ActionAnim.Monster(m.id, "MonsterHurt")
	if stagger and stagger > 0 then
		local t = os.clock()
		m.staggerUntil = math.max(m.staggerUntil, t + stagger)
		m.hitAt = nil
		m.nextAttack = math.max(m.nextAttack, t + stagger)
		m.humanoid:MoveTo(m.root.Position)
		if attacker then
			local character = attacker.Character
			local actorRoot = if character
				then character:FindFirstChild("HumanoidRootPart")
				else nil
			if actorRoot and actorRoot:IsA("BasePart") then
				local push = m.root.Position - actorRoot.Position
				push = Vector3.new(push.X, 0, push.Z)
				if push.Magnitude > 0.05 then
					m.root.AssemblyLinearVelocity = m.root.AssemblyLinearVelocity
						+ push.Unit * (stagger * 18)
				end
			end
		end
	end
	local info = if attacker then playerById[attacker.UserId] else nil
	if
		info
		and canTarget(m, info)
		and m.state ~= "Despawn"
		and m.state ~= "Chase"
		and m.state ~= "Attack"
	then
		-- Hit: skip the reaction delay and go straight for the attacker.
		m.targetId = info.userId
		m.lastSeen = info.position
		m.lastSeenAt = os.clock()
		m.waypoints = nil
		setState(m, "Chase", os.clock())
	end
	return true, false
end

function MonsterService.GetCounts(): { hostile: number, animals: number }
	return { hostile = counts.Monster, animals = counts.Animal }
end

export type Hostile = {
	id: number,
	defId: string,
	position: Vector3,
	distance: number,
}

-- Alive hostile monsters (Kind "Monster", not walking away) within `radius` of `position`,
-- sorted nearest first. Used by DefenseService turrets and traps; wildlife is never returned.
function MonsterService.FindHostilesNear(position: Vector3, radius: number): { Hostile }
	local out: { Hostile } = {}
	if not open or radius ~= radius or radius <= 0 then
		return out
	end
	for _, m in monsters do
		if m.alive and m.def.Kind == "Monster" and m.state ~= "Despawn" then
			local p = m.root.Position
			local distance = (p - position).Magnitude
			if distance <= radius then
				table.insert(out, {
					id = m.id,
					defId = m.def.Id,
					position = p,
					distance = distance,
				})
			end
		end
	end
	table.sort(out, function(a: Hostile, b: Hostile): boolean
		return a.distance < b.distance
	end)
	return out
end

-- Studio-only: spawns an archetype at `position` (default: 25 studs in front of the first player),
-- ignoring budget and phase; it stays until killed. Needs a running session. Run from the server command bar:
-- require(game.ServerScriptService.Services.MonsterService).DebugSpawn("NightStalker")
function MonsterService.DebugSpawn(defId: string, position: Vector3?): number?
	if not RunService:IsStudio() then
		return nil
	end
	local def = MonsterConfig.Get(defId)
	if not def then
		warn(`[RAX] unknown monster "{defId}"`)
		return nil
	end
	local at = position
	if not at then
		for _, player in Players:GetPlayers() do
			local root = if player.Character
				then player.Character:FindFirstChild("HumanoidRootPart")
				else nil
			if root and root:IsA("BasePart") then
				at = root.Position + root.CFrame.LookVector * 25
				break
			end
		end
	end
	if not at then
		return nil
	end
	if not open then
		warn("[RAX] DebugSpawn needs a running session (press Start in the lobby first)")
		return nil
	end
	return spawnMonster(def, at, true).id
end

return MonsterService
