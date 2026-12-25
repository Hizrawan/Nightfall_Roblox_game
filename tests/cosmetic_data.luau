--!strict
-- CosmeticData + CosmeticConfig tests (L7). Pure logic, no Roblox APIs. Run from the project root:
--   lune run tests/cosmetic_data
-- Covers: catalog rules (visual-only fields, unique ids, reward tables point at real items), ownership
-- (Starter items implicit), migration of garbage, loadout rules (slots, category, ownership, emote compaction,
-- duplicates, limit), invariants and Encode.

local CosmeticConfig = require("../src/shared/CosmeticConfig")
local CosmeticData = require("../src/shared/CosmeticData")
local AchievementConfig = require("../src/shared/AchievementConfig")
local ProgressionConfig = require("../src/shared/ProgressionConfig")

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local CATALOG = CosmeticConfig :: any

-- Catalog -----------------------------------------------------------------------------------------------------
do
	local seen = {}
	local allowed = {
		Skin = { "Head", "Torso", "Arms", "Legs" },
		Nametag = { "Title", "TitleColor" },
		Effect = { "Trail" },
		Emote = { "AnimationId" },
		Weapon = { "Weapon", "Swing" },
	}
	local common = { Id = true, Category = true, Rarity = true, Source = true }
	for _, item in CosmeticConfig.Items do
		check("unique id " .. item.Id, not seen[item.Id])
		seen[item.Id] = true
		check("id length " .. item.Id, #item.Id > 0 and #item.Id <= 64)
		check("known category " .. item.Id, allowed[item.Category] ~= nil)
		check(
			"known source " .. item.Id,
			item.Source == "Starter"
				or item.Source == "Rank"
				or item.Source == "Achievement"
				or item.Source == "Shop"
				or item.Source == "Tutorial"
		)
		-- GDD 8.1: only visual fields of its own category (no transparency / size / material / stats).
		local ok = true
		for key in item :: any do
			local isCommon = common[key] == true
			local isOwn = table.find(allowed[item.Category] or {}, key) ~= nil
			if not isCommon and not isOwn then
				ok = false
				print("  unexpected field " .. tostring(key) .. " on " .. item.Id)
			end
		end
		check("visual-only fields " .. item.Id, ok)
		for _, key in { "Head", "Torso", "Arms", "Legs", "TitleColor", "Trail", "Swing" } do
			local rgb = (item :: any)[key]
			if rgb ~= nil then
				local good = type(rgb) == "table" and #rgb == 3
				for _, channel in rgb or {} do
					good = good and channel >= 0 and channel <= 255
				end
				check("rgb ok " .. item.Id .. "." .. key, good)
			end
		end
		if item.Category == "Weapon" then
			check(
				"weapon skin has a slot " .. item.Id,
				table.find(CosmeticConfig.WeaponSlots, item.Weapon) ~= nil
			)
		end
		if item.Category == "Nametag" then
			check(
				"nametag has a title " .. item.Id,
				type(item.Title) == "string" and #item.Title > 0 and #item.Title <= 20
			)
		end
		if item.Category == "Emote" then
			check("emote has an animation field " .. item.Id, type(item.AnimationId) == "string")
		end
	end
	-- weapon skins: every tool of a slot is a known slot, every slot has at least two skins
	local perSlot = {}
	for _, item in CosmeticConfig.Items do
		if item.Weapon then
			perSlot[item.Weapon] = (perSlot[item.Weapon] or 0) + 1
		end
	end
	for _, slot in CosmeticConfig.WeaponSlots do
		check("skins for " .. slot, (perSlot[slot] or 0) >= 2)
	end
	for tool, slot in CosmeticConfig.WeaponSlotOf do
		check("slot of " .. tool, table.find(CosmeticConfig.WeaponSlots, slot) ~= nil)
	end
	-- rewards point at real items of the right source
	for _, reward in CosmeticConfig.RankRewards do
		local item = CosmeticConfig.ById[reward.Item]
		check("rank reward item exists " .. reward.Item, item ~= nil)
		check("rank reward source " .. reward.Item, item ~= nil and item.Source == "Rank")
		check(
			"rank reward level in range " .. reward.Item,
			reward.Level >= 1 and reward.Level <= ProgressionConfig.MaxLevel
		)
	end
	local achievementIds = {}
	for _, def in AchievementConfig do
		achievementIds[def.Id] = true
	end
	for achievementId, itemId in CosmeticConfig.AchievementRewards do
		check("achievement exists " .. achievementId, achievementIds[achievementId] == true)
		local item = CosmeticConfig.ById[itemId]
		check("achievement reward item " .. itemId, item ~= nil and item.Source == "Achievement")
	end
	-- every non-starter, non-shop item is reachable, and nothing is granted twice from two tables
	local granted = {}
	for _, reward in CosmeticConfig.RankRewards do
		granted[reward.Item] = (granted[reward.Item] or 0) + 1
	end
	for _, itemId in CosmeticConfig.AchievementRewards do
		granted[itemId] = (granted[itemId] or 0) + 1
	end
	for _, item in CosmeticConfig.Items do
		if item.Source == "Rank" or item.Source == "Achievement" then
			check("reachable " .. item.Id, granted[item.Id] == 1)
		else
			check("not granted by tables " .. item.Id, granted[item.Id] == nil)
		end
	end
end

-- Default / ownership ----------------------------------------------------------------------------------------
local default = CosmeticData.Default(CATALOG)
check("default valid", CosmeticData.IsValid(default, CATALOG))
check("default nametag is the starter tag", default.loadout.nametag == "TagSurvivor")
check(
	"default emote is the starter emote",
	#default.loadout.emotes == 1 and default.loadout.emotes[1] == "EmoteWave"
)
check("default has no skin/effect", default.loadout.skin == nil and default.loadout.effect == nil)
check(
	"starter owned without storing",
	CosmeticData.Owns(default, "TagSurvivor", CATALOG) and next(default.owned) == nil
)
check("non-starter not owned", not CosmeticData.Owns(default, "SkinRaider", CATALOG))
check("unknown not owned", not CosmeticData.Owns(default, "Nope", CATALOG))

-- AddOwned ---------------------------------------------------------------------------------------------------
do
	local data = CosmeticData.Default(CATALOG)
	check("add grants", CosmeticData.AddOwned(data, "SkinRaider", 100, CATALOG) == "Granted")
	check("add stores time", data.owned.SkinRaider == 100)
	check(
		"add twice",
		CosmeticData.AddOwned(data, "SkinRaider", 200, CATALOG) == "AlreadyOwned"
			and data.owned.SkinRaider == 100
	)
	check(
		"add starter",
		CosmeticData.AddOwned(data, "TagSurvivor", 1, CATALOG) == "AlreadyOwned"
			and data.owned.TagSurvivor == nil
	)
	check("add unknown", CosmeticData.AddOwned(data, "Nope", 1, CATALOG) == "UnknownItem")
end

-- Migrate ----------------------------------------------------------------------------------------------------
do
	check("nil -> default", CosmeticData.IsValid(CosmeticData.Migrate(nil, CATALOG), CATALOG))
	check("string -> default", CosmeticData.Migrate("x", CATALOG).loadout.nametag == "TagSurvivor")
	local garbage = CosmeticData.Migrate({
		owned = { SkinRaider = 5, [""] = 1, Bad = "x", Inf = math.huge, Future = 7 },
		loadout = {
			skin = "SkinApex", -- not owned
			nametag = "SkinRaider", -- wrong category
			effect = 42,
			emotes = { "EmoteWave", "EmoteWave", "Nope", "EmoteCheer", "EmotePoint", "EmoteDance" },
		},
		receipts = { r1 = true, r2 = "no", [5] = true },
	}, CATALOG)
	check("migrated is valid", CosmeticData.IsValid(garbage, CATALOG))
	check(
		"keeps owned ids even if the catalog does not know them",
		garbage.owned.Future == 7 and garbage.owned.SkinRaider == 5
	)
	check(
		"drops garbage owned",
		garbage.owned[""] == nil and garbage.owned.Bad == nil and garbage.owned.Inf == nil
	)
	check("drops unowned skin", garbage.loadout.skin == nil)
	check("drops wrong category", garbage.loadout.nametag == nil)
	check("drops non-string effect", garbage.loadout.effect == nil)
	check(
		"emotes: starter only (others not owned), no duplicates",
		#garbage.loadout.emotes == 1 and garbage.loadout.emotes[1] == "EmoteWave"
	)
	check("receipts cleaned", garbage.receipts.r1 == true and garbage.receipts.r2 == nil)
	local owned = CosmeticData.Migrate({
		owned = { EmoteCheer = 1, EmotePoint = 1, EmoteDance = 1 },
		loadout = { emotes = { "EmoteCheer", "EmotePoint", "EmoteDance", "EmoteWave" } },
	}, CATALOG)
	check("emotes capped at MaxEmotes", #owned.loadout.emotes == CosmeticConfig.MaxEmotes)
	check(
		"loadout without table gets the default",
		#CosmeticData.Migrate({ owned = {} }, CATALOG).loadout.emotes == 1
	)
	check(
		"empty stored loadout stays empty",
		#CosmeticData.Migrate({ loadout = {} }, CATALOG).loadout.emotes == 0
	)
end

-- SetLoadout -------------------------------------------------------------------------------------------------
do
	local function fresh()
		local d = CosmeticData.Default(CATALOG)
		for _, id in
			{
				"SkinRaider",
				"SkinVeteran",
				"TagWarden",
				"TrailEmber",
				"EmoteCheer",
				"EmotePoint",
				"EmoteDance",
			}
		do
			CosmeticData.AddOwned(d, id, 1, CATALOG)
		end
		return d
	end
	local d = fresh()
	local ok, reason = CosmeticData.SetLoadout(d, "Skin", "SkinRaider", nil, CATALOG)
	check("equip skin", ok and d.loadout.skin == "SkinRaider" and reason == nil)
	ok = CosmeticData.SetLoadout(d, "Skin", "SkinVeteran", nil, CATALOG)
	check("replace skin", ok and d.loadout.skin == "SkinVeteran")
	ok = CosmeticData.SetLoadout(d, "Skin", nil, nil, CATALOG)
	check("clear skin", ok and d.loadout.skin == nil)
	ok = CosmeticData.SetLoadout(d, "Nametag", "TagWarden", nil, CATALOG)
	check("equip nametag", ok and d.loadout.nametag == "TagWarden")
	ok = CosmeticData.SetLoadout(d, "Effect", "TrailEmber", nil, CATALOG)
	check("equip effect", ok and d.loadout.effect == "TrailEmber")

	local function rejects(name: string, slot: any, item: any, index: any, expected: string)
		local before = CosmeticData.Clone(d)
		local done, why = CosmeticData.SetLoadout(d, slot, item, index, CATALOG)
		check(name .. " rejected", done == false)
		check(name .. " reason " .. expected, why == expected)
		check(
			name .. " leaves data untouched",
			CosmeticData.IsValid(d, CATALOG)
				and d.loadout.skin == before.loadout.skin
				and table.concat(d.loadout.emotes, ",")
					== table.concat(before.loadout.emotes, ",")
		)
	end
	rejects("bad slot", "Hat", "SkinRaider", nil, "BadSlot")
	rejects("slot not a string", 5, "SkinRaider", nil, "BadSlot")
	rejects("not owned", "Skin", "SkinApex", nil, "NotOwned")
	rejects("shop item not owned", "Skin", "SkinSand", nil, "NotOwned")
	rejects("wrong category", "Skin", "TagWarden", nil, "WrongCategory")
	rejects("unknown item", "Skin", "Nope", nil, "UnknownItem")
	rejects("item not a string", "Skin", {}, nil, "UnknownItem")
	rejects("index on a non-emote slot", "Skin", "SkinRaider", 1, "BadIndex")

	-- emotes: starts as { EmoteWave }
	ok = CosmeticData.SetLoadout(d, "Emote", "EmoteCheer", nil, CATALOG)
	check("append emote", ok and #d.loadout.emotes == 2 and d.loadout.emotes[2] == "EmoteCheer")
	ok = CosmeticData.SetLoadout(d, "Emote", "EmotePoint", 3, CATALOG)
	check("emote at next index", ok and d.loadout.emotes[3] == "EmotePoint")
	rejects("emotes full", "Emote", "EmoteDance", nil, "Full")
	ok = CosmeticData.SetLoadout(d, "Emote", "EmoteDance", 2, CATALOG)
	check(
		"replace emote at index",
		ok and d.loadout.emotes[2] == "EmoteDance" and #d.loadout.emotes == 3
	)
	rejects("duplicate emote elsewhere", "Emote", "EmoteWave", 2, "Duplicate")
	ok = CosmeticData.SetLoadout(d, "Emote", "EmoteWave", 1, CATALOG)
	check("same emote same index is a no-op", ok and d.loadout.emotes[1] == "EmoteWave")
	rejects("index 0", "Emote", "EmoteWave", 0, "BadIndex")
	rejects("index too high", "Emote", "EmoteWave", 4, "BadIndex")
	rejects("fractional index", "Emote", "EmoteWave", 1.5, "BadIndex")
	rejects("nan index", "Emote", "EmoteWave", 0 / 0, "BadIndex")
	rejects("clear without index", "Emote", nil, nil, "BadIndex")
	ok = CosmeticData.SetLoadout(d, "Emote", nil, 1, CATALOG)
	check(
		"clear first emote compacts",
		ok
			and #d.loadout.emotes == 2
			and d.loadout.emotes[1] == "EmoteDance"
			and d.loadout.emotes[2] == "EmotePoint"
	)
	rejects("clear past the end", "Emote", nil, 3, "BadIndex")
	d = fresh()
	d.loadout.emotes = {}
	rejects("gap: index 2 on an empty list", "Emote", "EmoteCheer", 2, "BadIndex")
	check("data still valid after everything", CosmeticData.IsValid(d, CATALOG))
end

-- IsValid ----------------------------------------------------------------------------------------------------
do
	local d = CosmeticData.Default(CATALOG)
	d.loadout.skin = "SkinRaider"
	check("unowned skin in loadout is invalid", not CosmeticData.IsValid(d, CATALOG))
	d = CosmeticData.Default(CATALOG)
	d.loadout.emotes = { "EmoteWave", "EmoteWave" }
	check("duplicate emotes invalid", not CosmeticData.IsValid(d, CATALOG))
	d = CosmeticData.Default(CATALOG)
	d.loadout.nametag = "EmoteWave"
	check("wrong category invalid", not CosmeticData.IsValid(d, CATALOG))
	check("non-table invalid", not CosmeticData.IsValid(5, CATALOG))
end

-- Weapon skins -------------------------------------------------------------------------------------------------
do
	local d = CosmeticData.Default(CATALOG)
	CosmeticData.AddOwned(d, "AxeEmberDrake", 1, CATALOG)
	CosmeticData.AddOwned(d, "BowSakura", 1, CATALOG)
	check("equip axe skin", (CosmeticData.SetLoadout(d, "Axe", "AxeEmberDrake", nil, CATALOG)))
	check("equip bow skin", (CosmeticData.SetLoadout(d, "Bow", "BowSakura", nil, CATALOG)))
	check(
		"both stay equipped",
		d.loadout.axe == "AxeEmberDrake"
			and d.loadout.bow == "BowSakura"
			and CosmeticData.IsValid(d, CATALOG)
	)
	local done, why = CosmeticData.SetLoadout(d, "Spear", "AxeEmberDrake", nil, CATALOG)
	check("axe skin on a spear is refused", done == false and why == "WrongCategory")
	done, why = CosmeticData.SetLoadout(d, "Axe", "AxeFrostShard", nil, CATALOG)
	check("unowned weapon skin is refused", done == false and why == "NotOwned")
	done = CosmeticData.SetLoadout(d, "Skin", "AxeEmberDrake", nil, CATALOG)
	check("weapon skin is not a body skin", done == false)
	local back = CosmeticData.Migrate(CosmeticData.Encode(nil, d, nil, 1), CATALOG)
	check(
		"weapon skins survive a save",
		back.loadout.axe == "AxeEmberDrake" and back.loadout.bow == "BowSakura"
	)
	d.loadout.spear = "AxeEmberDrake"
	check("a skin in the wrong slot is invalid", not CosmeticData.IsValid(d, CATALOG))
	check("... and dropped by a load", CosmeticData.Migrate(d, CATALOG).loadout.spear == nil)
	d.loadout.spear = nil
	check(
		"take off",
		(CosmeticData.SetLoadout(d, "Axe", nil, nil, CATALOG)) and d.loadout.axe == nil
	)
end

-- ClientView / Encode ----------------------------------------------------------------------------------------
do
	local d = CosmeticData.Default(CATALOG)
	d.receipts.abc = true
	local view: any = CosmeticData.ClientView(d)
	check(
		"client view hides receipts",
		view.receipts == nil and view.owned ~= nil and view.loadout ~= nil
	)
	view.loadout.emotes[1] = "x"
	check("client view is a copy", d.loadout.emotes[1] == "EmoteWave")
	local record = CosmeticData.Encode(
		{ futureField = 9, lock = { serverId = "old" } },
		d,
		{ serverId = "me", at = 5 },
		77
	)
	check("encode keeps unknown fields", record.futureField == 9)
	check(
		"encode sets lock and time",
		record.lock.serverId == "me" and record.savedAt == 77 and record.schemaVersion == 1
	)
	check("encode clears lock", CosmeticData.Encode(nil, d, nil, 1).lock == nil)
end

print(`cosmetic_data: {passed} passed, {failed} failed`)
if failed > 0 then
	require("@lune/process").exit(1)
end
