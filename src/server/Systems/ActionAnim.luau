--!strict
-- ActionAnim (server helper): broadcasts presentation-only action animation events to clients
-- (GDD Phase 3 P3.8: animation is presentation; the server still decides every outcome). Services
-- call it only after their own server checks have passed, so a client can never trigger an
-- animation for an action the server refused. The single ActionAnimation remote carries player
-- and monster events as ids + action name; CombatService attacks keep using SwingAnimation.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)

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

-- One animation for a player, seen by everybody (participants and nearby onlookers).
function ActionAnim.Player(player: Player, action: string, extra: PlayerExtra?)
	getRemote():FireAllClients({
		action = action,
		userId = player.UserId,
		weaponId = if extra then extra.weaponId else nil,
		nodeType = if extra then extra.nodeType else nil,
		duration = if extra then extra.duration else nil,
		targetUserId = if extra then extra.targetUserId else nil,
	} :: Types.ActionAnimationPayload)
end

-- One animation for a monster (resolved on the client through the model's MonsterId attribute).
function ActionAnim.Monster(monsterId: number, action: string)
	getRemote():FireAllClients({
		action = action,
		monsterId = monsterId,
	} :: Types.ActionAnimationPayload)
end

-- Forgets the cached remote (tests / simulated servers that swap the Remotes module).
function ActionAnim.Reset()
	remote = nil
end

return ActionAnim
