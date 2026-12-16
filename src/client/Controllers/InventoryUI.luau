--!strict
-- InventoryUI: hotbar (always visible in a session), bag panel (button or B key) and the
-- gather toast ("+3 Wood", "Bag is full."). Display only: it renders InventoryController
-- state. Moving and dropping items arrive with the inventory milestone (M17 / LootService M9).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Types = require(ReplicatedStorage.Shared.Types)
local InventoryController = require(script.Parent.InventoryController)
local PhaseController = require(script.Parent.PhaseController)
local ResourceController = require(script.Parent.ResourceController)
local UIKit = require(script.Parent.UIKit)

local make = UIKit.make
local makeLabel = UIKit.makeLabel

local TOAST_DURATION = 2
local SLOT_SIZE = 56 -- >= 44 px touch target (GDD Bab 16)
local BAG_COLUMNS = 5

local root: any
local hotbarFrame: any
local bagPanel: any
local bagGrid: any
local toastLabel: any
local toastUntil = 0

local InventoryUI = {}

local function slotText(stack: Types.ItemStack | false): string
	if not stack then
		return ""
	end
	local name = Locale.get("item." .. stack.id)
	if stack.qty > 1 then
		return `{name}\nx{stack.qty}`
	end
	return name
end

local function makeSlot(parent: Instance, order: number): any
	local slot = make("TextLabel", {
		LayoutOrder = order,
		Size = UDim2.fromOffset(SLOT_SIZE, SLOT_SIZE),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamMedium,
		TextColor3 = UIKit.COLOR_TEXT,
		TextScaled = true,
		TextWrapped = true,
		Text = "",
	}, parent)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, slot)
	make("UIPadding", {
		PaddingLeft = UDim.new(0, 3),
		PaddingRight = UDim.new(0, 3),
		PaddingTop = UDim.new(0, 3),
		PaddingBottom = UDim.new(0, 3),
	}, slot)
	make("UITextSizeConstraint", { MaxTextSize = 14, MinTextSize = 8 }, slot)
	return slot
end

local function renderInventory()
	local state = InventoryController.GetState()
	-- L12: the bag can be larger than 20 slots (Forager). Add or remove slot labels to match.
	local capacity = if state.capacity > 0 then state.capacity else 20
	local existing = 0
	for _, child in bagGrid:GetChildren() do
		if child:IsA("TextLabel") then
			if child.LayoutOrder > capacity then
				child:Destroy()
			else
				existing += 1
			end
		end
	end
	for index = existing + 1, capacity do
		makeSlot(bagGrid, index)
	end
	local rows = math.ceil(capacity / BAG_COLUMNS)
	bagPanel.Size = UDim2.fromOffset(BAG_COLUMNS * (SLOT_SIZE + 6) + 18, rows * (SLOT_SIZE + 6) + 52)
	local hotbarSlots = hotbarFrame:GetChildren()
	for _, child in hotbarSlots do
		if child:IsA("TextLabel") then
			child.Text = slotText(state.hotbar[child.LayoutOrder] or false)
		end
	end
	for _, child in bagGrid:GetChildren() do
		if child:IsA("TextLabel") then
			child.Text = slotText(state.slots[child.LayoutOrder] or false)
		end
	end
end

local function renderVisibility()
	local show = PhaseController.GetSessionState() == "InSession"
	root.Visible = show
	if not show then
		bagPanel.Visible = false
	end
end

local function showToast(text: string, isError: boolean)
	toastLabel.Text = text
	toastLabel.TextColor3 = if isError then Color3.fromRGB(255, 130, 130) else UIKit.COLOR_TEXT
	toastLabel.Visible = true
	toastUntil = os.clock() + TOAST_DURATION
end

local function toggleBag()
	bagPanel.Visible = not bagPanel.Visible
end

local function build()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = make("ScreenGui", {
		Name = "NightfallInventory",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 4,
	}, nil)
	root = make(
		"Frame",
		{ Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false },
		gui
	)

	-- Hotbar: bottom centre.
	hotbarFrame = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -12),
		Size = UDim2.new(0, 5 * (SLOT_SIZE + 6) - 6, 0, SLOT_SIZE),
		BackgroundTransparency = 1,
	}, root)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, hotbarFrame)
	for index = 1, 5 do
		makeSlot(hotbarFrame, index)
	end

	-- Bag button: right of the hotbar.
	local bagButton = make("TextButton", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0.5, 5 * (SLOT_SIZE + 6) / 2 + 6, 1, -12),
		Size = UDim2.fromOffset(SLOT_SIZE + 8, SLOT_SIZE),
		BackgroundColor3 = UIKit.COLOR_ACCENT,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		TextColor3 = UIKit.COLOR_TEXT,
		TextScaled = true,
		Text = Locale.get("inv.toggle") .. " [B]",
	}, root)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, bagButton)
	make("UITextSizeConstraint", { MaxTextSize = 16 }, bagButton)
	bagButton.Activated:Connect(toggleBag)

	-- Bag panel: above the hotbar.
	local gridWidth = BAG_COLUMNS * (SLOT_SIZE + 6) + 6
	bagPanel = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -(SLOT_SIZE + 24)),
		Size = UDim2.fromOffset(gridWidth + 12, 4 * (SLOT_SIZE + 6) + 52),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Visible = false,
	}, root)
	make("UICorner", { CornerRadius = UDim.new(0, 10) }, bagPanel)
	makeLabel(Locale.get("inv.title"), bagPanel, {
		Position = UDim2.fromOffset(12, 6),
		Size = UDim2.new(1, -24, 0, 24),
		Font = Enum.Font.GothamBold,
		TextColor3 = UIKit.COLOR_MUTED,
	})
	bagGrid = make("Frame", {
		Position = UDim2.fromOffset(6, 40),
		Size = UDim2.new(1, -12, 1, -46),
		BackgroundTransparency = 1,
	}, bagPanel)
	make("UIGridLayout", {
		CellSize = UDim2.fromOffset(SLOT_SIZE, SLOT_SIZE),
		CellPadding = UDim2.fromOffset(6, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, bagGrid)
	for index = 1, 20 do
		makeSlot(bagGrid, index)
	end

	-- Toast: above the hotbar.
	toastLabel = makeLabel("", root, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -(SLOT_SIZE + 20)),
		Size = UDim2.fromOffset(280, 28),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Enum.Font.GothamBold,
		Visible = false,
	})
	toastLabel.ZIndex = 5

	gui.Parent = playerGui
end

function InventoryUI.Start()
	build()

	InventoryController.Changed:Connect(renderInventory)
	PhaseController.SessionChanged:Connect(renderVisibility)
	ResourceController.Feedback:Connect(function(payload: Types.GatherFeedbackPayload)
		showToast(ResourceController.Describe(payload), not payload.ok)
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == Enum.KeyCode.B then
			toggleBag()
		end
	end)

	RunService.Heartbeat:Connect(function()
		if toastLabel.Visible and os.clock() >= toastUntil then
			toastLabel.Visible = false
		end
	end)

	renderInventory()
	renderVisibility()
end

return InventoryUI
