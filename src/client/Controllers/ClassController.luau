--!strict
-- ClassController (L12): keeps the last ClassUpdated snapshot and sends the class requests. Display only: the
-- server decides ownership, prices and modifiers.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ClassMath = require(ReplicatedStorage.Shared.ClassMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

export type State = {
	available: boolean,
	classes: { [string]: number },
	activeClass: string?,
	rank: number,
	coins: number,
	lockedClass: string?,
	modifiers: { [string]: number },
}

local ClassController = {}

ClassController.Changed = Signal.new()
ClassController.Result = Signal.new()

local state: State = { available = false, classes = {}, rank = 1, coins = 0, modifiers = {} }

function ClassController.Get(): State
	return state
end

function ClassController.Modifier(stat: string): number
	return state.modifiers[stat] or 0
end

-- The cost this player pays right now, for the build and craft menus.
function ClassController.Cost(cost: { [string]: number }, stat: string): { [string]: number }
	return ClassMath.Discount(cost, ClassController.Modifier(stat))
end

function ClassController.Select(classId: string)
	Remotes.get("ClassSelect"):FireServer(classId)
end

function ClassController.Buy(classId: string, level: number, currency: string)
	if level == 1 then
		Remotes.get("ClassUnlock"):FireServer(classId, currency)
	else
		Remotes.get("ClassUpgrade"):FireServer(classId, level, currency)
	end
end

function ClassController.Refresh()
	Remotes.get("RequestClass"):FireServer()
end

function ClassController.Init()
	Remotes.get("ClassUpdated").OnClientEvent:Connect(function(payload: State)
		state = payload
		ClassController.Changed:Fire()
	end)
	Remotes.get("ClassResult").OnClientEvent:Connect(function(result: any)
		ClassController.Result:Fire(result)
	end)
end

function ClassController.Start()
	ClassController.Refresh()
end

return ClassController
