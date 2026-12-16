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

local SLOT_SIZE = 56 -- matches InventoryUI / CraftingUI / BaseUI so the buttons line up with the hotbar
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
local pieceButtons: { [string]: { button: any, cost: any } } = {}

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
	toastLabel.TextColor3 = if isError then Color3.fromRGB(255, 130, 130) else UIKit.COLOR_TEXT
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
		entry.cost.TextColor3 = if BuildController.CanAfford(pieceType)
			then UIKit.COLOR_MUTED
			else Color3.fromRGB(255, 130, 130)
	end
	demolishButton.BackgroundColor3 = if demolish then UIKit.COLOR_DANGER else UIKit.COLOR_CARD
	toggleButton.BackgroundColor3 = if BuildController.IsActive()
		then UIKit.COLOR_ACCENT
		else UIKit.COLOR_CARD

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
		AutoButtonColor = false,
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, BUTTON_HEIGHT),
		LayoutOrder = order,
	}, panel.List)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, button)
	makeLabel(Locale.get("piece." .. pieceType), button, {
		Position = UDim2.fromOffset(10, 3),
		Size = UDim2.new(1, -20, 0, 22),
		Font = Enum.Font.GothamBold,
	})
	local cost = makeLabel(costText(def), button, {
		Position = UDim2.fromOffset(10, 25),
		Size = UDim2.new(1, -20, 0, 16),
		TextColor3 = UIKit.COLOR_MUTED,
	})
	button.Activated:Connect(function()
		BuildController.Select(pieceType)
	end)
	pieceButtons[pieceType] = { button = button, cost = cost }
end

local function build()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = make("ScreenGui", {
		Name = "NightfallBuild",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5,
	}, nil)
	root = make(
		"Frame",
		{ Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false },
		gui
	)

	-- Build button: left of the Base button, which sits left of the Craft button and the hotbar.
	toggleButton = make("TextButton", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(
			0.5,
			-(5 * (SLOT_SIZE + 6) / 2) - 6 - (SLOT_SIZE + 8) - 6 - (SLOT_SIZE + 8) - 6,
			1,
			-12
		),
		Size = UDim2.fromOffset(SLOT_SIZE + 8, SLOT_SIZE),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		TextColor3 = UIKit.COLOR_TEXT,
		TextScaled = true,
		Text = Locale.get("build.toggle") .. " [V]",
	}, root)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, toggleButton)
	make("UITextSizeConstraint", { MaxTextSize = 16 }, toggleButton)
	toggleButton.Activated:Connect(BuildController.Toggle)

	panel = make("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -12),
		Size = UDim2.fromOffset(210, PANEL_HEIGHT),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Visible = false,
	}, root)
	make("UICorner", { CornerRadius = UDim.new(0, 10) }, panel)
	makeLabel(Locale.get("build.title"), panel, {
		Position = UDim2.fromOffset(12, 6),
		Size = UDim2.new(1, -24, 0, 24),
		Font = Enum.Font.GothamBold,
		TextColor3 = UIKit.COLOR_MUTED,
	})
	local list = make("Frame", {
		Name = "List",
		Position = UDim2.fromOffset(6, 36),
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
		Font = Enum.Font.GothamBold,
		TextColor3 = UIKit.COLOR_TEXT,
		BackgroundColor3 = UIKit.COLOR_CARD,
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, DEMOLISH_HEIGHT),
		LayoutOrder = 100,
	}, list)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, demolishButton)
	make("UITextSizeConstraint", { MaxTextSize = 16 }, demolishButton)
	demolishButton.Activated:Connect(function()
		BuildController.SetDemolish(not BuildController.IsDemolish())
	end)

	hintLabel = makeLabel("", panel, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -8),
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
		Font = Enum.Font.GothamBold,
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
