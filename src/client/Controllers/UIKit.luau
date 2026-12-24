--!strict
-- Shared UI kit: the RAX theme (tokens) plus the builders every panel uses.
-- Not a controller: required by UI modules, never listed in CONTROLLER_ORDER.
--
-- Art direction: quiet fantasy. Flat midnight-blue panels, one thin antique-gold rim, one gold thread along the top
-- edge, a single clean sans family for all text (hierarchy by size and weight, never by a second font or capitals)
-- and pictures made in Blender instead of letters. New panels build from these helpers.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local PadInput = require(script.Parent.PadInput)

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
-- Deep midnight-indigo panels with arcane blue rim light, warm antique-gold trim and parchment
-- text. The gold stays the primary action/focus colour; teal/blue is used only for glow and
-- status (day/night, frost, arcane highlights).
UIKit.COLOR_BACKDROP = Color3.fromRGB(7, 10, 20) -- backdrop of the whole screen
UIKit.COLOR_PANEL = Color3.fromRGB(16, 23, 43) -- panel body (midnight indigo)
UIKit.COLOR_PANEL_DEEP = Color3.fromRGB(10, 15, 30) -- recessed wells / panel headers
UIKit.COLOR_CARD = Color3.fromRGB(26, 36, 62) -- rows, slots, buttons at rest
UIKit.COLOR_CARD_HOVER = Color3.fromRGB(40, 55, 94) -- rows / buttons under the pointer
UIKit.COLOR_CARD_ACTIVE = Color3.fromRGB(20, 29, 50) -- pressed, or a selected-but-not-accent row
UIKit.COLOR_EDGE = Color3.fromRGB(60, 78, 118) -- subtle blue-slate borders and separators
UIKit.COLOR_OFF = Color3.fromRGB(44, 53, 78) -- muted / disabled / already-claimed buttons
UIKit.COLOR_TRIM = Color3.fromRGB(198, 160, 94) -- antique-gold panel trim
UIKit.COLOR_TRIM_DEEP = Color3.fromRGB(118, 86, 44)
UIKit.COLOR_GOLD = Color3.fromRGB(232, 199, 130) -- headings, highlights
UIKit.COLOR_GOLD_BRIGHT = Color3.fromRGB(255, 236, 184)
UIKit.COLOR_GOLD_DEEP = Color3.fromRGB(160, 120, 62)
UIKit.COLOR_ACCENT = UIKit.COLOR_GOLD -- selection, primary action, focus
UIKit.COLOR_ACCENT_BRIGHT = UIKit.COLOR_GOLD_BRIGHT
UIKit.COLOR_ACCENT_DEEP = UIKit.COLOR_GOLD_DEEP
UIKit.COLOR_ACCENT_SOFT = Color3.fromRGB(62, 50, 32) -- warm dark fill behind a gold selection
UIKit.COLOR_ARCANE = Color3.fromRGB(98, 208, 255) -- arcane cyan rim light / highlights
UIKit.COLOR_ARCANE_DEEP = Color3.fromRGB(34, 78, 138)
UIKit.COLOR_VIOLET = Color3.fromRGB(154, 124, 255) -- rare/arcane violet accents
UIKit.COLOR_DAY = Color3.fromRGB(255, 208, 120)
UIKit.COLOR_NIGHT = Color3.fromRGB(140, 166, 255)
UIKit.COLOR_SUCCESS = Color3.fromRGB(104, 208, 156)
UIKit.COLOR_DANGER = Color3.fromRGB(224, 94, 96)
UIKit.COLOR_DANGER_SOFT = Color3.fromRGB(76, 34, 42)
UIKit.COLOR_TEXT = Color3.fromRGB(244, 236, 220) -- warm parchment body text
UIKit.COLOR_TEXT_DARK = Color3.fromRGB(30, 22, 12) -- text on gold buttons
UIKit.COLOR_ERROR = Color3.fromRGB(255, 168, 158) -- error / warning toast text
UIKit.COLOR_MUTED = Color3.fromRGB(154, 168, 198) -- blue-gray secondary text

