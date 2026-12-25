--!strict
-- BuildUI: build mode (button or V). One row of pictures replaces the hotbar: press its number or click it, point,
-- click. The line above it says what a click does now, or in words why nothing fits. Display only:
-- BuildController picks the spot, BuildingService validates every request.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Types = require(ReplicatedStorage.Shared.Types)
local BaseController = require(script.Parent.BaseController)
local BuildController = require(script.Parent.BuildController)
local ClassController = require(script.Parent.ClassController)
local HudKit = require(script.Parent.HudKit)
local InventoryController = require(script.Parent.InventoryController)
local ItemIcon = require(script.Parent.ItemIcon)
local PhaseController = require(script.Parent.PhaseController)
local PadInput = require(script.Parent.PadInput)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local make = UIKit.make
local makeLabel = UIKit.makeLabel

local PANEL = "Build"
local TILE = Vector2.new(62, 70)
local GAP = 4
local PAD = 6
local MAX_COSTS = 3
local THUMB_ROOM = 125 -- screen pixels kept free for each thumb on a phone
local THUMB_ROOM_TABLET = 216
local HEIGHT = TILE.Y + 2 * PAD
local MATERIALS = { "Wood", "Stone", "Scrap" }
local KEYS: { Enum.KeyCode } = {
	Enum.KeyCode.One,
	Enum.KeyCode.Two,
	Enum.KeyCode.Three,
	Enum.KeyCode.Four,
	Enum.KeyCode.Five,
	Enum.KeyCode.Six,
	Enum.KeyCode.Seven,
	Enum.KeyCode.Eight,
	Enum.KeyCode.Nine,
	Enum.KeyCode.Zero,
	Enum.KeyCode.Minus,
	Enum.KeyCode.Equals,
}
local KEY_NAMES = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "=" }

type Cost = { icon: any, label: any }
type Tile = { button: any, costs: { Cost } }

local root: any
local panel: any
local line: any
local status: any
local stock: { [string]: any } = {}
local tiles: { [string]: Tile } = {}
local demolishButton: any
local placeButton: any
local rotateButton: any
local statusClock = 0

local BuildUI = {}

local function missingText(pieceType: string): string
	local parts: { string } = {}
	for id, qty in BuildController.Missing(pieceType) do
		table.insert(parts, `{qty} {Locale.get("item." .. id)}`)
	end
	table.sort(parts)
	return Locale.format("build.needMore", table.concat(parts, ", "))
end

local function refreshStatus()
	-- A controller has its own words (".pad") with the names of its buttons in them.
	local pad = PadInput.isActive()
	local touch = if pad then ".pad" elseif UIKit.isTouch() then ".touch" else ""
	local place, turn = PadInput.name("Place"), PadInput.name("Turn")
	local text, color = "", UIKit.COLOR_TEXT
	local reason = BuildController.GetPreviewReason()
	if BaseController.GetBase() == nil then
		text, color = Locale.get("build.noBase"), UIKit.COLOR_ERROR
	elseif BuildController.IsDemolish() then
		local percent = math.floor(GameConfig.Building.RefundFraction * 100 + 0.5)
		text = if pad
			then Locale.format("build.demolishHint.pad", place, percent)
			else Locale.format("build.demolishHint" .. touch, percent)
	elseif reason == "MissingMaterials" then
		text, color = missingText(BuildController.GetSelected()), UIKit.COLOR_ERROR
	elseif reason then
		local key = "build.err." .. reason
		text, color = Locale.get(key), UIKit.COLOR_ERROR
		if text == key then
			text = Locale.get("build.err.Unknown")
		end
	else
		local def = BuildingConfig.Get(BuildController.GetSelected())
		text = if pad
			then Locale.format(
				"build.placeHint.pad",
				place,
				PadInput.name("PreviousPiece"),
				PadInput.name("NextPiece")
			)
			else Locale.get("build.placeHint" .. touch)
		if def and def.Directional and touch ~= ".touch" then
			text ..= "   " .. (if pad
				then Locale.format("build.rotate.pad", turn)
				else Locale.get("build.rotate"))
		end
	end
	if status.Text ~= text then
		status.Text = text
	end
	status.TextColor3 = color
end

