--!strict
-- PadInput: everything about a controller (gamepad) in one place: which button does what, the names on the screen, and
-- which panel is open. Not a controller; GamepadController decides when each set of buttons works.
-- Buttons run through the Input Action System: one InputContext per situation, one InputAction per button.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Locale = require(ReplicatedStorage.Shared.Locale)

local PadInput = {}

export type ContextName = "Always" | "Play" | "Medic" | "Build" | "Panel" | "Lobby" | "Down"

-- Free for Roblox and the prompts: left stick (walk), right stick (camera), A (jump, choose), X and Y (prompts).
local MAP: { [ContextName]: { [string]: Enum.KeyCode } } = {
	Always = { Menu = Enum.KeyCode.ButtonSelect },
	Play = {
		Attack = Enum.KeyCode.ButtonR2,
		Heavy = Enum.KeyCode.ButtonL2,
		Run = Enum.KeyCode.ButtonL3,
		PreviousTool = Enum.KeyCode.ButtonL1,
		NextTool = Enum.KeyCode.ButtonR1,
		Bag = Enum.KeyCode.ButtonB, -- puts a carried player down first
		Build = Enum.KeyCode.DPadUp,
		Food = Enum.KeyCode.DPadLeft,
		Water = Enum.KeyCode.DPadRight,
		Bandage = Enum.KeyCode.DPadDown,
	},
	Medic = { BandageAlly = Enum.KeyCode.ButtonR3 }, -- only for a class that has it: R3 is the camera zoom
	Build = {
		Place = Enum.KeyCode.ButtonR2,
		Turn = Enum.KeyCode.ButtonL2,
		PreviousPiece = Enum.KeyCode.ButtonL1,
		NextPiece = Enum.KeyCode.ButtonR1,
		Demolish = Enum.KeyCode.ButtonY,
		BuildDone = Enum.KeyCode.ButtonB,
		BuildToggle = Enum.KeyCode.DPadUp,
	},
	Panel = { Close = Enum.KeyCode.ButtonB },
	Lobby = {
		Emote1 = Enum.KeyCode.DPadLeft,
		Emote2 = Enum.KeyCode.DPadUp,
		Emote3 = Enum.KeyCode.DPadRight,
	},
	Down = {
		ReviveNow = Enum.KeyCode.ButtonY,
		Spectate = Enum.KeyCode.ButtonX, -- and back
		PreviousMate = Enum.KeyCode.ButtonL1,
		NextMate = Enum.KeyCode.ButtonR1,
		LeaveMatch = Enum.KeyCode.ButtonB,
	},
}

local contexts: { [string]: InputContext } = {}
local actions: { [string]: InputAction } = {}
local keys: { [string]: Enum.KeyCode } = {}

local folder = Instance.new("Folder")
folder.Name = "RAXInputs"
for contextName, list in MAP do
	local context = Instance.new("InputContext")
	context.Name = contextName
	context.Enabled = contextName == "Always"
	context.Priority = 2000 -- before the Roblox camera and movement scripts
	context.Sink = true
	for actionName, key in list do
		local action = Instance.new("InputAction")
		action.Name = actionName
		action.Type = Enum.InputActionType.Bool
		local binding = Instance.new("InputBinding")
		binding.Name = "Gamepad"
		binding.KeyCode = key
		binding.Parent = action
		action.Parent = context
		actions[actionName] = action
		keys[actionName] = key
	end
	context.Parent = folder
	contexts[contextName] = context
end
folder.Parent = ReplicatedStorage

function PadInput.setContext(name: ContextName, enabled: boolean)
	local context = contexts[name]
	if context.Enabled ~= enabled then
		context.Enabled = enabled
	end
end

function PadInput.on(name: string, pressed: () -> (), released: (() -> ())?)
	actions[name].Pressed:Connect(pressed)
	if released then
		actions[name].Released:Connect(released)
	end
end

-- True while the player uses a controller. It follows the device in the player's hands.
function PadInput.isActive(): boolean
	return UserInputService.PreferredInput == Enum.PreferredInput.Gamepad
end

-- Runs now and every time the player changes device.
function PadInput.watch(callback: (active: boolean) -> ())
	UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
		callback(PadInput.isActive())
	end)
	callback(PadInput.isActive())
end

local NAMES: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.ButtonA] = "A",
	[Enum.KeyCode.ButtonB] = "B",
	[Enum.KeyCode.ButtonX] = "X",
	[Enum.KeyCode.ButtonY] = "Y",
	[Enum.KeyCode.ButtonR2] = "RT",
	[Enum.KeyCode.ButtonL2] = "LT",
	[Enum.KeyCode.ButtonR1] = "RB",
	[Enum.KeyCode.ButtonL1] = "LB",
}

-- Name of the button on this controller ("RT" on Xbox, "R2" on PlayStation).
function PadInput.name(action: string): string
	local key = keys[action]
	local ok, own = pcall(function(): string
		return UserInputService:GetStringForKeyCode(key)
	end)
	if ok and type(own) == "string" and own ~= "" then
		return (string.gsub(string.gsub(own, "^Button", ""), "^DPad", "D-Pad "))
	end
	return NAMES[key] or key.Name
end

function PadInput.image(action: string): string
	local ok, image = pcall(UserInputService.GetImageForKeyCode, UserInputService, keys[action])
	return if ok and type(image) == "string" then image else ""
end

-- "<key>.pad" when that text exists, else nil.
function PadInput.text(key: string): string?
	local full = key .. ".pad"
	local text = Locale.get(full)
	return if text ~= full then text else nil
end

-- ---------------------------------------------------------------- open panels

export type Panel = {
	frame: any,
	close: (() -> ())?, -- B; nil = the player has to choose
	first: (() -> GuiObject?)?, -- what is selected first
	open: boolean?, -- true = the selection may leave the panel (bag: down to the hotbar)
	passive: boolean?, -- a message during play: B closes it, the sticks keep moving the character
}

local panels: { [any]: Panel } = {}

function PadInput.addPanel(panel: Panel)
	panels[panel.frame] = panel
	if not panel.open and not panel.passive then
		panel.frame.SelectionGroup = true
		panel.frame.SelectionBehaviorUp = Enum.SelectionBehavior.Stop
		panel.frame.SelectionBehaviorDown = Enum.SelectionBehavior.Stop
		panel.frame.SelectionBehaviorLeft = Enum.SelectionBehavior.Stop
		panel.frame.SelectionBehaviorRight = Enum.SelectionBehavior.Stop
	end
end

function PadInput.removePanel(frame: any)
	panels[frame] = nil
	frame.SelectionGroup = false
end

function PadInput.hasPanel(frame: any): boolean
	return panels[frame] ~= nil
end

function PadInput.isShown(object: Instance): boolean
	local current: Instance? = object
	while current do
		if current:IsA("ScreenGui") then
			return current.Enabled and current.Parent ~= nil
		elseif current:IsA("GuiObject") and not current.Visible then
			return false
		end
		current = current.Parent
	end
	return false
end

-- The open panel in front of all others.
function PadInput.topPanel(): Panel?
	local best: Panel? = nil
	local bestOrder = -math.huge
	for frame, panel in panels do
		if frame.Visible and PadInput.isShown(frame) then
			local gui = frame:FindFirstAncestorOfClass("ScreenGui")
			local order = if gui then gui.DisplayOrder else 0
			if order > bestOrder then
				best, bestOrder = panel, order
			end
		end
	end
	return best
end

return PadInput
