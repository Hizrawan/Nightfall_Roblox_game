--!strict
-- UnstuckService: the way out for a player who is stuck in the world (the Roblox reset button is off, because 0 HP means
-- down). The client only asks; the server makes the player wait without moving and then puts them on a free spot in the
-- own base. Not an escape: refused while carrying a flag or a person, while down and shortly after a fight, and the
-- same rules are checked again during the whole wait. Numbers: GameConfig.Unstuck.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Systems = ServerScriptService.Systems
local GroundProbe = require(Systems.GroundProbe)
local MoveGuard = require(Systems.MoveGuard)
local RateLimiter = require(Systems.RateLimiter)
local Services = ServerScriptService.Services
local CombatService = require(Services.CombatService)
local SessionService = require(Services.SessionService)

local CONFIG = GameConfig.Unstuck
local BODY = Vector3.new(4, 5, 4) -- room a standing character needs
local ROOT_HEIGHT = 3.2 -- studs from the ground to the middle of that room

local UnstuckService = {}

local limiter = RateLimiter.new(CONFIG.RateLimit.Max, CONFIG.RateLimit.Window)
local readyAt: { [number]: number } = {} -- by UserId, so leaving and coming back does not reset it
local waiting: { [Player]: boolean } = {}

local function send(player: Player, code: string, seconds: number?)
	Remotes.get("UnstuckStatus"):FireClient(player, code, seconds)
end

local function rootOf(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if root and root:IsA("BasePart") and humanoid then
		return root, humanoid
	end
	return nil, nil
end

-- Why the player may not be moved right now (nil = fine).
local function refusal(player: Player): string?
	local _, humanoid = rootOf(player)
	if not SessionService.IsInSession() or SessionService.IsSpectator(player) or not humanoid then
		return "NotNow"
	elseif player:GetAttribute("Downed") == true or humanoid.Health <= 0 then
		return "Down"
	elseif player:GetAttribute("CarryingFlag") == true then
		return "Flag"
	elseif player:GetAttribute("Carrying") ~= nil then
		return "Carrying"
	elseif CombatService.InCombat(player, CONFIG.MonsterSeconds) then
		return "Combat"
	end
	return nil
end

-- A place in the own base where nothing solid is in the way.
local function findSpot(player: Player): Vector3?
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local characters: { Instance } = {}
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(characters, other.Character)
		end
	end
	params.FilterDescendantsInstances = characters
	params.RespectCanCollide = true
	local fallback: Vector3? = nil
	for _ = 1, CONFIG.SpotAttempts do
		local point = CombatService.PickBaseSpot(player)
		if not point then
			return nil
		end
		local ground = GroundProbe.Cast(point.X, point.Z)
		if ground then
			local at = ground.Position + Vector3.new(0, ROOT_HEIGHT, 0)
			fallback = fallback or at
			if
				ground.Instance:IsA("Terrain")
				and #workspace:GetPartBoundsInBox(CFrame.new(at), BODY, params) == 0
			then
				return at
			end
		end
	end
	return fallback
end

local function run(player: Player)
	local reason = refusal(player)
	if reason then
		send(player, reason)
		return
	end
	local left = (readyAt[player.UserId] or 0) - os.clock()
	if left > 0 then
		send(player, "Cooldown", math.ceil(left))
		return
	end
	local spot = findSpot(player)
	local start, body = rootOf(player)
	if not spot or not start or not body then
		send(player, "NotNow")
		return
	end
	local from = start.Position
	local health = body.Health
	send(player, "Wait", CONFIG.WaitSeconds)
	-- Loads the base on the client while the player waits.
	task.spawn(pcall, player.RequestStreamAroundAsync, player, spot, CONFIG.WaitSeconds)
	local deadline = os.clock() + CONFIG.WaitSeconds
	while os.clock() < deadline do
		task.wait(0.2)
		if player.Parent ~= Players then
			return
		end
		local root, humanoid = rootOf(player)
		reason = refusal(player)
		if reason or not root or not humanoid then
			send(player, reason or "NotNow")
			return
		elseif humanoid.Health < health - 0.5 then
			send(player, "Combat")
			return
		elseif (root.Position - from).Magnitude > CONFIG.MoveTolerance then
			send(player, "Moved")
			return
		end
		health = humanoid.Health
	end
	local character = player.Character
	local root = rootOf(player)
	if not character or not root then
		return
	end
	readyAt[player.UserId] = os.clock() + CONFIG.CooldownSeconds
	MoveGuard.Allow(player)
	root.AssemblyLinearVelocity = Vector3.zero
	character:PivotTo(CFrame.new(spot))
	send(player, "Done")
end

function UnstuckService.Start()
	Remotes.get("UnstuckRequest").OnServerEvent:Connect(function(player: Player)
		if waiting[player] or not limiter:check(player) then
			return
		end
		waiting[player] = true
		local ok, err = pcall(run, player)
		waiting[player] = nil
		if not ok then
			warn(`[UnstuckService] {tostring(err)}`)
		end
	end)
	SessionService.StateChanged:Connect(function(state: string)
		if state == "Lobby" then
			table.clear(readyAt)
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:clear(player)
		waiting[player] = nil
	end)
end

return UnstuckService
