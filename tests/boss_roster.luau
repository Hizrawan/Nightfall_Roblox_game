--!nocheck
-- The order of the bosses in one match, their HP, and a boss that survives. Run:   lune run tests/boss_roster

local GameConfig = require("../src/shared/GameConfig")
local MonsterMath = require("../src/shared/MonsterMath")

local rules = GameConfig.Monsters.Boss
local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local plan = MonsterMath.NewBossPlan(rules.FirstNight, rules.NightInterval)
local wanted = {
	"AlphaBeast",
	"FireDragon",
	"AlphaBeast",
	"WaterDragon",
	"AlphaBeast",
	"EarthDragon",
	"AlphaBeast",
	"WindDragon",
	"AlphaBeast",
}
local night = rules.FirstNight
for kills, id in wanted do
	check(`boss {kills} is {id}`, MonsterMath.BossDue(plan, night, rules.Roster) == id)
	check(
		`boss {kills} HP`,
		MonsterMath.BossHealth(1500, rules.HealthGrowth, plan.kills) == 750 * (kills + 1)
	)
	MonsterMath.BossAppeared(plan, id, night)
	if id == "FireDragon" then -- walks away alive: the same dragon again, with the HP it had left
		MonsterMath.BossLeft(plan, 321)
		night += rules.NightInterval
		check("no boss in between", MonsterMath.BossDue(plan, night - 1, rules.Roster) == nil)
		check(
			"same dragon again",
			MonsterMath.BossDue(plan, night, rules.Roster) == id and plan.hp == 321
		)
		MonsterMath.BossAppeared(plan, id, night)
	end
	MonsterMath.BossKilled(plan)
	check("a new boss starts with full HP", plan.hp == nil)
	night += rules.NightInterval
end

print(`{passed} passed, {failed} failed`)
if failed > 0 then
	require("@lune/process").exit(1)
end
