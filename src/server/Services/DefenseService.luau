--!strict
-- DefenseService (Phase 3 P3.5 Advanced Building): server-side behaviour of the base defense
-- pieces. It owns no pieces and no remotes from clients: it reads the Turret / SpikeTrap
-- snapshots from BuildingService and drives them from one low-rate tick.
--
-- Turret (GDD P3.5): only fires during Raid Active (config switch), only ever at hostile
--   monsters (MonsterService.FindHostilesNear returns Kind "Monster" only), only with arrows in
--   its magazine (ammo is taken before each shot, loaded from the owner's bag through the
--   ProximityPrompt in BuildingService), and only with line of sight. The head part turns toward
--   the target; every accepted shot fires the presentation-only `TurretShot` remote.
-- SpikeTrap: triggers on a hostile monster standing on the trap's own floor (vertical tolerance)
--   with a per-trap cooldown. It never hurts players or wildlife.
-- Both are server-authoritative: the client shows models and tracers, never decides a hit.
-- Tunables: GameConfig.Defense.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local BuildingService = require(ServerScriptService.Services.BuildingService)
local MonsterService = require(ServerScriptService.Services.MonsterService)
local PhaseService = require(ServerScriptService.Services.PhaseService)
local Sight = require(ServerScriptService.Systems.Sight)
local Nearby = require(ServerScriptService.Systems.Nearby)

type HeadPart = { part: BasePart, localCFrame: CFrame }
type TurretState = {
	yaw: number,
	nextShot: number,
	parts: { HeadPart },
}
type TrapState = { nextTrigger: number }
type DefensePiece = {
	id: string,
	pieceType: string,
	baseId: string,
	groupId: string,
	model: Model,
	center: Vector3,
	surfaceY: number,
	layer: number,
	dir: number,
}
type Hostile = { id: number, defId: string, position: Vector3, distance: number }

local config = GameConfig.Defense
local turretConfig = config.Turret
local trapConfig = config.Trap

local turretStates: { [string]: TurretState } = {}
local trapStates: { [string]: TrapState } = {}
local shotRemote: RemoteEvent
local running = false
local loopToken = 0

local DefenseService = {}

local function wrapAngle(angle: number): number
	return (angle + math.pi) % (2 * math.pi) - math.pi
end

local function collectHeadParts(model: Model): { BasePart }
	local parts: { BasePart } = {}
	for _, descendant in model:GetDescendants() do
		if
			descendant:IsA("BasePart")
			and (descendant.Name == "Head" or descendant.Name == "Barrel")
		then
			table.insert(parts, descendant)
		end
	end
	return parts
end

-- Captures the head parts relative to an unrotated turret base so the service can aim the head
-- at an absolute world yaw without drifting from repeated relative turns.
local function createTurretState(piece: DefensePiece): TurretState
	local baseYaw = BuildingConfig.DirYaw(piece.dir)
	local state: TurretState = { yaw = baseYaw, nextShot = 0, parts = {} }
	local pivot = CFrame.new(piece.center)
	local unrotate = CFrame.Angles(0, -baseYaw, 0)
	for _, part in collectHeadParts(piece.model) do
		local localCFrame = unrotate * (pivot:Inverse() * part.CFrame)
		table.insert(state.parts, { part = part, localCFrame = localCFrame })
	end
	return state
end

local function applyHeadYaw(state: TurretState, center: Vector3, yaw: number)
	if #state.parts == 0 then
		return
	end
	local base = CFrame.new(center) * CFrame.Angles(0, yaw, 0)
	for _, entry in state.parts do
		if entry.part.Parent then
			entry.part.CFrame = base * entry.localCFrame
		end
	end
end

local function aimPoint(position: Vector3): Vector3
	return position + Vector3.new(0, 1.2, 0)
end

