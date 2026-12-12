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
export type LobbyStatusPayload = {
	playerCount: number,
	minPlayers: number,
	countdownEndsAt: number?, -- workspace:GetServerTimeNow() timestamp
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

export type InventoryData = {
	slots: { [number]: ItemStack? }, -- 1..capacity
	hotbar: { [number]: ItemStack? }, -- 1..5
	capacity: number,
}

-- Payload of the InventoryChanged remote. Remotes drop the array shape of tables with gaps,
-- so both lists are dense and an empty slot is `false`.
export type InventoryPayload = {
	capacity: number,
	slots: { ItemStack | false },
	hotbar: { ItemStack | false },
}

-- Reply to a gather attempt. `reason` is a stable code the client maps to text, e.g.
-- NeedAxe, NeedPickaxe, InventoryFull. On success itemId/qty say what was added.
export type GatherFeedbackPayload = {
	ok: boolean,
	nodeType: string?,
	itemId: string?,
	qty: number?,
	reason: string?,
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
}

export type VictoryRecord = {
	type: "Flee" | "CTF" | "Surrender",
	winnerGroupId: string,
	targetGroupId: string?,
	playerIds: { number },
	nightNumber: number,
	sessionTime: number,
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

return {}
