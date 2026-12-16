--!strict
-- Shared UI kit: the Nightfall theme (tokens) plus the builders every panel uses.
-- Not a controller: required by UI modules, never listed in CONTROLLER_ORDER.
--
-- The goal is one consistent look across ~20 screens: same palette, same radii, same fonts, same
-- button behaviour. New panels should build from these helpers instead of re-declaring colours.
-- Existing panels keep working: every older API (make, makeLabel, applyScale, touchHeight,
-- formatClock and the COLOR_* tokens) still exists with the same values.

local TweenService = game:GetService("TweenService")

local UIKit = {}

-- Merges the defaults a builder wants with the caller's overrides (Luau has no table spread).
local function with(base: { [string]: any }, extra: { [string]: any }?): { [string]: any }
	local out: { [string]: any } = table.clone(base)
	if extra then
		for key, value in extra do
			out[key] = value
		end
	end
	return out
end
UIKit.with = with

-- ---------------------------------------------------------------- palette
-- Backdrop of the whole screen and the space between panels.
UIKit.COLOR_BACKDROP = Color3.fromRGB(14, 17, 23)
UIKit.COLOR_PANEL = Color3.fromRGB(28, 32, 42) -- panel body
UIKit.COLOR_CARD = Color3.fromRGB(44, 50, 64) -- rows, slots, buttons at rest
UIKit.COLOR_CARD_HOVER = Color3.fromRGB(57, 65, 84) -- rows / buttons under the pointer
UIKit.COLOR_CARD_ACTIVE = Color3.fromRGB(34, 40, 54) -- pressed, or a selected-but-not-accent row
UIKit.COLOR_EDGE = Color3.fromRGB(64, 74, 94) -- 1px strokes and separators
UIKit.COLOR_ACCENT = Color3.fromRGB(76, 155, 232) -- the blue: selection, primary action, focus
UIKit.COLOR_ACCENT_DEEP = Color3.fromRGB(38, 96, 160)
UIKit.COLOR_ACCENT_SOFT = Color3.fromRGB(30, 56, 88) -- tinted fill behind an accent selection
UIKit.COLOR_DAY = Color3.fromRGB(240, 190, 80)
UIKit.COLOR_NIGHT = Color3.fromRGB(120, 130, 230)
UIKit.COLOR_SUCCESS = Color3.fromRGB(79, 191, 135)
UIKit.COLOR_DANGER = Color3.fromRGB(200, 70, 70)
UIKit.COLOR_DANGER_SOFT = Color3.fromRGB(78, 34, 38)
UIKit.COLOR_GOLD = Color3.fromRGB(240, 190, 80)
UIKit.COLOR_TEXT = Color3.fromRGB(235, 238, 245)
UIKit.COLOR_MUTED = Color3.fromRGB(152, 162, 184)

-- ---------------------------------------------------------------- shape / type
UIKit.RADIUS_SM = 6
UIKit.RADIUS_MD = 10
UIKit.RADIUS_LG = 14
UIKit.RADIUS_PILL = 999

UIKit.FONT_TITLE = Enum.Font.GothamBold
UIKit.FONT_BODY = Enum.Font.Gotham
UIKit.FONT_MEDIUM = Enum.Font.GothamMedium

UIKit.STROKE = 1 -- standard 1px border
UIKit.STROKE_SELECTED = 2 -- border width for the selected hotbar slot / focused card
UIKit.TRANSITION = 0.12 -- seconds for hover/press colour tweens

-- Smallest comfortable touch target in screen pixels (GDD 16). New panels size their buttons with
-- UIKit.touchHeight so they keep this size after applyScale shrinks them.
UIKit.TOUCH_MIN = 44

-- ---------------------------------------------------------------- instance builders

function UIKit.make(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end

function UIKit.makeLabel(text: string, parent: Instance, props: { [string]: any }?): any
	local label = UIKit.make("TextLabel", {
		Text = text,
		TextScaled = true,
		Font = UIKit.FONT_BODY,
		TextColor3 = UIKit.COLOR_TEXT,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, nil)
	if props then
		for key, value in props do
			label[key] = value
		end
	end
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 20 }, label)
	label.Parent = parent
	return label
end

-- Rounded corners with the theme radius.
function UIKit.corner(instance: Instance, radius: number?): any
	return UIKit.make(
		"UICorner",
		{ CornerRadius = UDim.new(0, radius or UIKit.RADIUS_MD) },
		instance
	)
