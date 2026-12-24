--!strict
-- MoveGuard: the client simulates its own character, so an exploiter can report any position. The server measures how
-- far a player moved against what the WalkSpeed allows (plus a saved-up burst for lag) and puts the character
-- back when it is more. Server-side moves announce themselves with Allow. Numbers: GameConfig.MoveGuard.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MoveSpeed = require(ServerScriptService.Systems.MoveSpeed)

local CONFIG = GameConfig.MoveGuard

type Track = {
	character: Model?,
	good: CFrame?, -- last accepted place
	flat: number, -- studs that may still be moved
	up: number,
	freeUntil: number, -- os.clock
	strikes: number,
	warnedAt: number,
}

local tracks: { [Player]: Track } = {}

local MoveGuard = {}

local function trackOf(player: Player): Track
	local track = tracks[player]
	if not track then
		track = {
			flat = CONFIG.MinBurst,
			up = CONFIG.UpBurst,
			freeUntil = os.clock() + CONFIG.GraceSeconds,
			strikes = 0,
			warnedAt = 0,
		}
		tracks[player] = track
	end
	return track
end

-- The server is about to move this player: accept every position for a moment.
function MoveGuard.Allow(player: Player?, seconds: number?)
	if player and player.Parent then
		local track = trackOf(player)
		track.freeUntil = math.max(track.freeUntil, os.clock() + (seconds or CONFIG.GraceSeconds))
	end
end

-- A push (knockback) that may carry the player `studs` farther.
function MoveGuard.Bonus(player: Player, studs: number)
	trackOf(player).flat += studs
end

local function check(player: Player, dt: number, now: number)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if not character or not humanoid or not root or not root:IsA("BasePart") then
		return
	end
	local track = trackOf(player)
	if track.character ~= character then
		track.character = character
		track.good = nil
		track.freeUntil = math.max(track.freeUntil, now + CONFIG.GraceSeconds)
	end
	local here = root.Position
	local broken = here.X ~= here.X or here.Y ~= here.Y or here.Z ~= here.Z
	-- Carried, lying down, dead or held in place by the server: not walking by itself.
	if root.Anchored or humanoid.Health <= 0 or player:GetAttribute("Downed") == true then
		track.freeUntil = math.max(track.freeUntil, now + 1)
	end
	local good = track.good
	if not good or now < track.freeUntil then
		if not broken then
			track.good = root.CFrame
		end
		return
	end
	local speed = MoveSpeed.GetSpeed(player.UserId) * CONFIG.SpeedTolerance + CONFIG.SpeedSlack
	local burst = math.max(CONFIG.MinBurst, speed * CONFIG.BurstSeconds)
	if track.flat < burst then
		track.flat = math.min(burst, track.flat + speed * dt)
	else
		track.flat = math.max(burst, track.flat - speed * dt) -- an unused push runs out
	end
	track.up = math.min(CONFIG.UpBurst, track.up + CONFIG.UpPerSecond * dt)
	local delta = here - good.Position
	local moved = Vector3.new(delta.X, 0, delta.Z).Magnitude
	local rise = math.max(0, delta.Y)
	if not broken and moved <= track.flat and rise <= track.up then
		track.flat -= moved
		track.up -= rise
		track.good = root.CFrame
		return
	end
	character:PivotTo(good)
	root.AssemblyLinearVelocity = Vector3.zero
	track.strikes += 1
	if now - track.warnedAt > 5 then
		track.warnedAt = now
		warn(
			`[MoveGuard] {player.Name} ({player.UserId}) moved {math.floor(moved)} studs, rose {math.floor(rise)}: put back ({track.strikes}x)`
		)
	end
end

if CONFIG.Enabled then
	RunService.Heartbeat:Connect(function(dt: number)
		local now = os.clock()
		for _, player in Players:GetPlayers() do
			check(player, dt, now)
		end
	end)
end
Players.PlayerRemoving:Connect(function(player: Player)
	tracks[player] = nil
end)

return MoveGuard
