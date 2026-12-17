--!strict
-- CraftingUI (GDD Bab 16 "Crafting menu"): recipe list with ingredient counts, Craft buttons, a
-- progress bar with Cancel for the running craft, a "place in the world" list for Campfire /
-- Workbench items in the bag, and a toast for results. Opens with the Craft button or the C key
-- during a session. Display only: it renders InventoryController / CraftingController state and
-- sends requests; the server validates everything (the "near a Workbench" hint is only a hint).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local RecipeConfig = require(ReplicatedStorage.Shared.RecipeConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local ClassController = require(script.Parent.ClassController)
local CraftingController = require(script.Parent.CraftingController)
local InventoryController = require(script.Parent.InventoryController)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)

local make = UIKit.make
local makeLabel = UIKit.makeLabel

local SLOT_SIZE = 56 -- hotbar slot size, used for the progress bar and toast offsets
local TOAST_DURATION = 2.5
local CARD_HEIGHT = 84
local PLACE_ROW_HEIGHT = 40
local NEAR_CHECK_INTERVAL = 0.5
local COLOR_BAD = "#ff8080"

local root: any
local panel: any
local list: any
local progressFrame: any
local progressLabel: any
local progressFill: any
local toastLabel: any
local toastUntil = 0
local nearWorkbench = false
local nextNearCheck = 0

local CraftingUI = {}

local function countItem(state: Types.InventoryPayload, itemId: string): number
	local total = 0
	for _, stack in state.slots do
		if type(stack) == "table" and stack.id == itemId then
			total += stack.qty
		end
	end
	for _, stack in state.hotbar do
		if type(stack) == "table" and stack.id == itemId then
			total += stack.qty
		end
	end
	return total
end

-- Themed action button: card fill (accent for a primary action, danger fill for Cancel),
-- theme radius, hairline border and hover feedback.
local function makeButton(text: string, color: Color3, parent: Instance, onActivated: () -> ()): any
	local primary = color == UIKit.COLOR_ACCENT
	local danger = color == UIKit.COLOR_DANGER_SOFT
	local textColor = UIKit.COLOR_TEXT
	if primary then
		textColor = UIKit.COLOR_TEXT_DARK
	elseif danger then
		textColor = Color3.fromRGB(255, 190, 182)
	end
	local button = make("TextButton", {
		Text = text,
		TextScaled = true,
		Font = UIKit.FONT_TITLE,
		TextSize = 15,
		TextColor3 = textColor,
		BackgroundColor3 = color,
		AutoButtonColor = false,
		BorderSizePixel = 0,
	}, parent)
	UIKit.corner(button, UIKit.RADIUS_MD)
	UIKit.stroke(button, nil, UIKit.STROKE, 0.45)
	make("UITextSizeConstraint", { MaxTextSize = 15 }, button)
	make("UIPadding", {
		PaddingLeft = UDim.new(0, 4),
		PaddingRight = UDim.new(0, 4),
		PaddingTop = UDim.new(0, 3),
		PaddingBottom = UDim.new(0, 3),
	}, button)
	if primary then
		UIKit.stroke(button, UIKit.COLOR_GOLD_BRIGHT, 1, 0.25)
		UIKit.hover(button, UIKit.COLOR_ACCENT, UIKit.COLOR_GOLD_BRIGHT, UIKit.COLOR_ACCENT_DEEP)
	elseif danger then
		UIKit.hover(
			button,
			UIKit.COLOR_DANGER_SOFT,
			Color3.fromRGB(104, 46, 46),
			Color3.fromRGB(70, 30, 32)
		)
	else
		UIKit.hover(button)
	end
	button.Activated:Connect(function()
		if button:GetAttribute("Disabled") ~= true then
			onActivated()
		end
	end)
	return button
end

local function setEnabled(button: any, enabled: boolean)
	button:SetAttribute("Disabled", not enabled)
	button.BackgroundTransparency = if enabled then 0 else 0.6
	button.TextTransparency = if enabled then 0 else 0.5
end

local function itemName(itemId: string): string
	return Locale.get("item." .. itemId)
end

