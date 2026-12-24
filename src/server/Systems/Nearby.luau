--!strict
-- Nearby: sends a presentation-only event (swing, arrow, animation, node hit) to the players around it instead of to
-- the whole island. Never use it for something every client has to know: whoever is far away does not hear of it, also not
-- later. Events that END something a client is still showing go to the players who saw it start (see `Fire`'s result).

local Players = game:GetService("Players")

local Nearby = {}

-- Everybody whose character is within `radius` of `position`. Players without a character are included: we
-- can not tell where they look.
function Nearby.Players(position: Vector3, radius: number): { Player }
	local list: { Player } = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if not character or (character:GetPivot().Position - position).Magnitude <= radius then
			table.insert(list, player)
		end
	end
	return list
end

-- Sends to those players and returns them.
function Nearby.Fire(remote: RemoteEvent, position: Vector3, radius: number, ...: any): { Player }
	local list = Nearby.Players(position, radius)
	Nearby.FireTo(remote, list, ...)
	return list
end

-- The same event to a list from before; players who left meanwhile are skipped.
function Nearby.FireTo(remote: RemoteEvent, list: { Player }, ...: any)
	for _, player in list do
		if player.Parent == Players then
			remote:FireClient(player, ...)
		end
	end
end

return Nearby
