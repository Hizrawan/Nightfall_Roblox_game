--!strict
-- L9 pure logic of the beginner guide (GDD Phase 2 Bab 10): step progress, completion and the payload shape.
-- No Roblox APIs, so Lune can test it. The steps are passed in (shared modules cannot require siblings under Lune).
-- TutorialService owns the state and the rewards; this module only counts.

export type Step = {
	Id: string,
	Events: { string },
	Target: number,
	Title: string,
	Text: string,
}

-- Per-player progress of the running guide.
export type Run = {
	progress: { [string]: number },
}

export type State = "Active" | "Done" | "Skipped" | "Unavailable" | "Disabled"

export type StepView = {
	id: string,
	title: string,
	text: string,
	progress: number,
	target: number,
	done: boolean,
}

-- S->C payload (remote TutorialUpdated). `current` = index (1-based) of the first unfinished step, nil when none.
export type Payload = {
	state: State,
	steps: { StepView },
	current: number?,
	doneCount: number,
}

local TutorialMath = {}

function TutorialMath.NewRun(): Run
	return { progress = {} }
end

local function progressOf(run: Run, step: Step): number
	return math.min(run.progress[step.Id] or 0, step.Target)
end

function TutorialMath.IsStepDone(run: Run, step: Step): boolean
	return progressOf(run, step) >= step.Target
end

function TutorialMath.DoneCount(run: Run, steps: { Step }): number
	local count = 0
	for _, step in steps do
		if TutorialMath.IsStepDone(run, step) then
			count += 1
		end
	end
	return count
end

function TutorialMath.AllDone(run: Run, steps: { Step }): boolean
	return #steps > 0 and TutorialMath.DoneCount(run, steps) == #steps
end

-- Adds `amount` of event `kind` to every unfinished step that listens to it. Progress is clamped at the target and
-- a bad amount (not a finite whole number >= 1) counts for nothing; `maxAmount` caps one event.
-- Returns whether anything changed and the ids of the steps this event finished.
function TutorialMath.Advance(
	run: Run,
	steps: { Step },
	kind: string,
	amount: number,
	maxAmount: number
): (boolean, { string })
	local finished: { string } = {}
	if type(amount) ~= "number" or amount ~= amount or amount < 1 or amount == math.huge then
		return false, finished
	end
	local add = math.min(math.floor(amount), maxAmount)
	local changed = false
	for _, step in steps do
		if table.find(step.Events, kind) and not TutorialMath.IsStepDone(run, step) then
			local before = progressOf(run, step)
			local after = math.min(before + add, step.Target)
			run.progress[step.Id] = after
			changed = true
			if after >= step.Target then
				table.insert(finished, step.Id)
			end
		end
	end
	return changed, finished
end

function TutorialMath.Snapshot(run: Run?, steps: { Step }, state: State): Payload
	local views: { StepView } = {}
	local current: number? = nil
	local done = 0
	for index, step in steps do
		local progress = if run then progressOf(run, step) else 0
		local isDone = progress >= step.Target
		if state == "Done" then
			progress, isDone = step.Target, true -- a finished guide shows every step ticked
		end
		if isDone then
			done += 1
		elseif current == nil then
			current = index
		end
		table.insert(views, {
			id = step.Id,
			title = step.Title,
			text = step.Text,
			progress = progress,
			target = step.Target,
			done = isDone,
		})
	end
	if state ~= "Active" then
		current = nil
	end
	return { state = state, steps = views, current = current, doneCount = done }
end

-- Sanity check of a steps table (tests/tutorial_math and release_check use it): unique ids, positive whole targets,
-- known event kinds. Returns a list of problems (empty = fine).
function TutorialMath.ValidateSteps(steps: { Step }, kinds: { string }): { string }
	local problems: { string } = {}
	local seen: { [string]: boolean } = {}
	if #steps == 0 then
		table.insert(problems, "no steps")
	end
	for index, step in steps do
		local label = `step {index} ({tostring(step.Id)})`
		if type(step.Id) ~= "string" or #step.Id == 0 or #step.Id > 32 then
			table.insert(problems, `{label}: bad id`)
		elseif seen[step.Id] then
			table.insert(problems, `{label}: duplicate id`)
		else
			seen[step.Id] = true
		end
		if
			type(step.Target) ~= "number"
			or step.Target < 1
			or step.Target ~= math.floor(step.Target)
		then
			table.insert(problems, `{label}: Target must be a whole number >= 1`)
		end
		if type(step.Events) ~= "table" or #step.Events == 0 then
			table.insert(problems, `{label}: no events`)
		else
			for _, kind in step.Events do
				if not table.find(kinds, kind) then
					table.insert(problems, `{label}: unknown event {tostring(kind)}`)
				end
			end
		end
		if
			type(step.Title) ~= "string"
			or #step.Title == 0
			or type(step.Text) ~= "string"
			or #step.Text == 0
		then
			table.insert(problems, `{label}: missing text`)
		end
	end
	return problems
end

TutorialMath.EventKinds = { "Gather", "Craft", "Claim", "Piece", "Night", "Monster" }

return TutorialMath