-- Rarity pills / labels (COMMON gray, UNCOMMON green, RARE blue, EPIC purple, LEGENDARY gold).
UIKit.COLOR_RARITY_COMMON = Color3.fromRGB(164, 176, 198)
UIKit.COLOR_RARITY_UNCOMMON = Color3.fromRGB(104, 208, 150)
UIKit.COLOR_RARITY_RARE = Color3.fromRGB(106, 172, 248)
UIKit.COLOR_RARITY_EPIC = Color3.fromRGB(190, 138, 246)
UIKit.COLOR_RARITY_LEGENDARY = Color3.fromRGB(252, 208, 118)
UIKit.RARITY_COLORS = {
	Common = UIKit.COLOR_RARITY_COMMON,
	Uncommon = UIKit.COLOR_RARITY_UNCOMMON,
	Rare = UIKit.COLOR_RARITY_RARE,
	Epic = UIKit.COLOR_RARITY_EPIC,
	Legendary = UIKit.COLOR_RARITY_LEGENDARY,
}
UIKit.RARITY_NAMES = {
	Common = "Common",
	Uncommon = "Uncommon",
	Rare = "Rare",
	Epic = "Epic",
	Legendary = "Legendary",
}

function UIKit.rarityColor(rarity: string?): Color3
	return UIKit.RARITY_COLORS[rarity or "Common"] or UIKit.COLOR_RARITY_COMMON
end

-- ---------------------------------------------------------------- shape / type
UIKit.RADIUS_SM = 6
UIKit.RADIUS_MD = 10
UIKit.RADIUS_LG = 14
UIKit.RADIUS_PILL = 999

-- One family for everything: readable at every size on a phone.
UIKit.FONT_DISPLAY = Enum.Font.BuilderSansExtraBold
UIKit.FONT_TITLE = Enum.Font.BuilderSansBold
UIKit.FONT_BODY = Enum.Font.BuilderSansMedium
UIKit.FONT_MEDIUM = Enum.Font.BuilderSansMedium
UIKit.FONT_STRONG = Enum.Font.BuilderSansBold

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

-- A bronze-gold trim border for panels, selected cards and gold buttons. The stroke carries a
-- vertical bright-gold -> bronze -> bright-gold gradient so the rim reads as polished metal.
function UIKit.goldStroke(instance: Instance, thickness: number?, transparency: number?): any
	local stroke = UIKit.stroke(instance, UIKit.COLOR_TRIM, thickness or 1.2, transparency or 0.3)
	UIKit.make("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 230, 168)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(186, 144, 78)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(236, 198, 124)),
		}),
		Rotation = 90,
	}, stroke)
	return stroke
end

-- Applies the themed glass body to an existing panel frame: sets the base to white so the
-- UIGradient colours render true (UIGradient multiplies BackgroundColor3), then lays a deep
-- midnight-indigo vertical gradient over it. Idempotent: callers may call it repeatedly.
function UIKit.glassBody(frame: any): any
	-- CanvasGroup renders children into its own texture, and a UIGradient on it tints that whole
	-- texture (text and cards included), so canvas panels get a flat midnight body instead.
	if frame:IsA("CanvasGroup") then
		frame.BackgroundColor3 = UIKit.COLOR_PANEL
		return frame
	end
	local existing = frame:FindFirstChild("ThemeGlass")
	if existing then
		return frame
	end
	frame.BackgroundColor3 = Color3.new(1, 1, 1)
	UIKit.make("UIGradient", {
		Name = "ThemeGlass",
		Rotation = 90,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(24, 34, 62)),
			ColorSequenceKeypoint.new(0.45, Color3.fromRGB(18, 26, 48)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(13, 19, 37)),
		}),
	}, frame)
	return frame
end

