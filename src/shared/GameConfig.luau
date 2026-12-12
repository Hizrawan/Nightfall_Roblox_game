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
		MinPlayers = 4, -- PROPOSED (GDD Bab 5.2): the Start button needs this many players
		CountdownDuration = 30, -- seconds between pressing Start and the teleport
	},

	LateJoin = {
		LastDay = 1, -- PROPOSED: Solo late join allowed until Night 1 ends (during day 1)
	},

	-- Studio-only conveniences; the server ignores these outside Studio.
	Dev = {
		MinPlayers = 1,
		LobbyCountdown = 30, -- seconds between Start and teleport; lower it for quick tests
		SessionDuration = 30 * MINUTE, -- short session for testing (GDD Bab 23.4)
		GrantStarterTools = true, -- Axe + Pickaxe on spawn until crafting (M5) exists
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

	Inventory = {
		BagSlots = 20, -- GDD Bab 6.4, PROPOSED
		HotbarSlots = 5,
	},

	-- Per-node tables (drops, tiers, zone counts) live in ResourceConfig.
	Resources = {
		Respawn = { Min = 3 * MINUTE, Max = 7 * MINUTE }, -- clamp for the jittered node timer
		RespawnJitter = 0.2, -- +/- fraction applied to each node's base respawn time
		GatherCooldown = 0.5, -- seconds between accepted gathers per player
		MaxGatherDistance = 12, -- studs, server-checked (prompt range is a little smaller)
		PromptDistance = 9, -- ProximityPrompt activation range
		PromptHoldDuration = 0.3, -- swing time, seconds
		MinNodeSpacing = 8, -- studs between nodes
		SpawnZoneClearance = 25, -- studs kept free around beach SpawnZone parts
		-- Anti-farm soft cap (GDD 6.3): above PerMinute items in a minute, yield is scaled down
		-- (never below 1 item per hit).
		SoftCap = { PerMinute = 60, OverCapMultiplier = 0.25 },
		RateLimit = { Max = 8, Window = 5 }, -- gather triggers per player per window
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
		-- Where groups appear when the session starts: "GatheringPoint" (the safe zone inside
		-- the world, spread on a ring) or "Beach" (the SpawnZone arc, GDD Bab 5.3).
		InitialMode = "GatheringPoint",
		GatheringRingRadius = 34, -- studs from the zone centre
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
