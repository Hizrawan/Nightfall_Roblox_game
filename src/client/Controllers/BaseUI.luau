--!strict
-- BaseUI: base panel (N key or the Base button during a session): the building radius and the team list; the owner can
-- cycle each teammate between Builder, Access and No access. Display only: BaseService validates every request.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Types = require(ReplicatedStorage.Shared.Types)
local BaseController = require(script.Parent.BaseController)
local HudKit = require(script.Parent.HudKit)
local PhaseController = require(script.Parent.PhaseController)
local PadInput = require(script.Parent.PadInput)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local make = UIKit.make
local makeLabel = UIKit.makeLabel

local ROW_HEIGHT = 40

local root: any
local panel: any
local list: any

local BaseUI = {}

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

local function showToast(text: string, isError: boolean)
	HudKit.message(text, isError, 3)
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
	UIState.set("panel", if panel.Visible then nil else "Base")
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
		Name = "RAXBase",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5,
	}, playerGui)
	UIKit.applyScale(gui)
	root = make(
		"Frame",
		{ Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, Visible = false },
		gui
	)

	UIKit.menuButton(gui, Locale.get("menu.base"), "Base", togglePanel)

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
	makeLabel(Locale.get("base.title"), panel, {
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
end

function BaseUI.Start()
	build()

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

	PadInput.addPanel({
		frame = panel,
		close = function()
			UIState.set("panel", nil)
		end,
	})
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if
			not processed
			and input.KeyCode == Enum.KeyCode.N
			and PhaseController.GetSessionState() == "InSession"
		then
			togglePanel()
		end
	end)

	UIState.track("Base", panel)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" then
			panel.Visible = value == "Base" and root.Visible
			render()
		end
	end)

	renderVisibility()
end

return BaseUI