end

-- A 1px border. `color` defaults to the theme edge colour.
function UIKit.stroke(
	instance: Instance,
	color: Color3?,
	thickness: number?,
	transparency: number?
): any
	return UIKit.make("UIStroke", {
		Color = color or UIKit.COLOR_EDGE,
		Thickness = thickness or UIKit.STROKE,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, instance)
end

-- Uniform padding inside a frame.
function UIKit.pad(instance: Instance, px: number): any
	return UIKit.make("UIPadding", {
		PaddingTop = UDim.new(0, px),
		PaddingBottom = UDim.new(0, px),
		PaddingLeft = UDim.new(0, px),
		PaddingRight = UDim.new(0, px),
	}, instance)
end

-- A vertical stack (UIListLayout) with the theme gap.
function UIKit.vList(parent: Instance, gap: number?, props: { [string]: any }?): any
	return UIKit.make(
		"UIListLayout",
		with({
			FillDirection = Enum.FillDirection.Vertical,
			Padding = UDim.new(0, gap or 8),
			SortOrder = Enum.SortOrder.LayoutOrder,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			VerticalAlignment = Enum.VerticalAlignment.Top,
		}, props),
		parent
	)
end

-- A horizontal stack (UIListLayout) with the theme gap.
function UIKit.hList(parent: Instance, gap: number?, props: { [string]: any }?): any
	return UIKit.make(
		"UIListLayout",
		with({
			FillDirection = Enum.FillDirection.Horizontal,
			Padding = UDim.new(0, gap or 8),
			SortOrder = Enum.SortOrder.LayoutOrder,
			HorizontalAlignment = Enum.HorizontalAlignment.Left,
			VerticalAlignment = Enum.VerticalAlignment.Center,
		}, props),
		parent
	)
end

-- ---------------------------------------------------------------- panels

-- A panel: dark body, rounded, hairline border, optional title bar. `props` is passed to make()
-- for the outer frame, `title` adds a header row (with an optional close callback).
function UIKit.panel(
	parent: Instance,
	props: { [string]: any },
	title: string?,
	onClose: (() -> ())?
): any
	local frame = UIKit.make(
		"Frame",
		with({
			BackgroundColor3 = UIKit.COLOR_PANEL,
			BackgroundTransparency = 0.04,
			BorderSizePixel = 0,
		}, props),
		parent
	)
	UIKit.corner(frame, UIKit.RADIUS_LG)
	UIKit.stroke(frame)

	if title then
		local header = UIKit.make("Frame", {
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 34),
			LayoutOrder = 0,
		}, frame)
		UIKit.makeLabel(title, header, {
			Position = UDim2.fromOffset(2, 0),
			Size = UDim2.new(1, onClose and -44 or 0, 1, 0),
			Font = UIKit.FONT_TITLE,
			TextSize = 18,
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		if onClose then
			local close = UIKit.closeButton(header, onClose)
			close.AnchorPoint = Vector2.new(1, 0.5)
			close.Position = UDim2.new(1, 0, 0.5, 0)
		end
		UIKit.make("Frame", {
			BackgroundColor3 = UIKit.COLOR_EDGE,
			BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, 1),
			LayoutOrder = 1,
			BackgroundTransparency = 0.55,
		}, header)
	end
	return frame
end

-- A small square close button for a panel header.
function UIKit.closeButton(parent: Instance, onClose: () -> (), order: number?): any
	local button = UIKit.make("TextButton", {
		Text = "✕",
		TextColor3 = UIKit.COLOR_MUTED,
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		Font = UIKit.FONT_TITLE,
		TextSize = 16,
		AutoButtonColor = false,
		LayoutOrder = order or 99,
		Size = UDim2.fromOffset(28, 28),
	}, parent)
	UIKit.corner(button, UIKit.RADIUS_SM)
	button.MouseButton1Click:Connect(onClose)
	UIKit.hover(button, UIKit.COLOR_CARD, UIKit.COLOR_CARD_HOVER)
	return button
end

-- ---------------------------------------------------------------- buttons

-- Hover / press feedback shared by every button in the game.
function UIKit.hover(button: any, rest: Color3?, hoverColor: Color3?, pressed: Color3?)
	local base = rest or UIKit.COLOR_CARD
	local over = hoverColor or UIKit.COLOR_CARD_HOVER
	local down = pressed or UIKit.COLOR_ACCENT_DEEP
	local function tween(color: Color3)
		TweenService:Create(
			button,
			TweenInfo.new(UIKit.TRANSITION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundColor3 = color }
		):Play()
	end
	button.AutoButtonColor = false
	button.MouseEnter:Connect(function()
		tween(over)
	end)
	button.MouseLeave:Connect(function()
		tween(base)
	end)
	button.MouseButton1Down:Connect(function()
		tween(down)
	end)
	button.MouseButton1Up:Connect(function()
		tween(over)
	end)
	return button
end

-- The standard button: theme card, rounded, hairline border, hover + press, touch-safe height.
-- `props` is passed to make(); `text` and `onClick` are conveniences.
function UIKit.button(
	parent: Instance,
	text: string,
	onClick: (() -> ())?,
	props: { [string]: any }?,
	height: number?
): any
	local button = UIKit.make(
		"TextButton",
		with({
			Text = text,
			Font = UIKit.FONT_TITLE,
			TextSize = 15,
			TextColor3 = UIKit.COLOR_TEXT,
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Size = UDim2.new(1, 0, 0, height or 36),
		}, props),
		parent
	)
	UIKit.corner(button, UIKit.RADIUS_MD)
	UIKit.stroke(button, nil, UIKit.STROKE, 0.45)
	UIKit.hover(button)
	if onClick then
		button.MouseButton1Click:Connect(onClick)
	end
	return button
end

-- The primary action: accent fill, used once per panel (Start, Craft, Claim...).
function UIKit.primaryButton(
	parent: Instance,
	text: string,
	onClick: (() -> ())?,
	props: { [string]: any }?,
	height: number?
): any
	local button = UIKit.button(parent, text, onClick, props, height)
	button.BackgroundColor3 = UIKit.COLOR_ACCENT
	button.TextColor3 = Color3.new(1, 1, 1)
	button.TextSize = 16
	UIKit.hover(button, UIKit.COLOR_ACCENT, Color3.fromRGB(96, 172, 240), UIKit.COLOR_ACCENT_DEEP)
	return button
end

-- The dangerous action (Kick, Demolish, Ban): danger fill, two-tap confirm handled by the caller.
function UIKit.dangerButton(
	parent: Instance,
	text: string,
	onClick: (() -> ())?,
	props: { [string]: any }?,
	height: number?
): any
	local button = UIKit.button(parent, text, onClick, props, height)
	button.BackgroundColor3 = UIKit.COLOR_DANGER_SOFT
	button.TextColor3 = Color3.fromRGB(255, 168, 168)
	UIKit.hover(
		button,
		UIKit.COLOR_DANGER_SOFT,
		Color3.fromRGB(104, 44, 48),
		Color3.fromRGB(72, 30, 34)
	)
	return button
end

-- A row of tabs; the active one is filled with the accent. Returns the container.
function UIKit.tabBar(
	parent: Instance,
	tabs: { { id: string, label: string } },
	activeId: string,
	onPick: (id: string) -> (),
	order: number?
): any
	local bar = UIKit.make("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 34),
		LayoutOrder = order or 0,
	}, parent)
	UIKit.hList(bar, 6)
	for _, tab in tabs do
		local active = tab.id == activeId
		local button = UIKit.make("TextButton", {
			Text = tab.label,
			Font = if active then UIKit.FONT_TITLE else UIKit.FONT_MEDIUM,
			TextSize = 14,
			TextColor3 = if active then Color3.new(1, 1, 1) else UIKit.COLOR_MUTED,
			BackgroundColor3 = if active then UIKit.COLOR_ACCENT else UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Size = UDim2.fromOffset(0, 30),
			AutomaticSize = Enum.AutomaticSize.X,
		}, bar)
		UIKit.corner(button, UIKit.RADIUS_PILL)
		UIKit.make(
			"UIPadding",
			{ PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) },
			button
		)
		if not active then
			UIKit.hover(button)
		end
		button.MouseButton1Click:Connect(function()
			onPick(tab.id)
		end)
	end
	return bar
