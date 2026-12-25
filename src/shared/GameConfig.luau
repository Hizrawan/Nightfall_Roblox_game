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
		DistrictPickSeconds = 25, -- time the team leaders have to choose a district
		AfterEscapeSeconds = 6, -- the winners see their victory before the session closes
		EndingDuration = 30, -- seconds between Ending and Wipe (placeholder, not in GDD)
	},

	Lobby = {
		MinPlayers = 1, -- DECIDED: allow a solo player to start (GDD Bab 5.2)
		WaitForPlayers = 24, -- the wait option starts by itself when this many stand in the start box (= District.MaxPlayers)
		ImmediateCountdownDuration = 10, -- short countdown after choosing immediate start
		CountdownDuration = 30, -- wait-mode countdown after the required players gather
	},

	-- Solo Mode: the second circle in the lobby. One player alone on the island (Systems/MatchMode). All PROPOSED.
	SoloMode = {
		BoatAfterNights = 3, -- the boat can be built once this many nights are over
		MonsterPowerPerNight = 0.15, -- night monsters: +15% HP and damage for every night after the first
		MaxMonsterPower = 2.5,
		RewardMultiplier = 0.6, -- Coins and XP of the capped sources (Rewards.Sources), and of the session cap
	},

	LateJoin = {
		LastDay = 1, -- match servers only: a player of the roster who arrives late still gets a district until this day
		-- Nobody else can enter a running match: new players stay in a lobby server (Systems/MatchServer).
	},

	-- M19: shown in the server log at boot and in Telemetry; bump on every publish (see docs/RELEASE_CHECKLIST.md).
	Release = {
		Version = "0.1.0",
		Channel = "private-beta", -- "private-beta" | "public-alpha" | "live"
	},

	-- Lobby servers and match servers (Systems/MatchServer). Public servers are lobbies; every match runs in its own
	-- reserved server of the same place. Studio and private servers have no match server: the match runs in place.
	MatchServer = {
		Enabled = true,
		ArriveSeconds = 30, -- the match server waits this long for everybody on the roster
		RosterSeconds = 3 * 60 * MINUTE, -- how long the roster is kept (MemoryStore)
		RejoinSeconds = 180, -- a player who dropped out can return this long after the last refresh
		RejoinRefreshSeconds = 60,
		DefeatReturnSeconds = 12, -- a team that lost goes back to a lobby after this
		TeleportAttempts = 5,
		LobbyListSeconds = 20, -- how often a lobby server lists itself for players who come back
	},

	-- Speed / teleport check (Systems/MoveGuard). Movement is simulated by the client, so the server measures it.
	MoveGuard = {
		Enabled = true,
		SpeedTolerance = 1.2, -- allowed speed = WalkSpeed * this + SpeedSlack
		SpeedSlack = 3,
		BurstSeconds = 2.5, -- movement saved up for a lagging connection
		MinBurst = 40, -- studs
		UpPerSecond = 30,
		UpBurst = 45,
		GraceSeconds = 3, -- after the server itself moved the player
	},

	-- Studio-only conveniences; the server ignores these outside Studio.
	Dev = {
		TestMatchServers = false, -- Studio only: true = playtests teleport to a match server too (it loads the last SAVED version of the place)
		CosmeticsMemoryOnly = false, -- Studio only: fresh never-saved cosmetics when the store is unreachable (like ProgressionMemoryOnly)
		MinPlayers = 1,
		LobbyCountdown = 30, -- seconds between Start and teleport; lower it for quick tests
		GrantStarterTools = false, -- superseded by GameConfig.StarterKit (granted to every player); keep false to avoid duplicates
		GrantStarterMaterials = true, -- test materials so the whole recipe list can be crafted
		StarterMaterials = { Wood = 60, Stone = 30, Fiber = 20, Scrap = 24, Hide = 8 }, -- enough for a few Lv3 things
		SurvivalTimeScale = 1, -- multiplies survival decay speed; 20 = empty in under 2 minutes
		GrantSurvivalSupplies = true, -- some Food and Water on spawn so eating can be tested
		GrantBuildingMaterials = true, -- extra raw materials so a small house can be built right away (M7)
		BuildingMaterials = { Wood = 120, Stone = 40, Fiber = 30 },
		MonsterScale = 1, -- multiplies the wanted monster/wildlife population (budget still caps it)
		ProgressionMemoryOnly = false, -- L1: if the DataStore load fails, play with fresh in-memory data that is NEVER saved
		StudioAdmin = true, -- L10: in Studio every player may open the admin panel (AdminList is still the only list in a live server)
	},

	Phases = {
		-- Order of the cycle: Day -> NightPreparation -> RaidActive -> NightEnding
		-- GDD Bab 10 [DECIDED]: Day 1,5 min, malam 3 min total (0,5 + 2 + 0,5),
		-- one full cycle ~= 4,5 min => ~20-27 nights per 90-120 min session.
		Order = { "Day", "NightPreparation", "RaidActive", "NightEnding" },
		Day = { Duration = 1.5 * MINUTE, MinDuration = 30 },
		NightPreparation = { Duration = 0.5 * MINUTE, MinDuration = 10 },
		RaidActive = { Duration = 2 * MINUTE, MinDuration = 10 },
		NightEnding = { Duration = 0.5 * MINUTE, MinDuration = 10 },
	},

	-- Visual only. Gameplay decisions use server timers, never ClockTime (GDD Bab 10.1).
	-- How far (studs) presentation-only events travel. Sounds stop at 90 (boss: 350), see Controllers/WorldSound.
	EventRange = {
		Action = 250, -- swings, animations, node hits, turret shots
		Shot = 350, -- arrows: from the bow, they fly up to 160 studs
		Boss = 450,
	},

	Visual = {
		LobbyClockTime = 9.25, -- Lighting reset when the session is not running (sun on the front of the dragon gate)
		-- Lobby music, played in this order (Creator Store, APM; free). Volume 0 turns it off.
		LobbyMusic = {
			"rbxassetid://1836710096",
			"rbxassetid://1842008726",
			"rbxassetid://1839431807",
		},
		LobbyMusicVolume = 0.35,
		-- Shadows of trees, rocks and other nodes (thousands of parts, redrawn for every shadow layer).
		Shadows = {
			MinPartSize = 8, -- smaller extra parts of a node cast none; its main part always does
			TouchDistance = 100, -- phones and tablets: nodes further from the camera cast none
		},
		-- Moonlight on the island: by night these replace the Lighting values of the place, so that players and monsters
		-- can be seen under the trees. Dusk and Dawn are clock hours during which the light changes.
		Night = {
			Ambient = { 96, 108, 150 }, -- RGB as plain numbers: the Lune tests read this file
			OutdoorAmbient = { 110, 126, 176 },
			ExposureCompensation = 0.35,
			Dusk = { From = 17.5, To = 18.75 },
			Dawn = { From = 5, To = 6.5 },
		},
		ClockTime = {
			Day = { From = 6, To = 18 },
			NightPreparation = { From = 18, To = 20 },
			RaidActive = { From = 20, To = 4 },
			NightEnding = { From = 4, To = 6 },
		},
	},

	-- Overhead health bars (client presentation only, WorldHealthUI). All PROPOSED.
	HealthBars = {
		NodeMaxDistance = 70, -- studs a resource node bar can be seen from
		NodeAimDistance = 45, -- cursor hover ray length that reveals a node bar
		NodeBarHeight = 8, -- studs above the ground (clear of the striking player's own bar)
		NodeBarForward = 6, -- studs toward the camera, so the trunk or boulder does not cover the bar
		NodeNearDistance = 14, -- node bars also appear when the node is this close in front
		NodeNearDot = 0.5, -- how much in front of the camera the node has to be (dot of look)
		MonsterMaxDistance = 75,
		PlayerMaxDistance = 90,
	},

	Inventory = {
		BagSlots = 20, -- GDD Bab 6.4, PROPOSED
		HotbarSlots = 5,
	},

	-- Movement (GDD Phase 3 Bab P3.6 [PROPOSED]): hold Shift to sprint, paid for with stamina.
	-- Server-authoritative: the client only sends the intent (SprintRequest), the server owns
	-- the stamina counter, the WalkSpeed and the Player attributes `Stamina` / `Sprinting`.
	Movement = {
		BaseWalkSpeed = 16, -- Humanoid default; every speed modifier multiplies this
		SprintMultiplier = 1.6,
		Stamina = {
			Max = 100,
			DrainPerSecond = 14, -- only while sprinting AND moving
			RegenPerSecond = 14,
			RegenDelay = 1.2, -- seconds after releasing sprint before it regenerates
			MinToStart = 12, -- stamina needed to start sprinting (an empty bar cannot start)
		},
		TickRate = 0.25, -- seconds between server stamina updates
		RateLimit = { Max = 12, Window = 5 }, -- SprintRequest calls per player per window
	},

	Interaction = {
		PromptGap = 0.6, -- studs between the top of a model and its E button (Systems/PromptAnchor)
		PromptLift = 40, -- pixels: half the button, so its lower edge sits on that point at any distance
	},

	-- Per-node tables (drops, tiers, zone counts) live in ResourceConfig.
	Resources = {
		Respawn = { Min = 3 * MINUTE, Max = 7 * MINUTE }, -- clamp for the jittered node timer
		RespawnJitter = 0.2, -- +/- fraction applied to each node's base respawn time
		GatherCooldown = 0.5, -- seconds between accepted gathers per player
		MaxGatherDistance = 11, -- studs (horizontal) from the character to a node the server accepts
		MaxGatherHeight = 8, -- studs vertical tolerance between character and node pivot
		GatherArcDegrees = 70, -- cone the player has to aim at a node for the swing to gather it
		DepletedTransparency = 1, -- broken nodes are fully hidden until respawn
		-- Wood (trees) and Stone (rocks) leave a physical loot drop on the ground: it must be
		-- collected (ProximityPrompt) before the items enter the bag. Other resource nodes
		-- still grant their yield straight to the bag, with no health bar.
		-- Creator Store sound effects (Pro Sound Effects) by role, played by ResourceController.
		Sounds = {
			Chop = "rbxassetid://9120950231",
			Mine = "rbxassetid://9118629291",
			Ring = "rbxassetid://9116651688",
			TreeFall = "rbxassetid://9120957463",
			RockBreak = "rbxassetid://9118588165",
			Rustle = "rbxassetid://9114518077",
			Metal = "rbxassetid://9125781406",
			Water = "rbxassetid://9119678270",
		},
		DropPickupDistance = 10, -- studs from the character to the drop the server accepts
		DropLifetime = 180, -- seconds before an uncollected drop despawns
		DropRateLimit = { Max = 8, Window = 2 }, -- pickup triggers per player per window
		MinNodeSpacing = 8, -- studs between nodes
		-- Anti-farm soft cap (GDD 6.3): above PerMinute items in a minute, yield is scaled down
		-- (never below 1 item per hit).
		SoftCap = { PerMinute = 120, OverCapMultiplier = 0.25 }, -- iron tools reach 60 in half a minute
		RateLimit = { Max = 8, Window = 5 }, -- gather triggers per player per window
	},

	-- Crafting (GDD Bab 6.5). Recipes themselves live in RecipeConfig.
	Crafting = {
		StationHealth = { Campfire = 120, Workbench = 220 }, -- destroyable during Raid Active, like buildings
		StationRange = 12, -- studs from the player to a crafting table, server-checked
		PromptRange = 9, -- studs at which the table shows its E button
		HomeDistance = 13, -- studs from the flag to the table every team starts with
		TimeScale = 1, -- multiplies every recipe time; 0 = instant (handy for testing)
		RateLimit = { Max = 5, Window = 2 }, -- craft requests per player per window
		-- Temporary placement until BuildingService (M7) takes over: Campfire / Workbench go on
		-- the ground in front of the player, never in safe or no-build zones.
		MaxStationsPerPlayer = 6,
		PlaceDistance = 6, -- studs in front of the player
		StationSpacing = 5, -- minimum studs between two stations
		MaxPlaceHeightDelta = 10, -- studs: the ground must be this close in height to the player
	},

	-- Base claiming (GDD Bab 9.1). All values PROPOSED (GDD P-07).
	Bases = {
		ClaimRadius = 60, -- studs from the flag; building (M7) is only allowed inside
		DefaultMemberLevel = "Builder", -- level teammates get when the base is claimed
	},

	-- Building (GDD Bab 9.2-9.3, 12.3). Piece costs and HP live in BuildingConfig. All PROPOSED.
	Building = {
		GridSize = 8, -- studs per cell (GDD 9.3)
		MaxPiecesPerBase = 400, -- GDD 9.3
		BuildReach = 40, -- studs from the character to the piece centre, server-checked
		DoorReach = 14, -- studs from the character to a door when toggling it
		FoundationThickness = 3, -- slab depth: hides ground that dips below the top surface
		FoundationRise = 0.6, -- studs the slab top sits above the highest ground sample
		MaxFoundationSpread = 2.5, -- tallest minus lowest ground sample under one foundation
		MaxStepHeight = 2, -- height difference allowed between neighbouring foundations
		ObstacleClearance = 1, -- studs kept free between a foundation cell and resource nodes / stations
		WallHeight = 8, -- one storey; also the vertical spacing between grid layers (P3.5)
		WallThickness = 0.8,
		RoofThickness = 0.8,
		FloorThickness = 0.8, -- upper floor deck (under the walk surface)
		MaxLayers = 4, -- floor levels 0..3 (P3.5); stairs go up to MaxLayers-1
		MaxVerticalReach = 16, -- studs above/below the target floor level a builder may place
		DoorWidth = 4,
		DoorHeight = 7,
		RefundFraction = 0.5, -- share of the cost returned when a Builder demolishes a piece
		ReleaseDecayFraction = 0.25, -- GDD 8.5: HP lost (of max HP) when a base is Released
		MeleeStructureMultiplier = 0.3, -- GDD 12.3: melee damage against structures (used by combat, M9/M11)
		DamageNoticeInterval = 4, -- seconds between "your base is under attack" notices per base
		PlaceRateLimit = { Max = 16, Window = 2 }, -- holding the button keeps placing (HoldInterval)
		SnapDistance = 5, -- studs from the pointer in which the ghost looks for a spot that fits
		HoldSnapDistance = 1.5, -- the same while the button is held: only what the pointer really touches
		HoldDelay = 0.35, -- seconds the button is held before it starts to repeat
		HoldInterval = 0.16, -- seconds between two pieces while it is held
		DemolishRateLimit = { Max = 6, Window = 3 },
		DoorRateLimit = { Max = 6, Window = 3 },
	},

	-- Base defense pieces (Phase 3 P3.5: SpikeTrap, Turret, TorchPost). All PROPOSED.
	Defense = {
		TickSeconds = 0.2,
		Turret = {
			Range = 42, -- studs from the turret centre to a hostile monster
			Damage = 14, -- per shot, [PROPOSED]
			Cooldown = 0.9, -- seconds between shots
			MaxAmmo = 24, -- arrows the turret holds
			AmmoItem = "Arrow",
			StartAmmo = 0, -- loaded from the builder's bag through the prompt
			ActiveOnlyDuringRaid = true, -- GDD P3.5 recommendation: only hostile monsters during Raid Active
			MuzzleHeight = 4.2, -- studs above the turret base pivot
			AimFollow = 0.6, -- share of the remaining yaw error the head turns per tick
			LoadReach = 14, -- studs from the character to load arrows
			LoadRateLimit = { Max = 4, Window = 2 },
		},
		Trap = {
			Radius = 4.6, -- studs around the trap centre (one cell)
			VerticalTolerance = 4.5, -- only monsters on the trap's own floor trigger it
			Damage = 12, -- per trigger, [PROPOSED]
			Cooldown = 1.4, -- seconds between triggers
		},
		Torch = {
			LightRange = 22, -- matches the campfire light Monsters avoid
			LightBrightness = 2,
		},
	},

	-- Survival stats (GDD Bab 6.1). Decay intervals are the GDD starting values; restore,
	-- damage and regen numbers are PROPOSED (the GDD gives none) and tuned by playtest.
	Survival = {
		MaxHunger = 100,
		MaxThirst = 100,
		HungerSecondsPerPoint = 20,
		ThirstSecondsPerPoint = 15,
		TickSeconds = 1,
		DamageInterval = 5, -- seconds between damage ticks while a stat is at 0
		StarveDamage = 2,
		DehydrateDamage = 3,
		RegenThreshold = 0.5, -- both stats must be above this share of max
		RegenPerSecond = 0.5, -- health per second
		RespawnValue = 50, -- hunger and thirst after a death (M9 may revisit)
		FoodRestore = 20,
		WaterRestore = 25,
		BandageHeal = 25, -- health per bandage [PROPOSED]
		BandageRange = 10, -- studs, to bandage a teammate (L12 Medic)
		RateLimit = { Max = 4, Window = 2 }, -- consume requests per player per window
	},

	Social = {
		TeamCapacity = 4,
		MaxPlayers = 24, -- per match and in the start circle; the server size of the experience may be bigger (a lobby)
		MaxGroups = 12, -- teams and solo players together: one per district
		TeamNameMinLength = 3,
		TeamNameMaxLength = 20,
		FriendlyFire = { Team = false, Alliance = false },
	},

	Combat = {
		KillCreditWindow = 15,
		MonsterDeathWindow = 5, -- a monster hit this recently counts as the cause of death
		CombatTagDuration = 30, -- logging out while tagged still drops loot (GDD 12.2)
		RespawnProtection = 10, -- ends early when the player attacks
		AttackArcDegrees = 100,
		-- Hit forgiveness (fixes "kelihatan kena tapi tidak masuk"): the server sees the attacker
		-- slightly behind the client, and a target keeps moving during the wind-up. Both values
		-- only ever widen a hit, never create one out of nothing. PROPOSED, tune by playtest.
		RangeTolerance = 2.5, -- studs added to every melee range / ray length check
		-- Highest step up / down a melee swing reaches (one storey is Building.WallHeight = 8), so a
		-- swing on the second floor misses whoever stands below. Stairs and slopes stay hittable.
		MeleeVerticalReach = 4.5,
		ArcToleranceDegrees = 45, -- extra cone used only when the aimed direction found nothing
		AimOriginHeight = 1.4, -- studs above the root: where a ranged shot leaves the character
		RespawnMinEnemyDistance = 80, -- from the killer and every hostile player (GDD 12.2)
		RespawnCandidates = 16, -- random points tried when picking a respawn spot
		RateLimit = { Max = 8, Window = 2 }, -- attack / bow draw / bow cancel requests per player per window
		-- Light melee combo: clicking inside ComboWindow advances 1 -> 2 -> 3, then wraps.
		ComboWindow = 1.05, -- seconds allowed between chained light attacks
		ComboMultipliers = { 1, 1.06, 1.35 }, -- damage multiplier per combo step
		ComboKnockback = { 5, 6, 13 }, -- horizontal impulse applied to a struck player
		ComboStagger = { 0.1, 0.12, 0.28 }, -- seconds the struck player cannot start a swing
		-- Heavy attack (right click / held input): slower, wider, hits harder and staggers.
		HeavyMultiplier = 1.9,
		HeavyCooldown = 1.2,
		HeavyRangeMultiplier = 1.12,
		HeavyArcAddDegrees = 22,
		HeavyKnockback = 20,
		HeavyStagger = 0.45,
		-- Charged bow (HuntingBow): hold to draw, release to fire. Values PROPOSED.
		Bow = {
			MinDrawSeconds = 0.25, -- a shorter tap is held by the client until this long, then fired
			FullDrawSeconds = 0.8, -- charge reaches 1 here
			MaxDrawSeconds = 2.5, -- holding longer just stays at full charge
			MinDamageMultiplier = 0.55,
			MaxDamageMultiplier = 1.35,
			MinRangeMultiplier = 0.72,
			MaxRangeMultiplier = 1.15,
			MinSpeed = 110, -- studs/s at zero charge
			MaxSpeed = 210,
			Gravity = 45, -- studs/s^2 on the arrow; the launch angle already aims the arc at the crosshair
			HitRadius = 0.7, -- arrow thickness against players and monsters (forgiveness)
			MaxFlightSeconds = 3,
			MinSpreadDegrees = 0.15, -- at full draw
			MaxSpreadDegrees = 3.5, -- barely drawn
			MoveSpeedMultiplier = 0.55, -- MoveSpeed modifier while drawing
		},
	},

	-- Monsters and wildlife (GDD Bab 11). Per-archetype stats live in MonsterConfig. All PROPOSED
	-- except the GDD 11.4 values (budget 30, max 4 per player in 120 studs, 10 Hz AI, spawn >= 60 studs
	-- out of sight, despawn beyond 300 studs).
	-- M11 raid (GDD Bab 12.3).
	Raid = {
		WarningLeadSeconds = 30, -- banner this long before Raid Active
		BreachDamage = { -- PROPOSED: per swing on a wall/door; archetypes not listed never breach
			FeralLynx = 8,
			Goblin = 6,
			AlphaBeast = 24,
			FireDragon = 24,
			EarthDragon = 24,
			WindDragon = 24,
			WaterDragon = 24,
		},
		BreachCooldown = 1.5,
		SiegeRadius = 90, -- a monster with nobody to hunt goes for a building this close
	},

	-- Down instead of dead (DownService). All PROPOSED.
	Down = {
		MedkitItemId = "MedicalSupply",
		ReviveSeconds = 4, -- hold time of a teammate
		CarrySeconds = 1,
		ReviveHealth = 0.5, -- share of max HP after a revive
		WipeSeconds = 90, -- nobody of the team standing for this long: the team loses
		-- A SOLO player who loses the connection while not down and not in a fight has this long to come back and stands up
		-- again (PROPOSED).
		SoloAwaySeconds = 180,
		AwayMonsterSeconds = 10, -- "in a fight" = this soon after a monster hit, or Combat.CombatTagDuration after a player
		PromptDistance = 9,
		CarrySpeed = 0.75, -- walk speed of the carrier
		CarryOffset = { X = 0.95, Y = 2.2, Z = 0.1, Yaw = 180 }, -- hips on the right shoulder (fits the clips)
		VoidY = -30, -- fell off the map: lies in the own district instead
		SoloFreeRevives = 1, -- free Revive Now per solo player per session; a team gets none (token or product below)
		ReviveProductId = 3751357119, -- Developer Product "Medkit (Revive Now)", also in the shop; 0 = not on sale
		RevivePrice = 15, -- default price of the product; players see their own price from Roblox (client RobuxPrices)
		RevivePriceBefore = 0, -- not shown any more: the price follows the Creator Dashboard
	},

	-- "Stuck?" in the match menu (UnstuckService). All PROPOSED.
	Unstuck = {
		WaitSeconds = 5, -- the player stays still this long first
		CooldownSeconds = 120,
		MoveTolerance = 6, -- studs; a stuck character may shake or slide a little
		MonsterSeconds = 10, -- not this soon after a monster hit (after a fight with players: Combat.CombatTagDuration)
		SpotAttempts = 12, -- random places in the base tried until one is free
		RateLimit = { Max = 4, Window = 5 },
	},

	-- The escape boat (ExtractionService): only the last team can build it. All PROPOSED.
	Extraction = {
		Cost = { Wood = 80, Fiber = 30, Scrap = 24, Hide = 6, Fuel = 4, NavigationDevice = 1 },
		BuildSeconds = 60,
		ZoneRadius = 50, -- studs around the post: members here pay together
		PostPosition = { 0, 9, 640 },
		BoatPosition = { 0, 1, 742 }, -- pivot of the boat (waterline), bow to +Z
		DeckHeight = 7, -- studs above the pivot where the passengers stand
		SailSeconds = 7,
		SailDistance = 170,
	},

	-- M14 Capture the Flag (GDD 13.2). Every number is PROPOSED except the existence of the carrier
	-- speed penalty (DECIDED). Flags can only be taken during Raid Active (P-13); P-14: one neutral
	-- Capture Point (zone "CapturePoint1" in WorldConfig) first, more later.
	CaptureFlag = {
		Enabled = true,
		CarrierSpeedMultiplier = 0.75, -- GDD: -25% movement for the carrier
		BaseWalkSpeed = 16, -- reference only: Systems/MoveSpeed owns WalkSpeed, this penalty multiplies it
		PickupDistance = 12, -- server check: flat distance from the flag
		PickupMaxHeight = 10, -- server check: vertical distance
		PromptDistance = 9,
		PromptHoldSeconds = 1.5,
		DefenderTouchRadius = 6, -- a defender this close to a dropped flag returns it at once
		ReturnSeconds = 60, -- a dropped flag goes home by itself after this long
		CaptureSeconds = 1.5, -- carrier must stay next to their own flag this long
		CaptureRadius = 14, -- studs around the carrier's own flag
		OutOfBoundsPadding = 40, -- beyond IslandRadius + this the flag returns home
		KillY = -40, -- below this height the flag returns home
		ReturnWhenCarrierInSafeZone = true, -- stops carriers hiding in the Gathering Point
		TriggerCooldown = 0.5, -- per player, between prompt activations
	},

	-- M16 permanent statistics (GDD 15.3). One DataStore key per player; the schema version
	-- lives in the saved data (PlayerStatsService migrates older shapes).
	-- M18: plain server log (GDD 24.3). One "[Telemetry] {json}" line per event.
	-- L10 moderation and admin tools (GDD Phase 2 Bab 12). The admin UserIds are NOT here: GameConfig is replicated to every
	-- client, so the list lives in the server-only module ServerScriptService/Systems/AdminList.luau. Report categories, ban
	-- reasons and ban durations are data in src/shared/ModerationConfig.luau.
	Moderation = {
		Enabled = true, -- false: reports are refused and the admin panel does nothing (existing Roblox bans stay)
		DataStoreName = "Moderation_v1", -- keys: State (leaderboard exclusions) and Log (reports + admin actions)
		Retries = 3,
		BackoffSeconds = 1,
		FlushTimeoutSeconds = 20, -- BindToClose waits this long for the log to be saved
		LogCap = 300, -- entries kept in the stored log (the oldest are dropped)
		PendingCap = 200, -- unsaved entries kept in memory while the store is down (the oldest are dropped)
		LogFlushSeconds = 20, -- reports are saved in one batch this often; admin actions are saved at once
		MemoryLogSize = 100, -- entries kept in memory per server, shown when the store can not be read
		LogCacheSeconds = 30, -- the stored log is re-read at most this often for the admin panel
		StateRetrySeconds = 60, -- a failed load of the exclusion list is retried this often
		LogViewRows = 40, -- rows the admin panel gets for one log request
		-- Player reports (Bab 12: categories, saved with UserId, SessionId and time). A report never punishes anybody by itself.
		ReportEnabled = true,
		ReportRateLimit = { Max = 4, Window = 10 }, -- ReportPlayer remote
		ReportCooldownSeconds = 20, -- per reporter, between two reports
		ReportMaxPerSession = 5, -- per reporter and session (lobby time counts as one more bucket)
		ReportAlertReporters = 3, -- this many DIFFERENT reporters on one target in one session -> one alert for the admins
		-- Admin panel (only accounts in AdminList can use any of it; everybody else is ignored silently).
		AdminRateLimit = { Max = 10, Window = 5 }, -- shared by every Admin* remote and RequestAdmin
		MaxAdminGrant = 1000, -- one admin grant / revoke, must stay <= Rewards.MaxSingleGrant
		BanAltAccounts = false, -- true: BanAsync also bans the account's detected alts (false = ExcludeAltAccounts)
	},

	Telemetry = {
		Enabled = true,
		SampleSeconds = 30,
	},

	-- L11 live-ops (GDD Phase 2 Bab 13). Events and tunables are data in LiveOpsConfig; the record in this DataStore
	-- (key ConfigKey) may add events and override the whitelisted numbers without a new publish.
	LiveOps = {
		Enabled = true,
		DataStoreName = "LiveOps_v1",
		ConfigKey = "Config",
		MessagingTopic = "NightfallLiveOps",
		RefreshSeconds = 300, -- how often the record is re-read (a publish on another server refreshes at once)
		Retries = 3,
		BackoffSeconds = 1,
		MaxMultiplier = 3, -- hard ceiling for any event, built-in or remote [PROPOSED]
		MaxEvents = 10, -- remote events accepted from the record
	},

	-- L11 metrics (GDD Phase 2 Bab 13): log lines only, derived offline from the "[Telemetry]" stream.
	Analytics = {
		Enabled = true,
		FlushSeconds = 600, -- one "metrics" line per interval: coin / xp sources, missions, shop funnel, level distribution
		LevelEdges = { 5, 10, 20, 35, 50 }, -- bucket edges for the level distribution
	},

	Stats = {
		Enabled = true,
		DataStoreName = "PlayerLifetimeStats_v1",
		AutosaveSeconds = 5 * MINUTE,
		Retries = 3, -- load / save attempts before giving up
		BackoffSeconds = 1, -- doubles after each failed attempt
		FlushTimeoutSeconds = 25, -- how long BindToClose / session end wait for saves
	},

	-- L1 meta-game data (GDD Phase 2 Bab 15). One DataStore key per player in its own store, so a
	-- failing store can never damage PlayerLifetimeStats or the cosmetics (Bab 15.2). The saved record
	-- carries a session lock (serverId + time) so only one server writes a player's data at a time.
	Progression = {
		Enabled = true,
		DataStoreName = "PlayerProgression_v1",
		AutosaveSeconds = 2 * MINUTE, -- also renews the session lock
		Retries = 3, -- request attempts per load / save before giving up
		BackoffSeconds = 1, -- doubles after each failed attempt
		FlushTimeoutSeconds = 25, -- how long BindToClose / PlayerRemoving wait for a save
		LockStaleSeconds = 6 * MINUTE, -- a lock this old belongs to a crashed server (must be > AutosaveSeconds)
		LockWaitSeconds = 20, -- at join, wait this long for the previous server to release the lock
		LockRetrySeconds = 2, -- pause between lock attempts
		MaxAppliedRewardIds = 300, -- idempotency keys kept per player (newest win), see RewardService (L2)
		PushDebounceSeconds = 0.25, -- merges several changes into one ProgressionUpdated
	},

	-- L7 cosmetics (GDD Phase 2 Bab 8, 15.2): own store, same session-lock rules as Progression (a failed load never
	-- overwrites purchased items). Kept separate so a Progression outage cannot touch cosmetics.
	Cosmetics = {
		Enabled = true,
		DataStoreName = "PlayerCosmetics_v1",
		AutosaveSeconds = 2 * MINUTE,
		Retries = 3,
		BackoffSeconds = 1,
		FlushTimeoutSeconds = 25,
		LockStaleSeconds = 6 * MINUTE, -- must be > AutosaveSeconds
		LockWaitSeconds = 20,
		LockRetrySeconds = 2,
		PushDebounceSeconds = 0.25,
		EntitlementDelaySeconds = 1, -- rank / achievement rewards are re-checked this long after a payment (debounced)
		EmoteCooldownSeconds = 2, -- per player; EmotePlay is also rate limited
		NametagOffset = 2.6, -- studs above the head for the title billboard; tune so it sits under the Roblox name
		NametagMaxDistance = 60,
		TrailLifetime = 0.6,
		TrailMinTransparency = 0.4, -- an effect may never hide the player (GDD 8.1)
	},

	-- L13 / GDD Phase 3 P3-14 daily login reward. The 7-day track and its mock placeholder item labels
	-- live in DailyRewardConfig; these are the tunables. The claim day boundary is 00:00 WIB, the same
	-- clock as missions and the shop. State is stored in PlayerProgression.dailyReward (no new DataStore).
	DailyReward = {
		Enabled = true, -- false: claims refuse with "Disabled" and the client hides the panel
		CycleLength = 7, -- days in the streak track (DailyRewardConfig.Track has 7 entries)
		UtcOffsetHours = 7, -- day boundary: 00:00 WIB (Q-06)
		RolloverCheckSeconds = 30, -- how often a running server notices the day changed and pushes new state
		RewardSource = "Daily", -- must exist in Rewards.Sources (Capped = false)
		RewardIdPrefix = "Daily:", -- reward id = Daily:<dayKey> (idempotent: one payment per WIB day)
		RateLimit = { Max = 4, Window = 3 }, -- DailyRewardClaim per player
		RequestRateLimit = { Max = 8, Window = 5 }, -- RequestDailyReward per player
		LogSize = 100, -- claim audit entries kept in memory per server
	},

	-- L9 beginner guide (GDD Phase 2 Bab 10). Steps and hints are data in TutorialConfig; these are the tunables.
	-- The guide is a checklist inside the player's first real sessions (not a separate server): completing every step
	-- pays `RewardCoins` once and grants the CosmeticConfig.TutorialRewards kit; skipping pays nothing.
	Tutorial = {
		Enabled = true, -- false: nobody gets a guide (the Tutorial Portal says so); players who finished keep their rewards
		RewardCoins = 100, -- [PROPOSED] "sedikit Coins" (GDD 10); not capped, paid once (reward id Tutorial:done)
		RewardId = "Tutorial:done",
		RewardSource = "Tutorial",
		MaxEventAmount = 50, -- a single event can advance a step by at most this much (sanity limit)
		CompletionRetries = 3, -- a completion that could not be paid / saved (data hiccup) is retried this many times
		CompletionRetrySeconds = 5,
		RequestRateLimit = { Max = 5, Window = 10 }, -- RequestTutorial
		SkipRateLimit = { Max = 3, Window = 10 }, -- TutorialSkip
	},

	-- L8 lobby shop (GDD Phase 2 Bab 8.2, 15.5). Offers (item, currency, price, Developer Product id) live in ShopConfig;
	-- these are the tunables. No DataStore of its own: Coins are spent from PlayerProgression, items and Robux receipts
	-- are kept in PlayerCosmetics.
	Shop = {
		Enabled = true, -- false: the shop answers "Disabled" and lists nothing (Robux receipts are still processed)
		FeaturedCount = 2, -- items in the rotating Featured slot (Q-09)
		FeaturedRotation = "Daily", -- "Daily" (00:00 WIB) or "Weekly" (Monday 00:00 WIB)
		FeaturedCoinDiscount = 0.2, -- [PROPOSED] Featured Coins offers are this much cheaper (0 = no discount); Robux prices never change
		UtcOffsetHours = 7, -- rotation boundary, same as the missions (Q-06)
		RotationCheckSeconds = 30, -- how often a running server looks for a new rotation period and pushes the new Featured list
		ReceiptWaitSeconds = 20, -- ProcessReceipt waits this long for the player's cosmetics to load; then it answers NotProcessedYet
		ReceiptPollSeconds = 0.25,
		RequestRateLimit = { Max = 5, Window = 10 }, -- RequestShop
		PurchaseRateLimit = { Max = 4, Window = 5 }, -- ShopPurchase (Coins buys and Robux prompts)
		LogSize = 200, -- audit entries kept in memory per server (ShopService.GetLog); every purchase is also a Telemetry line
	},

	-- L2 rewards (GDD Phase 2 Bab 3.2). Only RewardService pays Coins and XP, only for a registered source.
	Rewards = {
		SessionCapCoins = 600, -- soft cap per session for Capped sources (Q-02, tune by playtest)
		SessionCapXp = 1500,
		MaxSingleGrant = 5000, -- sanity limit for one grant; a bigger number is a bug, not a reward
		LogSize = 200, -- audit entries kept in memory per server (GetLog); every grant is also a Telemetry line
		SessionEndCoins = 50, -- [PROPOSED] paid to every participant still connected when a session ends
		Sources = {
			-- Capped = counts toward the session cap. Missions, rank-ups and achievements sit outside it
			-- (GDD 4.8: a full class costs ~7 capped sessions "without daily missions").
			SessionEnd = { Capped = true },
			XpNight = { Capped = true }, -- L3
			XpDefeat = { Capped = true }, -- L3
			XpMonster = { Capped = true }, -- L3
			XpCraft = { Capped = true }, -- L3
			XpBase = { Capped = true }, -- L3
			XpVictory = { Capped = true }, -- L3
			XpSession = { Capped = true }, -- L3
			Mission = { Capped = false }, -- L5
			Daily = { Capped = false }, -- L13 / GDD P3-14 daily login reward (id Daily:<dayKey>, once per WIB day)
			RankUp = { Capped = false }, -- L3
			Achievement = { Capped = false }, -- L4
			Once = { Capped = false }, -- one-time missions (id Once:<Id>, OnceMissionConfig)
			Tutorial = { Capped = false }, -- L9 (paid once per account: id "Tutorial:done", see GameConfig.Tutorial)
			Admin = { Capped = false }, -- L10 (admin panel: GameConfig.Moderation.MaxAdminGrant limits one grant)
			-- Compensation when a Robux purchase can not be delivered (duplicate shop item, class receipt
			-- that no longer matches the rank/level gate). Paid in Coins, idempotent by receipt id.
			ShopRefund = { Capped = false },
			ClassRefund = { Capped = false },
		},
		-- Sources that may TAKE Coins away through RewardService.Revoke (L10). Nothing else can debit a balance this way
		-- (the shop spends Coins in ShopService, in its own atomic commit).
		RevokeSources = { Admin = true },
	},

	-- L6 leaderboards (GDD Phase 2 Bab 7). Board definitions live in LeaderboardConfig; these are the tunables.
	-- OrderedDataStore budgets are per minute and shared by the whole experience, so every write goes through one
	-- spaced queue and the top lists are read slowly and cached (acceptance L6: "tidak melebihi budget request").
	Leaderboard = {
		Enabled = true,
		ConfigVersion = 1, -- GDD 7.1 "versi papan": raise it when phase lengths or the Flee rules change; session boards start fresh
		EntriesStoreName = "LeaderboardEntries_v1", -- team details (name + members) for the team boards, plain DataStore
		TopSize = 50, -- rows kept per board (GDD 7.2: 50-100)
		RefreshSeconds = 120, -- every board is re-read this often; boards are spread over the interval
		WriteIntervalSeconds = 300, -- all-time scores of connected players are re-checked this often (only changed values are written)
		ScanTickSeconds = 15, -- how often the writer looks for players that are due
		FirstScanDelaySeconds = 45, -- a joining player is first checked this long after joining (stats need time to load)
		EndFlushDelaySeconds = 3, -- after a session ends, wait for the other services' end-of-session rewards, then queue the writes
		WriteSpacingSeconds = 1.5, -- minimum pause between two DataStore requests of the write queue
		ReadSpacingSeconds = 0.4, -- pause between the entry / name lookups of one refresh
		MinWriteBudget = 5, -- the queue waits while the OrderedWrite budget is below this
		Retries = 3,
		BackoffSeconds = 1,
		FlushTimeoutSeconds = 20, -- BindToClose / session end wait this long for the queue
		NameCacheSeconds = 3600,
		NameLookupSeconds = 12, -- one refresh spends at most this long resolving names (the rest follows next time)
		MineCacheSeconds = 120, -- "my score" lookups for session / weekly boards are cached per player and board
		RequestRateLimit = { Max = 6, Window = 10 },
		-- Longest Survival (Bab 7.1): time alive in a session, counted only while the player did something
		-- (gather, craft, build, hit) within ActiveWindowSeconds.
		ActiveWindowSeconds = 90,
		SurvivalTickSeconds = 1,
		MaxTickGapSeconds = 5, -- a stalled server never credits more than this per tick
		MinRecordSeconds = 60, -- nothing shorter is written to a session board
		-- Anti-boosting (Bab 7.1 / 7.3): session records only count when this many players took part.
		MinSessionPlayers = 4, -- PROPOSED leaderboard eligibility; independent of Lobby.MinPlayers
		-- Lobby leaderboard relic (stepped stone wall beside the north-east approach, see
		-- LobbyBuilder ensureLeaderboardMonument + WorldConfig.Lobby.LeaderboardMonument). Boards
		-- listed here are the ones physically built, in this order (left to right from the
		-- plaza): ids from LeaderboardConfig. Four boards fit the stone relic and keep the text
		-- readable; the other categories are still tracked server-side, so showing one is just
		-- adding its id here. To swap: e.g. add "FastestSoloFlee" / "SuccessfulEscapes" /
		-- "CtfVictories".
		MonumentBoards = { "MostNights", "RankXp", "WeeklyXp", "FastestGroupFlee" },
		MonumentRows = 12, -- rows shown on each board
		-- Accounts removed from every board (admin tool L10 will manage this list at runtime through Exclude()).
		ExcludedUserIds = {},
	},

	Monsters = {
		TickRate = 10, -- Hz of the single central AI loop
		Batches = 2, -- each monster is updated every Batches ticks
		Budget = {
			Hostile = 40, -- active night monsters
			Animals = 30, -- active wildlife
			PerPlayerNearby = 6, -- night monsters allowed within NearbyRadius of one player
			NearbyRadius = 120,
		},
		Population = {
			-- [PROPOSED] raised from 2/4+2: playtest said the island felt empty. These are the
			-- numbers a session actually sees, so they decide "how many monsters are there".
			HostilesPerPlayer = 3,
			-- Share of each archetype among the night monsters (MonsterConfig id, weight). PROPOSED.
			HostileMix = {
				{ Id = "FeralLynx", Weight = 1 },
				{ Id = "Goblin", Weight = 1 },
			},
			NightGrowth = 0.25, -- +25% per night after the first
			PrepFraction = 0.5, -- share of the full population reached by the end of Night Preparation
			BoarsBase = 6,
			BoarsPerPlayer = 3,
		},
		Spawn = {
			HostileInterval = 1.5, -- seconds between night spawns while below the target
			AnimalInterval = 4,
			MinPlayerDistance = 60,
			MaxPlayerDistance = 140, -- night monsters appear in a ring around a random player
			-- Second ring, farther out: still inside Despawn.FarDistance, so it is never culled one
			-- second after spawning, and past SightCheckDistance (200), so the line-of-sight
			-- rejection does not eat every attempt.
			WildMinDistance = 180,
			WildMaxDistance = 280,
			SightCheckDistance = 200, -- players farther than this are not checked for line of sight
			Attempts = 24, -- candidate points tried per spawn (validSpawn rejects a lot of them)
			NoSpawnMargin = 40, -- studs kept free around safe zones and claimed bases
			MinGroundHeight = 1, -- studs above sea level (keeps spawns out of the water)
			WildernessWeight = 0.6, -- acceptance weight for points outside every zone disc
		},
		Despawn = {
			FarDistance = 300, -- removed early when this far from every player
			WalkSeconds = 6, -- time spent walking away before removal
			WalkDistance = 50,
			UnseenDistance = 80, -- removed at once when no player is closer than this
			PerSecond = 2, -- gradual despawn rate when above the target
			KillY = -50, -- fell off the world
		},
		Pathfinding = {
			RepathInterval = 0.75, -- GDD 11.3: 0.5-1 s while chasing
			RepathMoveDistance = 6, -- target must move this far before a new path is worth computing
			MaxConcurrent = 4, -- ComputeAsync calls in flight at once
			DirectDistance = 8, -- closer than this the monster walks straight at the goal
			WaypointReach = 3.5,
			StuckSeconds = 2, -- moved less than StuckDistance in this time counts as stuck
			StuckDistance = 1.5,
			MaxStuck = 3, -- stuck this many times in a row: give up the target
		},
		Light = {
			Enabled = true, -- GDD 11 [PROPOSED]: monsters that avoid light skip players near a campfire
			Radius = 14,
			CacheSeconds = 2,
		},
		-- One boss per boss night, outside the population and budget above (docs/BOSS_MONSTERS.md). It appears in the
		-- Arena, the middle of the island (equally far from all twelve districts), and then attacks the bases in turns: the
		-- team with the fewest visits is next (MonsterMath.NextBossBase). At Night Ending it walks away and the SAME boss is back on the next boss night with the
		-- HP it had left. A kill brings the next one of the roster, stronger than the last. HP does not depend on how many
		-- players there are. All PROPOSED.
		Boss = {
			Enabled = true,
			FirstNight = 5,
			NightInterval = 5, -- nights 5, 10, 15, ...
			-- MonsterConfig ids, taken in order; only a kill moves on to the next.
			-- The dragons come in turns with the other boss. An id without a model in ServerStorage.MonsterModels is left out
			-- (MonsterService.readyRoster), so the order below works by itself once the model is there.
			Roster = {
				"AlphaBeast",
				"FireDragon",
				"AlphaBeast",
				"WaterDragon",
				"AlphaBeast",
				"EarthDragon",
				"AlphaBeast",
				"WindDragon",
			},
			HealthGrowth = 0.5, -- every kill: +50% of MaxHealth for the next one (1500, 2250, 3000, ...)
			SpawnDelay = 7, -- seconds into the phase, after the raid banner
			ArenaRadius = 70, -- it appears somewhere this close to the middle
			ClearRadius = 9, -- wanted free space around that spot
			MinPlayerDistance = 30, -- wanted distance to the players already waiting there
			ArenaSeconds = 15, -- then it sets off for the first base, fought or not
			BaseSeconds = 35, -- it stays this long at a base, then goes on to the next one
			MarchLimit = 45, -- a march that takes longer than this is given up for another base
			MarchSpeed = 1.6, -- times its normal speed while it marches (575 studs to a base)
			MarchProgress = 14, -- studs it must get closer per second; less = something is in the way, it leaps over it
			MarchLeap = 24, -- studs per leap
		},
		-- Raid Active: monsters hunt players. They notice them from far away, walls and campfires do not stop them, and a
		-- player with too few monsters around gets new ones close by. All PROPOSED.
		NightHunt = {
			Detection = 150, -- studs (instead of the archetype's Detection when that is smaller)
			Leash = 400, -- studs from home before giving up
			NearRadius = 120, -- monsters this close to a player count as "near"
			MinNear = 2, -- fewer than this near a player: spawn one more (night 1)
			MinNearPerNight = 0.5, -- added per later night
			MaxNear = 5,
			MinDistance = 45, -- ring around the player where the extra monster appears
			MaxDistance = 110,
			BaseMargin = 5, -- studs kept free around claimed bases
		},
		ThreatWeight = 0.5, -- studs of target score per point of damage a player dealt to the monster
		-- Group behaviour when several players and monsters are close together. All PROPOSED.
		Group = {
			RetargetSeconds = 0.6, -- how often a fighting monster reconsiders who to attack
			SwitchMargin = 8, -- studs of score a new target must win by (no flip-flopping)
			ThreatDecayPerSecond = 0.12, -- share of the remembered damage forgotten each second
			MaxThreatBonus = 45, -- studs: cap on how far damage alone can pull a monster
			CrowdWeight = 9, -- studs of score per other monster already on that player
			MaxAttackers = 3, -- monsters striking one player at once; the rest circle around
			CircleDistance = 12, -- studs from the player while waiting for a turn
			CircleStepDegrees = 28, -- how far a waiting monster walks around the player per update
			SlotDegrees = 55, -- wanted angle between two monsters around the same player
			TurnDegrees = 70, -- most a monster turns per AI update while attacking
		},
		ReturnIgnoreSeconds = 8, -- Return ignores new targets this long (or until close to home)
		ReturnResumeRadius = 15,
		PatrolSpeedFactor = 0.35, -- share of MonsterDef.Speed while patrolling (walk instead of run)
		CorpseSeconds = 2.5, -- a killed body stays this long so its Death clip can finish
		PoolMax = 8, -- idle models kept per archetype for reuse
	},

	-- Loot chests (LootConfig holds where they stand and what is inside). All PROPOSED.
	Chests = {
		OpenSeconds = 1, -- hold time of the prompt
		PromptDistance = 9,
		MaxOpenDistance = 13, -- server check
		RefillOnDay = true, -- opened chests are filled again when a new day starts
		MinSpacing = 45, -- studs between two chests
		MaxSlope = 0.82, -- lowest ground normal Y that still counts as flat
		Attempts = 60,
	},

	Loot = {
		BagDespawn = 5 * MINUTE,
		MaxBags = 60, -- oldest bag is removed beyond this (GDD 7.1)
		MergeDistance = 6,
		PromptDistance = 8,
		MaxPickupDistance = 11, -- server check
		PickupCooldown = 0.2,
	},

	Spawn = {
		MemberSpawnRadius = 10, -- team members spawn this far from their flag
	},

	-- The storm glider and the endless flask (dragon materials). PROPOSED.
	Glider = {
		FallSpeed = 8, -- studs/s
		OpenBelow = 6, -- opens only when falling faster than this
		SpeedMultiplier = 1.35,
	},
	EndlessFlask = { CooldownSeconds = 45 },

	-- Items every player receives once when a session starts (and on a late join). Required now
	-- that gathering only works while the right tool is HELD (ResourceService): the Lv2 Stone
	-- recipes need Wood + Stone, which needs those very tools. The pair handed out is the Lv1
	-- Wood set, so the progression Wood (Lv1) -> Stone (Lv2) -> Iron (Lv3) starts on equal
	-- footing. The bow is here so the trial ranged weapon can be tried without crafting.
	-- All PROPOSED (GDD starter kit).
	StarterKit = {
		WoodAxe = 1,
		WoodPickaxe = 1,
		HuntingBow = 1,
		Arrow = 20,
	},
}

return deepFreeze(GameConfig)