local function paint(button: any, on: boolean)
	button.BackgroundColor3 = if on then UIKit.COLOR_ACCENT_SOFT else UIKit.COLOR_CARD
	button.UIStroke.Color = if on then UIKit.COLOR_GOLD_BRIGHT else UIKit.COLOR_EDGE
	button.UIStroke.Thickness = if on then 2 else 1
end

local function refresh()
	local active = BuildController.IsActive()
	if active and not panel.Visible then
		UIState.set("panel", PANEL)
	end
	if panel.Visible ~= active then
		panel.Visible = active
		line.Visible = active
		HudKit.setRow(not active)
		HudKit.messageLift = if active then 34 else 0
	end
	local touch = active and UIKit.isTouch()
	placeButton.Visible = touch
	if not active then
		rotateButton.Visible = false
		return
	end
	local selected = BuildController.GetSelected()
	local demolish = BuildController.IsDemolish()
	local chosen = BuildingConfig.Get(selected)
	rotateButton.Visible = touch and not demolish and chosen ~= nil and chosen.Directional == true
	placeButton.Label.Text = Locale.get(if demolish then "build.demolish" else "build.place")
	for pieceType, tile in tiles do
		local def = BuildingConfig.Get(pieceType) :: BuildingConfig.PieceDef
		paint(tile.button, pieceType == selected and not demolish)
		ItemIcon.set(tile.button.Icon, pieceType)
		tile.button.Icon.ImageTransparency = if BuildController.CanAfford(pieceType) then 0 else 0.5
		local price = ClassController.Cost(def.Cost, "BuildCostReduction")
		local ids: { string } = {}
		for id in price do
			table.insert(ids, id)
		end
		table.sort(ids, function(a: string, b: string): boolean
			return price[a] > price[b] or (price[a] == price[b] and a < b)
		end)
		for index, cost in tile.costs do
			local id = ids[index]
			cost.label.Visible = id ~= nil
			-- One price needs no picture of its own; the wood count stands right above.
			cost.icon.Visible = id ~= nil and #ids == 1
			if id then
				ItemIcon.set(cost.icon, id)
				cost.label.Text = tostring(price[id])
				cost.label.TextColor3 = if BuildController.CountItem(id) >= price[id]
					then UIKit.COLOR_TEXT
					else UIKit.COLOR_DANGER
			end
		end
	end
	for id, chip in stock do
		ItemIcon.set(chip.Icon, id)
		chip.Value.Text = tostring(BuildController.CountItem(id))
	end
	demolishButton.BackgroundColor3 = if demolish
		then UIKit.COLOR_DANGER
		else UIKit.COLOR_DANGER_SOFT
	refreshStatus()
end

local function makeCard(parent: Instance, props: { [string]: any }): any
	local button = make(
		"TextButton",
		UIKit.with({
			Text = "",
			Size = UDim2.fromOffset(TILE.X, TILE.Y),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Font = UIKit.FONT_STRONG,
			TextSize = 22,
			TextColor3 = UIKit.COLOR_TEXT,
		}, props),
		parent
	)
	UIKit.corner(button, 9)
	UIKit.stroke(button, UIKit.COLOR_EDGE, 1, 0.2)
	return button
end

local function caption(button: any, text: string, y: number)
	makeLabel(text, button, {
		Position = UDim2.fromOffset(2, y),
		Size = UDim2.new(1, -4, 0, 13),
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
end

local function makeTile(row: Instance, pieceType: string, order: number)
	local button = makeCard(row, { LayoutOrder = order })
	ItemIcon.new(button, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 1),
		Size = UDim2.fromOffset(44, 38),
	})
	if not UIKit.isTouch() then
		HudKit.keyChip(button, KEY_NAMES[order], "")
	end
	caption(button, Locale.get("piece." .. pieceType), 39)
	local prices = make("Frame", {
		Position = UDim2.fromOffset(0, 53),
		Size = UDim2.new(1, 0, 0, 15),
		BackgroundTransparency = 1,
	}, button)
	UIKit.hList(prices, 3, { HorizontalAlignment = Enum.HorizontalAlignment.Center })
	local costs: { Cost } = {}
	for index = 1, MAX_COSTS do
		table.insert(costs, {
			icon = ItemIcon.new(prices, {
				LayoutOrder = index * 2,
				Size = UDim2.fromOffset(15, 15),
			}),
			label = make("TextLabel", {
				LayoutOrder = index * 2 + 1,
				Size = UDim2.fromOffset(0, 15),
				AutomaticSize = Enum.AutomaticSize.X,
				BackgroundTransparency = 1,
				Font = UIKit.FONT_STRONG,
				TextSize = 12,
			}, prices),
		})
	end
	button.Activated:Connect(function()
		BuildController.Select(pieceType)
	end)
	tiles[pieceType] = { button = button, costs = costs }
