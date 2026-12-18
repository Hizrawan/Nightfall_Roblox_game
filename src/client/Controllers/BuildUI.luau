--!strict
-- BuildUI: build menu (V key or the Build button during a session; Phase 3 P3.5 Advanced
-- Building). Shows category tabs (Structure / Access / Defense / Utility), a scrollable list of
-- the active category's pieces with their cost (red when the bag cannot pay), a Demolish toggle,
-- a live status line (green = the ghost fits, red = the preview reason, plus the floor layer and
-- a Q/E rotate hint for directional pieces), a short hint, and toasts for the server's answers
-- and for attacks on the group's structures. Display only: BuildingService validates every
-- request.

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
local BUTTON_GAP = 6
local DEMOLISH_HEIGHT = 32
local PANEL_WIDTH = 236
local LIST_HEIGHT = 208
local TAB_WIDTH = 52
local TAB_HEIGHT = 26

local root: any
local panel: any
local list: any
local hintLabel: any
local statusLabel: any
local toastLabel: any
local toastUntil = 0
local toggleButton: any
local demolishButton: any
local pieceButtons: { [string]: { button: any, name: any, cost: any } } = {}
local tabButtons: { [string]: any } = {}
local activeCategory: string = "Structure"
local lastSelected: string = ""
local lastActive = false
local lastStatusText = ""
local lastStatusColor: Color3? = nil
local statusClock = 0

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

local function pieceLayer(def: BuildingConfig.PieceDef): number
	local aim = BuildController.GetAimLayer()
	if def.KeyKind == "Foundation" then
		return 0
	elseif def.KeyKind == "Floor" then
		return aim + 1
	end
	return aim
end

local function refreshStatus()
	local text = ""
	local color = UIKit.COLOR_MUTED
	local active = BuildController.IsActive()
	local demolish = BuildController.IsDemolish()
	if active and not demolish and BaseController.GetBase() ~= nil then
		local def = BuildingConfig.Get(BuildController.GetSelected())
		if def and BuildController.HasPreview() then
			if not BuildController.IsPreviewValid() then
				local reason = BuildController.GetPreviewReason() or "Unknown"
				local key = "build.err." .. reason
				local message = Locale.get(key)
				if message == key then
					message = Locale.get("build.err.Unknown")
				end
				text = message
				color = UIKit.COLOR_ERROR
			else
				local parts: { string } = {
					Locale.format("build.layer", pieceLayer(def) + 1),
					Locale.get("build.statusReady"),
				}
				if def.Directional then
					table.insert(parts, Locale.get("build.rotate"))
				end
				text = table.concat(parts, "  -  ")
				color = UIKit.COLOR_SUCCESS
			end
		end
	end
	if text ~= lastStatusText then
		lastStatusText = text
		statusLabel.Text = text
	end
	if color ~= lastStatusColor then
		lastStatusColor = color
		statusLabel.TextColor3 = color
	end
end

