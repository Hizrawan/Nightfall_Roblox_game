--!strict
-- Tunable gameplay values (GDD Bab 24.1). No balancing numbers in service logic.
-- NOTE: replicated to clients -- nothing secret here, and the server never
-- trusts a client-reported value from this file. All durations are seconds.
-- Values marked PROPOSED in the GDD are tuned by playtest.

local MINUTE = 60

local function deepFreeze<T>(value: T): T
	if type(value) == "table" then
		for _, child in value :: any do
			deepFreeze(child)
		end
		table.freeze(value :: any)
	end
	return value
end

local GameConfig = {
	World = {
		DefaultIslandId = "Island01", -- every location record carries an IslandId (GDD Bab 3)
	},

	Session = {
		MinDuration = 90 * MINUTE,
		MaxDuration = 120 * MINUTE, -- placeholder end condition until Flee/CTF/Surrender land
		EndingDuration = 30, -- seconds between Ending and Wipe (placeholder, not in GDD)
	},

	Lobby = {
		MinPlayers = 4, -- PROPOSED (GDD Bab 5.2): countdown starts at this many players
		CountdownDuration = 60, -- placeholder, seconds
		MaxWait = 5 * MINUTE, -- placeholder: start anyway once anyone has waited this long
	},

	LateJoin = {
		LastDay = 1, -- PROPOSED: Solo late join allowed until Night 1 ends (during day 1)
	},

	-- Studio-only conveniences; the server ignores these outside Studio.
	Dev = {
		MinPlayers = 1,
		LobbyCountdown = 15, -- seconds to pick Solo/Team when testing alone
		SessionDuration = 30 * MINUTE, -- short session for testing (GDD Bab 23.4)
	},

	Phases = {
		-- Order of the cycle: Day -> NightPreparation -> RaidActive -> NightEnding
		Order = { "Day", "NightPreparation", "RaidActive", "NightEnding" },
		Day = { Duration = 11 * MINUTE, MinDuration = 30 }, -- 10-12 min
		NightPreparation = { Duration = 2 * MINUTE, MinDuration = 10 },
		RaidActive = { Duration = 8 * MINUTE, MinDuration = 10 },
		NightEnding = { Duration = 2 * MINUTE, MinDuration = 10 },
	},

	-- Visual only. Gameplay decisions use server timers, never ClockTime (GDD Bab 10.1).
	Visual = {
		ClockTime = {
			Day = { From = 6, To = 18 },
			NightPreparation = { From = 18, To = 20 },
			RaidActive = { From = 20, To = 4 },
			NightEnding = { From = 4, To = 6 },
		},
	},

	Resources = {
		Respawn = { Min = 3 * MINUTE, Max = 7 * MINUTE }, -- plus jitter
	},

	Social = {
		TeamCapacity = 4,
		MaxTeams = 12, -- placeholder cap on simultaneous Permanent Teams per server
		TeamNameMinLength = 3,
		TeamNameMaxLength = 20,
		AllianceCapacity = 4,
		AllianceMinMembers = 2,
		AllianceInviteExpiry = 30, -- PROPOSED
		AllianceDisconnectGrace = 3 * MINUTE, -- PROPOSED
		FriendlyFire = { Team = false, Alliance = true }, -- PROPOSED
	},

	Combat = {
		KillCreditWindow = 15,
	},

	Loot = {
		BagDespawn = 5 * MINUTE,
	},

	Spawn = {
		RespawnTimer = { Min = 5, Max = 15 }, -- grows gradually
		MinGroupDistance = 150, -- PROPOSED (GDD Bab 5.3), best-effort on the beach arc
		MemberSpawnRadius = 10, -- team members spawn within this radius of their zone centre
	},

	Extraction = {
		SoloDuration = 6 * MINUTE,
		GroupDuration = 4 * MINUTE,
	},
}

return deepFreeze(GameConfig)
