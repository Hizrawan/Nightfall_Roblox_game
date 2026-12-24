--!strict
-- GamepadController: playing with a controller. Decides which buttons work now (PadInput has the list), selects the first
-- button of a panel that opens, and closes it with B. The actions themselves stay in the controllers that own them.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")

local BuildController = require(script.Parent.BuildController)
local ClassController = require(script.Parent.ClassController)
local PadInput = require(script.Parent.PadInput)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)

local TICK = 0.1

local GamepadController = {}

local function canChoose(object: Instance): boolean
	return (object:IsA("GuiButton") or object:IsA("TextBox"))
		and object.Selectable
		and object.Active
		and object.AbsoluteSize.X > 1
		and PadInput.isShown(object)
end

-- The button nearest to `from` (a list was rebuilt under the selection), else the highest one that is not the X.
local function pick(panel: PadInput.Panel, from: Vector2?): GuiObject?
	if not from and panel.first then
		local first = panel.first()
		if first and canChoose(first) then
			return first
		end
	end
	local target = from or (panel.frame.AbsolutePosition :: Vector2)
	local best: GuiObject? = nil
	local bestScore = math.huge
	for _, object in panel.frame:GetDescendants() do
		if canChoose(object) then
			local button = object :: GuiObject
			local delta = button.AbsolutePosition - target
			local score = if from then delta.Magnitude else delta.Y * 4 + delta.X
			if button:GetAttribute("CloseButton") == true then
				score += 100000
			end
			if score < bestScore then
				best, bestScore = button, score
			end
		end
	end
	return best
end

function GamepadController.Start()
	local me = Players.LocalPlayer
	local playerGui = me:WaitForChild("PlayerGui") :: PlayerGui
	GuiService.AutoSelectGuiEnabled = false -- the Select button opens our menu

	local ring = UIKit.make("Frame", {
		Name = "PadSelection",
		Size = UDim2.new(1, 6, 1, 6),
		Position = UDim2.fromOffset(-3, -3),
		BackgroundTransparency = 1,
	}, nil)
	UIKit.corner(ring, 10)
	UIKit.stroke(ring, UIKit.COLOR_GOLD_BRIGHT, 3, 0)
	playerGui.SelectionImageObject = ring

	local shown: PadInput.Panel? = nil
	local lastSpot: Vector2? = nil

	local function update()
		local pad = PadInput.isActive()
		local panel = if pad then PadInput.topPanel() else nil
		local blocking = panel ~= nil and not panel.passive
		local inSession = PhaseController.GetSessionState() == "InSession"
		local down = me:GetAttribute("Downed") == true
		local building = BuildController.IsActive()
		local play = pad and inSession and not blocking and not down and not building
		PadInput.setContext("Panel", panel ~= nil and panel.close ~= nil)
		PadInput.setContext("Play", play)
		PadInput.setContext("Medic", play and ClassController.Modifier("BandageAlly") >= 1)
		PadInput.setContext("Build", pad and inSession and not blocking and building)
		PadInput.setContext("Lobby", pad and not blocking and PhaseController.IsLobby())
		PadInput.setContext("Down", pad and inSession and not blocking and down)

		if not pad then
			-- Back to mouse or touch: the place in the panel is kept, a bumped mouse must not lose it.
			if shown then
				GuiService.SelectedObject = nil
			end
			return
		end
		if panel ~= shown then
			shown = panel
			lastSpot = nil
			GuiService.SelectedObject = nil
		end
		if panel and blocking then
			local selected = GuiService.SelectedObject
			if selected and PadInput.isShown(selected) then
				lastSpot = selected.AbsolutePosition
			else
				GuiService.SelectedObject = pick(panel, lastSpot)
			end
		end
	end

	PadInput.on("Close", function()
		local panel = PadInput.topPanel()
		if panel and panel.close then
			panel.close()
			update()
		end
	end)
	BuildController.Changed:Connect(update)
	PadInput.watch(update)
	while true do
		update()
		task.wait(TICK)
	end
end

return GamepadController