local function showToast(text: string, isError: boolean)
	toastLabel.Text = text
	toastLabel.TextColor3 = if isError then UIKit.COLOR_ERROR else UIKit.COLOR_TEXT
	toastLabel.Visible = true
	toastUntil = os.clock() + TOAST_DURATION
end

-- L12: what this player's class actually pays.
local function ingredientsOf(recipe: RecipeConfig.Recipe): { [string]: number }
	if recipe.Id == "ClaimFlag" then
		return ClassController.Cost(recipe.Ingredients, "FlagCostReduction")
	end
	return recipe.Ingredients
end

-- Ingredient line with have/need; missing ones are red (RichText).
local function ingredientsText(recipe: RecipeConfig.Recipe, state: Types.InventoryPayload): string
	local ids: { string } = {}
	local ingredients = ingredientsOf(recipe)
	for itemId in ingredients do
		table.insert(ids, itemId)
	end
	table.sort(ids)
	local parts: { string } = {}
	for _, itemId in ids do
		local need = ingredients[itemId] or 0
		local have = countItem(state, itemId)
		local text = `{itemName(itemId)} {have}/{need}`
		if have < need then
			text = `<font color="{COLOR_BAD}">{text}</font>`
		end
		table.insert(parts, text)
	end
	return table.concat(parts, "   ")
end

local function clearList()
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function renderRecipe(
	recipe: RecipeConfig.Recipe,
	state: Types.InventoryPayload,
	busy: boolean,
	order: number
)
	local card = make("Frame", {
		Size = UDim2.new(1, -6, 0, CARD_HEIGHT),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		LayoutOrder = order,
	}, list)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, card)

	makeLabel(itemName(recipe.ResultItem), card, {
		Position = UDim2.fromScale(0.03, 0.05),
		Size = UDim2.fromScale(0.62, 0.27),
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
	})
	makeLabel(ingredientsText(recipe, state), card, {
		Position = UDim2.fromScale(0.03, 0.34),
		Size = UDim2.fromScale(0.64, 0.32),
		RichText = true,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
	})

	local speed = if recipe.Id == "Bandage"
		then ClassController.Modifier("BandageCraftSpeed")
		else 0
	local seconds = math.ceil(recipe.Time * GameConfig.Crafting.TimeScale * (1 - speed))
	local info =
		Locale.format("craft.stationInfo", Locale.get("craft.station." .. recipe.Station), seconds)
	local needsStation = recipe.Station ~= "Hand"
	local stationOk = not needsStation or nearWorkbench
	if not stationOk then
		info = Locale.get("craft.needWorkbench")
	end
	makeLabel(info, card, {
		Position = UDim2.fromScale(0.03, 0.7),
		Size = UDim2.fromScale(0.64, 0.24),
		TextColor3 = if stationOk then UIKit.COLOR_MUTED else UIKit.COLOR_ERROR,
	})

	local affordable = true
	for itemId, need in ingredientsOf(recipe) do
		if countItem(state, itemId) < need then
			affordable = false
		end
	end
	local button = makeButton(Locale.get("craft.button"), UIKit.COLOR_ACCENT, card, function()
		CraftingController.Craft(recipe.Id)
	end)
	button.Position = UDim2.fromScale(0.7, 0.22)
	button.Size = UDim2.fromScale(0.27, 0.56)
	setEnabled(button, affordable and stationOk and not busy)
end

local function renderPlaceables(state: Types.InventoryPayload, order: number)
	UIKit.heading(list, Locale.get("craft.placeHeader"), {
		Size = UDim2.new(1, -6, 0, 26),
		LayoutOrder = order,
	})

	local found = 0
	for itemId, def in ItemConfig.Items do
		if def.StationType == nil then
			continue
		end
		local qty = countItem(state, itemId)
		if qty <= 0 then
			continue
		end
		found += 1
		local row = make("Frame", {
			Size = UDim2.new(1, -6, 0, PLACE_ROW_HEIGHT),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			LayoutOrder = order + found,
		}, list)
		make("UICorner", { CornerRadius = UDim.new(0, 8) }, row)
		makeLabel(`{itemName(itemId)}  x{qty}`, row, {
			Position = UDim2.fromScale(0.03, 0.1),
			Size = UDim2.fromScale(0.6, 0.8),
		})
		local place = makeButton(Locale.get("craft.place"), UIKit.COLOR_ACCENT, row, function()
			CraftingController.PlaceStation(itemId)
		end)
		place.Position = UDim2.fromScale(0.68, 0.12)
		place.Size = UDim2.fromScale(0.3, 0.76)
	end

	if found == 0 then
		makeLabel(Locale.get("craft.nothingToPlace"), list, {
			Size = UDim2.new(1, -6, 0, 28),
			TextColor3 = UIKit.COLOR_MUTED,
			TextWrapped = true,
			LayoutOrder = order + 1,
		})
	end
