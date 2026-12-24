--!strict
-- CraftingUI: the crafting menu. It opens ONLY at a crafting table (the E prompt of StationService) and closes when the
-- player walks away. Left: category tabs and a grid of pictures, a green dot marks
-- what can be made right now. Right: the chosen recipe with what it is for, every ingredient as have / need
-- (and where to find a missing one) and ONE button that always says what is needed next. Display only: the
-- server checks materials, workbench and bag space.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ProximityPromptService = game:GetService("ProximityPromptService")

local ArmorConfig = require(ReplicatedStorage.Shared.ArmorConfig)
local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local RecipeConfig = require(ReplicatedStorage.Shared.RecipeConfig)
local ResourceConfig = require(ReplicatedStorage.Shared.ResourceConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local ClassController = require(script.Parent.ClassController)
local CraftingController = require(script.Parent.CraftingController)
local HudKit = require(script.Parent.HudKit)
local InventoryController = require(script.Parent.InventoryController)
local ItemIcon = require(script.Parent.ItemIcon)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local make = UIKit.make
local makeLabel = UIKit.makeLabel

local PANEL = "Crafting"
local LEFT = 0.54 -- share of the panel for the grid
local TAB = 46
local TILE_H = 104
local ROW = 34 -- three ingredients and the workbench line fit on a phone
local MAX_ROWS = 4
local NEAR_SECONDS = 0.4

type Tile = { button: any, recipe: RecipeConfig.Recipe }
type Row = { frame: any, icon: any, name: any, count: any, from: any }

local root: any
local panel: any
local tabs: { [string]: any } = {}
local tiles: { Tile } = {}
local rows: { Row } = {}
local detail: any -- { icon, name, info, stats }
local craftButton: any
local craftFill: any
local placeButton: any
local progress: any
local progressFill: any

local category = "Tools"
local chosen = RecipeConfig.Order[1]
local nextCheck = 0

local CraftingUI = {}

local function itemName(id: string): string
	return Locale.get("item." .. id)
end

local function countItem(id: string): number
	local state = InventoryController.GetState()
	local total = 0
	for _, list in { state.slots, state.hotbar } do
		for _, stack in list do
			if stack and stack.id == id then
				total += stack.qty
			end
		end
	end
	return total
end

-- L12: what this player's class actually pays.
local function costOf(recipe: RecipeConfig.Recipe): { [string]: number }
	if recipe.Id == "ClaimFlag" then
		return ClassController.Cost(recipe.Ingredients, "FlagCostReduction")
	end
	return recipe.Ingredients
end

local function affordable(recipe: RecipeConfig.Recipe): boolean
	for id, need in costOf(recipe) do
		if countItem(id) < need then
			return false
		end
	end
	return true
end

-- The numbers that matter for the choice, in plain words.
local function statsOf(id: string): string
	local def = ItemConfig.Get(id)
	local armor = ArmorConfig.Get(id)
	local weapon = CombatConfig.Weapons[id]
	local parts: { string } = {}
	if armor then
		table.insert(parts, Locale.format("craft.stat.armor", math.round(armor.Reduction * 100)))
	elseif def and def.ToolClass then
		local node = if def.ToolClass == "Axe" then "Tree" else "Rock"
		local hits = ResourceConfig.HitsFor(node, def.Tier or 1)
		table.insert(parts, Locale.format("craft.stat." .. node, hits))
	elseif weapon then
		table.insert(parts, Locale.format("craft.stat.damage", weapon.Damage))
	end
	if def and def.MaxDurability then
		table.insert(
			parts,
			Locale.format(
				if armor then "craft.stat.hits" else "craft.stat.durability",
				def.MaxDurability
			)
		)
	end
	return table.concat(parts, "\n")
end

local function checkBench(): boolean
	local character = Players.LocalPlayer.Character
	local body = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not body or not body:IsA("BasePart") then
		return false
	end
	for _, station in CollectionService:GetTagged("CraftingStation") do
		if
			station:GetAttribute("StationType") == "Workbench"
			and station:IsA("Model")
			and (station:GetPivot().Position - body.Position).Magnitude
				<= GameConfig.Crafting.StationRange
		then
			return true
		end
	end
	return false
end

local function renderDetail()
	local recipe = RecipeConfig.Get(chosen)
	if not recipe then
		return
	end
	ItemIcon.set(detail.icon, recipe.ResultItem)
	local amount = if recipe.ResultQty > 1 then ` x{recipe.ResultQty}` else ""
	detail.name.Text = itemName(recipe.ResultItem) .. amount
	detail.info.Text = Locale.get("item.desc." .. recipe.ResultItem)
	detail.stats.Text = statsOf(recipe.ResultItem)

	local cost = costOf(recipe)
	local ids: { string } = {}
	for id in cost do
		table.insert(ids, id)
	end
	table.sort(ids, function(a: string, b: string): boolean
		return cost[a] > cost[b] or (cost[a] == cost[b] and a < b)
	end)
	for index, row in rows do
		local id = ids[index]
		row.frame.Visible = id ~= nil
		if id then
			local have, need = countItem(id), cost[id]
			local enough = have >= need
			ItemIcon.set(row.icon, id)
			row.name.Text = itemName(id)
			row.name.Position = UDim2.fromOffset(42, if enough then 8 else 1)
			row.count.Text = `{have} / {need}`
			row.count.TextColor3 = if enough then UIKit.COLOR_SUCCESS else UIKit.COLOR_DANGER
			row.from.Text = if enough then "" else Locale.get("item.from." .. id)
		end
	end

	local active = CraftingController.GetActive()
	local ready = affordable(recipe)
	local key = "craft.button"
	if active then
		key = "craft.cancel"
	elseif not affordable(recipe) then
		key = "craft.missing"
	end
	craftButton.Text = Locale.get(key)
	craftButton.Active = active ~= nil or ready
	craftButton.BackgroundColor3 = if active
		then UIKit.COLOR_DANGER_SOFT
		elseif ready then UIKit.COLOR_ACCENT
		else UIKit.COLOR_OFF
	craftButton.TextColor3 = if ready and not active
		then UIKit.COLOR_TEXT_DARK
		else UIKit.COLOR_TEXT

	local def = ItemConfig.Get(recipe.ResultItem)
	local placeable = def ~= nil and def.Kind == "Placeable" and countItem(recipe.ResultItem) > 0
	placeButton.Visible = placeable
	craftButton.Size = UDim2.new(if placeable then 0.5 else 1, if placeable then -4 else 0, 0, 48)
end

local function render()
	if not panel.Visible then
		return
	end
	local readyIn: { [string]: boolean } = {}
	for _, tile in tiles do
		local recipe = tile.recipe
		local ready = affordable(recipe)
		readyIn[recipe.Category] = readyIn[recipe.Category] or ready
		tile.button.Visible = recipe.Category == category
		tile.button.Ready.Visible = ready
		tile.button.Icon.ImageTransparency = if ready then 0 else 0.35
		ItemIcon.set(tile.button.Icon, recipe.ResultItem)
		local on = recipe.Id == chosen
		tile.button.BackgroundColor3 = if on then UIKit.COLOR_ACCENT_SOFT else UIKit.COLOR_CARD
		tile.button.UIStroke.Color = if on then UIKit.COLOR_GOLD_BRIGHT else UIKit.COLOR_EDGE
		tile.button.UIStroke.Thickness = if on then 2 else 1
	end
	for id, tab in tabs do
		local on = id == category
		tab.BackgroundColor3 = if on then UIKit.COLOR_ACCENT_SOFT else UIKit.COLOR_CARD
		tab.UIStroke.Color = if on then UIKit.COLOR_GOLD_BRIGHT else UIKit.COLOR_EDGE
		tab.UIStroke.Thickness = if on then 2 else 1
		tab.Ready.Visible = readyIn[id] == true
	end
	renderDetail()
end

local function pickCategory(id: string)
	category = id
	-- Start on something the player can make right now.
	local first: string? = nil
	local ready: string? = nil
	for _, tile in tiles do
		local recipe = tile.recipe
		if recipe.Category == id then
			first = first or recipe.Id
			if not ready and affordable(recipe) then
				ready = recipe.Id
			end
		end
	end
	chosen = ready or first or chosen
	render()
end

local function setOpen(open: boolean)
	panel.Visible = open and root.Visible and checkBench()
	HudKit.messageLift = if panel.Visible then HudKit.UNDER_PANEL else 0
	if panel.Visible then
		UIState.set("panel", PANEL)
		pickCategory(category)
	end
end

local function renderProgress()
	local craft = CraftingController.GetActive()
	progress.Visible = craft ~= nil and not panel.Visible
	craftFill.Visible = craft ~= nil
	if craft then
		local share = if craft.duration > 0
			then math.clamp((workspace:GetServerTimeNow() - craft.startedAt) / craft.duration, 0, 1)
			else 1
		progressFill.Size = UDim2.fromScale(share, 1)
		craftFill.Size = UDim2.new(share, 0, 0, 4)
	end
end

local function readyDot(parent: Instance)
	local dot = make("Frame", {
		Name = "Ready",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -5, 0, 5),
		Size = UDim2.fromOffset(10, 10),
		BackgroundColor3 = UIKit.COLOR_SUCCESS,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, parent)
	UIKit.corner(dot, UIKit.RADIUS_PILL)
end

local function card(parent: Instance, props: { [string]: any }): any
	local button = make(
		"TextButton",
		UIKit.with({
			Text = "",
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			AutoButtonColor = false,
		}, props),
		parent
	)
	UIKit.corner(button, 10)
	UIKit.stroke(button, UIKit.COLOR_EDGE, 1, 0.2)
	readyDot(button)
	return button
end

local function buildLeft()
	local strip = make("Frame", {
		Position = UDim2.fromOffset(0, 40),
		Size = UDim2.new(LEFT, -8, 0, TAB),
		BackgroundTransparency = 1,
	}, panel)
	UIKit.hList(strip, 6)
	for index, entry in RecipeConfig.Categories do
		local tab = card(strip, {
			LayoutOrder = index,
			Size = UDim2.new(1 / #RecipeConfig.Categories, -5, 1, 0),
		})
		local icon = ItemIcon.new(tab, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 1),
			Size = UDim2.fromOffset(30, 28),
		})
		tab:SetAttribute("IconItem", entry.Icon)
		makeLabel(Locale.get("craft.cat." .. entry.Id), tab, {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 2, 1, -2),
			Size = UDim2.new(1, -4, 0, 14),
			TextScaled = false,
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		task.spawn(function()
			while not ItemIcon.set(icon, entry.Icon) do
				task.wait(1)
			end
		end)
		tab.Activated:Connect(function()
			pickCategory(entry.Id)
		end)
		tabs[entry.Id] = tab
	end

	local grid = make("ScrollingFrame", {
		Position = UDim2.fromOffset(0, 40 + TAB + 8),
		Size = UDim2.new(LEFT, -8, 1, -(40 + TAB + 8)),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, panel)
	UIKit.pad(grid, 3)
	make("UIGridLayout", {
		CellSize = UDim2.new(1 / 3, -8, 0, TILE_H),
		CellPadding = UDim2.fromOffset(7, 7),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, grid)
	for index, id in RecipeConfig.Order do
		local recipe = RecipeConfig.Get(id) :: RecipeConfig.Recipe
		local tile = card(grid, { LayoutOrder = index })
		ItemIcon.new(tile, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 4),
			Size = UDim2.fromOffset(66, 64),
		})
		makeLabel(itemName(recipe.ResultItem), tile, {
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 4, 1, -4),
			Size = UDim2.new(1, -8, 0, 30),
			TextScaled = false,
			TextSize = 12,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		tile.Activated:Connect(function()
			chosen = id
			render()
		end)
		table.insert(tiles, { button = tile, recipe = recipe })
	end
end

local function buildRight()
	local side = make("Frame", {
		Position = UDim2.new(LEFT, 4, 0, 40),
		Size = UDim2.new(1 - LEFT, -4, 1, -40),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
	}, panel)
	UIKit.corner(side, 12)
	UIKit.pad(side, 10)
	detail = {
		icon = ItemIcon.new(side, { Size = UDim2.fromOffset(84, 84) }),
		name = makeLabel("", side, {
			Position = UDim2.fromOffset(92, 0),
			Size = UDim2.new(1, -92, 0, 40),
			TextScaled = false,
			TextSize = 17,
			TextWrapped = true,
			Font = UIKit.FONT_STRONG,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			TextYAlignment = Enum.TextYAlignment.Center,
		}),
		stats = makeLabel("", side, {
			Position = UDim2.fromOffset(92, 42),
			Size = UDim2.new(1, -92, 0, 42),
			TextScaled = false,
			TextSize = 13,
			TextWrapped = true,
			TextColor3 = UIKit.COLOR_SUCCESS,
			TextYAlignment = Enum.TextYAlignment.Top,
		}),
		info = makeLabel("", side, {
			Position = UDim2.fromOffset(0, 88),
			Size = UDim2.new(1, 0, 0, 32),
			TextScaled = false,
			TextSize = 13,
			TextWrapped = true,
			TextColor3 = UIKit.COLOR_MUTED,
			TextYAlignment = Enum.TextYAlignment.Top,
		}),
	}
	local list = make("Frame", {
		Position = UDim2.fromOffset(0, 124),
		Size = UDim2.new(1, 0, 1, -178),
		BackgroundTransparency = 1,
	}, side)
	UIKit.vList(list, 4)
	for index = 1, MAX_ROWS do
		local frame = make("Frame", {
			LayoutOrder = index,
			Size = UDim2.new(1, 0, 0, ROW),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BackgroundTransparency = 0.3,
			BorderSizePixel = 0,
		}, list)
		UIKit.corner(frame, 8)
		rows[index] = {
			frame = frame,
			icon = ItemIcon.new(frame, {
				Position = UDim2.fromOffset(5, 2),
				Size = UDim2.fromOffset(30, 30),
			}),
			name = makeLabel("", frame, {
				Size = UDim2.new(1, -112, 0, 18),
				TextScaled = false,
				TextSize = 14,
			}),
			from = makeLabel("", frame, {
				Position = UDim2.fromOffset(42, 18),
				Size = UDim2.new(1, -46, 0, 14),
				TextScaled = false,
				TextSize = 11,
				TextColor3 = UIKit.COLOR_MUTED,
			}),
			count = makeLabel("", frame, {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -8, 0, 8),
				Size = UDim2.fromOffset(70, 18),
				TextScaled = false,
				TextSize = 14,
				Font = UIKit.FONT_STRONG,
				TextXAlignment = Enum.TextXAlignment.Right,
			}),
		}
	end

	craftButton = make("TextButton", {
		Text = "",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 48),
		BackgroundColor3 = UIKit.COLOR_ACCENT,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		ClipsDescendants = true,
		Font = UIKit.FONT_STRONG,
		TextSize = 16,
		TextWrapped = true,
	}, side)
	UIKit.corner(craftButton, 10)
	craftFill = make("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(0, 0, 0, 4),
		BackgroundColor3 = UIKit.COLOR_GOLD_BRIGHT,
		BorderSizePixel = 0,
		Visible = false,
	}, craftButton)
	craftButton.Activated:Connect(function()
		local recipe = RecipeConfig.Get(chosen)
		if CraftingController.GetActive() then
			CraftingController.Cancel()
		elseif recipe and affordable(recipe) then
			CraftingController.Craft(chosen)
		end
	end)
	placeButton = UIKit.primaryButton(side, Locale.get("craft.place"), function()
		if chosen == "ClaimFlag" then
			UIState.set("panel", "Base")
		else
			CraftingController.PlaceStation(chosen)
		end
	end, {
		AnchorPoint = Vector2.one,
		Position = UDim2.fromScale(1, 1),
		Size = UDim2.new(0.5, -4, 0, 48),
		Font = UIKit.FONT_STRONG,
		TextSize = 16,
		Visible = false,
	})
