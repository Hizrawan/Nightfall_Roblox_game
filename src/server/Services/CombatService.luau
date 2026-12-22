--!strict
-- CombatService (GDD Bab 12, 19.3.11): server-side hit detection, damage, combat tag, kill
-- credit, death -> full loot, respawn protection and respawn spot.
--
-- Controls (all validated here, the client only says what it intends and where it aimed):
--  * AttackRequest(aimPoint)      light melee swing: chains a 1 -> 2 -> 3 combo inside ComboWindow
--                                 (damage / knockback / stagger rise per step, then wraps to 1)
--  * HeavyAttackRequest(aimPoint) heavy overhead swing: slower, wider, hits harder and staggers
--  * BowDraw / BowRelease / BowCancel  charged bow: hold to draw (server slows the player), release
--                                 to fire. The charge is computed on the server clock; the shot
--                                 charges damage, speed, range and shrinks the spread.
-- The weapon is always the held hotbar slot: a weapon/tool in hand fights, anything else (empty
-- slot, resource, consumable) is a bare-hand punch. Nothing is picked from the bag automatically.
-- `PlayerKilled` (victim, killer?, cause) fires on every death; killer is set only for a valid PvP
-- defeat (GDD 8.4), which RecruitmentService (M15) uses.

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
local ResourceService = require(ServerScriptService.Services.ResourceService)
local SpawnService = require(ServerScriptService.Services.SpawnService)
local SurvivalService = require(ServerScriptService.Services.SurvivalService)
local ActionAnim = require(ServerScriptService.Systems.ActionAnim)
local GroundProbe = require(ServerScriptService.Systems.GroundProbe)
local MoveSpeed = require(ServerScriptService.Systems.MoveSpeed)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local Sight = require(ServerScriptService.Systems.Sight)

local CONFIG = GameConfig.Combat

type State = {
	nextSwing: number,
	comboStep: number, -- last light combo step (0 = none)
	comboAt: number, -- when the last light swing started (ComboWindow check)
	staggerUntil: number, -- hits taken block starting a swing until then
	drawing: boolean, -- bow is currently drawn
	drawStartedAt: number,
	drawWeaponId: string?,
	protectedUntil: number,
	taggedUntil: number,
	lastDamager: number?, -- UserId of the last player who damaged this one
	lastDamageAt: number,
	lastMonsterHitAt: number, -- os.clock of the last monster hit (death cause for M16 stats)
	died: boolean, -- dead, or waiting for the respawn placement
	killerId: number?,
	swingToken: number, -- bumped on every swing / death / stagger so stale wind-up hits do nothing
}

type HitParams = {
	damage: number,
	knockback: number,
	stagger: number,
}

local states: { [number]: State } = {}
local open = false
local rng = Random.new()
local limiter = RateLimiter.new(CONFIG.RateLimit.Max, CONFIG.RateLimit.Window)
local attackRemote: RemoteEvent
local heavyRemote: RemoteEvent
local bowDrawRemote: RemoteEvent
local bowReleaseRemote: RemoteEvent
local bowCancelRemote: RemoteEvent
local bowStateRemote: RemoteEvent
local swingRemote: RemoteEvent
local rangedRemote: RemoteEvent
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
		comboStep = 0,
		comboAt = 0,
		staggerUntil = 0,
		drawing = false,
		drawStartedAt = 0,
		drawWeaponId = nil,
		protectedUntil = 0,
		taggedUntil = 0,
		lastDamageAt = 0,
		lastMonsterHitAt = 0,
		died = false,
		swingToken = 0,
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

-- Stops a bow draw: clears the slow-down modifier and tells every client to end the draw pose.
-- Safe to call on any player at any time (no-op when not drawing).
local function cancelDraw(player: Player, state: State)
	if not state.drawing then
		return
	end
	state.drawing = false
	state.drawStartedAt = 0
	local weaponId = state.drawWeaponId
	state.drawWeaponId = nil
	MoveSpeed.SetModifier(player, "BowDraw", nil)
	bowStateRemote:FireAllClients(player, false, weaponId)
end

-- Attacking / firing gives up respawn protection (GDD 12.2).
local function endProtection(player: Player, state: State, now: number)
	if state.protectedUntil > now then
		state.protectedUntil = 0
		local character = player.Character
		local shield = if character then character:FindFirstChildOfClass("ForceField") else nil
		if shield then
			shield:Destroy()
		end
	end
