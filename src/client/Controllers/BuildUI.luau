--!strict
-- BuildUI: build menu (V key or the Build button during a session). Lists the piece types with
-- their cost (red when the bag cannot pay), a Demolish toggle, a one-line hint, and toasts for
-- the server's answers and for attacks on the group's structures. Display only: BuildingService
-- validates every request.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Types = require(ReplicatedStorage.Shared.Types)
local ClassController = require(script.Parent.ClassController)
local BaseController = require(script.Parent.BaseController)
local BuildController = require(script.Parent.BuildController)
local InventoryController = require(script.Parent.InventoryController)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)

local make = UIKit.make
local makeLabel = UIKit.makeLabel

local SLOT_SIZE = 56 -- hotbar slot size, used for the toast offset above the hotbar
local TOAST_DURATION = 3
local BUTTON_HEIGHT = 46
local DEMOLISH_HEIGHT = 34
local LIST_HEIGHT = #BuildingConfig.Order * (BUTTON_HEIGHT + 6) + DEMOLISH_HEIGHT
local PANEL_HEIGHT = 36 + LIST_HEIGHT + 56 -- title + list + hint

local root: any
local panel: any
local hintLabel: any
local toastLabel: any
local toastUntil = 0
local toggleButton: any
local demolishButton: any
local pieceButtons: { [string]: { button: any, name: any, cost: any } } = {}

local BuildUI = {}

local function costText(def: BuildingConfig.PieceDef): string
	local parts: { string } = {}
	for itemId, qty in ClassController.Cost(def.Cost, "BuildCostReduction") do
		table.insert(parts, `{Locale.get("item." .. itemId)} {qty}`)
	end
	table.sort(parts)
	return table.concat(parts, ", ")
end

local function showToast(text: string, isError: boolean)
	toastLabel.Text = text
	toastLabel.TextColor3 = if isError then UIKit.COLOR_ERROR else UIKit.COLOR_TEXT
	toastLabel.Visible = true
	toastUntil = os.clock() + TOAST_DURATION
end

-- Recolours in place (no rebuild), so a bag change never eats a click.
local function refresh()
	local selected = BuildController.GetSelected()
	local demolish = BuildController.IsDemolish()
	for pieceType, entry in pieceButtons do
		local isSelected = pieceType == selected and not demolish
		entry.button.BackgroundColor3 = if isSelected then UIKit.COLOR_ACCENT else UIKit.COLOR_CARD
		entry.name.TextColor3 = if isSelected
			then UIKit.COLOR_TEXT_DARK
			else UIKit.COLOR_GOLD_BRIGHT
		entry.cost.TextColor3 = if isSelected
			then UIKit.COLOR_TEXT_DARK
			elseif BuildController.CanAfford(pieceType) then UIKit.COLOR_MUTED
			else UIKit.COLOR_ERROR
	end
	demolishButton.BackgroundColor3 = if demolish then UIKit.COLOR_DANGER else UIKit.COLOR_CARD
	local active = BuildController.IsActive()
	toggleButton.BackgroundColor3 = if active then UIKit.COLOR_ACCENT else UIKit.COLOR_CARD
	toggleButton.TextColor3 = if active then UIKit.COLOR_TEXT_DARK else UIKit.COLOR_TEXT

	if BaseController.GetBase() == nil then
		hintLabel.Text = Locale.get("build.noBase")
	elseif demolish then
		hintLabel.Text = Locale.format(
			"build.demolishHint",
			math.floor(GameConfig.Building.RefundFraction * 100 + 0.5)
		)
	else
		hintLabel.Text = Locale.get("build.placeHint")
	end
	panel.Visible = BuildController.IsActive()
end

local function renderVisibility()
	local show = PhaseController.GetSessionState() == "InSession"
	root.Visible = show
	if not show then
		BuildController.Clear()
	end
	refresh()
end

local function makePieceButton(pieceType: string, order: number)
	local def = BuildingConfig.Get(pieceType)
	if not def then
		return
	end
	local button = make("TextButton", {
		Text = "",
		Font = UIKit.FONT_TITLE,
		TextSize = 15,
		TextColor3 = UIKit.COLOR_TEXT,
		AutoButtonColor = false,
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, BUTTON_HEIGHT),
		LayoutOrder = order,
	}, panel.List)
	UIKit.corner(button, UIKit.RADIUS_MD)
	UIKit.stroke(button, nil, UIKit.STROKE, 0.45)
	UIKit.hover(button)
	local name = makeLabel(Locale.get("piece." .. pieceType), button, {
		Position = UDim2.fromOffset(10, 3),
		Size = UDim2.new(1, -20, 0, 22),
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
	})
	local cost = makeLabel(costText(def), button, {
		Position = UDim2.fromOffset(10, 25),
		Size = UDim2.new(1, -20, 0, 16),
		TextColor3 = UIKit.COLOR_MUTED,
	})
	button.Activated:Connect(function()
		BuildController.Select(pieceType)
	end)
	pieceButtons[pieceType] = { button = button, name = name, cost = cost }
