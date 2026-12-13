--!strict
-- UIState: tiny shared store so HUD modules can read what other UI modules already received
-- (flag payload, extraction payload, my victories) without a second remote. Display data only;
-- never used for gameplay decisions. Not a controller.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Signal = require(ReplicatedStorage.Shared.Util.Signal)

local UIState = {}

-- Fires (key: string, value: any) whenever a value is set.
UIState.Changed = Signal.new()

local values: { [string]: any } = {}

function UIState.set(key: string, value: any)
	values[key] = value
	UIState.Changed:Fire(key, value)
end

function UIState.get(key: string): any
	return values[key]
end

return UIState
