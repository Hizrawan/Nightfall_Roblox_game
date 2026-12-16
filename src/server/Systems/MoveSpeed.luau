--!strict
-- MoveSpeed: the single place that writes Humanoid.WalkSpeed. Several systems change how fast a
-- player moves (the CTF flag carrier penalty, the sprint from MovementService), and whoever
-- writes last must not erase the other's rule, so nobody writes WalkSpeed directly: they set a
-- keyed modifier here and the final speed is
--
--     BaseWalkSpeed * product(every modifier)
--
-- Modifiers are keyed by UserId (not by Player) so they survive a character respawn; MovementService
-- re-applies them on CharacterAdded through MoveSpeed.Apply. Systems never require each other for
-- speed: they only touch their own key.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local CONFIG = GameConfig.Movement

local modifiers: { [number]: { [string]: number } } = {}

local MoveSpeed = {}

-- Speed with no modifiers at all (16 studs/s, the Roblox default).
function MoveSpeed.GetBase(): number
	return CONFIG.BaseWalkSpeed
end

-- The speed a player would have right now, without touching the Humanoid.
function MoveSpeed.GetSpeed(userId: number): number
	local list = modifiers[userId]
	local speed = CONFIG.BaseWalkSpeed
	if list then
		for _, multiplier in list do
			speed *= multiplier
		end
	end
	return speed
end

-- Set (or with a nil/<=0 multiplier, remove) one modifier and write the result to the character.
-- Safe to call before the character exists: the value is kept and applied on the next Apply.
function MoveSpeed.SetModifier(player: Player, key: string, multiplier: number?)
	local userId = player.UserId
	local list = modifiers[userId]
	if not list then
		list = {}
		modifiers[userId] = list
	end
	if multiplier and multiplier > 0 and multiplier ~= 1 then
		list[key] = multiplier
	else
		list[key] = nil
	end
	MoveSpeed.Apply(player)
end

function MoveSpeed.HasModifier(player: Player, key: string): boolean
	local list = modifiers[player.UserId]
	return list ~= nil and list[key] ~= nil
end

-- Write the computed speed onto the living character, if there is one.
function MoveSpeed.Apply(player: Player)
	local character = player.Character
	if not character then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	humanoid.WalkSpeed = MoveSpeed.GetSpeed(player.UserId)
end

-- Drop every modifier (used on disconnect and when a session wipes speed rules).
function MoveSpeed.Clear(player: Player)
	modifiers[player.UserId] = nil
	MoveSpeed.Apply(player)
end

-- Re-apply after a respawn, and keep doing so for the rest of the visit.
function MoveSpeed.Bind(player: Player)
	MoveSpeed.Apply(player)
	player.CharacterAdded:Connect(function()
		-- The new Humanoid starts at the engine default; put our computed speed back at once.
		MoveSpeed.Apply(player)
		task.defer(function()
			MoveSpeed.Apply(player)
		end)
	end)
end

Players.PlayerRemoving:Connect(function(player: Player)
	modifiers[player.UserId] = nil
end)

return MoveSpeed