-- Vertical / angled colour gradient (UIGradient) applied to a frame or button.
function UIKit.gradient(instance: Instance, top: Color3, bottom: Color3, rotation: number?): any
	-- Reuse an existing gradient so a glass body and a caller tint never stack two UIGradients.
	local existing = instance:FindFirstChildWhichIsA("UIGradient", false)
	if existing then
		existing.Color = ColorSequence.new(top, bottom)
		existing.Rotation = rotation or 90
		return existing
	end
	return UIKit.make("UIGradient", {
		Color = ColorSequence.new(top, bottom),
		Rotation = rotation or 90,
	}, instance)
end

-- The signature gold gradient (bright top -> bronze bottom) used on primary buttons and prizes.
function UIKit.goldGradient(instance: Instance, rotation: number?): any
	local existing = instance:FindFirstChildWhichIsA("UIGradient", false)
	local sequence = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(246, 218, 154)),
		ColorSequenceKeypoint.new(0.45, Color3.fromRGB(234, 196, 122)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(210, 164, 90)),
	})
	if existing then
		existing.Color = sequence
		existing.Rotation = rotation or 90
		return existing
	end
	return UIKit.make("UIGradient", {
		Color = sequence,
		Rotation = rotation or 90,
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

-- ---------------------------------------------------------------- ornament

-- The one ornament of a panel: a gold thread along the top edge that fades out to both sides. `inset` = the inner
-- padding of the frame. Skips containers with a list or grid of their own (it would take a slot).
function UIKit.ornate(frame: any, inset: number?): any
	if
		frame:FindFirstChildWhichIsA("UIListLayout", false)
		or frame:FindFirstChildWhichIsA("UIGridLayout", false)
		or frame:FindFirstChild("ChromeThread")
	then
		return frame
	end
	local thread = UIKit.make("Frame", {
		Name = "ChromeThread",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, -(inset or 0)),
		Size = UDim2.new(0.6, 0, 0, 2),
		BackgroundColor3 = UIKit.COLOR_GOLD_BRIGHT,
		BorderSizePixel = 0,
		Active = false,
		ZIndex = frame.ZIndex + 1,
	}, frame)
	UIKit.make("UIGradient", {
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.5, 0),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, thread)
	return frame
end

-- ---------------------------------------------------------------- panels

-- Panel chrome without inner padding: theme corner, gold rim and thread. For floating cards whose children are positioned by hand (Victory summary,
-- Night report, Recruitment...). Frames with a direct list/grid layout keep their layout only.
function UIKit.gilded(frame: any, radius: number?): any
	UIKit.glassBody(frame)
	UIKit.corner(frame, radius or UIKit.RADIUS_LG)
	UIKit.goldStroke(frame)
	UIKit.ornate(frame)
	return frame
end

-- A left-aligned gold section heading for list headers and card titles.
function UIKit.heading(parent: Instance, text: string, props: { [string]: any }?): any
	return UIKit.makeLabel(
		text,
		parent,
		with({
			Font = UIKit.FONT_DISPLAY,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			TextSize = 18,
		}, props)
	)
end

-- A centred gold heading. Use inside panel headers.
function UIKit.title(parent: Instance, text: string, props: { [string]: any }?): any
	local label = UIKit.make(
		"TextLabel",
		with({
			Text = text,
			Font = UIKit.FONT_DISPLAY,
			TextColor3 = UIKit.COLOR_GOLD,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextScaled = true,
			TextSize = 26,
			BackgroundTransparency = 1,
		}, props),
		parent
	)
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 34 }, label)
	return label
end

-- A small rounded rarity / category pill.
function UIKit.pill(parent: Instance, text: string, color: Color3?, props: { [string]: any }?): any
	local tint = color or UIKit.COLOR_MUTED
	local pill = UIKit.make(
		"Frame",
		with({
			BackgroundColor3 = if tint == UIKit.COLOR_MUTED
				then UIKit.COLOR_CARD
				else tint:Lerp(UIKit.COLOR_PANEL, 0.72),
			BorderSizePixel = 0,
		}, props),
		parent
	)
	UIKit.corner(pill, UIKit.RADIUS_PILL)
	UIKit.stroke(pill, tint, 1, 0.45)
	local label = UIKit.makeLabel(text, pill, {
		Position = UDim2.new(0, 5, 0, 1),
		Size = UDim2.new(1, -10, 1, -2),
		Font = UIKit.FONT_STRONG,
		TextSize = 10,
		TextColor3 = tint,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = true,
	})
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 11, MinTextSize = 7 }, label)
	return pill
