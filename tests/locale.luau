-- Every text exists in Indonesian and English, with the same placeholders, and everything the UI looks up exists.
-- Run: lune run tests/locale
local fs = require("@lune/fs")
local luau = require("@lune/luau")

local SHARED = "src/shared/"
local passed, failed = 0, 0
local function check(name, ok)
	if ok then
		passed += 1
	else
		failed += 1
		print("FAIL " .. name)
	end
end

local localeId = "en-us"
local function load(name)
	local env = setmetatable({
		game = {
			GetService = function()
				return { RobloxLocaleId = localeId }
			end,
		},
	}, { __index = getfenv() })
	return luau.load(
		fs.readFile(SHARED .. name .. ".luau"),
		{ debugName = name, environment = env }
	)()
end

local source = fs.readFile(SHARED .. "Locale.luau")
local split = string.find(source, "local ENGLISH", 1, true)
local function keysOf(text)
	local keys = {}
	for key, value in string.gmatch(text, '%["([%w%._]+)"%]%s*=%s*"([^\n]*)",\n') do
		check(`{key}: only once per language`, keys[key] == nil)
		keys[key] = value
	end
	return keys
end
local id, en = keysOf(string.sub(source, 1, split)), keysOf(string.sub(source, split))
local function specs(text)
	local list = {}
	for spec in string.gmatch(text, "%%[%d%.]*([%a%%])") do
		table.insert(list, spec)
	end
	return table.concat(list)
end
-- Texts shown with Locale.get may contain a plain "%"; those are never formatted.
for key, value in id do
	check(`{key}: in English too`, en[key] ~= nil)
	if en[key] and not string.find(key, "^class%.%a+%.%d$") then
		check(`{key}: same placeholders`, specs(value) == specs(en[key]))
	end
end
for key in en do
	check(`{key}: in Indonesian too`, id[key] ~= nil)
end

local function has(key)
	check(`{key} exists`, en[key] ~= nil and id[key] ~= nil)
end
for missionId in load("MissionConfig").ById do
	has(`mission.{missionId}.name`)
	has(`mission.{missionId}.text`)
end
for _, def in load("AchievementConfig") do
	has(`badge.{def.Id}.name`)
	has(`badge.{def.Id}.text`)
	has(`badge.{def.Id}.tip`)
	check(`{def.Id} pays Coins`, def.Coins > 0)
end
for _, def in load("OnceMissionConfig").List do
	has(`once.{def.Id}.name`)
	has(`once.{def.Id}.text`)
	has(`once.{def.Id}.go`)
end
for classId, def in load("ClassConfig").Classes do
	has(`class.{classId}.role`)
	has(`class.{classId}.tag`)
	for index in def.Levels do
		has(`class.{classId}.{index}`)
	end
end
for _, item in load("CosmeticConfig").Items do
	has("cosmetic." .. item.Id)
	has("cos.cat." .. item.Category)
	has("cos.info." .. item.Category)
	has("cos.rarity." .. item.Rarity)
	has("cos.hint." .. item.Source)
end
for _, board in load("LeaderboardConfig").Boards do
	has(`board.{board.Id}.title`)
	has(`board.{board.Id}.hint`)
end
for _, nodeType in
	{ "Bush", "BerryBush", "ScrapPile", "FuelDrum", "RadioCrate", "MedCrate", "WaterSpring" }
do
	has("gather.action." .. nodeType)
	has("node." .. nodeType)
end
for _, category in load("ModerationConfig").ReportCategories do
	has("report.cat." .. category.Id)
end

-- Keys written out in the code.
local function scan(folder)
	for _, name in fs.readDir(folder) do
		local path = folder .. "/" .. name
		if fs.isDir(path) then
			scan(path)
		elseif string.sub(name, -5) == ".luau" then
			local code = fs.readFile(path)
			for _, call in
				{ "Locale%.get%(%s*", "Locale%.format%(%s*", "WorldText%.Set%([^,\n]+,%s*" }
			do
				for key in string.gmatch(code, call .. '"([%w%._]+)"%s*[,%)]') do
					check(`{name}: {key} exists`, en[key] ~= nil)
				end
			end
		end
	end
end
scan("src")

localeId = "id-id"
local Indonesian = load("Locale")
localeId = "en-us"
local English = load("Locale")
check(
	"follows the Roblox language",
	Indonesian.get("missions.claim") == "Klaim" and English.get("missions.claim") == "Claim"
)
check(
	"a mission text shows its target",
	English.format("mission.GatherWood.text", 100) == "Gather 100 Wood"
)
check("unknown result code has a text", English.reason("missions.msg.", nil) == "Failed.")
check(
	"duration",
	Indonesian.duration(2 * 86400 + 3 * 3600) == "2 hari 3 jam" and English.duration(59) == "0 min"
)

print(`locale: {passed} passed, {failed} failed`)
if failed > 0 then
	error("tests failed")
end
