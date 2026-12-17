--!strict
-- BaseUI: base panel (N key or the Base button during a session). Without a base it explains how
-- to claim one and offers "Claim in front of me" (enabled when the bag holds a Claim Flag). With
-- a base it shows the radius and the team list; the owner can cycle each teammate between
-- Builder, Access and No access. Display only: BaseService validates every request.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Types = require(ReplicatedStorage.Shared.Types)
local BaseController = require(script.Parent.BaseController)
local InventoryController = require(script.Parent.InventoryController)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)

local make = UIKit.make
local makeLabel = UIKit.makeLabel

local SLOT_SIZE = 56 -- hotbar slot size, used for the toast offset above the hotbar
local TOAST_DURATION = 3
local ROW_HEIGHT = 40

local root: any
local panel: any
local list: any
local toastLabel: any
local toastUntil = 0
local lastHasFlag = false

local BaseUI = {}

local function hasFlag(): boolean
	local state = InventoryController.GetState()
	local flagId = GameConfig.Bases.FlagItemId
	for _, stack in state.slots do
		if type(stack) == "table" and stack.id == flagId then
			return true
		end
	end
	for _, stack in state.hotbar do
		if type(stack) == "table" and stack.id == flagId then
			return true
		end
	end
	return false
end

-- Themed action button: card fill (or accent for the panel's primary action, danger fill for a
-- destructive one), theme radius, hairline border and hover feedback.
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

local function showToast(text: string, isError: boolean)
	toastLabel.Text = text
	toastLabel.TextColor3 = if isError then UIKit.COLOR_ERROR else UIKit.COLOR_TEXT
	toastLabel.Visible = true
	toastUntil = os.clock() + TOAST_DURATION
end

local function clearList()
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

-- Next level when the owner presses a member's button: Builder -> Access -> None -> Builder.
local function nextLevel(level: Types.BasePermissionLevel): string
	if level == "Builder" then
		return "Access"
	elseif level == "Access" then
		return "None"
	end
	return "Builder"
end

local function render()
	if not panel.Visible then
		return
	end
	clearList()
	local base = BaseController.GetBase()
	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end

	if not base then
		makeLabel(Locale.get("base.none"), list, {
			Size = UDim2.new(1, -6, 0, 70),
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			LayoutOrder = nextOrder(),
		})
		local flag = hasFlag()
		local claim = makeButton(Locale.get("base.claim"), UIKit.COLOR_ACCENT, list, function()
			BaseController.Claim()
		end)
		claim.Size = UDim2.new(1, -6, 0, 44)
		claim.LayoutOrder = nextOrder()
		setEnabled(claim, flag)
		if not flag then
			makeLabel(Locale.get("base.needFlag"), list, {
				Size = UDim2.new(1, -6, 0, 26),
				TextColor3 = UIKit.COLOR_ERROR,
				TextWrapped = true,
				LayoutOrder = nextOrder(),
			})
		end
		return
	end

	makeLabel(Locale.format("base.radius", base.radius), list, {
		Size = UDim2.new(1, -6, 0, 26),
		LayoutOrder = nextOrder(),
	})
	UIKit.heading(list, Locale.get("base.members"), {
		Size = UDim2.new(1, -6, 0, 26),
		LayoutOrder = nextOrder(),
	})
	local localUserId = Players.LocalPlayer.UserId
	for _, member in base.members do
		local row = make("Frame", {
			Size = UDim2.new(1, -6, 0, ROW_HEIGHT),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			LayoutOrder = nextOrder(),
		}, list)
		make("UICorner", { CornerRadius = UDim.new(0, 8) }, row)
		makeLabel(member.name, row, {
			Position = UDim2.fromScale(0.03, 0.1),
			Size = UDim2.fromScale(0.5, 0.8),
		})
		local levelText = Locale.get("base.level." .. member.level)
		local canEdit = base.myLevel == "Owner" and member.userId ~= localUserId
		if canEdit then
			local button = makeButton(levelText, UIKit.COLOR_CARD, row, function()
				BaseController.SetPermission(member.userId, nextLevel(member.level))
			end)
			button.Position = UDim2.fromScale(0.55, 0.12)
			button.Size = UDim2.fromScale(0.42, 0.76)
		else
			makeLabel(levelText, row, {
				Position = UDim2.fromScale(0.55, 0.1),
				Size = UDim2.fromScale(0.42, 0.8),
				TextXAlignment = Enum.TextXAlignment.Right,
				TextColor3 = UIKit.COLOR_MUTED,
			})
		end
	end
