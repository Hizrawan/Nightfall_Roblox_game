--!strict
-- HudKit: the shared layout of the in-session HUD and its two shared widgets. Not a controller.
--
--                        [ message ]
--                  [ health      | armor ]
--                  [ stamina             ]
--   [heal][drink][eat]  [1][2][3][4][5]  [bag][build]
--
-- Everything a player needs sits in one row at the bottom centre; every button is a picture with its key.
-- On touch the buttons are bigger: the menu becomes a 2 x 2 block on the left edge above the thumbstick, and the
-- survival buttons stand in two rows.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local ItemIcon = require(script.Parent.ItemIcon)
local PadInput = require(script.Parent.PadInput)
local UIKit = require(script.Parent.UIKit)

local HudKit = {}

HudKit.SLOT = 56 -- hotbar slot
HudKit.GAP = 6
HudKit.BAR_W = 5 * 56 + 4 * 6 + 16 -- hotbar shelf
HudKit.BAR_H = 72
HudKit.BOTTOM = 10
HudKit.BUTTON = if UIKit.isTouch() then 64 else 52 -- 64 = a 44 px finger target on a phone
HudKit.VITALS_Y = 88 -- bottom of the stamina line, above the shelf
HudKit.MESSAGE_Y = 132 -- bottom of the message line
HudKit.TOUCH_TOP = 138 -- touch: the row of menu buttons, below the guide card and its Skip button
HudKit.Buttons = {} :: { [string]: any } -- name -> button; the guide points at them

-- side "left": survival buttons, index 0 next to the hotbar. side "right": menu buttons, same rule.
function HudKit.place(button: any, side: "left" | "right", index: number)
	local step = HudKit.BUTTON + 5
	local touch = UIKit.isTouch()
	if side == "right" and touch then
		button.AnchorPoint = Vector2.zero
		button.Position = UDim2.fromOffset(10 + index * step, HudKit.TOUCH_TOP)
		return
	end
	local column, row = index, 0
	if touch then
		column, row = index % 2, index // 2
	end
	local x = HudKit.BAR_W / 2 + 10 + column * step
	button.AnchorPoint = Vector2.new(if side == "left" then 1 else 0, 1)
	button.Position =
		UDim2.new(0.5, if side == "left" then -x else x, 1, -(HudKit.BOTTOM + 10 + row * step))
end

-- A ScreenGui for a panel that must cover the HUD and the menu buttons.
function HudKit.panelGui(name: string): any
	local gui = UIKit.make("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9,
	}, Players.LocalPlayer:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)
	return gui
end

-- Build mode uses the place of this whole row. The buttons are moved off the screen instead of hidden, because
-- several controllers decide about their Visible.
HudKit.Shelf = nil :: any -- the hotbar frame (InventoryUI)
local parked: { [any]: UDim2 } = {}
local OFF = UDim2.fromOffset(0, 3000)

function HudKit.setRow(shown: boolean)
	if shown then
		for item, position in parked do
			item.Position = position
		end
		table.clear(parked)
		return
	end
	local items: { any } = { HudKit.Shelf }
	for name, button in HudKit.Buttons do
		if string.sub(name, 1, 4) ~= "Slot" then
			table.insert(items, button)
		end
	end
	for _, item in items do
		if not parked[item] then
			parked[item] = item.Position
			item.Position += OFF
		end
	end
end

-- padAction: the controller button shown instead of the key while the player uses a controller ("" = no chip then).
function HudKit.keyChip(parent: Instance, key: string, padAction: string?): any
	local chip = UIKit.make("TextLabel", {
		Name = "Key",
		Text = key,
		Position = UDim2.fromOffset(3, 3),
		Size = UDim2.fromOffset(16, 15),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		Font = UIKit.FONT_STRONG,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextSize = 11,
		Visible = not UIKit.isTouch(),
		ZIndex = 4,
	}, parent)
	UIKit.corner(chip, 5)
	local picture = UIKit.make("ImageLabel", {
		Name = "Pad",
		Size = UDim2.fromOffset(20, 20),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 5,
	}, chip)
	PadInput.watch(function(pad: boolean)
		local action = padAction or ""
		local image = if pad and action ~= "" then PadInput.image(action) else ""
		picture.Image = image
		-- The D-pad picture has finer detail (which arm is meant).
		local side = if string.find(image, "DPad") then 26 else 20
		picture.Size = UDim2.fromOffset(side, side)
		picture.Visible = image ~= ""
		chip.BackgroundTransparency = if image ~= "" then 1 else 0.15
		if not pad then
			chip.Text = key
			chip.Visible = not UIKit.isTouch()
		else
			chip.Text = if image == "" and action ~= "" then PadInput.name(action) else ""
			chip.Visible = action ~= ""
		end
	end)
	return chip
