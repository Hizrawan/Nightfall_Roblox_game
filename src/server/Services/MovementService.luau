--!strict
-- MovementService (GDD Phase 3 Bab P3.6): sprint and stamina, server-authoritative.
--
-- * The client only sends intent: SprintRequest(active). The server validates the type, rate
--   limits it, checks the character is alive and owns the decision (an empty bar cannot start).
-- * Stamina and the sprint flag are replicated as the Player attributes `Stamina` and
--   `Sprinting` (the same pattern SurvivalService uses for Hunger/Thirst), so the HUD needs no
--   extra remote.
-- * WalkSpeed is never written here directly: Systems/MoveSpeed owns it, so the CTF flag-carrier
--   penalty and sprint multiply together instead of overwriting each other.
-- * Stamina only drains while the player is actually moving, so holding Shift while standing
--   still costs nothing.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local MoveSpeed = require(ServerScriptService.Systems.MoveSpeed)

local CONFIG = GameConfig.Movement
local STAMINA = CONFIG.Stamina
local SPRINT_KEY = "sprint"

type Runner = {
	stamina: number,
	sprinting: boolean,
	releasedAt: number, -- os.clock() of the moment sprinting was last turned off
}

local runners: { [number]: Runner } = {}
local sprintRemote: RemoteEvent
local limiter = RateLimiter.new(CONFIG.RateLimit.Max, CONFIG.RateLimit.Window)

local MovementService = {}

local function runnerOf(player: Player): Runner
	local runner = runners[player.UserId]
	if not runner then
		runner = { stamina = STAMINA.Max, sprinting = false, releasedAt = os.clock() }
		runners[player.UserId] = runner
	end
	return runner
end

local function livingHumanoid(player: Player): Humanoid?
	local character = player.Character
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return nil
	end
	return humanoid
end

-- True when the character is actually travelling on the ground (used so an idle sprint costs nothing).
local function isMoving(player: Player): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return false
	end
	local velocity = root.AssemblyLinearVelocity
	return Vector3.new(velocity.X, 0, velocity.Z).Magnitude > 1
end

local function publish(player: Player, runner: Runner)
	player:SetAttribute("Stamina", math.floor(runner.stamina + 0.5))
	player:SetAttribute("Sprinting", runner.sprinting)
end

local function setSprinting(player: Player, runner: Runner, active: boolean)
	if active == runner.sprinting then
		return
	end
	runner.sprinting = active
	runner.releasedAt = os.clock()
	MoveSpeed.SetModifier(player, SPRINT_KEY, if active then CONFIG.SprintMultiplier else nil)
	publish(player, runner)
end

local function handleRequest(player: Player, active: unknown)
	if typeof(active) ~= "boolean" then
		return
	end
	if not limiter:check(player) then
		return
	end
	local runner = runnerOf(player)
	if not livingHumanoid(player) then
		setSprinting(player, runner, false)
		return
	end
	if active :: boolean then
		if runner.stamina < STAMINA.MinToStart then
			return
		end
		setSprinting(player, runner, true)
	else
		setSprinting(player, runner, false)
	end
end

local function tickAll(dt: number)
	for _, player in Players:GetPlayers() do
		local runner = runners[player.UserId]
		if not runner then
			continue
		end
		local alive = livingHumanoid(player) ~= nil
		if runner.sprinting and not alive then
			setSprinting(player, runner, false)
		end

		if runner.sprinting and isMoving(player) then
			runner.stamina = math.max(0, runner.stamina - STAMINA.DrainPerSecond * dt)
			if runner.stamina <= 0 then
				-- Empty bar: let go until it has regenerates enough to start again.
				setSprinting(player, runner, false)
				runner.releasedAt = os.clock() - STAMINA.RegenDelay
			end
		elseif not runner.sprinting and os.clock() - runner.releasedAt >= STAMINA.RegenDelay then
			runner.stamina = math.min(STAMINA.Max, runner.stamina + STAMINA.RegenPerSecond * dt)
		end

		local wanted = if runner.sprinting then CONFIG.SprintMultiplier else nil
		if MoveSpeed.HasModifier(player, SPRINT_KEY) ~= (wanted ~= nil) then
			MoveSpeed.SetModifier(player, SPRINT_KEY, wanted)
		end
		publish(player, runner)
	end
end

function MovementService.Init()
	sprintRemote = Remotes.get("SprintRequest")
end

function MovementService.Start()
	sprintRemote.OnServerEvent:Connect(handleRequest)

	local function onPlayer(player: Player)
		local runner = runnerOf(player)
		-- A fresh visit starts with a full bar; attributes must exist before the HUD reads them.
		player:SetAttribute("Stamina", math.floor(runner.stamina + 0.5))
		player:SetAttribute("Sprinting", false)
		MoveSpeed.Bind(player)
	end

	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	Players.PlayerAdded:Connect(onPlayer)
	Players.PlayerRemoving:Connect(function(player: Player)
		runners[player.UserId] = nil
		limiter:clear(player)
		MoveSpeed.Clear(player)
	end)

	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(CONFIG.TickRate)
			local now = os.clock()
			local dt = math.min(now - last, 1)
			last = now
			tickAll(dt)
		end
	end)
end

-- Read-only view for tests and the HUD (the attribute is what the HUD uses).
function MovementService.GetStamina(userId: number): number
	local runner = runners[userId]
	return if runner then runner.stamina else STAMINA.Max
end

function MovementService.IsSprinting(userId: number): boolean
	local runner = runners[userId]
	return runner ~= nil and runner.sprinting
end

return MovementService