local function updateTurret(piece: DefensePiece, state: TurretState, now: number)
	if turretConfig.ActiveOnlyDuringRaid and not PhaseService.IsRaidActive() then
		return
	end
	local origin = piece.center
	local muzzle = origin + Vector3.new(0, turretConfig.MuzzleHeight, 0)
	local target: Hostile? = nil
	for _, hostile in MonsterService.FindHostilesNear(origin, turretConfig.Range) do
		if Sight.ClearIgnoring(muzzle, aimPoint(hostile.position), piece.model) then
			target = hostile
			break
		end
	end
	if not target then
		return
	end
	local delta = aimPoint(target.position) - muzzle
	local wantYaw = math.atan2(delta.X, delta.Z)
	local diff = wrapAngle(wantYaw - state.yaw)
	state.yaw = wrapAngle(state.yaw + diff * turretConfig.AimFollow)
	applyHeadYaw(state, origin, state.yaw)

	if now < state.nextShot then
		return
	end
	local ammo = BuildingService.GetPieceAmmo(piece.id) or 0
	if ammo <= 0 then
		return
	end
	BuildingService.SetPieceAmmo(piece.id, ammo - 1)
	state.nextShot = now + turretConfig.Cooldown
	local hit = MonsterService.Damage(target.id, turretConfig.Damage, nil)
	if hit and shotRemote then
		Nearby.Fire(
			shotRemote,
			muzzle,
			GameConfig.EventRange.Action,
			muzzle,
			aimPoint(target.position)
		)
	end
end

local function updateTrap(piece: DefensePiece, state: TrapState, now: number)
	if now < state.nextTrigger then
		return
	end
	for _, hostile in MonsterService.FindHostilesNear(piece.center, trapConfig.Radius) do
		-- Monster root parts ride a few studs above the floor (never below it); the band keeps
		-- traps from hitting monsters on the storey below or above.
		local dy = hostile.position.Y - piece.surfaceY
		if dy >= -1 and dy <= trapConfig.VerticalTolerance then
			state.nextTrigger = now + trapConfig.Cooldown
			MonsterService.Damage(hostile.id, trapConfig.Damage, nil)
			return
		end
	end
end

local function step(now: number)
	local defensePieces = BuildingService.GetDefensePieces()
	if #defensePieces == 0 then
		if next(turretStates) ~= nil then
			table.clear(turretStates)
		end
		if next(trapStates) ~= nil then
			table.clear(trapStates)
		end
		return
	end
	local seenTurret: { [string]: boolean } = {}
	local seenTrap: { [string]: boolean } = {}
	for _, piece in defensePieces do
		if piece.pieceType == "Turret" then
			seenTurret[piece.id] = true
			local state = turretStates[piece.id]
			if not state then
				state = createTurretState(piece)
				turretStates[piece.id] = state
			end
			updateTurret(piece, state, now)
		elseif piece.pieceType == "SpikeTrap" then
			seenTrap[piece.id] = true
			local state = trapStates[piece.id]
			if not state then
				state = { nextTrigger = 0 }
				trapStates[piece.id] = state
			end
			updateTrap(piece, state, now)
		end
	end
	for id in turretStates do
		if not seenTurret[id] then
			turretStates[id] = nil
		end
	end
	for id in trapStates do
		if not seenTrap[id] then
			trapStates[id] = nil
		end
	end
end

function DefenseService.Init()
	shotRemote = Remotes.get("TurretShot")
end

function DefenseService.Start()
	if running then
		return
	end
	running = true
	loopToken += 1
	local token = loopToken
	task.spawn(function()
		while running and token == loopToken do
			task.wait(config.TickSeconds)
			if not running or token ~= loopToken then
				break
			end
			local ok, err = pcall(step, os.clock())
			if not ok then
				warn(`[RAX] DefenseService tick error: {err}`)
			end
		end
	end)
end

-- Session wipe: forget per-piece head/cooldown state (pieces themselves are reset by BuildingService).
function DefenseService.Reset()
	table.clear(turretStates)
	table.clear(trapStates)
end

return DefenseService