end

-- Weapon used by a swing: ONLY the held hotbar slot. A weapon or gathering tool in hand fights
-- with its own spec; an empty slot or a held non-weapon (resource, consumable, placeable) is a
-- bare-hand punch. The bag is never scanned: carrying a bow must not stop you punching and a
-- weapon only works when it is actually selected/held. Returns the weapon spec, the stack it
-- came from and its id (spec id nil for fists).
local function weaponOf(player: Player): (CombatConfig.WeaponSpec, Types.InventoryItemRef?, string?)
	local held = InventoryService.GetSelectedRef(player)
	if held then
		local heldSpec = CombatConfig.Weapons[held.id]
		if heldSpec then
			return heldSpec, held, held.id
		end
	end
	return CombatConfig.Fists, nil, nil
end

-- Horizontal unit vector from an optional client aim point, falling back to the character look.
local function flatUnit(vector: Vector3, fallback: Vector3): Vector3
	local flat = Vector3.new(vector.X, 0, vector.Z)
	if flat.X == flat.X and flat.Z == flat.Z and flat.Magnitude > 0.05 then
		return flat.Unit
	end
	local fallbackFlat = Vector3.new(fallback.X, 0, fallback.Z)
	if
		fallbackFlat.X == fallbackFlat.X
		and fallbackFlat.Z == fallbackFlat.Z
		and fallbackFlat.Magnitude > 0.05
	then
		return fallbackFlat.Unit
	end
	return Vector3.new(0, 0, -1)
end

-- Sanity bound for a client-supplied world point (the client raycasts at most ~600 studs).
local MAX_AIM_DISTANCE = 700

-- Flat direction from the attacker toward the aim POINT the client sent (the world position the
-- cursor / crosshair was on at click time). Untrusted: NaN, infinity and absurd distances are
-- rejected and the character look is used instead.
local function aimDirection(point: unknown, root: BasePart): Vector3
	local fallback = root.CFrame.LookVector
	if typeof(point) == "Vector3" then
		local candidate = point :: Vector3
		local dx = candidate.X - root.Position.X
		local dz = candidate.Z - root.Position.Z
		-- dx == dx is false for NaN; the magnitude bound also rejects infinity.
		if dx == dx and dz == dz then
			local flat = Vector3.new(dx, 0, dz)
			local magnitude = flat.Magnitude
			if magnitude > 0.05 and magnitude < MAX_AIM_DISTANCE then
				return flat.Unit
			end
		end
	end
	return flatUnit(fallback, Vector3.new(0, 0, -1))
end