end

-- A horizontal value bar (health, stamina, craft progress). Returns { back, fill, label }.
function UIKit.bar(parent: Instance, color: Color3, props: { [string]: any }?): any
	local back = UIKit.make(
		"Frame",
		with({
			BackgroundColor3 = UIKit.COLOR_BACKDROP,
			BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, 18),
		}, props),
		parent
	)
	UIKit.corner(back, UIKit.RADIUS_SM)
	UIKit.stroke(back, nil, UIKit.STROKE, 0.6)
	local fill = UIKit.make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
	}, back)
	UIKit.corner(fill, UIKit.RADIUS_SM)
	local label = UIKit.makeLabel("", back, {
		Position = UDim2.fromOffset(8, 0),
		Size = UDim2.new(1, -16, 1, 0),
		Font = UIKit.FONT_TITLE,
		TextSize = 13,
		TextStrokeTransparency = 0.5,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 2,
	})
	return { back = back, fill = fill, label = label }
end

-- A thin separator between sections of a panel.
function UIKit.divider(parent: Instance, order: number?): any
	return UIKit.make("Frame", {
		BackgroundColor3 = UIKit.COLOR_EDGE,
		BackgroundTransparency = 0.6,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 1),
		LayoutOrder = order or 50,
	}, parent)
end