end

local function render()
	if not panel.Visible then
		return
	end
	local state = InventoryController.GetState()
	local busy = CraftingController.GetActive() ~= nil
	clearList()
	for index, recipeId in RecipeConfig.Order do
		local recipe = RecipeConfig.Get(recipeId)
		if recipe then
			renderRecipe(recipe, state, busy, index)
		end
	end
	renderPlaceables(state, #RecipeConfig.Order + 1)
end

-- `refreshLabel` is false for the per-frame call: only the bar moves then (no string building).
local function renderProgress(refreshLabel: boolean)
	local craft = CraftingController.GetActive()
	progressFrame.Visible = craft ~= nil
	if not craft then
		return
	end
	if refreshLabel then
		local recipe = RecipeConfig.Get(craft.recipeId)
		if recipe then
			progressLabel.Text = Locale.format("craft.crafting", itemName(recipe.ResultItem))
		end
	end
	local fraction = 1
	if craft.duration > 0 then
		fraction =
			math.clamp((workspace:GetServerTimeNow() - craft.startedAt) / craft.duration, 0, 1)
	end
	progressFill.Size = UDim2.fromScale(fraction, 1)
end

local function renderVisibility()
	local show = PhaseController.GetSessionState() == "InSession"
	root.Visible = show
	if not show then
		panel.Visible = false
		CraftingController.Clear()
		progressFrame.Visible = false
	end
end

-- True when a Workbench station is within range of the local character (hint only).
local function checkNearWorkbench(): boolean
	local character = Players.LocalPlayer.Character
	local rootPart = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not rootPart or not rootPart:IsA("BasePart") then
		return false
	end
	for _, instance in CollectionService:GetTagged("CraftingStation") do
		if instance:GetAttribute("StationType") == "Workbench" and instance:IsA("Model") then
			local distance = (instance:GetPivot().Position - rootPart.Position).Magnitude
			if distance <= GameConfig.Crafting.StationRange then
				return true
			end
		end
	end
	return false
end

local function togglePanel()
	panel.Visible = not panel.Visible
	nearWorkbench = checkNearWorkbench()
	render()
end

local function build()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = make("ScreenGui", {
		Name = "NightfallCrafting",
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

	-- Craft button: index 1 of the column (between Base and Build).
	local toggle = make("TextButton", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -(emoteBarHeight + 18 + buttonHeight + 6)),
		Size = UDim2.fromOffset(108, buttonHeight),
		BackgroundColor3 = UIKit.COLOR_CARD,
		TextColor3 = UIKit.COLOR_TEXT,
		Font = UIKit.FONT_TITLE,
		TextSize = 15,
		TextScaled = true,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = Locale.get("craft.toggle") .. " [C]",
	}, root)
	UIKit.corner(toggle, UIKit.RADIUS_MD)
	UIKit.stroke(toggle, nil, UIKit.STROKE, 0.45)
	UIKit.hover(toggle)
	make("UITextSizeConstraint", { MaxTextSize = 15 }, toggle)
	toggle.Activated:Connect(togglePanel)

	panel = make("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 132, 0.5, 0), -- right of the bottom-left action column (12 + 108 + 12)
		Size = UDim2.new(0, 340, 0.72, 0),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Visible = false,
	}, root)
	UIKit.panelChrome(panel)
	make(
		"UISizeConstraint",
		{ MinSize = Vector2.new(260, 220), MaxSize = Vector2.new(340, 560) },
		panel
	)
	makeLabel(string.upper(Locale.get("craft.title")), panel, {
		Position = UDim2.fromOffset(12, 6),
		Size = UDim2.new(1, -24, 0, 26),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
	})
	make("Frame", {
		Position = UDim2.fromOffset(10, 34),
		Size = UDim2.new(1, -20, 0, 1),
		BackgroundColor3 = UIKit.COLOR_TRIM,
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
	}, panel)
	list = make("ScrollingFrame", {
		Position = UDim2.fromOffset(6, 38),
		Size = UDim2.new(1, -12, 1, -44),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, panel)
	make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, list)

	-- Progress bar with Cancel: above the hotbar, visible while a craft runs.
	progressFrame = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -(SLOT_SIZE + 84)),
		Size = UDim2.fromOffset(300, 34),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Visible = false,
	}, root)
	UIKit.corner(progressFrame, UIKit.RADIUS_MD)
	UIKit.stroke(progressFrame, nil, UIKit.STROKE, 0.45)
	local barBack = make("Frame", {
		Position = UDim2.fromOffset(8, 22),
		Size = UDim2.new(1, -90, 0, 6),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
	}, progressFrame)
	make("UICorner", { CornerRadius = UDim.new(0, 3) }, barBack)
	progressFill = make("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = UIKit.COLOR_ACCENT,
		BorderSizePixel = 0,
	}, barBack)
	make("UICorner", { CornerRadius = UDim.new(0, 3) }, progressFill)
	progressLabel = makeLabel("", progressFrame, {
		Position = UDim2.fromOffset(8, 2),
		Size = UDim2.new(1, -90, 0, 18),
	})
	local cancel = makeButton(
		Locale.get("craft.cancel"),
		UIKit.COLOR_DANGER_SOFT,
		progressFrame,
		function()
			CraftingController.Cancel()
		end
	)
	cancel.AnchorPoint = Vector2.new(1, 0.5)
	cancel.Position = UDim2.new(1, -6, 0.5, 0)
	cancel.Size = UDim2.fromOffset(70, 24)

	toastLabel = makeLabel("", root, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -(SLOT_SIZE + 48)),
		Size = UDim2.fromOffset(320, 28),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = UIKit.FONT_TITLE,
		Visible = false,
	})
	toastLabel.ZIndex = 5

	gui.Parent = playerGui
