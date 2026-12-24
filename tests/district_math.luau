--!nocheck
-- District mode: filling a match, handing out districts, and equal ground for everybody.
-- Run: lune run tests/district_math

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")

local loaded = {}
local function load(name)
	if loaded[name] then
		return loaded[name]
	end
	loaded[name] = luau.load(fs.readFile(`src/shared/{name}.luau`), {
		debugName = name,
		environment = {
			require = function(target)
				return if target == "GameConfig"
					then { World = { DefaultIslandId = "Island01" } }
					else load(target)
			end,
			script = {
				Parent = setmetatable({}, {
					__index = function(_, key)
						return key
					end,
				}),
			},
			Vector2 = {
				new = function(x, y)
					return { X = x, Y = y }
				end,
				zero = { X = 0, Y = 0 },
			},
			Vector3 = {
				new = function(x, y, z)
					return { X = x, Y = y, Z = z }
				end,
			},
			Color3 = {
				fromRGB = function(r, g, b)
					return { r, g, b }
				end,
			},
		},
	})()
	return loaded[name]
end

local DistrictMath = load("DistrictMath")
local DistrictConfig = load("DistrictConfig")
local WorldConfig = load("WorldConfig")
local ResourceConfig = load("ResourceConfig")
local LootConfig = load("LootConfig")

local passed, failed = 0, 0
local function check(label, ok)
	if ok then
		passed += 1
	else
		failed += 1
		print("FAIL " .. label)
	end
end

local function ids(n)
	local out = {}
	for i = 1, n do
		out[i] = i
	end
	return out
end

-- Every head count from 0 to 30 against every number of free districts.
for free = 0, 12 do
	for n = 0, 30 do
		local groups, left = DistrictMath.Distribute(ids(n), free, 4)
		local seen, big = 0, 0
		for _, group in groups do
			seen += #group
			big = math.max(big, #group)
		end
		check(`{n} players, {free} free: nobody lost`, seen + #left == n)
		check(`{n} players, {free} free: group count`, #groups == math.min(n, free))
		check(`{n} players, {free} free: team size`, big <= 4)
		check(`{n} players, {free} free: only overflow waits`, #left == math.max(0, n - free * 4))
	end
end
local groups = DistrictMath.Distribute(ids(12), 12, 4)
check("12 players play solo", #groups == 12 and #groups[1] == 1)
groups = DistrictMath.Distribute(ids(24), 12, 4)
check("24 players make pairs", #groups == 12 and #groups[12] == 2)

local function one()
	return 1
end
local given = DistrictMath.Assign({ "a", "b", "c" }, { b = 1, c = 1 }, 12, one)
check("first pick wins", given.b == 1)
check("late pick and no pick get others", given.a ~= 1 and given.c ~= 1 and given.a ~= given.c)
given = DistrictMath.Assign({ "a" }, { a = 99 }, 12, one)
check("invalid pick is replaced", given.a == 1)
given = DistrictMath.Assign({ "a", "b", "c" }, {}, 2, one)
check("more groups than districts", given.a and given.b and given.c == nil)

check("somebody stands: no countdown", DistrictMath.WipeDeadline(1, 5, 100, 90) == nil)
check("countdown starts now", DistrictMath.WipeDeadline(0, nil, 100, 90) == 190)
check("countdown keeps its start", DistrictMath.WipeDeadline(0, 50, 100, 90) == 140)

-- Ground: same distances, no overlaps, same worth.
local kinds = {}
for _, zone in WorldConfig.Zones do
	kinds[zone.Kind] = kinds[zone.Kind] or {}
	table.insert(kinds[zone.Kind], zone)
end
check("12 districts", #kinds.District == 12 and #DistrictConfig.List == 12)
check("12 wilds", #kinds.Wild == 12)
local function distance(a, b)
	return math.sqrt((a.Center.X - b.Center.X) ^ 2 + (a.Center.Y - b.Center.Y) ^ 2)
end
local arena = kinds.Arena[1]
for index, zone in WorldConfig.Zones do
	local out = math.sqrt(zone.Center.X ^ 2 + zone.Center.Y ^ 2)
	check(`{zone.Id} on the island`, out + zone.Radius <= WorldConfig.IslandRadius)
	for other = index + 1, #WorldConfig.Zones do
		local b = WorldConfig.Zones[other]
		check(`{zone.Id} and {b.Id} apart`, distance(zone, b) >= zone.Radius + b.Radius)
	end
end
for _, kind in { "District", "Wild" } do
	for _, zone in kinds[kind] do
		check(
			`{zone.Id}: as far from the middle`,
			math.abs(distance(zone, arena) - distance(kinds[kind][1], arena)) < 0.01
		)
		check(
			`{zone.Id}: same size`,
			zone.Radius == kinds[kind][1].Radius and zone.Inner == kinds[kind][1].Inner
		)
	end
end
for index, zone in kinds.District do
	check(`{zone.Id}: own wilds`, math.abs(distance(zone, kinds.Wild[index]) - 240) < 0.01)
	local nearest = math.huge
	for other, b in kinds.District do
		if other ~= index then
			nearest = math.min(nearest, distance(zone, b))
		end
	end
	check(
		`{zone.Id}: neighbour distance`,
		math.abs(nearest - 2 * 575 * math.sin(math.rad(11.5))) < 1
	)
end
for _, tables in { ResourceConfig.ZoneNodes, LootConfig.ZoneChests } do
	for key in tables do
		check(`"{key}" is a zone kind`, kinds[key] ~= nil)
	end
end
for _, node in { "Tree", "Rock", "Bush", "BerryBush", "WaterSpring", "ScrapPile", "MedCrate" } do
	check(`every district has {node}`, (ResourceConfig.ZoneNodes.District[node] or 0) > 0)
end

print(`district_math: {passed} passed, {failed} failed`)
process.exit(if failed == 0 then 0 else 1)
