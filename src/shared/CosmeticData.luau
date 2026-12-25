--!strict
-- CosmeticData (L7, GDD Phase 2 Bab 8.3, 15.2-15.3): the shape of PlayerCosmetics_v1 and every pure rule
-- around it (ownership, loadout changes, migration). No Roblox APIs and no sibling requires, so Lune can test it;
-- the catalog is passed in by the caller (CosmeticConfig satisfies the `Catalog` type). The session lock helpers
-- of ProgressionData (CheckLock / NewLock) are reused by CosmeticService, the lock record has the same shape.
--
-- Rules:
--   * Starter items are owned by everybody and are never stored (Owns() checks the catalog first).
--   * Migrate() turns ANY stored value into a valid table and never throws. Owned ids that the catalog does not
--     know are KEPT (an older build must not erase items a newer build granted); a loadout entry that is unknown
--     or not owned is dropped.
--   * Encode() keeps unknown top-level fields of the stored record.

export type Loadout = {
	skin: string?,
	nametag: string?,
	effect: string?,
	emotes: { string },
	-- weapon skins, one per tool
	axe: string?,
	pickaxe: string?,
	machete: string?,
	spear: string?,
	bow: string?,
}

export type PlayerCosmetics = {
	schemaVersion: number,
	owned: { [string]: number }, -- itemId -> time received
	loadout: Loadout,
	receipts: { [string]: boolean }, -- receiptId already processed (L8 Robux purchases)
}

-- What the owning client may see (no receipts).
export type ClientCosmetics = {
	owned: { [string]: number },
	loadout: Loadout,
}

export type Payload = {
	available: boolean,
	cosmetics: ClientCosmetics?,
}

export type CatalogItem = { Id: string, Category: string, Source: string, Weapon: string? }
export type Catalog = {
	ById: { [string]: CatalogItem },
	MaxEmotes: number,
}

local SCHEMA_VERSION = 1
local MAX_NUMBER = 2 ^ 50
local MAX_ID_LENGTH = 64
local MAX_OWNED = 1000
local MAX_RECEIPTS = 2000

local CosmeticData = {}
CosmeticData.SchemaVersion = SCHEMA_VERSION

-- Slot name (remote argument) -> catalog category and loadout field.
local SLOT_INFO: { [string]: { category: string, field: string, weapon: string? } } = {
	Skin = { category = "Skin", field = "skin" },
	Nametag = { category = "Nametag", field = "nametag" },
	Effect = { category = "Effect", field = "effect" },
	Emote = { category = "Emote", field = "emotes" },
	Axe = { category = "Weapon", field = "axe", weapon = "Axe" },
	Pickaxe = { category = "Weapon", field = "pickaxe", weapon = "Pickaxe" },
	Machete = { category = "Weapon", field = "machete", weapon = "Machete" },
	Spear = { category = "Weapon", field = "spear", weapon = "Spear" },
	Bow = { category = "Weapon", field = "bow", weapon = "Bow" },
}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function isId(value: any): boolean
	return type(value) == "string" and #value > 0 and #value <= MAX_ID_LENGTH
end

