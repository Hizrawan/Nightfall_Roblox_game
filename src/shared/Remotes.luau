--!strict
-- Remote registry. One RemoteEvent per action (GDD Bab 19.2); no generic remotes.
-- The server creates every remote once at boot (Remotes.createAll); both sides
-- fetch them by typed name with Remotes.get.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

export type RemoteName =
	"SessionStateChanged"
	| "PhaseChanged"
	| "RequestSessionState"
	| "LobbyStatusChanged"
	| "GroupPlaySolo"
	| "GroupCreate"
	| "GroupJoin"
	| "GroupLeave"
	| "GroupKick"
	| "GroupSetLock"
	| "GroupListUpdated"
	| "GroupResult"
	| "InventoryChanged"
	| "RequestInventory"
	| "ItemBroken"
	| "GatherFeedback"
	| "LobbyStartRequest"
	| "LobbyZoneExit"
	| "SoloStart"
	| "CraftRequest"
	| "CraftCancel"
	| "CraftResult"
	| "PlaceStation"
	| "StationResult"
	| "SetBasePermission"
	| "BaseUpdated"
	| "BaseResult"
	| "PlacePieceRequest"
	| "DemolishPiece"
	| "BuildResult"
	| "PieceStateChanged"
	| "TurretShot"
	| "ConsumeItem"
	| "BandageAlly"
	| "TeamPositions"
	| "SprintRequest"
	| "HotbarSelect"
	| "EquipFromBag"
	| "RequestClass"
	| "ClassSelect"
	| "ClassUnlock"
	| "ClassUpgrade"
	| "ClassUpdated"
	| "ClassResult"
	| "ConsumeResult"
	| "AttackRequest"
	| "HeavyAttackRequest"
	| "BowDraw"
	| "BowRelease"
	| "BowCancel"
	| "BowState"
	| "GatherRequest"
	| "NodeHit"
	| "CombatFeedback"
	| "LootFeedback"
	| "SwingAnimation"
	| "RangedShot"
	| "RangedHit"
	| "ActionAnimation"
	| "ExtractionUpdate"
	| "DistrictPick"
	| "DistrictUpdated"
	| "MatchUpdated"
	| "DownUpdated"
	| "DownNotice"
	| "ReviveNow"
	| "CarryDrop"
	| "SpectateTeam"
	| "DownLeave"
	| "UnstuckRequest"
	| "UnstuckStatus"
	| "AllianceRespond"
	| "AllianceLeave"
	| "AllianceUpdated"
	| "RaidAlert"
	| "BossAlert"
	| "BossReward"
	| "FlagUpdate"
	| "NightReport"
	| "VictoryAnnounced"
	| "VictorySummary"
	| "ProgressionUpdated"
	| "RequestProgression"
	| "RequestBadges"
	| "BadgeProgress"
	| "BadgesSeen"
	| "LobbyTravel"
	| "MissionClaim"
	| "MissionReroll"
	| "MissionResult"
	| "Glide"
	| "OnceRequest"
	| "OnceClaim"
	| "OnceState"
	| "LeaderboardRequest"
	| "LeaderboardData"
	| "CosmeticsUpdated"
	| "RequestCosmetics"
	| "LoadoutSet"
	| "LoadoutResult"
	| "EmotePlay"
	| "EmotePlayed"
	| "RequestShop"
	| "ShopUpdated"
	| "ShopPurchase"
	| "ShopResult"
	| "TutorialUpdated"
	| "TutorialSkip"
	| "TutorialReplay"
	| "RequestTutorial"
	| "ReportPlayer"
	| "ReportResult"
	| "RequestAdmin"
	| "AdminState"
	| "AdminKick"
	| "AdminBan"
	| "AdminUnban"
	| "AdminLeaderboard"
	| "AdminGrant"
	| "AdminRevoke"
	| "AdminLogRequest"
	| "AdminLogData"
	| "AdminResult"
	| "RequestDailyReward"
	| "DailyRewardClaim"
	| "DailyRewardUpdated"
	| "DailyRewardResult"
	| "MatchRejoin"

