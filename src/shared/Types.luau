--!strict
-- Shared type definitions (GDD Bab 20). Types that cross the client/server
-- boundary or are used by more than one service live here.
-- Persistent data stores ids (string/number), never Instance references.

export type IslandId = string

export type PhaseName = "Day" | "NightPreparation" | "RaidActive" | "NightEnding"

export type PhaseState = {
	name: PhaseName,
	startedAt: number, -- workspace:GetServerTimeNow()
	duration: number, -- seconds
	night: number,
	day: number,
}

export type Relation = "Self" | "Team" | "Alliance" | "Hostile"

export type SessionState = "Lobby" | "Starting" | "InSession" | "Ending" | "Wipe"

-- Payload of the SessionStateChanged remote (plain data only).
export type SessionStatePayload = {
	state: SessionState,
	sessionId: string?,
	startedAt: number?,
}

-- Payload of the LobbyStatusChanged remote.
export type LobbyStartMode = "Immediate" | "WaitForPlayers"

export type LobbyStatusPayload = {
	playerCount: number,
	minPlayers: number,
	playersInZone: number,
	waitForPlayers: number,
	waitingForPlayers: boolean,
	countdownEndsAt: number?, -- workspace:GetServerTimeNow() timestamp
	countdownMode: LobbyStartMode?,
}

-- Group / lobby payloads (GDD Bab 5.1). The roster is only sent for the player's own group.
export type GroupMemberInfo = { userId: number, name: string }

export type GroupSummary = {
	id: string,
	name: string,
	leaderName: string,
	memberCount: number,
	capacity: number,
	locked: boolean,
}

export type MyGroupInfo = {
	id: string,
	name: string,
	kind: "Solo" | "Team",
	leaderId: number,
	locked: boolean,
	members: { GroupMemberInfo },
}

export type GroupListPayload = {
	teams: { GroupSummary }, -- Team groups only; Solo groups are not listed
	mine: MyGroupInfo?,
	formationOpen: boolean,
}

-- S->C TeamPositions: the other members of the receiver's own team, once per second during a session.
export type TeamMatePosition = { userId: number, name: string, position: Vector3, down: boolean }

-- Reply to a group action. `reason` is a stable code the client maps to text, e.g.
-- FormationClosed, AlreadyInGroup, NoGroup, InvalidName, TooManyTeams, GroupNotFound,
-- GroupLocked, GroupFull, NotLeader, TargetNotMember, CannotKickSelf, Kicked.
export type GroupResultPayload = {
	action: string,
	ok: boolean,
	reason: string?,
}

export type NodeType = "Tree" | "Rock" | "Bush" | "BerryBush" | "ScrapPile" | "WaterSpring"

export type ItemStack = { id: string, qty: number, durability: number? }

export type InventoryItemRef = {
	id: string,
	kind: "hotbar" | "slots",
	index: number,
}

export type InventoryData = {
	slots: { [number]: ItemStack? }, -- 1..capacity
	hotbar: { [number]: ItemStack? }, -- 1..5
	capacity: number,
	armor: ItemStack?, -- worn suit (ArmorConfig)
}

-- Payload of the InventoryChanged remote. Remotes drop the array shape of tables with gaps,
-- so both lists are dense and an empty slot is `false`.
export type InventoryPayload = {
	capacity: number,
	slots: { ItemStack | false },
	hotbar: { ItemStack | false },
	selected: number, -- equipped hotbar slot (1..5); 0 = nothing held in hand
	armor: ItemStack | false, -- worn suit
}

-- Reply to ConsumeItem. `reason` is a stable code: NotAlive, NotConsumable, AlreadyFull, NoItem.
export type ConsumeResultPayload = {
	ok: boolean,
	itemId: string,
	reason: string?,
}

-- Combat notice for one player. kind: Hit (you hit), Hurt (you were hit), Kill (you killed),
-- Blocked (your swing could not damage; `reason` is SafeZone, Protected, Teammate or NoAmmo).
export type CombatFeedbackPayload = {
	kind: "Hit" | "Hurt" | "Kill" | "Blocked",
	amount: number?,
	name: string?,
	monster: string?, -- MonsterConfig id when the other side is a monster (client looks up the name)
	reason: string?,
}