end

local function pill(parent: Instance, order: number): any
	local frame = make("Frame", {
		LayoutOrder = order,
		Size = UDim2.fromOffset(0, 28),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
	}, parent)
	UIKit.corner(frame, UIKit.RADIUS_PILL)
	make("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }, frame)
	return frame
end

-- Round thumb button beside the jump button (touch only).
local function thumb(
	gui: any,
	name: string,
	text: string,
	left: number,
	up: number,
	px: number
): any
	local button = make("TextButton", {
		Name = name,
		Text = "",
		BackgroundColor3 = UIKit.COLOR_ACCENT_SOFT,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Visible = false,
	}, gui)
	UIKit.placeByJump(button, gui, left, up, px)
	UIKit.corner(button, UIKit.RADIUS_PILL)
	UIKit.goldStroke(button, 2, 0.08)
	local label = makeLabel(text, button, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.86, 0.34),
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	label.Name = "Label"
	return button
end

local function build()
	local gui = make("ScreenGui", {
		Name = "RAXBuild",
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
	HudKit.place(
		HudKit.button(root, "BuildButton", "Wall", "V", BuildController.Toggle, "Build"),
		"right",
		1
	)

	local fullRow = #BuildingConfig.Bar * (TILE.X + GAP) - GAP
	local others = 2 * (TILE.X + GAP) + 2 * PAD
	panel = make("Frame", {
		Name = "BuildBar",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -4),
		Size = UDim2.fromOffset(fullRow + others, HEIGHT),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.12,
		BorderSizePixel = 0,
		Active = true, -- a click between the pictures must not place a piece
		Visible = false,
	}, root)
	UIKit.corner(panel, 14)
	UIKit.goldStroke(panel, 1.3, 0.2)
	UIKit.pad(panel, PAD)
	UIKit.hList(panel, GAP)
	local row = make("ScrollingFrame", {
		LayoutOrder = 1,
		Size = UDim2.fromOffset(fullRow, TILE.Y),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = 0,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, panel)
	UIKit.hList(row, GAP)
	for order, pieceType in BuildingConfig.Bar do
		makeTile(row, pieceType, order)
	end
	if UIKit.isTouch() then
		-- Between the thumbstick and the jump button; the row scrolls when it does not fit.
		local scale = gui:FindFirstChildOfClass("UIScale")
		local camera = workspace.CurrentCamera
		local function fit()
			local view = camera.ViewportSize
			local tablet = math.min(view.X, view.Y) > 500 -- Roblox makes the thumbstick bigger there
			local room = (view.X - 2 * (if tablet then THUMB_ROOM_TABLET else THUMB_ROOM))
				/ (if scale then scale.Scale else 1)
			local width = math.clamp(room - others, 4.5 * TILE.X, fullRow)
			row.Size = UDim2.fromOffset(width, TILE.Y)
			panel.Size = UDim2.fromOffset(width + others, HEIGHT)
		end
		fit()
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			task.defer(fit) -- after the UIScale followed the new size
		end)
	end
	demolishButton = makeCard(panel, {
		LayoutOrder = 50,
		TextColor3 = Color3.fromRGB(255, 200, 192),
	})
	local cross = makeLabel("X", demolishButton, {
		Position = UDim2.fromOffset(0, 8),
		Size = UDim2.new(1, 0, 0, 26),
		TextScaled = true,
		Font = UIKit.FONT_STRONG,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	caption(demolishButton, Locale.get("build.demolish"), 45)
	PadInput.watch(function(pad: boolean)
		cross.Text = if pad then PadInput.name("Demolish") else "X"
	end)
	demolishButton.Activated:Connect(function()
		BuildController.SetDemolish(not BuildController.IsDemolish())
	end)
	local done = makeCard(panel, { LayoutOrder = 51 })
	if not UIKit.isTouch() then
		HudKit.keyChip(done, "V", "")
	end
	local okay = makeLabel("OK", done, {
		Position = UDim2.fromOffset(0, 10),
		Size = UDim2.new(1, 0, 0, 24),
		TextScaled = true,
		Font = UIKit.FONT_STRONG,
		TextColor3 = UIKit.COLOR_SUCCESS,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	caption(done, Locale.get("build.done"), 45)
	PadInput.watch(function(pad: boolean)
		okay.Text = if pad then PadInput.name("BuildDone") else "OK"
	end)
	done.Activated:Connect(function()
		BuildController.SetActive(false)
	end)

	-- What the player owns, and what a click does.
	line = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -(HudKit.VITALS_Y + 40)),
		Size = UDim2.fromOffset(700, 28),
		BackgroundTransparency = 1,
		Visible = false,
	}, root)
	UIKit.hList(line, 8, { HorizontalAlignment = Enum.HorizontalAlignment.Center })
	local bag = pill(line, 1)
	UIKit.hList(bag, 10)
	for index, id in MATERIALS do
		local chip = make("Frame", {
			LayoutOrder = index,
			Size = UDim2.fromOffset(0, 28),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1,
		}, bag)
		ItemIcon.new(chip, { Position = UDim2.fromOffset(0, 3), Size = UDim2.fromOffset(22, 22) })
		make("TextLabel", {
			Name = "Value",
			Position = UDim2.fromOffset(25, 0),
			Size = UDim2.fromOffset(0, 28),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1,
			Font = UIKit.FONT_STRONG,
			TextSize = 14,
			TextColor3 = UIKit.COLOR_TEXT,
		}, chip)
		stock[id] = chip
	end
	status = make("TextLabel", {
		Text = "",
		Size = UDim2.fromOffset(0, 28),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Font = UIKit.FONT_STRONG,
		TextSize = 14,
	}, pill(line, 2))

	placeButton = thumb(gui, "PlaceButton", Locale.get("build.place"), 1, 1, 64)
	placeButton.InputBegan:Connect(function(input: InputObject)
		if
			input.UserInputType ~= Enum.UserInputType.Touch
			and input.UserInputType ~= Enum.UserInputType.MouseButton1
		then
			return
		end
		BuildController.Hold(true)
		-- Followed by the finger itself: it may slide off the button before it lifts.
		local connection: RBXScriptConnection
		connection = input:GetPropertyChangedSignal("UserInputState"):Connect(function()
			if
				input.UserInputState == Enum.UserInputState.End
				or input.UserInputState == Enum.UserInputState.Cancel
			then
				connection:Disconnect()
				BuildController.Hold(false)
			end
		end)
	end)
	rotateButton = thumb(gui, "RotateButton", Locale.get("build.turn"), 1, 2, 50)
	rotateButton.Activated:Connect(BuildController.Rotate)

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

local function renderVisibility()
	root.Visible = PhaseController.GetSessionState() == "InSession"
	if not root.Visible then
		BuildController.Clear()
	end
	refresh()
end

function BuildUI.Start()
	build()
	BuildController.Changed:Connect(refresh)
	InventoryController.Changed:Connect(refresh)
	ClassController.Changed:Connect(refresh)
	BaseController.Updated:Connect(refresh)
	PhaseController.SessionChanged:Connect(renderVisibility)
	UIState.track(PANEL, panel)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= PANEL then
			BuildController.SetActive(false)
		end
	end)
	BuildController.Result:Connect(function(payload: Types.BuildResultPayload)
		HudKit.message(BuildController.DescribeResult(payload), not payload.ok)
	end)
	BuildController.PieceState:Connect(function(payload: Types.PieceStatePayload)
		HudKit.message(BuildController.DescribePieceState(payload) or "", true)
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or not root.Visible then
			return
		end
		if input.KeyCode == Enum.KeyCode.V then
			BuildController.Toggle()
		elseif BuildController.IsActive() then
			local index = table.find(KEYS, input.KeyCode)
			local pieceType = if index then BuildingConfig.Bar[index] else nil
			if pieceType then
				BuildController.Select(pieceType)
			end
		end
	end)
	RunService.Heartbeat:Connect(function(dt: number)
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