-- Add new remotes here (S->C notifications and C->S requests).
local REMOTE_NAMES: { RemoteName } = {
	"MatchRejoin", -- C->S: (accept: boolean) lobby server: return to the match this player dropped out of
	"DistrictPick", -- C->S: (index: number) the team leader wants this district; only while picking is open
	"DistrictUpdated", -- S->C: Types.DistrictPayload
	"MatchUpdated", -- S->C: Types.MatchPayload, teams left and who just lost
	"DownUpdated", -- S->C: Types.DownPayload, who of my team is down
	"DownNotice", -- S->C: (reason: string) a revive was refused, e.g. "NoMedkit"
	"ReviveNow", -- C->S: a downed player uses the free (solo) or a bought Revive Now, or opens the purchase (no arguments)
	"CarryDrop", -- C->S: put the carried player down (no arguments)
	"SpectateTeam", -- C->S: (userId: number?) a downed player watches this teammate; nil = stop
	"DownLeave", -- C->S: a downed player leaves the match for a lobby (no arguments)
	"UnstuckRequest", -- C->S: stuck in the world, back to the own base (no arguments)
	"UnstuckStatus", -- S->C: (code: string, seconds: number?) Wait, Done, Cooldown, Moved, Combat, Flag, Carrying, Down, NotNow
	"RequestDailyReward", -- C->S: ask for today's daily login reward state (no arguments, L13)
	"DailyRewardClaim", -- C->S: claim today's reward (no arguments); the server re-checks the WIB day, L13
	"DailyRewardUpdated", -- S->C: DailyRewardMath.Payload (today's card, streak, claimable, reset countdown)
	"DailyRewardResult", -- S->C: DailyRewardMath.ResultPayload (answer to DailyRewardClaim)
	"ReportPlayer", -- C->S: (targetUserId: number, category: string) report a player in this server; categories in ModerationConfig (L10)
	"ReportResult", -- S->C: ModerationMath.ReportResultPayload { ok, reason? } answer to ReportPlayer
	"RequestAdmin", -- C->S: ask for the admin panel state (no arguments); only admins get an answer, everybody else is ignored (L10)
	"AdminState", -- S->C: ModerationMath.AdminStatePayload, sent ONLY to admins (the client builds the panel when it arrives)
	"AdminKick", -- C->S: (userId: number, reasonId: string) admin only (L10)
	"AdminBan", -- C->S: (userId: number, reasonId: string, durationId: string) admin only; Players:BanAsync
	"AdminUnban", -- C->S: (userId: number) admin only; Players:UnbanAsync
	"AdminLeaderboard", -- C->S: (userId: number, exclude: boolean) admin only; take an account off / put it back on the boards
	"AdminGrant", -- C->S: (userId: number, currency: "Coins" | "Xp", amount: number) admin only; paid through RewardService
	"AdminRevoke", -- C->S: (userId: number, amount: number) admin only; takes Coins back through RewardService.Revoke
	"AdminLogRequest", -- C->S: (kind: "Reports" | "Actions" | "Rewards" | "Purchases") admin only
	"AdminLogData", -- S->C: ModerationMath.LogPayload (text rows, newest first)
	"AdminResult", -- S->C: ModerationMath.AdminResultPayload { ok, action, reason?, detail? } answer to an Admin* remote, or a notice
	"SwingAnimation", -- S->C: (attacker: Player, weaponId: string?) accepted melee swing
	"RangedShot", -- S->C: (shooter: Player, shotId: number, origin: Vector3, velocity: Vector3, gravity: number, charge: number) an arrow left the bow; every client flies the same arc
	"RangedHit", -- S->C: (shotId: number, position: Vector3, onBody: boolean) where the server stopped that arrow
	"ActionAnimation", -- S->C: ActionAnimationPayload (presentation only: gather, craft, build, hurt, monsters...)
	"ExtractionUpdate", -- S->C: Types.BoatPayload, the escape boat
	"AllianceRespond", -- C->S: (accept: boolean) answer for the whole team while a boss is on the island
	"AllianceLeave", -- C->S: the team leaves the boss alliance (no arguments)
	"AllianceUpdated", -- S->C: Types.AlliancePayload
	"RaidAlert", -- S->C: "Soon" | "Started" | "Ended"
	"BossAlert", -- S->C: ("Coming" | "Spawned" | "Marching" | "Defeated" | "Left", MonsterConfig id, team name when marching)
	"BossReward", -- S->C: (item id, whether it fitted into the bag) one boss reward for this player
	"FlagUpdate", -- S->C: FlagUpdatePayload (CTF flag states, carrier progress, events)
	"NightReport", -- S->C: NightReportPayload (Night Record summary after Night Ending)
	"VictoryAnnounced", -- S->C: VictoryEntry, to everybody when a victory is recorded
	"VictorySummary", -- S->C: VictorySummaryPayload at session end
	"ProgressionUpdated", -- S->C: ProgressionPayload (L1: the player's own meta data, or available=false)
	"RequestBadges", -- C->S: (no args) ask for the counters of the badge panel (L4)
	"BadgeProgress", -- S->C: { [stat: string]: number } lifetime counters some badges ask for
	"BadgesSeen", -- C->S: (no args) the badge panel was opened: the red dots go away
	"LobbyTravel", -- C->S: (menu: string) a menu was opened in the lobby: stand in front of its stall (WorldConfig.Lobby.MenuStalls)
	"RequestProgression", -- C->S: ask for the progression snapshot (controller start), no arguments
	"MissionClaim", -- C->S: (scope: "Daily" | "Weekly", missionId: string) claim a finished mission (L5)
	"MissionReroll", -- C->S: (missionId: string) swap one unfinished daily mission, once per day (L5)
	"Glide", -- C->S: (open: boolean) unfold / fold the glider (GliderService)
	"OnceRequest", -- C->S: (no args) the mission panel was opened: send OnceState
	"OnceClaim", -- C->S: (id: string, code: string?) claim a one-time mission
	"OnceState", -- S->C: OnceMissionService.State
	"MissionResult", -- S->C: MissionMath.ResultPayload (claim / reroll answer, or a mission just finished)
	"LeaderboardRequest", -- C->S: (boardId: string) ask for one board's cached top list (L6)
	"LeaderboardData", -- S->C: LeaderboardMath.Payload (rows, my position), answer to LeaderboardRequest
	"CosmeticsUpdated", -- S->C: CosmeticData.Payload (L7: own owned items + loadout, or available=false)
	"RequestCosmetics", -- C->S: ask for the cosmetics snapshot (controller start), no arguments
	"LoadoutSet", -- C->S: (slot: "Skin"|"Nametag"|"Effect"|"Emote"|CosmeticConfig.WeaponSlot, itemId: string?, index: number?) lobby only (L7)
	"LoadoutResult", -- S->C: { ok: boolean, reason: string?, slot: string } answer to LoadoutSet
	"EmotePlay", -- C->S: (index: number) play the emote in that loadout slot (L7)
	"EmotePlayed", -- S->C: (userId: number, emoteId: string) everybody plays it on that character
	"RequestShop", -- C->S: ask for the shop snapshot (offers, Featured, rotation countdown), no arguments (L8)
	"ShopUpdated", -- S->C: ShopMath.ShopPayload (offers with the server's prices; pushed on request and when the Featured slot rotates)
	"ShopPurchase", -- C->S: (itemId: string, payWith: "Coins"|"Robux"|nil) buy an offer; prices come from ShopConfig on the server, lobby only (L8)
	"ShopResult", -- S->C: ShopMath.ResultPayload (answer to ShopPurchase, or a Robux purchase that was just granted)
	"TutorialReplay", -- C->S: (no args) play a finished or skipped guide again; pays nothing
	"TutorialUpdated", -- S->C: TutorialMath.Payload (L9: own guide state + steps; pushed on request and when a step changes)
	"TutorialSkip", -- C->S: skip the beginner guide (no arguments, no reward), rate limited (L9)
	"RequestTutorial", -- C->S: ask for the tutorial snapshot (controller start), no arguments (L9)
	"SessionStateChanged", -- S->C: session state + id
	"PhaseChanged", -- S->C: PhaseState
	"RequestSessionState", -- C->S: ask for a full snapshot (late join / controller start)
	"LobbyStatusChanged", -- S->C: lobby occupancy, start-wait status and countdown mode
	"GroupPlaySolo", -- C->S: play as Solo
	"GroupCreate", -- C->S: (name: string) create a Permanent Team
	"GroupJoin", -- C->S: (groupId: string)
	"GroupLeave", -- C->S: leave current group
	"GroupKick", -- C->S: (userId: number) leader only
	"GroupSetLock", -- C->S: (locked: boolean) leader only
	"GroupListUpdated", -- S->C: GroupListPayload
	"GroupResult", -- S->C: GroupResultPayload
	"InventoryChanged", -- S->C: InventoryPayload (full snapshot, small enough for MVP)
	"RequestInventory", -- C->S: ask for the inventory snapshot (controller start)
	"ItemBroken", -- S->C: (itemId: string) a tool, weapon or armor of this player wore out
	"GatherFeedback", -- S->C: GatherFeedbackPayload
	"LobbyStartRequest", -- C->S: start-mode choice (Immediate or WaitForPlayers)
	"SoloStart", -- C->S: start Solo Mode from its own circle (no arguments)
	"LobbyZoneExit", -- C->S: Close / Leave pressed; the server walks the player out of the lobby box
	"CraftRequest", -- C->S: (recipeId: string) start a craft
	"CraftCancel", -- C->S: cancel the running craft
	"CraftResult", -- S->C: CraftResultPayload (Started / Completed / Failed / Cancelled)
	"PlaceStation", -- C->S: (itemId: string) put a Campfire / Workbench from the bag into the world
	"StationResult", -- S->C: StationResultPayload
	"SetBasePermission", -- C->S: (userId: number, level: "Builder" | "Access" | "None") owner only
	"BaseUpdated", -- S->C: BaseUpdatedPayload to the owning group's members
	"BaseResult", -- S->C: BaseResultPayload
	"PlacePieceRequest", -- C->S: (pieceType: string, position: Vector3, layer: number?, dir: number?) build a piece; server snaps and validates
	"DemolishPiece", -- C->S: (pieceId: string) Builder+ removes a piece of their base
	"BuildResult", -- S->C: BuildResultPayload
	"PieceStateChanged", -- S->C: PieceStatePayload to the owning group (destroyed / decayed / under attack)
	"TurretShot", -- S->C: (origin: Vector3, target: Vector3) tracer presentation for an accepted turret shot (P3.5)
	"TeamPositions", -- S->C: { TeamMatePosition } the receiver's own teammates, for the compass
	"BandageAlly", -- C->S: (userId) Medic L2 bandages a teammate
	"SprintRequest", -- C->S: (active: boolean) hold/release sprint; the server owns stamina and WalkSpeed (P3.6)
	"EquipFromBag", -- C->S: (index: number) wear / take in hand the item in that bag slot; 0 takes the armor off
	"HotbarSelect", -- C->S: (index: number) equip the hotbar slot (1..HotbarSlots); 0 unequips
	"RequestClass", -- C->S
	"ClassSelect", -- C->S: (classId) lobby only
	"ClassUnlock", -- C->S: (classId, "Coins" | "Robux")
	"ClassUpgrade", -- C->S: (classId, level, "Coins" | "Robux")
	"ClassUpdated", -- S->C: owned classes, active / locked class, modifiers
	"ClassResult", -- S->C: { ok, reason, classId }
	"ConsumeItem", -- C->S: (itemId: string) eat or drink one item from the inventory
	"ConsumeResult", -- S->C: ConsumeResultPayload
	"AttackRequest", -- C->S: (aimPoint: Vector3?) light melee swing (combo step 1..3); the world point the cursor was on, server picks the weapon and validates the rest
	"HeavyAttackRequest", -- C->S: (aimPoint: Vector3?) heavy overhead swing (right click / Q): slower, wider, harder hit, staggers
	"BowDraw", -- C->S: (no args) start drawing the held ranged weapon (bow); server slows the player and broadcasts BowState
	"BowRelease", -- C->S: (aimPoint: Vector3?) release the drawn bow; server computes the charge from its own clock
	"BowCancel", -- C->S: (no args) put the arrow back without firing
	"BowState", -- S->C: (player: Player, drawing: boolean, weaponId: string?) bow draw start / stop for the draw pose
	"GatherRequest", -- C->S: (aimPoint: Vector3?) swing at a resource node; server checks range, cone, tool, tier and bag
	"NodeHit", -- S->C: NodeHitPayload (broadcast: node health, shake/chips/cracks/fall/respawn)
	"CombatFeedback", -- S->C: CombatFeedbackPayload
	"LootFeedback", -- S->C: LootFeedbackPayload
}

local FOLDER_NAME = "Remotes"

local Remotes = {}

function Remotes.createAll()
	assert(RunService:IsServer(), "Remotes.createAll is server-only")

	local existing = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
	local folder: Instance
	if existing then
		folder = existing
	else
		local created = Instance.new("Folder")
		created.Name = FOLDER_NAME
		created.Parent = ReplicatedStorage
		folder = created
	end

	for _, name in REMOTE_NAMES do
		if not folder:FindFirstChild(name) then
			local remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = folder
		end
	end
end

function Remotes.get(name: RemoteName): RemoteEvent
	local folder = ReplicatedStorage:WaitForChild(FOLDER_NAME)
	local remote = folder:WaitForChild(name)
	assert(remote:IsA("RemoteEvent"), `Remote "{name}" is not a RemoteEvent`)
	return remote
end

return Remotes