export type LootFeedbackPayload = {
	locked: boolean?, -- the bag belongs to another team (boss loot)
	ok: boolean,
	taken: number, -- items moved into the inventory
	remaining: number, -- items still in the bag
}

-- Payload of the ActionAnimation remote (S->C, presentation only; the server has already decided
-- the action). Actions: Gather, Craft, CancelCraft, CraftDone, Build, Demolish, Interact, Claim,
-- Eat, Drink, Bandage, Bandaged, Loot, Extract, Capture, Hurt, Death, MonsterAttack, MonsterHurt,
-- MonsterDeath.
export type ActionAnimationPayload = {
	action: string,
	userId: number?, -- player actor
	monsterId: number?, -- MonsterService id when the actor is a monster
	weaponId: string?, -- weapon or tool shown for attacks / gathering (nil = bare hands)
	nodeType: string?, -- resource node type for Gather
	duration: number?, -- seconds for timed actions (Craft / Build)
	targetUserId: number?, -- second player involved (e.g. bandage target)
}

-- Reply to a gather attempt. `reason` is a stable code the client maps to text, e.g.
-- NeedAxe, NeedPickaxe (tool not owned / too low a tier), HoldTool (right tool owned but not
-- HELD in the hand), InventoryFull. On success itemId/qty say what was added.
export type GatherFeedbackPayload = {
	ok: boolean,
	nodeType: string?,
	itemId: string?,
	qty: number?,
	reason: string?,
	point: Vector3?, -- where the items came from (they fly from there to the player)
}

-- Payload of the NodeHit remote (S->C, broadcast after a validated gather strike): tells every
-- client how the node reacted (shake, chips, cracks, fall) and when it respawns. Presentation
-- only: health/depleted are the server's values.
export type NodeHitPayload = {
	nodeId: string,
	nodeType: string,
	health: number,
	maxHealth: number,
	depleted: boolean,
	respawned: boolean?,
	point: Vector3?, -- where the blow landed (particles / shake focus)
	attackerId: number?, -- UserId of the player who struck
	direction: Vector3?, -- flat unit vector of the blow; a tree falls this way
}

-- Live bow-draw state (S->C): `drawing` true when the player started a draw, false on release,
-- cancel, death or weapon change. Presentation only (the slow-down is a server MoveSpeed modifier).
export type BowStatePayload = {
	userId: number,
	drawing: boolean,
	weaponId: string?,
}

-- Payload of the CraftResult remote. `reason` is a stable code the client maps to text
-- (craft.err.<Code>): NotInSession, NoGroup, UnknownRecipe, Busy, NoCharacter, NeedStation,
-- MissingMaterials, InventoryFull.
export type CraftResultPayload = {
	event: "Started" | "Completed" | "Failed" | "Cancelled",
	recipeId: string?,
	reason: string?,
	startedAt: number?, -- workspace:GetServerTimeNow(), Started only
	duration: number?, -- seconds, Started only
}

-- Payload of the StationResult remote. `reason` maps to station.err.<Code>.
export type StationResultPayload = {
	ok: boolean,
	itemId: string?,
	reason: string?,
}

export type BasePermissionLevel = "Owner" | "Builder" | "Access" | "None"

export type BaseMemberInfo = {
	userId: number,
	name: string,
	level: BasePermissionLevel,
}

-- What a group member sees of their base. `myLevel` is the receiving player's level.
export type BaseInfoPayload = {
	id: string,
	position: Vector3,
	radius: number,
	state: "Active" | "Released",
	ownerUserId: number,
	myLevel: BasePermissionLevel,
	members: { BaseMemberInfo },
}

-- `base` is nil when the group has no base.
export type BaseUpdatedPayload = {
	base: BaseInfoPayload?,
	releasedReason: string?, -- set when the update announces a Release (AllLeft, ...)
}

-- `reason` maps to base.err.<Code>: NotInSession, NoGroup, AlreadyHasBase, NotLeader, NoCharacter, NoFlag,
-- NoBuildZone, NoGround, TooSteep, TooCloseToBase, NoBase, NotOwner, InvalidTarget.
export type BaseResultPayload = {
	action: "Claim" | "SetPermission",
	ok: boolean,
	reason: string?,
}