-- Full 3D direction from `origin` (the shooter's chest) toward the aim point, for ranged shots.
local function aim3D(point: unknown, origin: Vector3, root: BasePart): Vector3
	if typeof(point) == "Vector3" then
		local delta = (point :: Vector3) - origin
		local magnitude = delta.Magnitude
		if magnitude == magnitude and magnitude > 0.05 and magnitude < MAX_AIM_DISTANCE then
			return delta / magnitude
		end
	end
	return root.CFrame.LookVector
end

local function findTarget(
	attacker: Player,
	root: BasePart,
	range: number,
	look: Vector3,
	arcDegrees: number
): (Player?, BasePart?)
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
					and CombatMath.InArc(look.X, look.Z, delta.X, delta.Z, arcDegrees)
					and clearPath(root.Position, otherRoot.Position)
				then
					bestPlayer, bestRoot, bestDistance = other, otherRoot, delta.Magnitude
				end
			end
		end
	end
	return bestPlayer, bestRoot
end

-- Walks up from a raycast hit to the nearest ancestor carrying `attribute` (a structure piece or
-- a monster model), or nil.
local function attributeAncestor(inst: Instance, attribute: string): Instance?
	local current: Instance? = inst
	while current do
		if current:GetAttribute(attribute) ~= nil then
			return current
		end
		current = current.Parent
	end
	return nil
end

-- The player whose character contains `inst`, or nil (terrain, props, monsters).
local function playerFromPart(inst: Instance): Player?
	local current: Instance? = inst
	while current do
		if current:IsA("Model") then
			local found = Players:GetPlayerFromCharacter(current)
			if found then
				return found
			end
		end
		current = current.Parent
	end
	return nil
end

local function rounded(amount: number): number
	return math.floor(amount + 0.5)
end

-- Damage one structure piece a swing / ray landed on. BuildingService only accepts damage during
-- Raid Active; own-group pieces and safe zones are refused. Returns true when damage landed.
local function damageStructure(
	player: Player,
	root: BasePart,
	damage: number,
	piece: Instance
): boolean
	local group = GroupService.GetGroupOf(player)
	if group and piece:GetAttribute("OwnerGroupId") == group.id then
		return false
	end
	-- Safe zones block every kind of outgoing damage, structures included.
	if inSafeZone(root.Position) then
		send(player, { kind = "Blocked", reason = "SafeZone" })
		return false
	end
	local final = damage * GameConfig.Building.MeleeStructureMultiplier
	local ok = BuildingService.DamagePiece(piece:GetAttribute("PieceId") :: string, final, player)
	if ok then
		send(player, { kind = "Hit", amount = math.ceil(final) })
	end
	return ok
end

-- Swing at a wall or door straight ahead (melee raycast along the aim direction).
local function hitStructure(
	player: Player,
	root: BasePart,
	range: number,
	damage: number,
	look: Vector3
): boolean
	local runtime = workspace:FindFirstChild("Runtime")
	local structures = if runtime then runtime:FindFirstChild("Structures") else nil
	if not structures then
		return false
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { structures }
	local result = workspace:Raycast(root.Position, look * (range + CONFIG.RangeTolerance), params)
	local hit: Instance? = if result then result.Instance else nil
	while hit and hit:GetAttribute("PieceId") == nil do
		hit = hit.Parent
	end
	if not hit then
		return false
	end
	return damageStructure(player, root, damage, hit)
end

-- A swing that lands on a monster. Safe zones block it like PvP (no sniping from the safe zone).
-- `stagger` briefly interrupts the monster's attack / movement (heavy hits). Returns true only
-- when damage was really applied (DamageDealt is activity, GDD L6).
local function hitMonster(
	player: Player,
	damage: number,
	ref: Types.InventoryItemRef?,
	hit: MonsterService.Hit,
	stagger: number
): boolean
	local _, root = living(player)
	if not root then
		return false
	end
	if inSafeZone(root.Position) then
		send(player, { kind = "Blocked", reason = "SafeZone" })
		return false
	end
	local applied, killed = MonsterService.Damage(hit.id, damage, player, stagger)
	if not applied then
		return false
	end
	if ref then
		InventoryService.WearItem(player, ref.kind, ref.index, 1)
	end
	send(player, { kind = "Hit", amount = rounded(damage), monster = hit.defId })
	if killed then
		send(player, { kind = "Kill", monster = hit.defId })
	end
	return true
end

-- Damage rules shared by melee and ranged hits on a player: relation, safe zones, respawn
-- protection, combat tag, kill credit bookkeeping, knockback + stagger and the feedback to both
-- sides. Returns true only when health was really removed.
local function applyPlayerHit(
	attacker: Player,
	attackerState: State,
	target: Player,
	hit: HitParams,
	attackerRoot: BasePart,
	targetRoot: BasePart
): boolean
	local targetState = stateOf(target)
	local relation = GroupService.GetRelation(attacker, target)
	local blocked: string? = nil
	local friendlyFire = (relation == "Team" and GameConfig.Social.FriendlyFire.Team)
		or (relation == "Alliance" and GameConfig.Social.FriendlyFire.Alliance)
	-- Relation is "Self" | "Team" | "Alliance" | "Hostile" (Types.Relation); only Hostile (and any
	-- relation whose friendly-fire switch is on) may be hit.
	if relation ~= "Hostile" and not friendlyFire then
		blocked = "Teammate"
	elseif inSafeZone(attackerRoot.Position) or inSafeZone(targetRoot.Position) then
		blocked = "SafeZone"
	elseif targetState.protectedUntil > os.clock() then
		blocked = "Protected"
	end
	if blocked then
		send(attacker, { kind = "Blocked", reason = blocked })
		return false
	end

	local humanoid = living(target)
	if not humanoid then
		return false
	end
	local now = os.clock()
	targetState.lastDamager = attacker.UserId
	targetState.lastDamageAt = now
	targetState.taggedUntil = now + CONFIG.CombatTagDuration
	attackerState.taggedUntil = now + CONFIG.CombatTagDuration
	humanoid.Health -= hit.damage
	send(attacker, { kind = "Hit", amount = rounded(hit.damage), name = target.DisplayName })
	send(target, { kind = "Hurt", amount = rounded(hit.damage), name = attacker.DisplayName })
	ActionAnim.Player(target, "Hurt")

	-- Hit reaction: the victim can not start a swing for `stagger` seconds and is pushed away
	-- horizontally. Heavy hits (>= 0.2 s) also interrupt a wind-up that has not landed yet.
	if hit.stagger > 0 then
		targetState.staggerUntil = math.max(targetState.staggerUntil, now + hit.stagger)
		if hit.stagger >= 0.2 then
			targetState.swingToken += 1
		end
		cancelDraw(target, targetState)
	end
	if hit.knockback > 0 then
		local push = Vector3.new(
			targetRoot.Position.X - attackerRoot.Position.X,
			0,
			targetRoot.Position.Z - attackerRoot.Position.Z
		)
		if push.Magnitude > 0.05 then
			push = push.Unit * hit.knockback
			local velocity = targetRoot.AssemblyLinearVelocity
			targetRoot.AssemblyLinearVelocity = Vector3.new(push.X, math.max(velocity.Y, 0), push.Z)
		end
	end
	return true
end

-- Closest player and monster along the aimed cone, with ONE wider-cone retry when the aimed
-- cone finds nothing at all: a target that stepped sideways during the wind-up still takes the
-- hit the player clearly lined up. Kept in its own function so the caller's locals are assigned
-- once (Luau loses its nil-refinement after a nested re-assignment).
local function findAimed(
	attacker: Player,
	root: BasePart,
	range: number,
	arc: number,
	look: Vector3
): (Player?, BasePart?, MonsterService.Hit?)
	local target, targetRoot = findTarget(attacker, root, range, look, arc)
	local monsterHit = MonsterService.FindHit(root.Position, look, range, arc)
	if target == nil and monsterHit == nil then
		local wide = arc + CONFIG.ArcToleranceDegrees
		target, targetRoot = findTarget(attacker, root, range, look, wide)
		monsterHit = MonsterService.FindHit(root.Position, look, range, wide)
	end
	return target, targetRoot, monsterHit
end

-- Resolves the hit check after the animation wind-up. Re-checks everything (alive, token, range,
-- cone, line of sight) at the moment of impact; the range is widened by RangeTolerance and the
-- aimed cone is retried once wider (see findAimed).
local function resolveSwing(
	player: Player,
	state: State,
	token: number,
	spec: CombatConfig.WeaponSpec,
	ref: Types.InventoryItemRef?,
	look: Vector3,
	hit: HitParams,
	range: number,
	arc: number
)
	if not open or states[player.UserId] ~= state or state.died or state.swingToken ~= token then
		return
	end
	local _, root = living(player)
	if not root then
		return
	end

	local reach = range + CONFIG.RangeTolerance
	local target, targetRoot, monsterHit = findAimed(player, root, reach, arc, look)

	-- Monsters and wildlife: the nearer of the closest monster and the closest player is hit.
	if monsterHit then
		local playerDistance = if targetRoot
			then (targetRoot.Position - root.Position).Magnitude
			else math.huge
		if monsterHit.distance <= playerDistance then
			-- Monster stagger scales with the hit's own stagger (heavy hits interrupt attacks).
			if hitMonster(player, hit.damage, ref, monsterHit, hit.stagger + 0.12) then
				CombatService.DamageDealt:Fire(player)
			end
			return
		end
	end

	if not target or not targetRoot then
		-- Trees and rocks are normal attack targets: the swing itself gathers them, but only
		-- with the matching tool held (the node answers NeedAxe / NeedPickaxe / HoldTool).
		-- Other resource nodes keep the GatherRequest click path (ResourceService.gatherAttempt).
		if ResourceService.AttackNode(player, root, look, reach, arc) then
			return
		end
		if hitStructure(player, root, range, hit.damage, look) and ref then
			InventoryService.WearItem(player, ref.kind, ref.index, spec.Wear)
		end
		return
	end

	if applyPlayerHit(player, state, target, hit, root, targetRoot) then
		if ref then
			InventoryService.WearItem(player, ref.kind, ref.index, spec.Wear)
		end
		CombatService.DamageDealt:Fire(player)
	end
end

-- Resolves a charged bow shot after the release delay: one server raycast from the character's
-- chest toward the aim POINT captured at release time, with a spread that shrinks as the draw
-- charge rises. `RangedShot` carries the real path, arrow speed and charge so every client draws
-- the arrow flying exactly the way the server resolved it. Ammo was already consumed on release.
local function resolveRanged(
	player: Player,
	state: State,
	token: number,
	spec: CombatConfig.WeaponSpec,
	ref: Types.InventoryItemRef?,
	weaponId: string?,
	point: unknown,
	charge: number
)
	if not open or states[player.UserId] ~= state or state.died or state.swingToken ~= token then
		return
	end
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if
		not character
		or not humanoid
		or humanoid.Health <= 0
		or not root
		or not root:IsA("BasePart")
	then
		return
	end

	local bow = CONFIG.Bow
	local origin = root.Position + Vector3.new(0, CONFIG.AimOriginHeight, 0)
	local baseDir = aim3D(point, origin, root)
	local angleX, angleY = CombatMath.BowSpread(
		charge,
		rng:NextNumber(),
		rng:NextNumber(),
		bow.MinSpreadDegrees,
		bow.MaxSpreadDegrees
	)
	local direction = CFrame.fromAxisAngle(Vector3.new(0, 1, 0), angleX) * baseDir
	local right = direction:Cross(Vector3.new(0, 1, 0))
	right = if right.Magnitude > 0.01 then right.Unit else Vector3.new(1, 0, 0)
	direction = (CFrame.fromAxisAngle(right, angleY) * direction).Unit

	local rangeMultiplier = bow.MinRangeMultiplier
		+ (bow.MaxRangeMultiplier - bow.MinRangeMultiplier) * charge
	local length = spec.Range * rangeMultiplier + CONFIG.RangeTolerance
	local speed = CombatMath.BowSpeed(charge, bow.MinSpeed, bow.MaxSpeed)
	local damage = spec.Damage
		* CombatMath.BowDamageMultiplier(charge, bow.MinDamageMultiplier, bow.MaxDamageMultiplier)

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	local result = workspace:Raycast(origin, direction * length, params)
	local endPos = if result then result.Position else origin + direction * length
	rangedRemote:FireAllClients(player, origin, endPos, weaponId, speed, charge)
	-- Damage lands when the drawn arrow arrives, not at release.
	task.wait(math.clamp((endPos - origin).Magnitude / speed, 0, 1.5))
	if not open or states[player.UserId] ~= state or state.died or not root.Parent then
		return
	end

	if inSafeZone(root.Position) then
		send(player, { kind = "Blocked", reason = "SafeZone" })
		return
	end
	if not result then
		return
	end

	local hit = result.Instance
	local piece = attributeAncestor(hit, "PieceId")
	if piece then
		if damageStructure(player, root, damage, piece) and ref then
			InventoryService.WearItem(player, ref.kind, ref.index, spec.Wear)
		end
		return
	end

	local monsterModel = attributeAncestor(hit, "MonsterId")
	if monsterModel then
		local hitInfo: MonsterService.Hit = {
			id = monsterModel:GetAttribute("MonsterId") :: number,
			defId = monsterModel:GetAttribute("DefId") :: string,
			distance = (endPos - origin).Magnitude,
		}
		if hitMonster(player, damage, ref, hitInfo, 0.1 + 0.15 * charge) then
			CombatService.DamageDealt:Fire(player)
		end
		return
	end

	local victim = playerFromPart(hit)
	if victim and victim ~= player then
		local _, victimRoot = living(victim)
		if
			victimRoot
			and applyPlayerHit(player, state, victim, {
				damage = damage,
				knockback = CONFIG.ComboKnockback[1] * (0.6 + 0.4 * charge),
				stagger = CONFIG.ComboStagger[1] + 0.1 * charge,
			}, root, victimRoot)
		then
			if ref then
				InventoryService.WearItem(player, ref.kind, ref.index, spec.Wear)
			end
			CombatService.DamageDealt:Fire(player)
		end
	end
end

-- Light (combo step 1..3) or heavy melee swing. Ranged weapons are refused here: they go through
-- BowDraw / BowRelease.
local function attack(player: Player, aim: unknown, heavy: boolean?)
	if not open then
		return
	end
	local _, root = living(player)
	if not root or GroupService.GetGroupOf(player) == nil then
		return
	end
	local state = stateOf(player)
	local now = os.clock()
	if state.died or now < state.nextSwing or now < state.staggerUntil then
		return
	end
	local spec, ref, weaponId = weaponOf(player)
	if spec.Ranged then
		return
	end
	cancelDraw(player, state)

	local step: number
	local damage: number
	local range: number
	local arc: number
	local knockback: number
	local stagger: number
	local cooldown: number
	local anim: CombatConfig.SwingAnim
	if heavy then
		step = 0
		state.comboStep = 0
		state.comboAt = 0
		anim = CombatConfig.GetSwingAnimation(weaponId, 0, true)
		damage = spec.Damage * CONFIG.HeavyMultiplier
		range = spec.Range * CONFIG.HeavyRangeMultiplier
		arc = CONFIG.AttackArcDegrees + CONFIG.HeavyArcAddDegrees
		knockback = CONFIG.HeavyKnockback
		stagger = CONFIG.HeavyStagger
		cooldown = math.max(spec.Cooldown, CONFIG.HeavyCooldown)
	else
		local steps = #CONFIG.ComboMultipliers
		step = CombatMath.NextCombo(state.comboStep, state.comboAt, now, CONFIG.ComboWindow, steps)
		state.comboStep = step
		state.comboAt = now
		anim = CombatConfig.GetSwingAnimation(weaponId, step, false)
		damage = spec.Damage * (CONFIG.ComboMultipliers[step] or 1)
		range = spec.Range
		arc = CONFIG.AttackArcDegrees
		knockback = CONFIG.ComboKnockback[step] or CONFIG.ComboKnockback[1]
		stagger = CONFIG.ComboStagger[step] or CONFIG.ComboStagger[1]
		cooldown = spec.Cooldown
	end

	state.nextSwing = now + cooldown
	state.swingToken += 1
	local token = state.swingToken
	-- The client turns its own character toward the aim before sending; the server never writes
	-- the root CFrame. `aim` is the world POINT the cursor was on, flattened into a direction.
	local direction = aimDirection(aim, root)
	endProtection(player, state, now)

	swingRemote:FireAllClients(player, weaponId, heavy == true, step)
	task.delay(
		anim.Windup,
		resolveSwing,
		player,
		state,
		token,
		spec,
		ref,
		direction,
		{ damage = damage, knockback = knockback, stagger = stagger } :: HitParams,
		range,
		arc
	)
end

-- Begins drawing the held bow: server slows the player while the draw holds and announces the
-- draw pose to every client. No arrow is spent yet.
local function startDraw(player: Player)
	if not open then
		return
	end
	local _, root = living(player)
	if not root or GroupService.GetGroupOf(player) == nil then
		return
	end
	local state = stateOf(player)
	local now = os.clock()
	if state.died or state.drawing or now < state.staggerUntil or now < state.nextSwing then
		return
	end
	local spec, _, weaponId = weaponOf(player)
	if not spec.Ranged or not weaponId then
		return
	end
	local ammo = spec.AmmoItem
	if ammo and InventoryService.CountItem(player, ammo) < 1 then
		send(player, { kind = "Blocked", reason = "NoAmmo" })
		return
	end
	state.drawing = true
	state.drawStartedAt = now
	state.drawWeaponId = weaponId
	MoveSpeed.SetModifier(player, "BowDraw", CONFIG.Bow.MoveSpeedMultiplier)
	bowStateRemote:FireAllClients(player, true, weaponId)
end

-- Releases the drawn bow. Releasing sooner than MinDrawSeconds (or after switching away from the
-- bow) just lowers it without spending an arrow or taking the cooldown.
local function releaseDraw(player: Player, aim: unknown)
	if not open then
		return
	end
	local _, root = living(player)
	if not root then
		return
	end
	local state = stateOf(player)
	if not state.drawing or state.died then
		return
	end
	local now = os.clock()
	local spec, ref, weaponId = weaponOf(player)
	local held = now - state.drawStartedAt
	local drawnId = state.drawWeaponId
	cancelDraw(player, state)
	if not spec.Ranged or not weaponId or weaponId ~= drawnId then
		return
	end
	local bow = CONFIG.Bow
	if held < bow.MinDrawSeconds then
		return
	end
	local ammo = spec.AmmoItem
	if ammo and InventoryService.CountItem(player, ammo) < 1 then
		send(player, { kind = "Blocked", reason = "NoAmmo" })
		return
	end
	local charge = CombatMath.DrawCharge(held, bow.FullDrawSeconds)
	if ammo then
		InventoryService.RemoveItem(player, ammo, 1)
	end
	state.nextSwing = now + spec.Cooldown
	state.comboStep = 0
	state.comboAt = 0
	state.swingToken += 1
	local token = state.swingToken
	endProtection(player, state, now)

	swingRemote:FireAllClients(player, weaponId, false, 0)
	task.delay(
		bow.ReleaseDelay,
		resolveRanged,
		player,
		state,
		token,
		spec,
		ref,
		weaponId,
		aim,
		charge
	)
end

local function cancelDrawRequest(player: Player)
	local state = states[player.UserId]
	if state then
		cancelDraw(player, state)
	end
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
	state.swingToken += 1 -- a pending wind-up must not land after death
	cancelDraw(player, state)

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
	ActionAnim.Player(player, "Death")
	deathRemote:FireClient(
		player,
		{
			cause = cause,
			killerName = if killer then killer.DisplayName else nil,
			respawnAt = workspace:GetServerTimeNow() + Players.RespawnTime,
		} :: Types.DeathInfoPayload
	)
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
	cancelDraw(player, state)
	if humanoid.Health - amount <= 0 then
		state.lastDamager = nil
	end
	humanoid.Health -= amount
	send(player, { kind = "Hurt", amount = amount, monster = source })
	ActionAnim.Player(player, "Hurt")
	return true
end

local function safeCall(fn: (...any) -> (), ...: any)
	local ok, err = pcall(fn, ...)
	if not ok then
		warn(`[CombatService] request failed: {err}`)
	end
end

function CombatService.Init()
	attackRemote = Remotes.get("AttackRequest")
	heavyRemote = Remotes.get("HeavyAttackRequest")
	bowDrawRemote = Remotes.get("BowDraw")
	bowReleaseRemote = Remotes.get("BowRelease")
	bowCancelRemote = Remotes.get("BowCancel")
	bowStateRemote = Remotes.get("BowState")
	swingRemote = Remotes.get("SwingAnimation")
	rangedRemote = Remotes.get("RangedShot")
	feedbackRemote = Remotes.get("CombatFeedback")
	deathRemote = Remotes.get("DeathInfo")
end

function CombatService.Start()
	-- Optional argument: the world POINT the client aimed at (Vector3, cursor / crosshair at
	-- click time). Untrusted: validated in aimDirection / aim3D and only used as the cone or ray
	-- destination after all server checks run.
	attackRemote.OnServerEvent:Connect(function(player: Player, aim: unknown)
		if limiter:check(player) then
			safeCall(function()
				attack(player, aim, false)
			end)
		end
	end)
	heavyRemote.OnServerEvent:Connect(function(player: Player, aim: unknown)
		if limiter:check(player) then
			safeCall(function()
				attack(player, aim, true)
			end)
		end
	end)
	bowDrawRemote.OnServerEvent:Connect(function(player: Player)
		if limiter:check(player) then
			safeCall(startDraw, player)
		end
	end)
	bowReleaseRemote.OnServerEvent:Connect(function(player: Player, aim: unknown)
		if limiter:check(player) then
			safeCall(function()
				releaseDraw(player, aim)
			end)
		end
	end)
	bowCancelRemote.OnServerEvent:Connect(function(player: Player)
		safeCall(cancelDrawRequest, player)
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
		if state then
			if state.drawing then
				cancelDraw(player, state)
			end
			-- Combat logging: leaving while tagged still drops everything (GDD 12.2).
			if open and not state.died and state.taggedUntil > os.clock() then
				state.taggedUntil = 0
				state.lastDamager = nil
				dropLoot(player)
			end
		end
	end)
end

function CombatService.SetOpen(isOpen: boolean)
	open = isOpen
end

function CombatService.Reset()
	open = false
	for userId, state in states do
		if state.drawing then
			local player = Players:GetPlayerByUserId(userId)
			if player then
				MoveSpeed.SetModifier(player, "BowDraw", nil)
				bowStateRemote:FireAllClients(player, false, state.drawWeaponId)
			end
		end
	end
	table.clear(states)
end

return CombatService