end

local function togglePanel()
	panel.Visible = not panel.Visible
	lastHasFlag = hasFlag()
	render()
end

local function renderVisibility()
	local show = PhaseController.GetSessionState() == "InSession"
	root.Visible = show
	if not show then
		panel.Visible = false
		BaseController.Clear()
	end
end

local function build()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = make("ScreenGui", {
		Name = "NightfallBase",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5,
	}, nil)
	UIKit.applyScale(gui)
	-- Bottom-left action column (shared with CraftUI index 1 and BuildUI index 2): stacked up
	-- from above the EmoteBar, 6px gap, clear of the hotbar in the centre of the screen.
	local emoteBarHeight = UIKit.touchHeight(44, gui)
	local buttonHeight = UIKit.touchHeight(40, gui)
	root = make(
		"Frame",
		{ Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false },
		gui
	)

	-- Base button: index 0 of the column (bottom slot, just above the EmoteBar).
	local toggle = make("TextButton", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -(emoteBarHeight + 18)),
		Size = UDim2.fromOffset(108, buttonHeight),
		BackgroundColor3 = UIKit.COLOR_CARD,
		TextColor3 = UIKit.COLOR_TEXT,
		Font = UIKit.FONT_TITLE,
		TextSize = 15,
		TextScaled = true,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = Locale.get("base.toggle") .. " [N]",
	}, root)
	UIKit.corner(toggle, UIKit.RADIUS_MD)
	UIKit.stroke(toggle, nil, UIKit.STROKE, 0.45)
	UIKit.hover(toggle)
	make("UITextSizeConstraint", { MaxTextSize = 15 }, toggle)
	toggle.Activated:Connect(togglePanel)

	panel = make("Frame", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.new(0, 320, 0.6, 0),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Visible = false,
	}, root)
	UIKit.panelChrome(panel)
	make(
		"UISizeConstraint",
		{ MinSize = Vector2.new(260, 200), MaxSize = Vector2.new(320, 480) },
		panel
	)
	makeLabel(string.upper(Locale.get("base.title")), panel, {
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

	toastLabel = makeLabel("", root, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -(SLOT_SIZE + 112)),
		Size = UDim2.fromOffset(420, 28),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = UIKit.FONT_TITLE,
		Visible = false,
	})
	toastLabel.ZIndex = 5

	gui.Parent = playerGui
end

function BaseUI.Start()
	build()

	-- Only flag possession matters here; rebuilding the list on every bag change could eat a click.
	InventoryController.Changed:Connect(function()
		local flag = hasFlag()
		if flag ~= lastHasFlag then
			lastHasFlag = flag
			render()
		end
	end)
	PhaseController.SessionChanged:Connect(renderVisibility)

	BaseController.Updated:Connect(function(payload: Types.BaseUpdatedPayload)
		if payload.base == nil and payload.releasedReason then
			showToast(BaseController.DescribeRelease(payload.releasedReason), true)
		end
		render()
	end)
	BaseController.Result:Connect(function(payload: Types.BaseResultPayload)
		showToast(BaseController.DescribeResult(payload), not payload.ok)
		render()
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if
			not processed
			and input.KeyCode == Enum.KeyCode.N
			and PhaseController.GetSessionState() == "InSession"
		then
			togglePanel()
		end
	end)

	RunService.Heartbeat:Connect(function()
		if toastLabel.Visible and os.clock() >= toastUntil then
			toastLabel.Visible = false
		end
	end)

	renderVisibility()
end

return BaseUI