-- Payload of the BuildResult remote. `reason` maps to build.err.<Code>: NotInSession, NoGroup, NoCharacter,
-- UnknownPiece, InvalidPosition, TooFar, NoBuildZone, NoBase, NoPermission, OutsideBase, LimitReached,
-- Occupied, NoGround, TooUneven, Blocked, NeedFoundation, NeedFloor, NeedUpperFloor, NeedWall, TooHigh,
-- MissingMaterials, AmmoFull, NotFound.
export type BuildResultPayload = {
	action: "Place" | "Demolish" | "Door" | "LoadAmmo",
	ok: boolean,
	pieceType: string?,
	reason: string?,
}

-- Payload of the PieceStateChanged remote (sent to the owning group's online members).
export type PieceStatePayload = {
	event: "Destroyed" | "Damaged" | "Demolished",
	pieceId: string,
	pieceType: string,
	health: number?,
	reason: string?, -- Destroyed: Damage | Collapsed
}

export type PlayerSession = {
	userId: number,
	groupId: string,
	status: "Active" | "Disconnected" | "Fled" | "Spectating",
	disconnectedAt: number?,
	recruitCooldownUntil: number?,
	inventory: InventoryData,
}

export type GroupData = {
	id: string,
	kind: "Solo" | "Team",
	name: string,
	leaderId: number,
	members: { number }, -- UserId, join order
	originalMembers: { number }, -- for base / Surrender rules
	locked: boolean,
	baseId: string?,
	allianceId: string?,
}

export type AllianceData = {
	id: string,
	members: { number }, -- PROPOSED: UserId
	createdAt: number,
}

export type BaseData = {
	id: string,
	ownerGroupId: string,
	claimPosition: Vector3,
	claimRadius: number,
	permissions: { [number]: "Owner" | "Builder" | "Access" },
	pieceIds: { string },
	flagId: string?,
	claimedAt: number,
	state: "Active" | "Released",
}

export type ExtractionData = {
	terminalId: string,
	state: "Idle" | "Active" | "Succeeded" | "Failed",
	mode: "Group" | "Solo",
	activatorId: number,
	manifest: { number }, -- participant UserIds
	startedAt: number,
	duration: number,
	cooldownUntil: number?,
}

export type FlagData = {
	id: string,
	ownerGroupId: string,
	state: "Home" | "Carried" | "Dropped",
	carrierId: number?,
	position: Vector3,
	droppedAt: number?,
}

-- Payloads of the FlagUpdate remote (M14). Plain data only; `mine` is computed per recipient.
export type FlagInfo = {
	id: string,
	ownerName: string,
	state: "Home" | "Carried" | "Dropped",
	carrierName: string?,
	position: Vector3,
	mine: boolean, -- the recipient's group owns this flag
	returnsAt: number?, -- server time a dropped flag goes home
}

export type FlagEvent = {
	kind: string, -- Taken | Dropped | Returned | Captured | Denied
	actor: string?, -- player or group name
	owner: string?, -- name of the group that owns the flag
	target: string?, -- Captured: the defeated group
	reason: string?, -- Denied / Returned: stable code
}

export type FlagUpdatePayload = {
	flags: { FlagInfo },
	capturePoints: { Vector3 },
	captureRadius: number,
	carrying: string?, -- id of the flag the recipient carries
	captureProgress: number?, -- 0..1 while the carrier stands in a Capture Point
	event: FlagEvent?,
}

-- M15 Recruitment / Surrender (GDD 8, 13.3).
export type RecruitmentChoice = "Join" | "Reject"

export type RecruitmentRecord = {
	victimId: number,
	killerId: number,
	fromGroupId: string, -- the victim's group when they were defeated
	toGroupId: string, -- the killer's group (the offered one)
	choice: RecruitmentChoice,
	timedOut: boolean, -- an unanswered offer counts as Reject
	at: number, -- server time
}

-- Payload of the RecruitmentOffer remote (S->C).
export type RecruitmentPayload = {
	kind: "Offer" | "Closed" | "Error",
	killerName: string?,
	groupName: string?, -- Offer / Closed(Join): the killer's group
	groupSize: number?,
	capacity: number?,
	canJoin: boolean?,
	leavesGroup: boolean?, -- Reject costs the old base claim (config)
	expiresAt: number?, -- server time
	result: string?, -- Closed: Join | Reject | Timeout | GroupGone
	reason: string?, -- Error / Closed: stable code
}

export type NightRecord = {
	nightNumber: number,
	deaths: { pvp: number, monster: number, environment: number },
	monsterKills: number,
	basesRaided: number,
	basesDefended: number,
	escapes: number,
	playersDefeated: number,
	resourcesGathered: number,
	perPlayer: { [number]: { survived: boolean, kills: number, deaths: number } },
	partial: boolean?, -- the session ended in the middle of this night (no survival credit)
}

-- Payload of the NightReport remote (S->C). `record.perPlayer` is always empty here (numeric
-- keys do not survive a remote); the recipient's own row is `mine`.
export type NightReportPayload = {
	record: NightRecord,
	mine: { survived: boolean, kills: number, deaths: number }?,
	lifetime: PlayerLifetimeStats?, -- nil when the stats could not be loaded
	statsAvailable: boolean,
}

export type VictoryRecord = {
	type: "Flee" | "CTF" | "Surrender",
	winnerGroupId: string,
	targetGroupId: string?,
	playerIds: { number },
	nightNumber: number,
	sessionTime: number,
}

-- M17: Victory announcements / summary and the death screen (S->C payloads).
export type VictoryEntry = {
	type: string, -- "Flee" | "CTF" | "Surrender"
	winnerName: string,
	targetName: string?, -- CTF / Surrender: the defeated group
	playerIds: { number },
	playerNames: { string },
	night: number,
}

export type VictorySummaryPayload = {
	reason: string,
	duration: number, -- session length in seconds
	nights: number,
	victories: { VictoryEntry },
	mine: { victories: { string }, nightsSurvived: number, kills: number, deaths: number }?,
}

export type DeathInfoPayload = {
	cause: string, -- "Player" | "Monster" | "Environment"
	killerName: string?,
	respawnAt: number, -- server time
}

export type SessionData = {
	id: string,
	state: SessionState,
	startedAt: number, -- workspace:GetServerTimeNow()
	dayNumber: number,
	nightNumber: number,
	players: { [number]: PlayerSession }, -- key: UserId
	groups: { [string]: GroupData },
	alliances: { [string]: AllianceData },
	bases: { [string]: BaseData },
	victories: { VictoryRecord },
}

-- The only type persisted to DataStore (one key per player).
export type PlayerLifetimeStats = {
	schemaVersion: number,
	nightsSurvived: number,
	successfulEscapes: number,
	ctfVictories: number,
	surrenderVictories: number,
	playersDefeated: number,
	timesSurrendered: number,
	totalDeaths: number,
	totalResourcesGathered: number,
}

export type DistrictSlot = { index: number, takenBy: string? }
export type DistrictPayload = {
	endsAt: number?, -- nil = picking is closed
	districts: { DistrictSlot },
	mine: number?,
	canPick: boolean,
}

export type MatchDefeat = { team: string, reason: string, by: string?, userIds: { number } }
export type MatchPayload = { running: boolean, teams: number, total: number, defeat: MatchDefeat? }

export type DownMember = { userId: number, name: string, offline: boolean, carriedBy: string? }
export type DownPayload = {
	me: { cause: string, killerName: string? }?, -- set while this player is down
	members: { DownMember }, -- everybody of the team who is down
	losesAt: number?, -- server time; set while nobody of the team stands
	reviveNow: "Token" | "Buy" | "Soon",
}

export type AlliancePayload = {
	boss: string?, -- MonsterConfig id while a boss is on the island
	answer: ("Joined" | "Declined" | "Left")?, -- of my team
	teams: { string },
}

export type BoatPayload = {
	state: string, -- Locked | Missing | Building | Built | Sailing | Escaped | Reset
	position: Vector3?,
	cost: { [string]: number },
	endsAt: number?,
	teams: number?, -- with Locked: teams still alive
}

return {}
