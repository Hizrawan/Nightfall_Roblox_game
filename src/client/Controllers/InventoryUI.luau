--!strict
-- InventoryUI: hotbar (always visible in a session), bag panel (button or B key) and the
-- gather toast ("+3 Wood", "Bag is full."). Display only: it renders InventoryController state.
--
-- The hotbar slots are buttons: clicking a slot (or pressing 1-5) equips it, the server confirms
-- through InventoryChanged and the equipped slot turns blue and stays held in hand
-- (CombatAnim.SetHeld). Clicking the equipped slot again puts the tool away.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local CombatAnim = require(script.Parent.CombatAnim)
local InventoryController = require(script.Parent.InventoryController)
local PhaseController = require(script.Parent.PhaseController)
local ResourceController = require(script.Parent.ResourceController)
local UIKit = require(script.Parent.UIKit)

local make = UIKit.make
local makeLabel = UIKit.makeLabel

local TOAST_DURATION = 2
local SLOT_SIZE = 56 -- >= 44 px touch target (GDD Bab 16)
local BAG_COLUMNS = 5
local HOTBAR_SLOTS = 5

local root: any
local hotbarFrame: any
local bagPanel: any
local bagGrid: any
local toastLabel: any
local toastUntil = 0
local hotbarSlots: { [number]: any } = {}
local selectRemote: RemoteEvent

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

-- Only tools and weapons are worth holding in hand; everything else (resources, placeables)
-- equips for the HUD but shows no prop.
local function heldItemId(itemId: string?): string?
	if not itemId then
		return nil
	end
	local def = ItemConfig.Get(itemId)
	if not def then
		return nil
	end
	return if def.Kind == "Tool" or def.Kind == "Weapon" then itemId else nil
end

local function makeSlot(parent: Instance, order: number, isHotbar: boolean): any
	local slot = make("TextButton", {
		LayoutOrder = order,
		Size = UDim2.fromOffset(SLOT_SIZE, SLOT_SIZE),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		Font = UIKit.FONT_MEDIUM,
		TextColor3 = UIKit.COLOR_TEXT,
		TextScaled = true,
		TextWrapped = true,
		Text = "",
		AutoButtonColor = false,
	}, parent)
	UIKit.corner(slot, UIKit.RADIUS_MD)
	UIKit.stroke(slot)
	make("UIPadding", {
		PaddingLeft = UDim.new(0, 3),
		PaddingRight = UDim.new(0, 3),
		PaddingTop = UDim.new(0, 13),
		PaddingBottom = UDim.new(0, 3),
	}, slot)
	make("UITextSizeConstraint", { MaxTextSize = 13, MinTextSize = 8 }, slot)

	if isHotbar then
		-- Slot number, top-left: the keyboard shortcut and the "which one is held" read-out.
		local hint = make("TextLabel", {
			Name = "KeyLabel",
			Text = tostring(order),
			Position = UDim2.fromOffset(5, 2),
			Size = UDim2.fromOffset(14, 12),
			BackgroundTransparency = 1,
			TextColor3 = UIKit.COLOR_MUTED,
			Font = UIKit.FONT_TITLE,
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			ZIndex = 3,
		}, slot)
		slot:SetAttribute("Order", order)
		slot:SetAttribute("Hotbar", true)
		UIKit.hover(slot)
		return slot, hint
	end
	slot:SetAttribute("Order", order)
	return slot, nil
end

-- Blue = held in hand; anything else = not in use.
local function applySelection(slot: any, selected: boolean)
	slot.BackgroundColor3 = if selected then UIKit.COLOR_ACCENT_SOFT else UIKit.COLOR_CARD
	local stroke = slot:FindFirstChildOfClass("UIStroke")
	if stroke then
		stroke.Color = if selected then UIKit.COLOR_ACCENT else UIKit.COLOR_EDGE
		stroke.Thickness = if selected then UIKit.STROKE_SELECTED else UIKit.STROKE
		stroke.Transparency = if selected then 0 else 0.35
	end
	local hint = slot:FindFirstChild("KeyLabel")
	if hint and hint:IsA("TextLabel") then
		hint.TextColor3 = if selected then Color3.new(1, 1, 1) else UIKit.COLOR_MUTED
	end
end

local function equip(index: number)
	selectRemote:FireServer(index)
end

