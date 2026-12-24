--!strict
-- LobbyPick: which lobby server a player goes back to. Pure, tested by tests/run.luau.
-- Most friends first; without friends anywhere (or a tie) the lobby with the most players. Full lobbies are skipped.

export type Lobby = { id: string, players: { number }, max: number }

local LobbyPick = {}

function LobbyPick.Best(lobbies: { Lobby }, friends: { [number]: boolean }): string?
	local best: string? = nil
	local bestFriends, bestCount = -1, -1
	for _, lobby in lobbies do
		local count = #lobby.players
		if count >= lobby.max then
			continue
		end
		local known = 0
		for _, userId in lobby.players do
			if friends[userId] then
				known += 1
			end
		end
		if known > bestFriends or (known == bestFriends and count > bestCount) then
			best, bestFriends, bestCount = lobby.id, known, count
		end
	end
	return best
end

return LobbyPick
