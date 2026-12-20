--!strict
-- TutorialMath + TutorialConfig tests (L9). Pure logic, no Roblox APIs. Run from the project root:
--   lune run tests/tutorial_math
-- Covers: the shipped steps are valid, progress counting (clamp, any order, several events per step, bad amounts),
-- completion, the client payload (current step, done / skipped / unavailable), and ValidateSteps catching broken data.
-- Also checks the reward kit against CosmeticConfig (every TutorialRewards item exists and is Source = "Tutorial", and
-- every Tutorial item is rewarded) and the tutorial reward source in GameConfig.

local CosmeticConfig = require("../src/shared/CosmeticConfig")
local GameConfig = require("../src/shared/GameConfig")
local TutorialConfig = require("../src/shared/TutorialConfig")
local TutorialMath = require("../src/shared/TutorialMath")

local passed, failed = 0, 0
local function check(name: string, condition: boolean)
	if condition then
		passed += 1
	else
		failed += 1
		print("FAIL: " .. name)
	end
end

local STEPS = TutorialConfig.Steps :: { TutorialMath.Step }
local MAX = 50

-- Shipped data ---------------------------------------------------------------------------------------------------
do
	local problems = TutorialMath.ValidateSteps(STEPS, TutorialMath.EventKinds)
	for _, problem in problems do
		print("  " .. problem)
	end
	check("shipped steps are valid", #problems == 0)
	check("there are 5 steps (gather, craft, claim, build, night)", #STEPS == 5)
	check(
		"ById matches Steps",
		TutorialConfig.ById.Craft ~= nil and TutorialConfig.ById.Night ~= nil
	)
	-- every event kind is produced by some step, so no kind is dead
	local used = {}
	for _, step in STEPS do
		for _, kind in step.Events do
			used[kind] = true
		end
	end
	for _, kind in TutorialMath.EventKinds do
		check("event kind is used by a step: " .. kind, used[kind] == true)
	end
	-- every step carries the objective / pointer / target tag metadata the client card and beam use
	for _, step in STEPS do
		check(
			"step objective " .. step.Id,
			type(step.Objective) == "string" and #step.Objective > 0
		)
		check("step pointer " .. step.Id, type(step.Pointer) == "string" and #step.Pointer > 0)
		check(
			"step target tag " .. step.Id,
			type(step.TargetTag) == "string" and #step.TargetTag > 0
		)
	end
end

-- First-time / returning derivation (from Progression.firstSeenAt, no new stored field) ----------------------------
do
	local now = 86400 * 100 + 3600
	check("firstTime: unset firstSeenAt is a new player", TutorialMath.IsFirstTime(0, now))
	check("firstTime: nil is a new player", TutorialMath.IsFirstTime(nil, now))
	check("firstTime: same WIB day is first-time", TutorialMath.IsFirstTime(now - 600, now))
	check("firstTime: next WIB day is returning", not TutorialMath.IsFirstTime(now - 86400, now))
	check(
		"firstTime: future / bad values are treated as new",
		TutorialMath.IsFirstTime(now + 60, now)
	)
	check("firstTime: NaN is treated as new", TutorialMath.IsFirstTime(0 / 0, now))
	-- WIB midnight is 17:00 UTC: one minute before is day 100, one minute after is day 101
	local boundary = 86400 * 100 - 25200 + 86400
	check(
		"firstTime: crosses midnight WIB",
		TutorialMath.IsFirstTime(boundary - 60, boundary - 30)
			and not TutorialMath.IsFirstTime(boundary - 60, boundary + 30)
	)
end

-- Reward kit -----------------------------------------------------------------------------------------------------
do
	check("kit is not empty", #CosmeticConfig.TutorialRewards >= 1)
	local rewarded = {}
	for _, itemId in CosmeticConfig.TutorialRewards do
		local item = CosmeticConfig.ById[itemId]
		check("kit item exists " .. itemId, item ~= nil)
		check("kit item is Source Tutorial " .. itemId, item ~= nil and item.Source == "Tutorial")
		check("kit item is not listed twice " .. itemId, not rewarded[itemId])
		rewarded[itemId] = true
		check("kit receipt id fits (<= 64) " .. itemId, #("Tutorial:" .. itemId) <= 64)
	end
	for _, item in CosmeticConfig.Items do
		if item.Source == "Tutorial" then
			check("Tutorial item is in the kit " .. item.Id, rewarded[item.Id] == true)
		end
	end
	local source = GameConfig.Rewards.Sources.Tutorial
	check("Tutorial reward source is registered", source ~= nil)
	check("Tutorial reward is not session-capped", source ~= nil and source.Capped == false)
	local tutorial = GameConfig.Tutorial
	check("reward id fits (<= 64)", #tutorial.RewardId > 0 and #tutorial.RewardId <= 64)
	check(
		"reward coins are sane",
		tutorial.RewardCoins >= 0 and tutorial.RewardCoins <= GameConfig.Rewards.MaxSingleGrant
	)
	check("reward source name matches", tutorial.RewardSource == "Tutorial")
end

-- Counting -------------------------------------------------------------------------------------------------------
do
	local run = TutorialMath.NewRun()
	check("new run: nothing done", TutorialMath.DoneCount(run, STEPS) == 0)
	check("new run: not all done", not TutorialMath.AllDone(run, STEPS))

	local changed, finished = TutorialMath.Advance(run, STEPS, "Gather", 3, MAX)
	check("gather 3: changed, nothing finished", changed and #finished == 0)
	check("gather 3: progress is 3", run.progress.Gather == 3)
	changed, finished = TutorialMath.Advance(run, STEPS, "Gather", 10, MAX)
	check("gather +10: finishes the step", changed and #finished == 1 and finished[1] == "Gather")
	check("progress is clamped at the target", run.progress.Gather == 5)
	changed, finished = TutorialMath.Advance(run, STEPS, "Gather", 1, MAX)
	check("a finished step ignores further events", not changed and #finished == 0)

	changed = TutorialMath.Advance(run, STEPS, "Nonsense", 1, MAX)
	check("unknown event kind changes nothing", not changed)

	-- steps count in any order
	changed, finished = TutorialMath.Advance(run, STEPS, "Piece", 1, MAX)
	check("build before craft is fine", changed and finished[1] == "Build")
	check("craft still open", not TutorialMath.IsStepDone(run, STEPS[2]))

	-- the Night step listens to two kinds
	changed, finished = TutorialMath.Advance(run, STEPS, "Monster", 1, MAX)
	check("a monster kill finishes the night step", changed and finished[1] == "Night")
	local second = TutorialMath.NewRun()
	changed, finished = TutorialMath.Advance(second, STEPS, "Night", 1, MAX)
	check("surviving a night finishes the night step", changed and finished[1] == "Night")

	TutorialMath.Advance(run, STEPS, "Craft", 1, MAX)
	check("not all done yet (claim missing)", not TutorialMath.AllDone(run, STEPS))
	TutorialMath.Advance(run, STEPS, "Claim", 1, MAX)
	check("all done", TutorialMath.AllDone(run, STEPS) and TutorialMath.DoneCount(run, STEPS) == 5)
end

-- Bad amounts ------------------------------------------------------------------------------------------------------
do
	local run = TutorialMath.NewRun()
	for _, bad in { 0, -5, 0.5, math.huge, -math.huge, 0 / 0 } do
		local changed = TutorialMath.Advance(run, STEPS, "Gather", bad, MAX)
		check("bad amount counts for nothing: " .. tostring(bad), not changed)
	end
	check("bad amounts left no progress", run.progress.Gather == nil or run.progress.Gather == 0)
	local changed = TutorialMath.Advance(run, STEPS, "Gather", ("3" :: any) :: number, MAX)
	check("a string amount is rejected", not changed)
	TutorialMath.Advance(run, STEPS, "Gather", 2.9, MAX)
	check("2.9 counts as 2 (whole numbers only)", run.progress.Gather == 2)
	-- one event is capped at maxAmount, so a cap below the target needs several events
	local capped = TutorialMath.NewRun()
	TutorialMath.Advance(capped, STEPS, "Gather", 1e9, 2)
	check("one event is capped by maxAmount", capped.progress.Gather == 2)
end

-- Payload ----------------------------------------------------------------------------------------------------------
do
	local run = TutorialMath.NewRun()
	TutorialMath.Advance(run, STEPS, "Gather", 5, MAX)
	TutorialMath.Advance(run, STEPS, "Claim", 1, MAX)
	local payload = TutorialMath.Snapshot(run, STEPS, "Active")
	check("payload: state Active", payload.state == "Active")
	check("payload: firstTime defaults to false", payload.firstTime == false)
	local firstPayload = TutorialMath.Snapshot(run, STEPS, "Active", true)
	check("payload: firstTime true when asked", firstPayload.firstTime == true)
	check(
		"payload: step views carry objective / pointer / tag",
		payload.steps[1].objective == STEPS[1].Objective
			and payload.steps[1].pointer == STEPS[1].Pointer
			and payload.steps[1].targetTag == STEPS[1].TargetTag
	)
	check("payload: one view per step", #payload.steps == #STEPS)
	check("payload: current is the first unfinished (Craft = 2)", payload.current == 2)
	check("payload: doneCount 2", payload.doneCount == 2)
	check(
		"payload: step views carry progress",
		payload.steps[1].done and payload.steps[1].progress == 5
	)
	check(
		"payload: unfinished step view",
		not payload.steps[2].done and payload.steps[2].progress == 0
	)

	local done = TutorialMath.Snapshot(TutorialMath.NewRun(), STEPS, "Done")
	check("Done payload ticks every step", done.doneCount == #STEPS and done.current == nil)
	for _, view in done.steps do
		check("Done payload step " .. view.id, view.done and view.progress == view.target)
	end

	local skipped = TutorialMath.Snapshot(run, STEPS, "Skipped")
	check(
		"Skipped payload keeps the real progress, no current step",
		skipped.doneCount == 2 and skipped.current == nil
	)

	local unavailable = TutorialMath.Snapshot(nil, STEPS, "Unavailable")
	check(
		"Unavailable payload works without a run",
		unavailable.doneCount == 0 and #unavailable.steps == #STEPS
	)

	-- the payload must be plain data (it crosses a remote): no functions, no cycles
	local function plain(value: any, depth: number): boolean
		if depth > 6 then
			return false
		end
		local kind = type(value)
		if kind == "table" then
			for key, inner in value do
				if type(key) ~= "string" and type(key) ~= "number" then
					return false
				end
				if not plain(inner, depth + 1) then
					return false
				end
			end
			return true
		end
		return kind == "string" or kind == "number" or kind == "boolean"
	end
	check("payload is plain data", plain(payload, 0))
end

-- ValidateSteps catches broken data ---------------------------------------------------------------------------------
do
	local kinds = TutorialMath.EventKinds
	local function problems(steps: any): number
		return #TutorialMath.ValidateSteps(steps, kinds)
	end
	local good = {
		Id = "A",
		Events = { "Gather" },
		Target = 1,
		Title = "t",
		Text = "x",
		Objective = "o",
		Pointer = "p",
		TargetTag = "ResourceNode",
	}
	local function step(overrides: { [string]: any }): any
		local out: { [string]: any } = table.clone(good)
		for key, value in overrides do
			out[key] = value
		end
		return out
	end
	check("valid sample passes", problems({ good }) == 0)
	check("no steps fails", problems({}) > 0)
	check("duplicate id fails", problems({ good, good }) > 0)
	check("zero target fails", problems({ step({ Target = 0 }) }) > 0)
	check("fractional target fails", problems({ step({ Target = 1.5 }) }) > 0)
	check("no events fails", problems({ step({ Events = {} }) }) > 0)
	check("unknown event fails", problems({ step({ Events = { "Fly" } }) }) > 0)
	check("empty text fails", problems({ step({ Title = "" }) }) > 0)
	check("long id fails", problems({ step({ Id = string.rep("a", 40) }) }) > 0)
	check("missing objective fails", problems({ step({ Objective = "" }) }) > 0)
	check("missing pointer fails", problems({ step({ Pointer = false }) }) > 0)
	check("missing target tag fails", problems({ step({ TargetTag = "" }) }) > 0)
end

print(`{passed} passed, {failed} failed`)
require("@lune/process").exit(if failed > 0 then 1 else 0)