local function deepClone(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local out: { [any]: any } = {}
	for key, child in value :: any do
		out[key] = deepClone(child)
	end
	return out
end

local function cleanOwned(raw: any): { [string]: number }
	local out: { [string]: number } = {}
	if type(raw) ~= "table" then
		return out
	end
	local count = 0
	for key, value in raw :: any do
		if isId(key) and isFinite(value) then
			count += 1
			if count > MAX_OWNED then
				break
			end
			out[key :: string] = math.clamp(value :: number, 0, MAX_NUMBER)
		end
	end
	return out
end

local function cleanReceipts(raw: any): { [string]: boolean }
	local out: { [string]: boolean } = {}
	if type(raw) ~= "table" then
		return out
	end
	local count = 0
	for key, value in raw :: any do
		if isId(key) and value == true then
			count += 1
			if count > MAX_RECEIPTS then
				break
			end
			out[key :: string] = true
		end
	end
	return out
end

-- True when the player may use the item: a Starter item, or one in `owned`.
function CosmeticData.Owns(
	data: { owned: { [string]: number } },
	itemId: string,
	catalog: Catalog
): boolean
	local item = catalog.ById[itemId]
	if not item then
		return false
	end
	return item.Source == "Starter" or data.owned[itemId] ~= nil
end

-- Loadout of a brand-new player: the starter nametag and the starter emote, when the catalog has them.
function CosmeticData.DefaultLoadout(catalog: Catalog): Loadout
	local loadout: Loadout = { emotes = {} }
	-- Deterministic: lowest id per category wins, so the result does not depend on table order.
	local tag: string? = nil
	local emote: string? = nil
	for id, item in catalog.ById do
		if item.Source == "Starter" then
			if item.Category == "Nametag" and (tag == nil or id < tag) then
				tag = id
			elseif item.Category == "Emote" and (emote == nil or id < emote) then
				emote = id
			end
		end
	end
	loadout.nametag = tag
	if emote then
		table.insert(loadout.emotes, emote)
	end
	return loadout
end

function CosmeticData.Default(catalog: Catalog): PlayerCosmetics
	return {
		schemaVersion = SCHEMA_VERSION,
		owned = {},
		loadout = CosmeticData.DefaultLoadout(catalog),
		receipts = {},
	}
end

local function cleanLoadout(raw: any, owned: { [string]: number }, catalog: Catalog): Loadout
	local source: any = if type(raw) == "table" then raw else {}
	local probe = { owned = owned }
	local function pick(value: any, category: string, weapon: string?): string?
		if not isId(value) then
			return nil
		end
		local item = catalog.ById[value]
		if
			item
			and item.Category == category
			and item.Weapon == weapon
			and CosmeticData.Owns(probe, value, catalog)
		then
			return value :: string
		end
		return nil
	end
	local loadout: Loadout = {
		skin = pick(source.skin, "Skin"),
		nametag = pick(source.nametag, "Nametag"),
		effect = pick(source.effect, "Effect"),
		emotes = {},
	}
	for _, info in SLOT_INFO do
		if info.weapon then
			(loadout :: any)[info.field] = pick(source[info.field], info.category, info.weapon)
		end
	end
	if type(source.emotes) == "table" then
		local seen: { [string]: boolean } = {}
		-- ipairs-style read: stop at the first hole, ignore anything but the first MaxEmotes valid entries.
		for index = 1, #(source.emotes :: any) do
			if #loadout.emotes >= catalog.MaxEmotes then
				break
			end
			local id = pick((source.emotes :: any)[index], "Emote")
			if id and not seen[id] then
				seen[id] = true
				table.insert(loadout.emotes, id)
			end
		end
	end
	return loadout
end

-- Any stored shape becomes a valid current-schema table. nil / garbage = a new player.
function CosmeticData.Migrate(raw: any, catalog: Catalog): PlayerCosmetics
	if type(raw) ~= "table" then
		return CosmeticData.Default(catalog)
	end
	local source: any = raw
	local owned = cleanOwned(source.owned)
	local loadout: Loadout
	if type(source.loadout) == "table" then
		loadout = cleanLoadout(source.loadout, owned, catalog)
	else
		loadout = CosmeticData.DefaultLoadout(catalog)
	end
	return {
		schemaVersion = SCHEMA_VERSION,
		owned = owned,
		loadout = loadout,
		receipts = cleanReceipts(source.receipts),
	}
end

-- Invariants a mutation must keep: every loadout entry is a known, owned item of the right category, emotes are
-- unique and at most MaxEmotes.
function CosmeticData.IsValid(data: any, catalog: Catalog): boolean
	if type(data) ~= "table" or type(data.owned) ~= "table" or type(data.receipts) ~= "table" then
		return false
	end
	local loadout = data.loadout
	if type(loadout) ~= "table" or type(loadout.emotes) ~= "table" then
		return false
	end
	local probe = { owned = data.owned }
	local function ok(value: any, category: string, weapon: string?): boolean
		if value == nil then
			return true
		end
		local item = if type(value) == "string" then catalog.ById[value] else nil
		return item ~= nil
			and item.Category == category
			and item.Weapon == weapon
			and CosmeticData.Owns(probe, value, catalog)
	end
	for _, info in SLOT_INFO do
		if info.weapon and not ok(loadout[info.field], info.category, info.weapon) then
			return false
		end
	end
	if
		not (
			ok(loadout.skin, "Skin")
			and ok(loadout.nametag, "Nametag")
			and ok(loadout.effect, "Effect")
		)
	then
		return false
	end
	if #loadout.emotes > catalog.MaxEmotes then
		return false
	end
	local seen: { [string]: boolean } = {}
	for _, id in loadout.emotes do
		if not ok(id, "Emote") or seen[id] then
			return false
		end
		seen[id] = true
	end
	return true
end

function CosmeticData.Clone(data: PlayerCosmetics): PlayerCosmetics
	return deepClone(data) :: PlayerCosmetics
end

function CosmeticData.ClientView(data: PlayerCosmetics): ClientCosmetics
	return { owned = deepClone(data.owned), loadout = deepClone(data.loadout) }
end

-- Adds `itemId` to `data.owned` (mutates). Returns "Granted", "AlreadyOwned" (also for Starter items) or "UnknownItem".
function CosmeticData.AddOwned(
	data: PlayerCosmetics,
	itemId: string,
	now: number,
	catalog: Catalog
): string
	local item = catalog.ById[itemId]
	if not item then
		return "UnknownItem"
	end
	if item.Source == "Starter" or data.owned[itemId] ~= nil then
		return "AlreadyOwned"
	end
	data.owned[itemId] = now
	return "Granted"
end

-- Applies one loadout change to `data` (mutates it only on success). Returns (true) or (false, reason).
--   slot   "Skin" | "Nametag" | "Effect" | "Emote" | "Axe" | "Pickaxe" | "Machete" | "Spear" | "Bow"
--   itemId the item to equip, nil to clear
--   index  Emote only: 1..MaxEmotes (an existing entry is replaced, index = #emotes + 1 appends; emotes stay
--          compact). nil with itemId appends to the first free slot; nil without itemId is invalid for Emote.
-- Reasons (stable codes for the UI): BadSlot, BadIndex, UnknownItem, WrongCategory, NotOwned, Duplicate, Full.
function CosmeticData.SetLoadout(
	data: PlayerCosmetics,
	slot: any,
	itemId: any,
	index: any,
	catalog: Catalog
): (boolean, string?)
	local info = if type(slot) == "string" then SLOT_INFO[slot] else nil
	if not info then
		return false, "BadSlot"
	end
	if itemId ~= nil then
		if not isId(itemId) then
			return false, "UnknownItem"
		end
		local item = catalog.ById[itemId]
		if not item then
			return false, "UnknownItem"
		end
		if item.Category ~= info.category or item.Weapon ~= info.weapon then
			return false, "WrongCategory"
		end
		if not CosmeticData.Owns(data, itemId, catalog) then
			return false, "NotOwned"
		end
	end
	local loadout = data.loadout
	if slot ~= "Emote" then
		if index ~= nil then
			return false, "BadIndex"
		end
		(loadout :: any)[info.field] = itemId
		return true, nil
	end

	local emotes = loadout.emotes
	if index ~= nil then
		if
			not isFinite(index)
			or index ~= math.floor(index)
			or index < 1
			or index > catalog.MaxEmotes
		then
			return false, "BadIndex"
		end
		if index > #emotes + (if itemId ~= nil then 1 else 0) then
			return false, "BadIndex" -- would leave a gap (or clear nothing)
		end
	elseif itemId == nil then
		return false, "BadIndex"
	end
	if itemId == nil then
		table.remove(emotes, index :: number)
		return true, nil
	end
	local existing = table.find(emotes, itemId)
	if existing and existing ~= index then
		return false, "Duplicate"
	end
	if existing then
		return true, nil -- already there
	end
	if index == nil then
		if #emotes >= catalog.MaxEmotes then
			return false, "Full"
		end
		table.insert(emotes, itemId)
	elseif index <= #emotes then
		emotes[index] = itemId
	else
		table.insert(emotes, itemId)
	end
	return true, nil
end

-- Builds the record to store: the old stored record (unknown fields kept) with every known field replaced, the
-- lock set (nil clears it) and the save time stamped.
function CosmeticData.Encode(
	old: any,
	data: PlayerCosmetics,
	lock: any,
	now: number,
	revision: number?
): { [string]: any }
	local record: { [string]: any } = if type(old) == "table" then table.clone(old) else {}
	for key, value in deepClone(data) :: any do
		record[key] = value
	end
	record.schemaVersion = SCHEMA_VERSION
	record.lock = lock
	record.savedAt = now
	if type(revision) == "number" then
		record.revision = revision
	end
	return record
end

return CosmeticData