end

local function build()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = make("ScreenGui", {
		Name = "NightfallBuild",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5,
	}, nil)
	UIKit.applyScale(gui)
	-- Bottom-left action column (BaseUI index 0, CraftUI index 1, BuildUI index 2): stacked up
	-- from above the EmoteBar, 6px gap, clear of the hotbar in the centre of the screen.
	local emoteBarHeight = UIKit.touchHeight(44, gui)
	local buttonHeight = UIKit.touchHeight(40, gui)
	root = make(
		"Frame",
		{ Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false },
		gui
	)

	-- Build button: index 2 of the column (top slot). Its fill is recoloured in refresh().
	toggleButton = make("TextButton", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -(emoteBarHeight + 18 + 2 * (buttonHeight + 6))),
		Size = UDim2.fromOffset(108, buttonHeight),
		BackgroundColor3 = UIKit.COLOR_CARD,
		TextColor3 = UIKit.COLOR_TEXT,
		Font = UIKit.FONT_TITLE,
		TextSize = 15,
		TextScaled = true,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = Locale.get("build.toggle") .. " [V]",
	}, root)
	UIKit.corner(toggleButton, UIKit.RADIUS_MD)
	UIKit.stroke(toggleButton, nil, UIKit.STROKE, 0.45)
	UIKit.hover(toggleButton)
	make("UITextSizeConstraint", { MaxTextSize = 15 }, toggleButton)
	toggleButton.Activated:Connect(BuildController.Toggle)

	panel = make("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 132, 1, -12), -- right of the bottom-left action column (12 + 108 + 12)
		Size = UDim2.fromOffset(210, PANEL_HEIGHT),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Visible = false,
	}, root)
	UIKit.panelChrome(panel)
	makeLabel(string.upper(Locale.get("build.title")), panel, {
		Position = UDim2.fromOffset(12, 6),
		Size = UDim2.new(1, -24, 0, 26),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
	})
	local list = make("Frame", {
		Name = "List",
		-- Offsets compensate for the 8px panelChrome padding so the inner layout keeps its
		-- original position (title 30px tall, hint pinned to the bottom edge).
		Position = UDim2.fromOffset(6, 30),
		Size = UDim2.new(1, -12, 0, LIST_HEIGHT),
		BackgroundTransparency = 1,
	}, panel)
	make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, list)

	for order, pieceType in BuildingConfig.Order do
		makePieceButton(pieceType, order)
	end

	demolishButton = make("TextButton", {
		Text = Locale.get("build.demolish"),
		TextScaled = true,
		Font = UIKit.FONT_TITLE,
		TextSize = 15,
		TextColor3 = UIKit.COLOR_TEXT,
		BackgroundColor3 = UIKit.COLOR_CARD,
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, DEMOLISH_HEIGHT),
		LayoutOrder = 100,
	}, list)
	UIKit.corner(demolishButton, UIKit.RADIUS_MD)
	UIKit.stroke(demolishButton, nil, UIKit.STROKE, 0.45)
	UIKit.hover(demolishButton)
	make("UITextSizeConstraint", { MaxTextSize = 15 }, demolishButton)
	demolishButton.Activated:Connect(function()
		BuildController.SetDemolish(not BuildController.IsDemolish())
	end)

	hintLabel = makeLabel("", panel, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 4, 1, 0), -- + padding = the original 12 / 8 from the panel edge
		Size = UDim2.new(1, -24, 0, 44),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = UIKit.COLOR_MUTED,
	})
	hintLabel.TextScaled = false
	hintLabel.TextSize = 13

	toastLabel = makeLabel("", root, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -(SLOT_SIZE + 140)),
		Size = UDim2.fromOffset(420, 28),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = UIKit.FONT_TITLE,
		Visible = false,
	})
	toastLabel.ZIndex = 5

	gui.Parent = playerGui
end

function BuildUI.Start()
	build()

	BuildController.Changed:Connect(refresh)
	InventoryController.Changed:Connect(refresh)
	BaseController.Updated:Connect(refresh)
	PhaseController.SessionChanged:Connect(renderVisibility)

	BuildController.Result:Connect(function(payload: Types.BuildResultPayload)
		local text = BuildController.DescribeResult(payload)
		if text ~= "" then
			showToast(text, not payload.ok)
		end
	end)
	BuildController.PieceState:Connect(function(payload: Types.PieceStatePayload)
		local text = BuildController.DescribePieceState(payload)
		if text then
			showToast(text, true)
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if
			not processed
			and input.KeyCode == Enum.KeyCode.V
			and PhaseController.GetSessionState() == "InSession"
		then
			BuildController.Toggle()
		end
	end)

	RunService.Heartbeat:Connect(function()
		if toastLabel.Visible and os.clock() >= toastUntil then
			toastLabel.Visible = false
		end
	end)

	renderVisibility()
end

return BuildUI
