--!strict
-- SurvivalService (GDD Bab 6.1, M8): server-owned hunger and thirst, starvation damage, health
-- regeneration and eating / drinking. Values live in server memory keyed by UserId (they survive a
-- reconnect, like the inventory) and are copied to Player attributes `Hunger` / `Thirst`, which the
-- client only displays. SessionService enrolls players who are in the world and calls SetOpen/Reset.
-- Stamina is Phase 2. Death and loot are M9; here a death only refills the stats on respawn.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local SurvivalMath = require(ReplicatedStorage.Shared.SurvivalMath)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)
local InventoryService = require(ServerScriptService.Services.InventoryService)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)

local CONFIG = GameConfig.Survival

type Stats = {
	hunger: number,
	thirst: number,
	starveClock: number,
	dryClock: number,
	died: boolean,
}

local stats: { [number]: Stats } = {}
local open = false
local consumeRemote: RemoteEvent
local resultRemote: RemoteEvent
local consumeLimiter = RateLimiter.new(CONFIG.RateLimit.Max, CONFIG.RateLimit.Window)

local SurvivalService = {}

-- Fires (player: Player) when starvation or dehydration damages someone.
SurvivalService.Damaged = Signal.new()

local function publish(player: Player, entry: Stats)
	-- Whole numbers only, so attributes replicate when the display actually changes.
	player:SetAttribute("Hunger", math.ceil(entry.hunger))
	player:SetAttribute("Thirst", math.ceil(entry.thirst))
end

local function livingHumanoid(player: Player): Humanoid?
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if humanoid and humanoid.Health > 0 then
		return humanoid
	end
	return nil
end

local function step(player: Player, entry: Stats, dt: number)
	local humanoid = livingHumanoid(player)
	if not humanoid then
		local character = player.Character
		local body = if character then character:FindFirstChildOfClass("Humanoid") else nil
		if body and body.Health <= 0 then
			entry.died = true
		end
		return
	end
	if entry.died then
		entry.died = false
		entry.hunger = CONFIG.RespawnValue
		entry.thirst = CONFIG.RespawnValue
		entry.starveClock = 0
		entry.dryClock = 0
	end

	local scale = if RunService:IsStudio() then GameConfig.Dev.SurvivalTimeScale else 1
	entry.hunger = SurvivalMath.Decay(entry.hunger, dt * scale, CONFIG.HungerSecondsPerPoint)
	entry.thirst = SurvivalMath.Decay(entry.thirst, dt * scale, CONFIG.ThirstSecondsPerPoint)

	local damage = 0
	entry.starveClock = if entry.hunger <= 0 then entry.starveClock + dt else 0
	if entry.starveClock >= CONFIG.DamageInterval then
		entry.starveClock -= CONFIG.DamageInterval
		damage += CONFIG.StarveDamage
	end
	entry.dryClock = if entry.thirst <= 0 then entry.dryClock + dt else 0
	if entry.dryClock >= CONFIG.DamageInterval then
		entry.dryClock -= CONFIG.DamageInterval
		damage += CONFIG.DehydrateDamage
	end

	if damage > 0 then
		-- Not TakeDamage: a ForceField must not protect against starving.
		SurvivalService.Damaged:Fire(player)
		humanoid.Health -= damage
	elseif
		humanoid.Health < humanoid.MaxHealth
		and SurvivalMath.CanRegen(
			entry.hunger,
			CONFIG.MaxHunger,
			entry.thirst,
			CONFIG.MaxThirst,
			CONFIG.RegenThreshold
		)
	then
		humanoid.Health = math.min(humanoid.MaxHealth, humanoid.Health + CONFIG.RegenPerSecond * dt)
	end
	publish(player, entry)
end

local function consume(player: Player, itemId: string): (boolean, string?)
	local entry = stats[player.UserId]
	if not open or not entry or entry.died or not livingHumanoid(player) then
		return false, "NotAlive"
	end
	local isFood = itemId == "Food"
	if not isFood and itemId ~= "Water" then
		return false, "NotConsumable"
	end
	local value = if isFood then entry.hunger else entry.thirst
	local maximum = if isFood then CONFIG.MaxHunger else CONFIG.MaxThirst
	if math.ceil(value) >= maximum then
		return false, "AlreadyFull"
	end
	if not InventoryService.RemoveItem(player, itemId, 1) then
		return false, "NoItem"
	end
	if isFood then
		entry.hunger = math.min(maximum, value + CONFIG.FoodRestore)
	else
		entry.thirst = math.min(maximum, value + CONFIG.WaterRestore)
	end
	publish(player, entry)
	return true, nil
end

function SurvivalService.Init()
	consumeRemote = Remotes.get("ConsumeItem")
	resultRemote = Remotes.get("ConsumeResult")
end

function SurvivalService.Start()
	consumeRemote.OnServerEvent:Connect(function(player: Player, itemId: unknown)
		if not consumeLimiter:check(player) then
			return
		end
		if type(itemId) ~= "string" or (itemId ~= "Food" and itemId ~= "Water") then
			return
		end
		local ok, reason = consume(player, itemId)
		local payload: Types.ConsumeResultPayload = { ok = ok, itemId = itemId, reason = reason }
		resultRemote:FireClient(player, payload)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		consumeLimiter:clear(player)
	end)

	local last = os.clock()
	while true do
		task.wait(CONFIG.TickSeconds)
		local now = os.clock()
		local dt = now - last
		last = now
		if open then
			for _, player in Players:GetPlayers() do
				local entry = stats[player.UserId]
				if entry then
					local ok, err = pcall(step, player, entry, dt)
					if not ok then
						warn("[SurvivalService] step error: " .. tostring(err))
					end
				end
			end
		end
	end
end

-- Starts tracking a player who entered the world. Existing values are kept (reconnect).
function SurvivalService.Enroll(player: Player)
	local entry = stats[player.UserId]
	if not entry then
		entry = {
			hunger = CONFIG.MaxHunger,
			thirst = CONFIG.MaxThirst,
			starveClock = 0,
			dryClock = 0,
			died = false,
		}
		stats[player.UserId] = entry
		local humanoid = livingHumanoid(player)
		if humanoid then
			humanoid.Health = humanoid.MaxHealth
		end
	end
	publish(player, entry)
end

-- Stops hunger/thirst for a player who left the island.
function SurvivalService.Unenroll(player: Player)
	stats[player.UserId] = nil
end

function SurvivalService.SetOpen(isOpen: boolean)
	open = isOpen
end

function SurvivalService.Reset()
	open = false
	table.clear(stats)
	for _, player in Players:GetPlayers() do
		player:SetAttribute("Hunger", nil)
		player:SetAttribute("Thirst", nil)
	end
end

return SurvivalService