end

local function build()
	local gui = make("ScreenGui", {
		Name = "RAXCrafting",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5,
	}, nil)
	UIKit.applyScale(gui)
	root = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	}, gui)

	panel = UIKit.stationPanel(HudKit.panelGui("RAXCraftingPanel"), {
		Name = "Crafting",
		Width = 0.94,
		Height = 0.72,
		MinW = 560,
		MinH = 400,
		MaxW = 720,
		MaxH = 470,
		Padding = 12,
		OnClose = function()
			setOpen(false)
		end,
	})
	panel.Position = UDim2.new(0.5, 0, 0.5, -44) -- keeps the hotbar and the health bar in view
	UIKit.heading(panel, Locale.get("craft.title"), {
		Position = UDim2.fromOffset(4, 0),
		Size = UDim2.new(1, -60, 0, 30),
	})
	buildLeft()
	buildRight()

	-- Small bar while something is being made and the menu is closed.
	progress = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -(HudKit.VITALS_Y + 36)),
		Size = UDim2.fromOffset(HudKit.BAR_W, 6),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
		Visible = false,
	}, root)
	UIKit.corner(progress, 3)
	progressFill = make("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = UIKit.COLOR_ACCENT,
		BorderSizePixel = 0,
	}, progress)
	UIKit.corner(progressFill, 3)

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

