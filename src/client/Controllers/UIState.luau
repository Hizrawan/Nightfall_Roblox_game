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

-- Only one panel is open at a time: a panel sets "panel" to its name when it opens and hides itself when another name
-- comes. This clears the name again however the panel was closed (X, menu button, end of the lobby ...), so the panel of a
-- lobby circle knows when it may come back. Call it once per panel, with the frame that is shown and hidden.
function UIState.track(name: string, frame: GuiObject)
	frame:GetPropertyChangedSignal("Visible"):Connect(function()
		if not frame.Visible and values.panel == name then
			UIState.set("panel", nil)
		end
	end)
end

function UIState.get(key: string): any
	return values[key]
end

return UIState
