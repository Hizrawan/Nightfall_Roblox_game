--!strict
-- MonsterService (GDD Bab 11, 19.3.12-13): night monsters (Feral Lynx, Goblin) and daytime wildlife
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
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local LootConfig = require(ReplicatedStorage.Shared.LootConfig)
local LootMath = require(ReplicatedStorage.Shared.LootMath)
local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local MonsterMath = require(ReplicatedStorage.Shared.MonsterMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local BaseService = require(ServerScriptService.Services.BaseService)
local BuildingService = require(ServerScriptService.Services.BuildingService)
local GroupService = require(ServerScriptService.Services.GroupService)
local InventoryService = require(ServerScriptService.Services.InventoryService)
local LootService = require(ServerScriptService.Services.LootService)
local ClassModifiers = require(ServerScriptService.Systems.ClassModifiers)
local ActionAnim = require(ServerScriptService.Systems.ActionAnim)
local PhaseService = require(ServerScriptService.Services.PhaseService)
local GroundProbe = require(ServerScriptService.Systems.GroundProbe)
local Sight = require(ServerScriptService.Systems.Sight)
local MatchMode = require(ServerScriptService.Systems.MatchMode)
local MoveGuard = require(ServerScriptService.Systems.MoveGuard)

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
	maxHp: number, -- def.MaxHealth, scaled by player count for a boss
	home: Vector3,
	state: State,
	stateSince: number,
	stateUntil: number,
	targetId: number?,
	lastSeen: Vector3?,
	lastSeenAt: number,
	threat: { [number]: number },
	fighters: { [number]: number }, -- damage by everybody who ever hurt it (boss stats)
	startHp: number, -- HP it appeared with
	moveAt: number, -- when it sets off for the next base (boss)
	marchLeft: number?, -- studs to that base a second ago
	marching: string?, -- id of the base it is on its way to or at (boss)
	arrived: boolean?, -- it is at that base
	lastAttacker: number?,
	nextAttack: number,
	staggerUntil: number, -- stunned until this os.clock (heavy hits interrupt attacks / movement)
	hitAt: number?,
	slamAt: number?, -- the area attack lands at this os.clock
	slamHits: number, -- how often the running area attack still hits
	busyUntil: number, -- recovering from an area attack: no moving, no new attack
	nextSlam: number,
	nextRetarget: number,
	circleSign: number, -- which way it walks around a player (1 or -1)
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
local bossNight = 0 -- last night whose boss has already appeared
local warnedNight = 0 -- last night whose boss has been announced
local bossPlan = MonsterMath.NewBossPlan(CONFIG.Boss.FirstNight, CONFIG.Boss.NightInterval)

-- Melee ranges were tuned from centre to centre; the body box starts about this much closer.
local BODY_REACH = 1.2

local MonsterService = {}

-- Fires (defId: string, killer: Player?, position: Vector3) when a monster is killed. M16 counts
-- monsterKills from this.
MonsterService.MonsterKilled = Signal.new()

-- Fires (event: "Coming" | "Spawned" | "Marching" | "Defeated" | "Left", defId: string, teamName: string?) for boss monsters (RaidService).
MonsterService.BossEvent = Signal.new()

local bossGate: ((Player) -> boolean)? = nil
local bossVisits: { [string]: number } = {} -- groupId -> how often a boss came to their base in this match
local rewardBalance: { [number]: number } = {} -- UserId -> boss weapons minus trophies received in this match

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
		m.humanoid.WalkSpeed = m.def.Speed
			* (if state == "Patrol" then CONFIG.PatrolSpeedFactor else 1)
	end
	m.stateSince = t
	m.stateUntil = t + (duration or 0)
	m.hitAt = nil
	m.slamAt = nil
	m.humanoid.AutoRotate = state ~= "Attack" -- an attacking monster faces its target even when it steps sideways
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
			local cloneRoot = clone:FindFirstChild("HumanoidRootPart") :: BasePart
			clone.PrimaryPart = cloneRoot
			-- Arrows and the crosshair are raycasts: the whole visible body has to stop them, not only
			-- the smaller root box.
			for _, part in clone:GetDescendants() do
				if part:IsA("BasePart") then
					part.CanQuery = true
				end
			end
			if def.Scale and def.Scale ~= 1 then
				clone:ScaleTo(clone:GetScale() * def.Scale)
			end
			local cloneHumanoid = clone:FindFirstChildOfClass("Humanoid") :: Humanoid
			cloneHumanoid.WalkSpeed = def.Speed
			cloneHumanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
			if not cloneHumanoid:FindFirstChildOfClass("Animator") then
				Instance.new("Animator").Parent = cloneHumanoid
			end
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
			-- The body is scenery now: it neither blocks players nor stops arrows.
			m.model:SetAttribute("State", "Dead")
			m.root.Anchored = true
			for _, part in m.model:GetDescendants() do
				if part:IsA("BasePart") then
					part.CanCollide = false
					part.CanQuery = false
				end
			end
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

-- Solo Mode: night monsters get stronger every night (of a boss only the damage). 1 in every other match.
local function nightPower(def: MonsterDef): number
	if def.Kind ~= "Monster" or not MatchMode.IsSolo() then
		return 1
	end
	local phase = PhaseService.GetPhase()
	local rules = GameConfig.SoloMode
	return MonsterMath.NightPower(
		if phase then phase.night else 1,
		rules.MonsterPowerPerNight,
		rules.MaxMonsterPower
	)
end

local function spawnMonster(
	def: MonsterDef,
	position: Vector3,
	pinned: boolean?,
	maxHealth: number?
): Monster
	-- `maxHealth` (a boss) is final: Solo Mode does not raise it further.
	local maxHp = maxHealth or math.floor(def.MaxHealth * nightPower(def) + 0.5)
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
	humanoid.AutoRotate = true
	model:SetAttribute("MonsterId", nextId)
	model:SetAttribute("DefId", def.Id)
	model:SetAttribute("MaxHealth", maxHp)
	model:SetAttribute("Health", maxHp)
	model:SetAttribute("State", "Idle")
	model:SetAttribute("Flying", nil)
	model:SetAttribute(
		"Entrance",
		if def.EntranceSeconds then workspace:GetServerTimeNow() else nil
	)
	model:SetAttribute("IslandId", WorldConfig.IslandId)

	local m: Monster = {
		id = nextId,
		def = def,
		model = model,
		root = root,
		humanoid = humanoid,
		alive = true,
		hp = maxHp,
		maxHp = maxHp,
		home = Vector3.new(position.X, y, position.Z),
		state = "Idle",
		stateSince = t,
		stateUntil = t + rng:NextNumber(def.IdleMin, def.IdleMax),
		lastSeenAt = 0,
		threat = {},
		fighters = {},
		startHp = maxHp,
		moveAt = t + CONFIG.Boss.ArenaSeconds,
		nextAttack = 0,
		staggerUntil = t + (def.EntranceSeconds or 0), -- lands and roars first
		busyUntil = 0,
		nextSlam = t + 4 + (def.EntranceSeconds or 0),
		slamHits = 0,
		nextRetarget = 0,
		circleSign = if rng:NextNumber() < 0.5 then -1 else 1,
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
	local function roll(): number
		return rng:NextNumber()
	end
	for _, rolled in LootMath.Roll(m.def.Drops, roll) do
		local qty = rolled.qty
		if rolled.id == "Food" and foodBonus > 0 then
			qty = ClassMath.RoundChance(qty * (1 + foodBonus), rng:NextNumber())
		end
		local item = ItemConfig.Get(rolled.id)
		local max = if item then item.MaxDurability else nil
		table.insert(items, {
			id = rolled.id,
			qty = qty,
			durability = if max
				then LootMath.FoundDurability(max, LootConfig.FoundDurabilityLow, roll())
				else nil,
		})
	end
	if #items > 0 then
		local at = m.root.Position
		local ground = GroundProbe.Cast(at.X, at.Z)
		LootService.Drop(if ground then ground.Position else at, items)
	end
end

-- A boss leaves no loot bag: every player of the alliance gets one item straight into the bag (docs/BOSS_MONSTERS.md).
-- What does not fit lies next to the player, for their own team only.
local function rewardAlliance(m: Monster)
	local reward = m.def.Reward
	if not reward then
		return
	end
	local entries: { LootMath.RewardEntry } = {}
	for _, player in Players:GetPlayers() do
		local group = GroupService.GetGroupOf(player)
		if group and (not bossGate or bossGate(player)) then
			table.insert(entries, {
				id = player.UserId,
				team = group.id,
				balance = rewardBalance[player.UserId] or 0,
			})
		end
	end
	local weapon = LootMath.SplitReward(entries, function(): number
		return rng:NextNumber()
	end)
	for _, entry in entries do
		local player = Players:GetPlayerByUserId(entry.id)
		local itemId = if weapon[entry.id] then reward.Weapon else reward.Trophy
		local item = ItemConfig.Get(itemId)
		if player and item then
			rewardBalance[entry.id] = entry.balance + (if weapon[entry.id] then 1 else -1)
			local stack: Types.ItemStack = { id = itemId, qty = 1, durability = item.MaxDurability }
			local fits = InventoryService.AddStack(player, stack) > 0
			local character = player.Character
			if not fits then
				local at = if character then character:GetPivot().Position else m.root.Position
				local ground = GroundProbe.Cast(at.X, at.Z)
				LootService.Drop(if ground then ground.Position else at, { stack }, entry.team)
			end
			Remotes.get("BossReward"):FireClient(player, itemId, fits)
		end
	end
end

local function killMonster(m: Monster)
	if not m.alive then
		return
	end
	local killerId = m.lastAttacker
	local killer = if killerId then Players:GetPlayerByUserId(killerId) else nil
	local position = m.root.Position
	if m.def.Boss then
		for userId in m.fighters do
			local fighter = Players:GetPlayerByUserId(userId)
			if fighter and fighter ~= killer then
				MonsterService.MonsterKilled:Fire(m.def.Id, fighter, position)
			end
		end
		rewardAlliance(m)
	else
		dropLoot(m, killer)
	end
	ActionAnim.Monster(m.id, "MonsterDeath", m.root.Position, m.def.Boss)
	removeMonster(m, true, m.def.CorpseSeconds or CONFIG.CorpseSeconds) -- a killed monster is never reused: its model is gone, not pooled
	MonsterService.MonsterKilled:Fire(m.def.Id, killer, position)
	if m.def.Boss then
		if not m.pinned then
			MonsterMath.BossKilled(bossPlan)
		end
		MonsterService.BossEvent:Fire("Defeated", m.def.Id)
	end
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

-- Turns towards `point`, at most Group.TurnDegrees per update, so a circling player can get behind it.
local function face(m: Monster, point: Vector3)
	local position = m.root.Position
	local wanted = flat(point - position)
	local look = flat(m.root.CFrame.LookVector)
	if wanted.Magnitude < 0.5 or look.Magnitude < 0.01 then
		return
	end
	local turn = math.atan2(look:Cross(wanted).Y, look:Dot(wanted))
	local limit = math.rad(CONFIG.Group.TurnDegrees)
	turn = math.clamp(turn, -limit, limit)
	local direction = CFrame.Angles(0, turn, 0) * look.Unit
	m.root.CFrame = CFrame.lookAt(position, position + direction)
end

--------------------------------------------------------------------------------------------------
-- Perception
--------------------------------------------------------------------------------------------------

-- Raid Active: every common night monster hunts (GameConfig.Monsters.NightHunt).
local function hunting(def: MonsterDef): boolean
	return def.Kind == "Monster" and not def.Boss and PhaseService.IsRaidActive()
end

local function leashOf(def: MonsterDef): number
	return if hunting(def) then math.max(def.Leash, CONFIG.NightHunt.Leash) else def.Leash
end

local function canTarget(m: Monster, info: PlayerInfo): boolean
	if not info.targetable then
		return false
	end
	if m.def.AvoidsLight and not hunting(m.def) and isLit(info.position) then
		return false
	end
	return true
end

-- L12: the Hunter class is noticed later by the common night monsters (not by bosses). Losing a chase is unchanged.
local function detectionOf(def: any, userId: number): number
	local player = if def.Kind == "Monster" and not def.Boss
		then Players:GetPlayerByUserId(userId)
		else nil
	local range = if hunting(def)
		then math.max(def.Detection, CONFIG.NightHunt.Detection)
		else def.Detection
	if not player then
		return range
	end
	return range * (1 - ClassModifiers.Get(player, "StalkerDetectReduction"))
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
			local threat = if def.Boss then 0 else m.threat[info.userId] or 0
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
			if inRange and flatDistance(info.position, m.home) <= leashOf(def) then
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
-- Group behaviour: several players, several monsters
--------------------------------------------------------------------------------------------------

-- Monsters fighting `userId` apart from `m`: how many, how many of them are striking right now, and the
-- angles they stand at around the player.
local function rivals(m: Monster, info: PlayerInfo): (number, number, { number })
	local total, striking = 0, 0
	local angles: { number } = {}
	for _, other in monsters do
		if
			other ~= m
			and other.targetId == info.userId
			and (other.state == "Chase" or other.state == "Attack")
		then
			total += 1
			if other.state == "Attack" then
				striking += 1
			end
			local offset = other.root.Position - info.position
			if flat(offset).Magnitude < CONFIG.Group.CircleDistance * 1.6 then
				table.insert(angles, math.atan2(offset.Z, offset.X))
			end
		end
	end
	return total, striking, angles
end

-- Reconsiders the target while fighting. Close players, players who hurt it and players nobody else is
-- busy with are preferred; a new target must be clearly better. Never in the middle of a swing.
local function retarget(m: Monster, t: number, position: Vector3)
	if t < m.nextRetarget or m.hitAt or m.slamAt then
		return
	end
	local rules = CONFIG.Group
	m.nextRetarget = t + rules.RetargetSeconds
	local keep = (1 - rules.ThreatDecayPerSecond) ^ rules.RetargetSeconds
	for userId, threat in m.threat do
		m.threat[userId] = if threat > 1 then threat * keep else nil
	end
	local def = m.def
	local best: PlayerInfo? = nil
	local bestScore = math.huge
	local currentScore = math.huge
	for _, info in snapshot do
		local distance = (info.position - position).Magnitude
		if
			canTarget(m, info)
			and distance <= detectionOf(def, info.userId)
			and flatDistance(info.position, m.home) <= leashOf(def)
		then
			local crowd = if def.Boss then 0 else (rivals(m, info))
			local score = MonsterMath.AggroScore(
				distance,
				if def.Boss then 0 else m.threat[info.userId] or 0, -- a boss goes for the nearest player
				CONFIG.ThreatWeight,
				rules.MaxThreatBonus,
				crowd,
				rules.CrowdWeight
			)
			if info.userId == m.targetId then
				currentScore = score
			end
			if score < bestScore then
				best, bestScore = info, score
			end
		end
	end
	if best and best.userId ~= m.targetId and bestScore < currentScore - rules.SwitchMargin then
		m.targetId = best.userId
		m.lastSeen = best.position
		m.lastSeenAt = t
		m.waypoints = nil
		if m.state == "Attack" then
			setState(m, "Chase", t)
		end
	end
end

-- Where to stand around the player at `distance`, spread out from the other monsters.
local function slotAround(
	info: PlayerInfo,
	position: Vector3,
	distance: number,
	taken: { number },
	step: number
): Vector3
	local offset = position - info.position
	local own = math.atan2(offset.Z, offset.X) + step
	local angle = MonsterMath.SurroundAngle(own, taken, math.rad(CONFIG.Group.SlotDegrees))
	return info.position + Vector3.new(math.cos(angle) * distance, 0, math.sin(angle) * distance)
end

-- Walks around the player while it can not strike (waiting for a turn, or between two hits).
local function circle(m: Monster, info: PlayerInfo, position: Vector3, taken: { number })
	local rules = CONFIG.Group
	local step = math.rad(rules.CircleStepDegrees) * m.circleSign
	m.humanoid:MoveTo(slotAround(info, position, rules.CircleDistance, taken, step))
end

-- Players a blow reaches: within `radius` (flat), inside `arcDegrees` around the look direction, visible.
local function playersInReach(m: Monster, radius: number, arcDegrees: number): { PlayerInfo }
	local position = m.root.Position
	local look = m.root.CFrame.LookVector
	local out: { PlayerInfo } = {}
	for _, info in snapshot do
		local offset = info.position - position
		if
			info.targetable
			and flat(offset).Magnitude <= radius
			and math.abs(offset.Y) <= m.def.AgentHeight
			and (arcDegrees >= 360 or CombatMath.InArc(
				look.X,
				look.Z,
				offset.X,
				offset.Z,
				arcDegrees
			))
			and sees(m, info)
		then
			table.insert(out, info)
		end
	end
	return out
end

-- Players the area attack reaches (`share` of its size): the circle around the monster and the cone in front of it.
local function playersInSlam(
	m: Monster,
	slam: MonsterConfig.SlamSpec,
	share: number
): { PlayerInfo }
	local out = if slam.Radius > 0 then playersInReach(m, slam.Radius * share, 360) else {}
	local front = slam.Front
	if front then
		for _, info in playersInReach(m, front.Range * share, front.Degrees) do
			if not table.find(out, info) then
				table.insert(out, info)
			end
		end
	end
	return out
end

-- A boss that can fly does so while it travels (the client picks the clips).
local function setFlying(m: Monster, flying: boolean)
	local animations = m.def.Animations
	if animations and animations.Fly then
		m.model:SetAttribute("Flying", flying)
	end
end

-- A slam or a cleave also hits the buildings around it (DamagePiece itself refuses outside Raid Active).
local function sweepBuildings(m: Monster, radius: number)
	local damage = (GameConfig.Raid.BreachDamage :: { [string]: number })[m.def.Id]
	if damage and PhaseService.IsRaidActive() then
		for _, id in BuildingService.GetPiecesNear(m.root.Position, radius) do
			BuildingService.DamagePiece(id, damage, nil)
		end
	end
end

-- Area attack: warning ring, then one blow for everybody still in reach. True while it is busy with it.
local function updateSlam(m: Monster, t: number): boolean
	local slam = m.def.Slam
	if not slam then
		return false
	end
	local slamAt = m.slamAt
	if slamAt then
		if t >= slamAt then
			m.slamHits -= 1
			local more = m.slamHits > 0
			m.slamAt = if more then t + (slam.TickSeconds or 0) else nil
			if not more then
				m.busyUntil = t + slam.Recover
			end
			local activeBridge = bridge
			if activeBridge then
				for _, info in playersInSlam(m, slam, 1) do
					MoveGuard.Bonus(info.player, slam.Push) -- the blow throws the player away
					activeBridge.DamagePlayer(
						info.player,
						slam.Damage * nightPower(m.def),
						m.def.Id
					)
				end
			end
			if not more then
				sweepBuildings(m, math.max(slam.Radius, m.def.AttackRange))
			end
		end
		return true
	end
	if t < m.busyUntil then
		return true
	end
	if m.hitAt or t < m.nextSlam then
		return false
	end
	-- Lone fighters see it less often (SoloCooldown is counted from the same moment).
	local close = #playersInSlam(m, slam, 0.8)
	if close == 0 or (close == 1 and t < m.nextSlam + slam.SoloCooldown - slam.Cooldown) then
		return false
	end
	m.slamAt = t + slam.Windup
	m.slamHits = slam.Ticks or 1
	m.nextSlam = t + slam.Windup + (m.slamHits - 1) * (slam.TickSeconds or 0) + slam.Cooldown
	m.humanoid:MoveTo(m.root.Position)
	ActionAnim.Monster(m.id, "MonsterSlam", m.root.Position, m.def.Boss)
	return true
end

--------------------------------------------------------------------------------------------------
-- State handlers (GDD 11.2)
--------------------------------------------------------------------------------------------------

local HANDLERS: { [State]: (m: Monster, t: number, position: Vector3) -> () } = {}

-- One swing at a building.
local function strikePiece(m: Monster, t: number, pieceId: string, at: Vector3, damage: number)
	local position = m.root.Position
	face(m, at)
	m.humanoid:MoveTo(position)
	m.stuckSince = t
	m.stuckPos = position
	if t >= m.nextAttack then
		m.nextAttack = t + GameConfig.Raid.BreachCooldown
		ActionAnim.Monster(m.id, "MonsterAttack", m.root.Position, m.def.Boss)
		BuildingService.DamagePiece(pieceId, damage, nil)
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
	strikePiece(m, t, instance:GetAttribute("PieceId") :: string, goal, damage)
	return true
end

-- Raid Active only: a monster with nobody to hunt goes for the nearest building. True while it is busy with one.
local function siege(m: Monster, t: number, position: Vector3): boolean
	local damage = (GameConfig.Raid.BreachDamage :: { [string]: number })[m.def.Id]
	if not damage or not PhaseService.IsRaidActive() then
		return false
	end
	local target = BuildingService.GetNearestPiece(position, GameConfig.Raid.SiegeRadius)
	if not target then
		return false
	end
	if flatDistance(position, target.position) <= m.def.AttackRange + target.reach then
		strikePiece(m, t, target.id, target.position, damage)
		return true
	end
	if checkStuck(m, t) or flatDistance(position, m.home) > m.def.Leash then
		return false
	end
	moveToward(m, target.position, t)
	return true
end

HANDLERS.Idle = function(m, t, position)
	local info = acquireTarget(m, position)
	if info then
		startDetect(m, info, t)
	elseif siege(m, t, position) then
		m.stateUntil = t + 1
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
	if
		distance <= detectionOf(m.def, info.userId)
		and (m.def.SeeksUnseen == true or hunting(m.def) or sees(m, info))
	then
		m.lastSeen = info.position
		m.lastSeenAt = t
		setState(m, "Chase", t)
	else
		m.targetId = nil
		m.goal = patrolPoint(m)
		setState(m, "Patrol", t, 12)
	end
end

HANDLERS.Chase = function(m, t, position)
	local def = m.def
	if updateSlam(m, t) then
		return
	end
	retarget(m, t, position)
	local info = if m.targetId then playerById[m.targetId] else nil
	if not info or not canTarget(m, info) then
		toSearch(m, t)
		return
	end
	if flatDistance(position, m.home) > leashOf(def) then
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
		(not visible and not hunting(def) and t - m.lastSeenAt > def.LoseSightSeconds)
		or distance > detectionOf(def, info.userId) * def.LoseRangeFactor
		or checkStuck(m, t)
	then
		toSearch(m, t)
		return
	end
	if visible and distance <= CONFIG.Group.CircleDistance * 1.5 and not def.Boss then
		local _, striking, taken = rivals(m, info)
		if striking >= CONFIG.Group.MaxAttackers then
			-- Enough monsters on this player: wait around them instead of piling up.
			m.stuckSince = t
			m.stuckPos = position
			circle(m, info, position, taken)
			return
		end
		if distance > def.AttackRange then
			-- Come in from a free side.
			moveToward(m, slotAround(info, position, def.AttackRange * 0.7, taken, 0), t)
			return
		end
	end
	if visible and distance <= def.AttackRange then
		setState(m, "Attack", t)
		return
	end
	moveToward(m, info.position, t)
end

HANDLERS.Attack = function(m, t, position)
	local def = m.def
	if updateSlam(m, t) then
		return
	end
	retarget(m, t, position)
	local info = if m.targetId then playerById[m.targetId] else nil
	if m.state ~= "Attack" then
		return -- switched to somebody farther away
	end
	if not info or not canTarget(m, info) then
		toSearch(m, t)
		return
	end
	local distance = (info.position - position).Magnitude
	-- A hit-and-run monster is allowed to be out of reach while it waits for its next strike.
	local waiting = def.HitAndRun == true and m.hitAt == nil and t < m.nextAttack - 0.35
	local limit = if waiting then CONFIG.Group.CircleDistance * 1.6 else def.AttackRange * 1.25
	if distance > limit then
		setState(m, "Chase", t)
		return
	end
	face(m, info.position)
	local hitAt = m.hitAt
	if hitAt then
		if t >= hitAt then
			m.hitAt = nil
			m.nextAttack = t + def.AttackCooldown
			if rng:NextNumber() < 0.35 then
				m.circleSign = -m.circleSign
			end
			local activeBridge = bridge
			if not activeBridge then
				return
			end
			-- Re-check at the moment of the hit: a player who stepped away dodges the swing.
			local cleave = def.CleaveDegrees
			if cleave then
				for _, struck in playersInReach(m, def.AttackRange * 1.15, cleave) do
					activeBridge.DamagePlayer(struck.player, def.Damage * nightPower(def), def.Id)
				end
				sweepBuildings(m, def.AttackRange)
			elseif distance <= def.AttackRange * 1.3 then
				activeBridge.DamagePlayer(info.player, def.Damage * nightPower(def), def.Id)
			end
		end
	elseif t >= m.nextAttack and distance <= def.AttackRange * 1.25 then
		m.hitAt = t + def.AttackWindup
		m.humanoid:MoveTo(position)
		ActionAnim.Monster(m.id, "MonsterAttack", m.root.Position, m.def.Boss)
	elseif waiting then
		local _, _, taken = rivals(m, info)
		circle(m, info, position, taken)
	elseif def.HitAndRun and distance > def.AttackRange * 0.9 then
		m.humanoid:MoveTo(info.position)
	else
		m.humanoid:MoveTo(position)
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
	if m.hp < m.maxHp then
		local dt = math.max(t - m.lastUpdate, 0)
		m.hp = math.min(m.maxHp, m.hp + m.maxHp * def.RegenFraction * dt)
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
			and not other.def.Boss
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
-- `allowSeen` skips the sight rule (boss fallback on open ground). `hunt` = an extra monster for a player with none
-- around: closer to players and bases, on any ground kind.
local function validSpawn(
	def: MonsterDef,
	point: Vector3,
	allowSeen: boolean?,
	hunt: boolean?
): Vector3?
	local rules = CONFIG.Spawn
	local minDistance = if hunt then CONFIG.NightHunt.MinDistance - 5 else rules.MinPlayerDistance
	local zone = WorldConfig.ZoneAt(point.X, point.Z)
	if zone and zone.Safe then
		return nil
	end
	local weight = zoneWeightFor(def, zone and zone.Kind or nil)
	if weight <= 0 or (not hunt and rng:NextNumber() > weight) then
		return nil
	end
	local ground = GroundProbe.Cast(point.X, point.Z)
	if
		not ground
		or ground.Instance ~= workspace.Terrain
		or ground.Material == Enum.Material.Water
		or ground.Position.Y < WorldConfig.SeaLevel + rules.MinGroundHeight
	then
		return nil
	end
	local position = ground.Position
	for _, other in WorldConfig.Zones do
		if
			other.Safe
			and MonsterMath.FlatDistance(position.X, position.Z, other.Center.X, other.Center.Y)
				< other.Radius + rules.NoSpawnMargin
		then
			return nil
		end
	end
	local margin = if hunt then CONFIG.NightHunt.BaseMargin else rules.NoSpawnMargin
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
		if distance < minDistance then
			return nil
		end
		if
			not allowSeen
			and distance < rules.SightCheckDistance
			and Sight.Clear(info.position + EYE_HEIGHT, position + EYE_HEIGHT)
		then
			return nil
		end
	end
	if nearestPlayerDistance(position) > CONFIG.Despawn.FarDistance then
		-- Housekeeping deletes anything this far from EVERY player within a second, so spawning here
		-- would only burn the population target on a monster nobody ever sees.
		return nil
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

-- Raid Active: a player with too few monsters around gets one more close by, hidden when possible.
local function huntPlayers(night: number, pick: () -> MonsterDef)
	local rules = CONFIG.NightHunt
	local wanted = math.min(
		rules.MaxNear,
		math.floor(rules.MinNear + math.max(0, night - 1) * rules.MinNearPerNight)
	)
	for _, info in snapshot do
		if counts.Monster >= CONFIG.Budget.Hostile then
			return
		end
		if info.targetable then
			local near = 0
			for _, m in monsters do
				if
					m.def.Kind == "Monster"
					and m.state ~= "Despawn"
					and (m.root.Position - info.position).Magnitude <= rules.NearRadius
				then
					near += 1
				end
			end
			if near < wanted then
				local def = pick()
				for attempt = 1, CONFIG.Spawn.Attempts do
					local angle = rng:NextNumber(0, math.pi * 2)
					local radius = rng:NextNumber(rules.MinDistance, rules.MaxDistance)
					local point = info.position
						+ Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
					local position =
						validSpawn(def, point, attempt > CONFIG.Spawn.Attempts / 2, true)
					if position then
						spawnMonster(def, position)
						break
					end
				end
			end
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
		if m.def.Kind == kind and m.state ~= "Despawn" and not m.pinned and not m.def.Boss then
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

-- A spot for the boss in the Arena. The wishes (free space, no player on it) are dropped when the first half of the
-- attempts did not find one, so a crowd waiting in the middle cannot keep it away.
local function arenaSpot(): Vector3?
	local rules = CONFIG.Boss
	local arena = WorldConfig.GetZone("Arena")
	local center = if arena then arena.Center else Vector2.zero
	for attempt = 1, CONFIG.Spawn.Attempts * 2 do
		local angle = rng:NextNumber(0, math.pi * 2)
		local radius = rules.ArenaRadius * math.sqrt(rng:NextNumber())
		local ground = GroundProbe.Cast(
			center.X + math.cos(angle) * radius,
			center.Y + math.sin(angle) * radius
		)
		if
			ground
			and ground.Instance == workspace.Terrain
			and ground.Material ~= Enum.Material.Water
		then
			local position = ground.Position
			if attempt > CONFIG.Spawn.Attempts then
				return position
			end
			local free = nearestPlayerDistance(position) >= rules.MinPlayerDistance
			local middle = position + Vector3.new(0, rules.ClearRadius + 2, 0)
			for _, part in workspace:GetPartBoundsInRadius(middle, rules.ClearRadius) do
				free = free and not part.CanCollide
			end
			if free then
				return position
			end
		end
	end
	return nil
end

-- The boss attacks the bases in turns, fought or not: next is the team with the fewest visits in this match.
local function march(m: Monster, t: number)
	local targets: { [string]: Types.BaseData } = {}
	local options: { { id: string, visits: number, distance: number } } = {}
	for _, group in GroupService.GetGroups() do
		local base = BaseService.GetBaseOf(group)
		if base and base.state == "Active" and base.id ~= m.marching then
			targets[base.id] = base
			table.insert(options, {
				id = base.id,
				visits = bossVisits[group.id] or 0,
				distance = flatDistance(m.root.Position, base.claimPosition),
			})
		end
	end
	local id = MonsterMath.NextBossBase(options)
	local base = if id then targets[id] else nil
	if not base then
		setFlying(m, false)
		m.moveAt = t + CONFIG.Boss.BaseSeconds -- only one team left: it stays at their base
		return
	end
	local group = GroupService.GetGroupById(base.ownerGroupId)
	m.marching = base.id
	m.arrived = false
	m.marchLeft = nil
	m.moveAt = t + CONFIG.Boss.MarchLimit
	m.home = base.claimPosition
	m.hitAt = nil
	m.slamAt = nil
	toReturn(m, t)
	setFlying(m, true)
	MonsterService.BossEvent:Fire("Marching", m.def.Id, if group then group.name else "?")
end

-- Once a second on the way to a base: fast, and over whatever blocks the way (trees, cliffs, water).
local function keepMarching(m: Monster, t: number)
	local rules = CONFIG.Boss
	local position = m.root.Position
	local left = flatDistance(position, m.home)
	local before = m.marchLeft
	m.marchLeft = left
	if m.arrived then
		return
	end
	if left <= m.def.Leash * 0.4 then
		m.arrived = true
		setFlying(m, false)
		m.moveAt = t + rules.BaseSeconds
		local base = BaseService.GetBaseById(m.marching :: string)
		if base then
			bossVisits[base.ownerGroupId] = (bossVisits[base.ownerGroupId] or 0) + 1
		end
		return
	end
	if m.state ~= "Return" then
		toReturn(m, t)
	end
	m.humanoid.WalkSpeed = m.def.Speed * rules.MarchSpeed
	if not before or before - left >= rules.MarchProgress then
		return
	end
	local here = GroundProbe.Cast(position.X, position.Z)
	local direction = flat(m.home - position).Unit
	for step = 1, 4 do
		local point = position + direction * rules.MarchLeap * step
		local ground = GroundProbe.Cast(point.X, point.Z)
		if ground and ground.Material ~= Enum.Material.Water then
			local rise = ground.Position.Y - (if here then here.Position.Y else position.Y)
			m.model:PivotTo(
				m.model:GetPivot()
					+ Vector3.new(point.X - position.X, rise + 1, point.Z - position.Z)
			)
			m.waypoints = nil
			m.marchLeft = flatDistance(m.root.Position, m.home)
			return
		end
	end
end

-- The boss roster without the bosses whose model is not in the place yet.
local roster: { string }? = nil
local function readyRoster(): { string }
	local known = roster
	if known then
		return known
	end
	local models = ServerStorage:FindFirstChild("MonsterModels")
	local list: { string } = {}
	local missing: { string } = {}
	for _, id in CONFIG.Boss.Roster do
		if models and models:FindFirstChild(id) then
			table.insert(list, id)
			local def = MonsterConfig.Get(id)
			if def and def.Element then
				workspace:SetAttribute("DragonsReady", true) -- AchievementUI: the dragon badge can be earned
			end
		else
			table.insert(missing, id)
		end
	end
	if #missing > 0 then
		print(`[RAX] bosses without a model are skipped: {table.concat(missing, ", ")}`)
	end
	roster = list
	return list
end

-- At most one boss per night (GameConfig.Monsters.Boss, MonsterMath.BossDue), announced when the night begins. At any
-- phase but Raid Active a surviving boss walks away.
local function updateBoss(t: number)
	local rules = CONFIG.Boss
	local phase = PhaseService.GetPhase()
	local raid = phase ~= nil and phase.name == "RaidActive"
	local where: Vector3? = nil
	for _, m in monsters do
		if m.def.Boss and m.state ~= "Despawn" then
			if raid or m.pinned then
				where = m.root.Position
				if not m.pinned then
					local base = if m.marching then BaseService.GetBaseById(m.marching) else nil
					local gone = m.marching ~= nil and (base == nil or base.state ~= "Active")
					if t >= m.moveAt or gone then
						march(m, t)
					elseif m.marching then
						keepMarching(m, t)
					end
				end
			else
				startDespawn(m, t)
				setFlying(m, true)
				MonsterMath.BossLeft(bossPlan, m.hp)
				MonsterService.BossEvent:Fire("Left", m.def.Id)
			end
		end
	end
	workspace:SetAttribute("BossPosition", where) -- CompassHUD
	if not phase or not rules.Enabled or #snapshot == 0 then
		return
	end
	local coming = phase.name == "NightPreparation" and phase.night ~= warnedNight
	if not coming and (not raid or phase.night == bossNight) then
		return
	end
	if workspace:GetServerTimeNow() - phase.startedAt < rules.SpawnDelay then
		return
	end
	local id = MonsterMath.BossDue(bossPlan, phase.night, readyRoster())
	if not id then
		return
	end
	if coming then
		warnedNight = phase.night
		MonsterService.BossEvent:Fire("Coming", id)
		return
	end
	local def = MonsterConfig.Get(id)
	if not def or not def.Boss then
		bossNight = phase.night -- warn once, not every second
		warn(`[RAX] boss "{id}" is missing from MonsterConfig or has no Boss = true`)
		return
	end
	local position = arenaSpot()
	if not position then
		return -- again in a second
	end
	bossNight = phase.night
	MonsterMath.BossAppeared(bossPlan, id, phase.night)
	local health = MonsterMath.BossHealth(def.MaxHealth, rules.HealthGrowth, bossPlan.kills)
	local boss = spawnMonster(def, position, false, health)
	boss.hp = math.min(bossPlan.hp or health, health)
	boss.startHp = boss.hp
	boss.model:SetAttribute("Health", boss.hp)
	print(`[RAX] night {phase.night}: boss {id} spawned ({boss.hp} / {health} HP)`)
	MonsterService.BossEvent:Fire("Spawned", id)
end

-- Which archetype the next night spawn is (GameConfig.Monsters.Population.HostileMix).
local function pickHostile(): MonsterDef
	local mix = CONFIG.Population.HostileMix
	local weights: { number } = {}
	local alive: { number } = {}
	for index, entry in mix do
		weights[index] = entry.Weight
		alive[index] = 0
		for _, m in monsters do
			if m.def.Id == entry.Id and m.state ~= "Despawn" and not m.pinned then
				alive[index] += 1
			end
		end
	end
	local index = MonsterMath.PickMix(weights, alive, rng:NextNumber())
	local def = if index then MonsterConfig.Get(mix[index].Id) else nil
	return def or MonsterConfig.Defs.FeralLynx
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
					pop.HostilesPerPlayer,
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
			and not m.def.Boss
			and nearestPlayerDistance(m.root.Position) <= CONFIG.Despawn.FarDistance
		then
			if m.def.Kind == "Monster" then
				activeHostile += 1
			else
				activeAnimal += 1
			end
		end
	end

	if phase and PhaseService.IsRaidActive() then
		huntPlayers(phase.night, pickHostile)
	end
	if activeHostile < hostileTarget and counts.Monster < CONFIG.Budget.Hostile then
		if t >= nextHostileSpawn then
			nextHostileSpawn = t + rules.HostileInterval
			local hostile = pickHostile()
			-- Half the pressure spawns in the outer ring (180-280 studs), half in the close ring.
			if rng:NextNumber() < 0.5 then
				trySpawnWild(hostile)
			else
				trySpawnHostile(hostile)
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
		updateBoss(t)
		for index = #monsters, 1, -1 do
			local m = monsters[index]
			-- A boss is an island-wide event: outrunning it must not delete it.
			if
				not m.def.Boss
				and nearestPlayerDistance(m.root.Position) > CONFIG.Despawn.FarDistance
			then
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
	bossNight = 0
	warnedNight = 0
	workspace:SetAttribute("BossPosition", nil)
	bossPlan = MonsterMath.NewBossPlan(CONFIG.Boss.FirstNight, CONFIG.Boss.NightInterval)
	table.clear(bossVisits)
	table.clear(rewardBalance)
end

--------------------------------------------------------------------------------------------------
-- Public API
--------------------------------------------------------------------------------------------------

function MonsterService.Init() end

function MonsterService.Start()
	readyRoster()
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
-- AllianceService decides who may fight a boss (nil = everybody).
function MonsterService.SetBossGate(gate: (Player) -> boolean)
	bossGate = gate
end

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
			-- Measured to the nearest point of the body, so a huge monster can be hit from every side.
			local half = m.root.Size / 2
			local inside = m.root.CFrame:PointToObjectSpace(origin)
			local nearest = m.root.CFrame
				* Vector3.new(
					math.clamp(inside.X, -half.X, half.X),
					math.clamp(inside.Y, -half.Y, half.Y),
					math.clamp(inside.Z, -half.Z, half.Z)
				)
			local delta = nearest - origin
			local distance = delta.Magnitude
			if
				distance <= range + m.def.HitRadius - BODY_REACH
				and math.abs(delta.Y) <= GameConfig.Combat.MeleeVerticalReach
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
): (boolean, boolean, boolean?)
	local m = byId[id]
	if not m or not m.alive or amount <= 0 then
		return false, false
	end
	if m.def.Boss and attacker and bossGate and not bossGate(attacker) then
		return false, false, true
	end
	m.hp -= amount
	m.model:SetAttribute("Health", math.max(0, math.floor(m.hp)))
	if attacker then
		m.threat[attacker.UserId] = (m.threat[attacker.UserId] or 0) + amount
		m.fighters[attacker.UserId] = (m.fighters[attacker.UserId] or 0) + amount
		m.lastAttacker = attacker.UserId
	end
	if m.hp <= 0 then
		killMonster(m)
		return true, true
	end
	ActionAnim.Monster(m.id, "MonsterHurt", m.root.Position, m.def.Boss)
	if stagger and stagger > 0 and not m.def.StaggerImmune then
		local t = os.clock()
		m.staggerUntil = math.max(m.staggerUntil, t + stagger)
		m.hitAt = nil
		m.slamAt = nil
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
-- require(game.ServerScriptService.Services.MonsterService).DebugSpawn("FeralLynx")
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