end

-- A panel: dark body, rounded, bronze-gold border, optional title bar. `props` is passed to
-- make() for the outer frame, `title` adds a header row (with an optional close callback).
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
			BackgroundTransparency = 0.02,
			BorderSizePixel = 0,
		}, props),
		parent
	)
	UIKit.glassBody(frame)
	UIKit.corner(frame, UIKit.RADIUS_LG)
	UIKit.goldStroke(frame)
	UIKit.ornate(frame)

	if title then
		local header = UIKit.make("Frame", {
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 34),
			LayoutOrder = 0,
		}, frame)
		UIKit.makeLabel(title, header, {
			Position = UDim2.fromOffset(2, 0),
			Size = UDim2.new(1, onClose and -44 or 0, 1, 0),
			Font = UIKit.FONT_DISPLAY,
			TextColor3 = UIKit.COLOR_GOLD,
			TextSize = 20,
			TextXAlignment = Enum.TextXAlignment.Left,
		})
		if onClose then
			local close = UIKit.closeButton(header, onClose)
			close.AnchorPoint = Vector2.new(1, 0.5)
			close.Position = UDim2.new(1, 0, 0.5, 0)
		end
		UIKit.make("Frame", {
			BackgroundColor3 = UIKit.COLOR_TRIM,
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
	local gui: Instance? = if parent:IsA("ScreenGui")
		then parent
		else parent:FindFirstAncestorOfClass("ScreenGui")
	local size = if UIKit.isTouch() then UIKit.touchHeight(30, gui) else 34
	local button = UIKit.make("TextButton", {
		Text = "X",
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		Font = UIKit.FONT_STRONG,
		TextSize = 20,
		AutoButtonColor = false,
		LayoutOrder = order or 99,
		Size = UDim2.fromOffset(size, size),
	}, parent)
	UIKit.corner(button, UIKit.RADIUS_SM)
	button.Activated:Connect(onClose)
	button:SetAttribute("CloseButton", true)
	PadInput.addPanel({ frame = parent, close = onClose })
	PadInput.watch(function(pad: boolean)
		button.Text = if pad and PadInput.hasPanel(parent) then PadInput.name("Close") else "X"
	end)
	UIKit.hover(button, UIKit.COLOR_CARD, UIKit.COLOR_CARD_HOVER, UIKit.COLOR_ACCENT_SOFT)
	return button
end

-- A centered lobby panel (Shop, Locker, Misi, Class, ...): fills the middle of the screen, clamped
-- to a readable size, with theme chrome and a top-right close button. Returns the panel and the
-- close button (nil when no OnClose was passed). `opts`: Name, Width, Height (scales), MinW/MinH,
-- MaxW/MaxH (offsets), OnClose, Padding.
function UIKit.stationPanel(gui: Instance, opts: { [string]: any }): (any, any)
	local panel = UIKit.make("Frame", {
		Name = opts.Name or "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(opts.Width or 0.62, opts.Height or 0.88),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.make("UISizeConstraint", {
		MaxSize = Vector2.new(opts.MaxW or 820, opts.MaxH or 720),
		MinSize = Vector2.new(opts.MinW or 320, opts.MinH or 320),
	}, panel)
	UIKit.panelChrome(panel, opts.Padding or 10)
	local closeButton: any = nil
	local onClose = opts.OnClose
	if onClose then
		closeButton = UIKit.closeButton(panel, onClose)
		closeButton.Name = "Close"
		closeButton.AnchorPoint = Vector2.new(1, 0)
		closeButton.Position = UDim2.new(1, -2, 0, 2)
		closeButton.ZIndex = 30
	end
	return panel, closeButton
end

-- ---------------------------------------------------------------- buttons

-- Hover / press feedback shared by every button in the game.
function UIKit.hover(button: any, rest: Color3?, hoverColor: Color3?, pressed: Color3?)
	local base = rest or UIKit.COLOR_CARD
	local over = hoverColor or UIKit.COLOR_CARD_HOVER
	local down = pressed or UIKit.COLOR_ACCENT_SOFT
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
			TextSize = 16,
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

-- The primary action: gold gradient, dark text, bright rim, subtle white sheen on hover.
-- Used once per panel (Claim, Craft, Start...).
function UIKit.primaryButton(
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
			TextSize = 18,
			TextColor3 = UIKit.COLOR_TEXT_DARK,
			BackgroundColor3 = Color3.new(1, 1, 1),
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Size = UDim2.new(1, 0, 0, height or 38),
		}, props),
		parent
	)
	UIKit.corner(button, UIKit.RADIUS_MD)
	UIKit.goldGradient(button, 90)

	-- Hover / press sheen (a white overlay the mouse never hits).
	local sheen = UIKit.make("Frame", {
		Name = "Sheen",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = false,
		ZIndex = button.ZIndex,
	}, button)
	UIKit.corner(sheen, UIKit.RADIUS_MD)
	local function tweenSheen(value: number)
		TweenService:Create(
			sheen,
			TweenInfo.new(UIKit.TRANSITION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = value }
		):Play()
	end
	button.AutoButtonColor = false
	button.MouseEnter:Connect(function()
		tweenSheen(0.82)
	end)
	button.MouseLeave:Connect(function()
		tweenSheen(1)
	end)
	button.MouseButton1Down:Connect(function()
		tweenSheen(0.62)
	end)
	button.MouseButton1Up:Connect(function()
		tweenSheen(0.82)
	end)
	if onClick then
		button.MouseButton1Click:Connect(onClick)
	end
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
	local button = UIKit.make(
		"TextButton",
		with({
			Text = text,
			Font = UIKit.FONT_TITLE,
			TextSize = 16,
			TextColor3 = Color3.fromRGB(255, 178, 170),
			BackgroundColor3 = UIKit.COLOR_DANGER_SOFT,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Size = UDim2.new(1, 0, 0, height or 36),
		}, props),
		parent
	)
	UIKit.corner(button, UIKit.RADIUS_MD)
	UIKit.stroke(button, UIKit.COLOR_DANGER, 1, 0.4)
	UIKit.hover(
		button,
		UIKit.COLOR_DANGER_SOFT,
		Color3.fromRGB(104, 46, 46),
		Color3.fromRGB(70, 30, 32)
	)
	if onClick then
		button.MouseButton1Click:Connect(onClick)
	end
	return button