end

function CraftingUI.Start()
	build()

	ClassController.Changed:Connect(render)
	-- Inventory changes can arrive in bursts (gather, pickup, craft result): rebuild at most once per
	-- 0.1 s so the cards are not destroyed and recreated for every single event.
	local renderPending = false
	InventoryController.Changed:Connect(function()
		if renderPending then
			return
		end
		renderPending = true
		task.delay(0.1, function()
			renderPending = false
			render()
		end)
	end)
	PhaseController.SessionChanged:Connect(renderVisibility)

	CraftingController.Result:Connect(function(payload: Types.CraftResultPayload)
		if payload.event == "Failed" then
			showToast(CraftingController.DescribeFailure(payload), true)
		elseif payload.event == "Completed" then
			local recipe = RecipeConfig.Get(payload.recipeId or "")
			if recipe then
				showToast(Locale.format("craft.done", itemName(recipe.ResultItem)), false)
			end
		elseif payload.event == "Cancelled" then
			showToast(Locale.get("craft.cancelled"), false)
		end
		renderProgress(true)
		render()
	end)
	CraftingController.StationFeedback:Connect(function(payload: Types.StationResultPayload)
		showToast(CraftingController.DescribeStation(payload), not payload.ok)
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if
			not processed
			and input.KeyCode == Enum.KeyCode.C
			and PhaseController.GetSessionState() == "InSession"
		then
			togglePanel()
		end
	end)

	RunService.Heartbeat:Connect(function()
		local now = os.clock()
		if toastLabel.Visible and now >= toastUntil then
			toastLabel.Visible = false
		end
		if root.Visible then
			if CraftingController.GetActive() then
				renderProgress(false)
			end
			if panel.Visible and now >= nextNearCheck then
				nextNearCheck = now + NEAR_CHECK_INTERVAL
				local near = checkNearWorkbench()
				if near ~= nearWorkbench then
					nearWorkbench = near
					render()
				end
			end
		end
	end)

	renderVisibility()
end

return CraftingUI