end

-- Small number in the bottom-right corner ("12").
function HudKit.countLabel(parent: Instance): any
	return UIKit.make("TextLabel", {
		Name = "Count",
		Text = "",
		AnchorPoint = Vector2.one,
		Position = UDim2.new(1, -5, 1, -3),
		Size = UDim2.fromOffset(40, 15),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_STRONG,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeColor3 = Color3.fromRGB(8, 10, 20),
		TextStrokeTransparency = 0.1,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 4,
	}, parent)
end

-- Square picture button of the HUD row. Children: Icon, Key, Count, Fill (a level rising from the bottom).
function HudKit.button(
	parent: Instance,
	name: string,
	icon: string,
	key: string,
	onPress: () -> (),
	padAction: string?
): any
	local button = UIKit.make("TextButton", {
		Name = name,
		Text = "",
		Size = UDim2.fromOffset(HudKit.BUTTON, HudKit.BUTTON),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.12,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		ClipsDescendants = true,
	}, parent)
	UIKit.corner(button, 12)
	UIKit.goldStroke(button, 1.2, 0.35)
	local fill = UIKit.make("Frame", {
		Name = "Fill",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 0),
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		Active = false,
	}, button)
	UIKit.corner(fill, 12)
	local view = ItemIcon.new(button, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.52),
		Size = UDim2.fromScale(0.82, 0.82),
		ZIndex = 2,
	})
	task.spawn(function()
		while not ItemIcon.set(view, icon) do
			task.wait(1)
		end
	end)
	HudKit.keyChip(button, key, padAction or name)
	HudKit.countLabel(button)
	UIKit.hover(button, UIKit.COLOR_PANEL, UIKit.COLOR_CARD_HOVER, UIKit.COLOR_ACCENT_SOFT)
	button.Activated:Connect(onPress)
	HudKit.Buttons[name] = button
	return button
end

-- ---------------------------------------------------------------- message line

local message: any = nil
local messageUntil = 0

local function messageLabel(): any
	if message then
		return message
	end
	local gui = UIKit.make("ScreenGui", {
		Name = "RAXMessage",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 12,
	}, Players.LocalPlayer:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)
	message = UIKit.make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -HudKit.MESSAGE_Y),
		Size = UDim2.fromOffset(0, 30),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		Font = UIKit.FONT_STRONG,
		TextSize = 15,
		Visible = false,
	}, gui)
	UIKit.corner(message, UIKit.RADIUS_PILL)
	UIKit.make(
		"UIPadding",
		{ PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16) },
		message
	)
	RunService.Heartbeat:Connect(function()
		if message.Visible and os.clock() >= messageUntil then
			message.Visible = false
		end
	end)
	return message
end

-- One short line above the health bar; a new one replaces the old one.
function HudKit.message(text: string, isError: boolean?, seconds: number?)
	if text == "" then
		return
	end
	local label = messageLabel()
	label.Text = text
	label.TextColor3 = if isError then UIKit.COLOR_ERROR else UIKit.COLOR_TEXT
	label.Position = UDim2.new(0.5, 0, 1, -(HudKit.MESSAGE_Y + HudKit.messageLift))
	label.Visible = true
	messageUntil = os.clock() + (seconds or 2.5)
end

HudKit.messageLift = 0 -- BuildUI raises the line above its own bar
HudKit.UNDER_PANEL = 31 - HudKit.MESSAGE_Y -- while the crafting panel is open: over the hotbar, not over its button

return HudKit