local function renderVisibility()
	root.Visible = PhaseController.GetSessionState() == "InSession"
	if not root.Visible then
		panel.Visible = false
		CraftingController.Clear()
	end
end

-- What a beginner should press next while the menu is open: a tab, a picture, or the craft button (TutorialUI).
function CraftingUI.NextButton(): GuiObject?
	if not panel or not panel.Visible then
		return nil
	end
	local recipe = RecipeConfig.Get(chosen)
	if recipe and affordable(recipe) then
		return craftButton
	end
	for _, tile in tiles do
		if affordable(tile.recipe) then
			return if tile.recipe.Category == category
				then tile.button
				else tabs[tile.recipe.Category]
		end
	end
	return nil
end

-- True when at least one recipe can be made right now.
function CraftingUI.AnyReady(): boolean
	for _, tile in tiles do
		if affordable(tile.recipe) then
			return true
		end
	end
	return false
end

function CraftingUI.Start()
	build()
	ClassController.Changed:Connect(render)
	-- Bag changes arrive in bursts: redraw at most once per 0.1 s.
	local pending = false
	InventoryController.Changed:Connect(function()
		if pending then
			return
		end
		pending = true
		task.delay(0.1, function()
			pending = false
			render()
		end)
	end)
	PhaseController.SessionChanged:Connect(renderVisibility)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= PANEL and panel.Visible then
			setOpen(false)
		end
	end)
	CraftingController.Result:Connect(function(payload: Types.CraftResultPayload)
		if payload.event == "Failed" then
			HudKit.message(CraftingController.DescribeFailure(payload), true)
		elseif payload.event == "Completed" then
			local recipe = RecipeConfig.Get(payload.recipeId or "")
			if recipe then
				HudKit.message(Locale.format("craft.done", itemName(recipe.ResultItem)))
			end
		elseif payload.event == "Cancelled" then
			HudKit.message(Locale.get("craft.cancelled"))
		end
		render()
	end)
	CraftingController.StationFeedback:Connect(function(payload: Types.StationResultPayload)
		HudKit.message(CraftingController.DescribeStation(payload), not payload.ok)
		if payload.ok then
			setOpen(false) -- show what was just put down
		end
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if prompt:GetAttribute("Panel") == PANEL then
			setOpen(not panel.Visible)
		end
	end)
	RunService.Heartbeat:Connect(function()
		if not root.Visible then
			return
		end
		renderProgress()
		local now = os.clock()
		if panel.Visible and now >= nextCheck then
			nextCheck = now + NEAR_SECONDS
			if not checkBench() then
				setOpen(false)
			end
		end
	end)
	renderVisibility()
end

return CraftingUI