-- ---------------------------------------------------------------- menu layout

-- Every top-level menu toggle lives in one of two grids so nothing overlaps the phase box
-- (top centre), the compass or the panels below. `col`/`row` are 0-based; on the right side
-- col 0 is the rightmost column (anchored to the screen edge).
UIKit.MENU_W = 98
UIKit.MENU_H = 40
UIKit.MENU_COL_GAP = 6
UIKit.MENU_ROW_GAP = 6
UIKit.MENU_TOP = 64 -- below Objectives (right) / the status line (left)
UIKit.MENU_EDGE = 10

function UIKit.menuPos(side: string, col: number, row: number): UDim2
	local y = UIKit.MENU_TOP + row * (UIKit.MENU_H + UIKit.MENU_ROW_GAP)
	local x = UIKit.MENU_EDGE + col * (UIKit.MENU_W + UIKit.MENU_COL_GAP)
	if side == "right" then
		return UDim2.new(1, -x, 0, y)
	end
	return UDim2.fromOffset(x, y)
end

-- The standard menu toggle: card fill, hairline border, hover feedback, touch-safe.
function UIKit.menuButton(
	parent: Instance,
	text: string,
	side: string,
	col: number,
	row: number,
	onClick: (() -> ())?
): TextButton
	local button = UIKit.make("TextButton", {
		Text = text,
		Font = UIKit.FONT_TITLE,
		TextSize = 15,
		TextColor3 = UIKit.COLOR_TEXT,
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		AnchorPoint = if side == "right" then Vector2.new(1, 0) else nil,
		Position = UIKit.menuPos(side, col, row),
		Size = UDim2.fromOffset(UIKit.MENU_W, UIKit.MENU_H),
	}, parent)
	UIKit.corner(button, UIKit.RADIUS_MD)
	UIKit.stroke(button, nil, UIKit.STROKE, 0.45)
	UIKit.hover(button)
	if onClick then
		button.MouseButton1Click:Connect(onClick)
	end
	return button
end

-- Chrome for an existing panel container (Frame or ScrollingFrame): rounded body, hairline
-- border and inner padding, so every panel matches the same theme.
function UIKit.panelChrome(frame: any, padding: number?)
	UIKit.corner(frame, UIKit.RADIUS_LG)
	UIKit.stroke(frame)
	UIKit.pad(frame, padding or 8)
	return frame
end

-- ---------------------------------------------------------------- scaling / helpers

-- Scales a ScreenGui with the viewport height so fixed-size panels still fit a phone (never below
-- 0.7) and are not tiny on a big monitor (never above 1.2). Opt-in per ScreenGui.
function UIKit.applyScale(gui: Instance): any
	local scale = UIKit.make("UIScale", {}, gui)
	local function update()
		local camera = workspace.CurrentCamera
		if camera then
			scale.Scale = math.clamp(camera.ViewportSize.Y / 800, 0.7, 1.2)
		end
	end
	update()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
	end
	return scale
end

-- A button height (offset) that is at least TOUCH_MIN on screen once the gui's UIScale is applied.
function UIKit.touchHeight(height: number, gui: Instance?): number
	local scale = 1
	local found = if gui then gui:FindFirstChildOfClass("UIScale") else nil
	if found then
		scale = found.Scale
	end
	return math.max(height, math.ceil(UIKit.TOUCH_MIN / scale))
end

-- "07:05" style clock from a number of seconds (rounded up so 0:00 only shows at zero).
function UIKit.formatClock(seconds: number): string
	local total = math.max(0, math.ceil(seconds))
	return string.format("%02d:%02d", total // 60, total % 60)
end

return UIKit