end

-- A row of tabs; the active one is filled with the warm gold-accent soft tint and a gold rim.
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
			TextSize = 15,
			TextColor3 = if active then UIKit.COLOR_TEXT_DARK else UIKit.COLOR_MUTED,
			BackgroundColor3 = if active then Color3.new(1, 1, 1) else UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Size = UDim2.fromOffset(0, 30),
			AutomaticSize = Enum.AutomaticSize.X,
		}, bar)
		UIKit.corner(button, UIKit.RADIUS_PILL)
		if active then
			UIKit.goldGradient(button, 90)
		end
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
			BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
			BorderSizePixel = 0,
			Size = UDim2.new(1, 0, 0, 18),
		}, props),
		parent
	)
	UIKit.corner(back, UIKit.RADIUS_SM)
	UIKit.stroke(back, UIKit.COLOR_EDGE, UIKit.STROKE, 0.5)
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
		BackgroundTransparency = 0.55,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 1),
		LayoutOrder = order or 50,
	}, parent)
end

-- The title of a panel: large, left-aligned, nothing around it. The close button stands on the same line.
function UIKit.flourishTitle(parent: Instance, text: string, props: { [string]: any }?): any
	local row = UIKit.make(
		"Frame",
		with({
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 30),
		}, props),
		parent
	)
	UIKit.make("TextLabel", {
		Name = "Title",
		Text = text,
		Position = UDim2.fromOffset(6, 0),
		Size = UDim2.new(1, -56, 1, 0),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextSize = 24,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, row)
	return row
end

-- ---------------------------------------------------------------- menu buttons

UIKit.MENU_W = 148
UIKit.MENU_H = 44 -- keeps the >= 44px touch target after applyScale (GDD 16)
UIKit.MENU_GAP = 6
UIKit.MENU_EDGE = 10
UIKit.MENU_TILE = 70 -- lobby dock: picture with its name below

-- Menu buttons live in one shared ScreenGui at DisplayOrder 8: above the world and HUDs, below
-- every centered station panel (9) and the lobby modal (10).
function UIKit.menuGui(container: Instance): ScreenGui
	local existing = container:FindFirstChild("RAXMenu")
	if existing and existing:IsA("ScreenGui") then
		return existing
	end
	local menuGui = UIKit.make("ScreenGui", {
		Name = "RAXMenu",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 8,
	}, container)
	UIKit.applyScale(menuGui)
	return menuGui
end

-- The standard menu toggle: a picture and a name. It starts hidden: MenuHUD adds the picture and decides by `key`
-- where the button is (dock tile in the lobby, row in the menu list). Text updates go to the child "Label".
function UIKit.menuButton(
	parent: Instance,
	text: string,
	key: string,
	onClick: (() -> ())?
): TextButton
	local host = UIKit.menuGui(if parent:IsA("ScreenGui") then parent.Parent or parent else parent)
	local button = UIKit.make("TextButton", {
		Name = key,
		Text = "",
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.12,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Visible = false,
	}, host)
	UIKit.corner(button, 12)
	UIKit.make("TextLabel", {
		Name = "Label",
		Text = text,
		BackgroundTransparency = 1,
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_TEXT,
		ZIndex = 2,
	}, button)
	local stroke = UIKit.stroke(button, UIKit.COLOR_TRIM, 1.2, 0.6)
	local scale = UIKit.make("UIScale", {}, button)
	local info = TweenInfo.new(UIKit.TRANSITION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local function tweenTo(color: Color3, border: number, zoom: number)
		TweenService:Create(button, info, { BackgroundColor3 = color }):Play()
		TweenService:Create(stroke, info, { Transparency = border }):Play()
		TweenService:Create(scale, info, { Scale = zoom }):Play()
	end
	button.MouseEnter:Connect(function()
		tweenTo(UIKit.COLOR_CARD_HOVER, 0.1, 1.05)
	end)
	button.MouseLeave:Connect(function()
		tweenTo(UIKit.COLOR_PANEL, 0.6, 1)
	end)
	button.MouseButton1Down:Connect(function()
		tweenTo(UIKit.COLOR_CARD, 0, 0.95)
	end)
	button.MouseButton1Up:Connect(function()
		tweenTo(UIKit.COLOR_PANEL, 0.6, 1)
	end)
	if onClick then
		button.MouseButton1Click:Connect(onClick)
	end
	return button
end

-- Turns an existing TextButton into an action plaque: midnight body, gold hairline rim, gold label. Active states may recolour `BackgroundColor3` afterwards.
function UIKit.plaque(button: any): any
	button.BackgroundColor3 = UIKit.COLOR_PANEL
	button.TextColor3 = UIKit.COLOR_GOLD_BRIGHT
	button.Font = UIKit.FONT_TITLE
	button.AutoButtonColor = false
	UIKit.corner(button, 12)
	UIKit.goldStroke(button, 1.2, 0.4)
	return button
end

-- Chrome for an existing panel container (Frame or ScrollingFrame): rounded body, gold rim, the thread (when the
-- frame has no list layout of its own) and inner padding.
function UIKit.panelChrome(frame: any, padding: number?)
	UIKit.glassBody(frame)
	UIKit.corner(frame, UIKit.RADIUS_LG)
	local existing = frame:FindFirstChildWhichIsA("UIStroke", false)
	if existing then
		existing.Color = UIKit.COLOR_TRIM
		existing.Thickness = 1.2
		existing.Transparency = 0.3
		existing.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	else
		UIKit.goldStroke(frame)
	end
	UIKit.ornate(frame, padding or 8)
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

-- Decided once: layouts and visibility must agree, and KeyboardEnabled can change during play.
local touchDevice = UserInputService.TouchEnabled
	and (
		UserInputService.PreferredInput == Enum.PreferredInput.Touch
		or not UserInputService.KeyboardEnabled
	)

-- True on phones/tablets where the Roblox thumbstick sits in the bottom-left corner.
function UIKit.isTouch(): boolean
	return touchDevice
end

-- Touch: keeps a round button of `px` screen pixels beside the Roblox jump button, `left` and `up` steps away from it.
-- It follows the real jump button, which Roblox places and sizes by the kind of screen; until that button exists the
-- numbers of the default TouchJump script (small / large screen) are used.
local besideJump: { () -> () } = {}
local jumpButton: GuiObject? = nil

local function placeAllByJump()
	for _, place in besideJump do
		place()
	end
end

local function watchJumpButton()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local function found(item: Instance)
		if
			item.Name == "JumpButton"
			and item:IsA("GuiObject")
			and item:FindFirstAncestor("TouchGui")
		then
			jumpButton = item
			item:GetPropertyChangedSignal("AbsolutePosition"):Connect(placeAllByJump)
			item:GetPropertyChangedSignal("AbsoluteSize"):Connect(placeAllByJump)
			placeAllByJump()
		end
	end
	playerGui.DescendantAdded:Connect(found)
	for _, item in playerGui:GetDescendants() do
		found(item)
	end
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(placeAllByJump)
	end
end

function UIKit.placeByJump(button: any, gui: any, left: number, up: number, px: number)
	button.AnchorPoint = Vector2.new(0.5, 0.5)
	local function place()
		local found = gui:FindFirstChildOfClass("UIScale")
		local scale = if found then found.Scale else 1
		local real = jumpButton
		local jump, right, bottom
		if real and real.Parent and real.AbsoluteSize.X > 0 then
			-- from the bottom right corner of our screen to the middle of the jump button
			local gap = gui.AbsolutePosition
				+ gui.AbsoluteSize
				- (real.AbsolutePosition + real.AbsoluteSize / 2)
			jump, right, bottom = real.AbsoluteSize.X, gap.X, gap.Y
		else
			local camera = workspace.CurrentCamera
			local view = if camera then camera.ViewportSize else Vector2.new(800, 400)
			local small = math.min(view.X, view.Y) <= 500
			jump = if small then 70 else 120
			right = if small then 60 else 110
			bottom = if small then 55 else 150
		end
		local size = if jump > 100 then px * 1.3 else px -- tablets: the jump button is larger, so are ours
		local step = jump / 2 + size / 2 + 8
		button.Position =
			UDim2.new(1, -(right + left * step) / scale, 1, -(bottom + up * step) / scale)
		button.Size = UDim2.fromOffset(size / scale, size / scale)
	end
	if #besideJump == 0 then
		task.spawn(watchJumpButton)
	end
	table.insert(besideJump, place)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	local uiScale = gui:FindFirstChildOfClass("UIScale")
	if uiScale then
		uiScale:GetPropertyChangedSignal("Scale"):Connect(place)
	end
	place()
end

-- "07:05" style clock from a number of seconds (rounded up so 0:00 only shows at zero).
function UIKit.formatClock(seconds: number): string
	local total = math.max(0, math.ceil(seconds))
	return string.format("%02d:%02d", total // 60, total % 60)
end

return UIKit
