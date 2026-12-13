--!strict
-- Pure-logic tests (M18). No Roblox APIs: run outside Studio with Lune from the project root:
--   lune run tests/run
-- Add a test with `check(name, condition)`. Exit code 1 on any failure.

local MonsterMath = require("../src/shared/MonsterMath")
local SurvivalMath = require("../src/shared/SurvivalMath")
local CombatMath = require("../src/shared/CombatMath")

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

-- MonsterMath
check("day has no hostiles", MonsterMath.HostileFraction("Day", 0.5, 0.4) == 0)
check("prep ramps", math.abs(MonsterMath.HostileFraction("NightPreparation", 0.5, 0.4) - 0.2) < 1e-9)
check("raid is full", MonsterMath.HostileFraction("RaidActive", 0, 0.4) == 1)
check("ending fades", math.abs(MonsterMath.HostileFraction("NightEnding", 0.25, 0.4) - 0.75) < 1e-9)
check("no players no hostiles", MonsterMath.HostileTarget(1, 0, 1, 2, 0.1, 30) == 0)
check("budget caps hostiles", MonsterMath.HostileTarget(1, 50, 1, 2, 0.1, 30) == 30)
check("night 1 has no growth", MonsterMath.HostileTarget(1, 2, 1, 2, 0.5, 30) == 4)
check("night 3 grows", MonsterMath.HostileTarget(1, 2, 3, 2, 0.5, 30) == 8)
check("animals only by day", MonsterMath.AnimalTarget("RaidActive", 4, 2, 1, 12) == 0)
check("animals capped", MonsterMath.AnimalTarget("Day", 20, 2, 1, 12) == 12)
check("threat pulls target", MonsterMath.TargetScore(30, 10, 2) < MonsterMath.TargetScore(20, 0, 2))
check("weighted all zero", MonsterMath.PickWeighted({ 0, 0 }, 0.5) == nil)
check("weighted first", MonsterMath.PickWeighted({ 1, 3 }, 0.1) == 1)
check("weighted second", MonsterMath.PickWeighted({ 1, 3 }, 0.9) == 2)
check("weighted roll 1 stays in range", MonsterMath.PickWeighted({ 1, 3 }, 1) == 2)
check("weighted skips trailing zero", MonsterMath.PickWeighted({ 1, 0 }, 1) == 1)
check("flat distance", MonsterMath.FlatDistance(0, 0, 3, 4) == 5)

-- SurvivalMath
check("decay", math.abs(SurvivalMath.Decay(10, 30, 15) - 8) < 1e-9)
check("decay floors at 0", SurvivalMath.Decay(1, 1000, 1) == 0)
check("regen needs both above", SurvivalMath.CanRegen(80, 100, 80, 100, 0.5))
check("regen blocked by thirst", not SurvivalMath.CanRegen(80, 100, 50, 100, 0.5))

-- CombatMath
check("arc straight ahead", CombatMath.InArc(0, 1, 0, 5, 90))
check("arc behind", not CombatMath.InArc(0, 1, 0, -5, 90))
check("arc edge outside", not CombatMath.InArc(0, 1, 5, 4, 60))
check("arc point blank always hits", CombatMath.InArc(0, 1, 0, -1, 10))
check("arc zero look vector", not CombatMath.InArc(0, 0, 0, 5, 90))

print(`{passed} passed, {failed} failed`)
if failed > 0 then
	error("tests failed")
end
