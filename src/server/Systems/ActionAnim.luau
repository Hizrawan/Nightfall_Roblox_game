--!strict
-- ActionAnim (server helper): sends presentation-only action animation events to the clients nearby
-- (GDD Phase 3 P3.8: animation is presentation; the server still decides every outcome). Services
-- call it only after their own server checks have passed, so a client can never trigger an
-- animation for an action the server refused. The single ActionAnimation remote carries player
-- and monster events as ids + action name; CombatService attacks keep using SwingAnimation.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local Nearby = require(script.Parent.Nearby)

local RANGE = GameConfig.EventRange

export type PlayerExtra = {
	weaponId: string?,
	nodeType: string?,
	duration: number?,
	targetUserId: number?,
}

local ActionAnim = {}

local remote: RemoteEvent? = nil

local function getRemote(): RemoteEvent
	local current = remote
	if current == nil then
		current = Remotes.get("ActionAnimation")
		remote = current
	end
	return current
end

-- One animation for a player, seen by the players around them.
function ActionAnim.Player(player: Player, action: string, extra: PlayerExtra?)
	local character = player.Character
	if not character then
		return -- nothing to animate
	end
	Nearby.Fire(
		getRemote(),
		character:GetPivot().Position,
		RANGE.Action,
		{
			action = action,
			userId = player.UserId,
			weaponId = if extra then extra.weaponId else nil,
			nodeType = if extra then extra.nodeType else nil,
			duration = if extra then extra.duration else nil,
			targetUserId = if extra then extra.targetUserId else nil,
		} :: Types.ActionAnimationPayload
	)
end

-- One animation for a monster (resolved on the client through the model's MonsterId attribute).
function ActionAnim.Monster(monsterId: number, action: string, position: Vector3, boss: boolean?)
	Nearby.Fire(
		getRemote(),
		position,
		if boss then RANGE.Boss else RANGE.Action,
		{
			action = action,
			monsterId = monsterId,
		} :: Types.ActionAnimationPayload
	)
end

-- Forgets the cached remote (tests / simulated servers that swap the Remotes module).
function ActionAnim.Reset()
	remote = nil
end

return ActionAnim