local function renderInventory()
	local state = InventoryController.GetState()
	-- L12: the bag can be larger than 20 slots (Forager). Add or remove slot labels to match.
	local capacity = if state.capacity > 0 then state.capacity else 20
	local existing = 0
	for _, child in bagGrid:GetChildren() do
		if child:IsA("GuiObject") then
			if child.LayoutOrder > capacity then
				child:Destroy()
			else
				existing += 1
			end
		end
	end
	for index = existing + 1, capacity do
		makeSlot(bagGrid, index, false)
	end
	local rows = math.ceil(capacity / BAG_COLUMNS)
	bagPanel.Size =
		UDim2.fromOffset(BAG_COLUMNS * (SLOT_SIZE + 6) + 18, rows * (SLOT_SIZE + 6) + 52)

	local selected = state.selected or 0
	for index = 1, HOTBAR_SLOTS do
		local slot = hotbarSlots[index]
		if slot then
			local stack = state.hotbar[index] or false
			slot.Text = slotText(stack)
			applySelection(slot, selected == index and stack ~= false)
		end
	end
	for _, child in bagGrid:GetChildren() do
		if child:IsA("GuiObject") then
			(child :: any).Text = slotText(state.slots[child.LayoutOrder] or false)
		end
	end

	-- The held tool follows the server's selection (local player only).
	local heldStack = if selected > 0 then state.hotbar[selected] else false
	CombatAnim.SetHeld(heldItemId(if heldStack then heldStack.id else nil))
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
	toastLabel.TextColor3 = if isError then Color3.fromRGB(255, 150, 150) else UIKit.COLOR_TEXT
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
	UIKit.applyScale(gui)
	root = make(
		"Frame",
		{ Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false },
		gui
	)

	-- Hotbar: bottom centre, on a dark shelf so the slots read as one control.
	hotbarFrame = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -12),
		Size = UDim2.new(0, HOTBAR_SLOTS * (SLOT_SIZE + 6) - 6, 0, SLOT_SIZE),
		BackgroundTransparency = 1,
	}, root)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, hotbarFrame)
	for index = 1, HOTBAR_SLOTS do
		local slot = makeSlot(hotbarFrame, index, true)
		hotbarSlots[index] = slot
		slot.Activated:Connect(function()
			local state = InventoryController.GetState()
			local stack = state.hotbar[index] or false
			if not stack then
				return
			end
			equip(if (state.selected or 0) == index then 0 else index)
		end)
	end

	-- Bag button: right of the hotbar.
	local bagButton = make("TextButton", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0.5, HOTBAR_SLOTS * (SLOT_SIZE + 6) / 2 + 6, 1, -12),
		Size = UDim2.fromOffset(SLOT_SIZE + 8, SLOT_SIZE),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_TEXT,
		TextScaled = true,
		AutoButtonColor = false,
		Text = Locale.get("inv.toggle") .. " [B]",
	}, root)
	UIKit.corner(bagButton, UIKit.RADIUS_MD)
	UIKit.stroke(bagButton, nil, UIKit.STROKE, 0.35)
	UIKit.hover(bagButton)
	make("UITextSizeConstraint", { MaxTextSize = 15 }, bagButton)
	bagButton.Activated:Connect(toggleBag)

	-- Bag panel: above the hotbar.
	local gridWidth = BAG_COLUMNS * (SLOT_SIZE + 6) + 6
	bagPanel = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -(SLOT_SIZE + 24)),
		Size = UDim2.fromOffset(gridWidth + 12, 4 * (SLOT_SIZE + 6) + 52),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
		Visible = false,
	}, root)
	UIKit.corner(bagPanel, UIKit.RADIUS_LG)
	UIKit.stroke(bagPanel)
	makeLabel(Locale.get("inv.title"), bagPanel, {
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.new(1, -24, 0, 24),
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_TEXT,
	})
	make("Frame", {
		BackgroundColor3 = UIKit.COLOR_EDGE,
		BackgroundTransparency = 0.6,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(10, 36),
		Size = UDim2.new(1, -20, 0, 1),
	}, bagPanel)
	bagGrid = make("Frame", {
		Position = UDim2.fromOffset(6, 44),
		Size = UDim2.new(1, -12, 1, -50),
		BackgroundTransparency = 1,
	}, bagPanel)
	make("UIGridLayout", {
		CellSize = UDim2.fromOffset(SLOT_SIZE, SLOT_SIZE),
		CellPadding = UDim2.fromOffset(6, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, bagGrid)
	for index = 1, 20 do
		makeSlot(bagGrid, index, false)
	end

	-- Toast: above the hotbar.
	toastLabel = makeLabel("", root, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -(SLOT_SIZE + 34)),
		Size = UDim2.fromOffset(320, 28),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = UIKit.FONT_TITLE,
		TextSize = 16,
		BackgroundColor3 = UIKit.COLOR_BACKDROP,
		BackgroundTransparency = 0.35,
		Visible = false,
	})
	UIKit.corner(toastLabel, UIKit.RADIUS_PILL)
	toastLabel.ZIndex = 5

	gui.Parent = playerGui
end

function InventoryUI.Start()
	selectRemote = Remotes.get("HotbarSelect")
	build()

	InventoryController.Changed:Connect(renderInventory)
	PhaseController.SessionChanged:Connect(renderVisibility)
	ResourceController.Feedback:Connect(function(payload: Types.GatherFeedbackPayload)
		showToast(ResourceController.Describe(payload), not payload.ok)
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.B then
			toggleBag()
			return
		end
		-- 1-5 equip the matching hotbar slot; the same key again puts the tool away.
		local number = input.KeyCode.Name
		if #number == 1 and number >= "1" and number <= "5" then
			local index = tonumber(number) :: number
			local state = InventoryController.GetState()
			local stack = state.hotbar[index] or false
			if not stack then
				return
			end
			equip(if (state.selected or 0) == index then 0 else index)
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