-- Recolours in place (no rebuild), so a bag change never eats a click.
local function refresh()
	local selected = BuildController.GetSelected()
	local demolish = BuildController.IsDemolish()
	local active = BuildController.IsActive()
	if selected ~= lastSelected or active ~= lastActive then
		lastSelected = selected
		lastActive = active
		local def = BuildingConfig.Get(selected)
		if def then
			activeCategory = def.Category
		end
	end

	for _, category in BuildingConfig.Categories do
		local tab = tabButtons[category.Id]
		if tab then
			local isCurrent = category.Id == activeCategory
			tab.BackgroundColor3 = if isCurrent then UIKit.COLOR_ACCENT else UIKit.COLOR_CARD
			tab.TextColor3 = if isCurrent then UIKit.COLOR_TEXT_DARK else UIKit.COLOR_MUTED
		end
	end
	for pieceType, entry in pieceButtons do
		local def = BuildingConfig.Get(pieceType)
		entry.button.Visible = def ~= nil and def.Category == activeCategory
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
	demolishButton.TextColor3 = if demolish then UIKit.COLOR_TEXT else UIKit.COLOR_GOLD_BRIGHT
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
	panel.Visible = active
	refreshStatus()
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
		Size = UDim2.new(1, -BUTTON_GAP, 0, BUTTON_HEIGHT),
		LayoutOrder = order,
	}, list)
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
		Size = UDim2.fromOffset(PANEL_WIDTH, 396),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Visible = false,
	}, root)
	UIKit.panelChrome(panel)
	makeLabel(string.upper(Locale.get("build.title")), panel, {
		Position = UDim2.fromOffset(4, 0),
		Size = UDim2.new(1, -16, 0, 24),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
	})

	-- Category tabs.
	local tabs = make("Frame", {
		Position = UDim2.fromOffset(4, 28),
		Size = UDim2.new(1, -16, 0, TAB_HEIGHT),
		BackgroundTransparency = 1,
	}, panel)
	for index, category in BuildingConfig.Categories do
		local tab = make("TextButton", {
			Text = Locale.get(category.NameKey),
			Font = UIKit.FONT_TITLE,
			TextSize = 12,
			TextScaled = true,
			TextColor3 = UIKit.COLOR_MUTED,
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Position = UDim2.fromOffset((index - 1) * (TAB_WIDTH + 4), 0),
			Size = UDim2.fromOffset(TAB_WIDTH, TAB_HEIGHT),
		}, tabs)
		UIKit.corner(tab, UIKit.RADIUS_MD)
		UIKit.stroke(tab, nil, UIKit.STROKE, 0.45)
		UIKit.hover(tab)
		make("UITextSizeConstraint", { MaxTextSize = 12, MinTextSize = 8 }, tab)
		tab.Activated:Connect(function()
			activeCategory = category.Id
			refresh()
		end)
		tabButtons[category.Id] = tab
	end

	-- Scrollable piece list for the active category.
	list = make("ScrollingFrame", {
		Position = UDim2.fromOffset(4, 60),
		Size = UDim2.new(1, -16, 0, LIST_HEIGHT),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, panel)
	make("UIListLayout", {
		Padding = UDim.new(0, BUTTON_GAP),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, list)

	for order, pieceType in BuildingConfig.Order do
		makePieceButton(pieceType, order)
	end

	demolishButton = make("TextButton", {
		Text = Locale.get("build.demolish"),
		TextScaled = true,
		Font = UIKit.FONT_TITLE,
		TextSize = 15,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		BackgroundColor3 = UIKit.COLOR_CARD,
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(4, 60 + LIST_HEIGHT + 6),
		Size = UDim2.new(1, -16, 0, DEMOLISH_HEIGHT),
	}, panel)
	UIKit.corner(demolishButton, UIKit.RADIUS_MD)
	UIKit.stroke(demolishButton, nil, UIKit.STROKE, 0.45)
	UIKit.hover(demolishButton)
	make("UITextSizeConstraint", { MaxTextSize = 15 }, demolishButton)
	demolishButton.Activated:Connect(function()
		BuildController.SetDemolish(not BuildController.IsDemolish())
	end)

	statusLabel = makeLabel("", panel, {
		Position = UDim2.fromOffset(4, 60 + LIST_HEIGHT + DEMOLISH_HEIGHT + 10),
		Size = UDim2.new(1, -16, 0, 18),
		Font = UIKit.FONT_TITLE,
		TextSize = 12,
		TextColor3 = UIKit.COLOR_MUTED,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})

	hintLabel = makeLabel("", panel, {
		Position = UDim2.fromOffset(4, 60 + LIST_HEIGHT + DEMOLISH_HEIGHT + 30),
		Size = UDim2.new(1, -16, 0, 40),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = UIKit.COLOR_MUTED,
		TextSize = 12,
	})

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

	RunService.Heartbeat:Connect(function(dt: number)
		if toastLabel.Visible and os.clock() >= toastUntil then
			toastLabel.Visible = false
		end
		statusClock += dt
		if statusClock >= 0.1 then
			statusClock = 0
			if panel.Visible then
				refreshStatus()
			end
		end
	end)

	renderVisibility()
end

return BuildUI
