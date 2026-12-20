--!strict
-- Shared UI kit: the RAX theme (tokens) plus the builders every panel uses.
-- Not a controller: required by UI modules, never listed in CONTROLLER_ORDER.
--
-- Art direction: dark slate / navy-green panels, bronze-gold rims and corner ornaments, serif
-- gold headings, warm parchment body text, gold primary buttons and rarity pills. The goal is
-- one consistent look across every screen: same palette, same radii, same fonts, same button
-- behaviour. New panels should build from these helpers instead of re-declaring colours.
-- Existing panels keep working: every older API (make, makeLabel, applyScale, touchHeight,
-- formatClock and the COLOR_* tokens) still exists with the same names.

local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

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
	Common = "COMMON",
	Uncommon = "UNCOMMON",
	Rare = "RARE",
	Epic = "EPIC",
	Legendary = "LEGENDARY",
}

function UIKit.rarityColor(rarity: string?): Color3
	return UIKit.RARITY_COLORS[rarity or "Common"] or UIKit.COLOR_RARITY_COMMON
end

-- ---------------------------------------------------------------- shape / type
UIKit.RADIUS_SM = 6
UIKit.RADIUS_MD = 10
UIKit.RADIUS_LG = 14
UIKit.RADIUS_PILL = 999

-- Gothic-fantasy display font for headings, gold buttons and menu plaques; clean sans for
-- dense body text so small values stay readable on phones.
UIKit.FONT_DISPLAY = Enum.Font.GrenzeGotisch
UIKit.FONT_TITLE = Enum.Font.GrenzeGotisch
UIKit.FONT_BODY = Enum.Font.GothamMedium
UIKit.FONT_MEDIUM = Enum.Font.GothamMedium
UIKit.FONT_STRONG = Enum.Font.GothamBold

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
	local stroke = UIKit.stroke(instance, UIKit.COLOR_TRIM, thickness or 1.5, transparency or 0.05)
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
			ColorSequenceKeypoint.new(0, Color3.fromRGB(28, 42, 78)),
			ColorSequenceKeypoint.new(0.45, Color3.fromRGB(16, 25, 48)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(9, 14, 29)),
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
		ColorSequenceKeypoint.new(0, Color3.fromRGB(250, 226, 168)),
		ColorSequenceKeypoint.new(0.45, Color3.fromRGB(224, 182, 108)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(166, 120, 58)),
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

-- Inner hairline + four rotated gold corner diamonds, layered over a panel body. Skips containers
-- that already have a list/grid layout directly on them (the decoration would take a layout slot).
function UIKit.ornate(frame: any): any
	if
		frame:FindFirstChildWhichIsA("UIListLayout", false)
		or frame:FindFirstChildWhichIsA("UIGridLayout", false)
	then
		return frame
	end
	local baseZ = if type(frame.ZIndex) == "number" then frame.ZIndex else 1

	local hasLayout = frame:FindFirstChildWhichIsA("UIListLayout", false)
		or frame:FindFirstChildWhichIsA("UIGridLayout", false)

	-- Soft top sheen: a slim white-to-transparent vertical fade over the upper 22% of the panel.
	if not hasLayout and not frame:FindFirstChild("ChromeSheen") then
		local sheen = UIKit.make("Frame", {
			Name = "ChromeSheen",
			Position = UDim2.fromOffset(2, 2),
			Size = UDim2.new(1, -4, 0, 22),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0.94,
			BorderSizePixel = 0,
			Active = false,
			ZIndex = baseZ,
		}, frame)
		UIKit.corner(sheen, math.max(4, UIKit.RADIUS_LG - 4))
	end

	local inner = frame:FindFirstChild("ChromeInner")
	if not inner then
		inner = UIKit.make("Frame", {
			Name = "ChromeInner",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(1, -10, 1, -10),
			BackgroundTransparency = 1,
			Active = false,
			ZIndex = baseZ + 1,
		}, frame)
		UIKit.make(
			"UICorner",
			{ CornerRadius = UDim.new(0, math.max(4, UIKit.RADIUS_LG - 5)) },
			inner
		)
		UIKit.make("UIStroke", {
			Color = UIKit.COLOR_GOLD,
			Thickness = 1,
			Transparency = 0.78,
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		}, inner)
	end

	local corners = {
		{ name = "ChromeCornerTL", anchor = Vector2.new(0, 0), pos = UDim2.fromOffset(5, 5) },
		{ name = "ChromeCornerTR", anchor = Vector2.new(1, 0), pos = UDim2.new(1, -5, 0, 5) },
		{ name = "ChromeCornerBL", anchor = Vector2.new(0, 1), pos = UDim2.new(0, 5, 1, -5) },
		{ name = "ChromeCornerBR", anchor = Vector2.new(1, 1), pos = UDim2.new(1, -5, 1, -5) },
	}
	for _, spec in corners do
		if not frame:FindFirstChild(spec.name) then
			local diamond = UIKit.make("Frame", {
				Name = spec.name,
				AnchorPoint = spec.anchor,
				Position = spec.pos,
				Size = UDim2.fromOffset(7, 7),
				BackgroundColor3 = UIKit.COLOR_TRIM,
				BorderSizePixel = 0,
				Rotation = 45,
				Active = false,
				ZIndex = baseZ + 2,
			}, frame)
			UIKit.make("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(3, 3),
				BackgroundColor3 = UIKit.COLOR_PANEL,
				BorderSizePixel = 0,
				Active = false,
				ZIndex = baseZ + 2,
			}, diamond)
		end
	end
	return frame
end

-- ---------------------------------------------------------------- panels

-- Panel chrome without inner padding: theme corner, bronze-gold rim, inner hairline and the
-- corner diamonds. For floating cards whose children are positioned by hand (Victory summary,
-- Night report, Recruitment...). Frames with a direct list/grid layout keep their layout only.
function UIKit.gilded(frame: any, radius: number?): any
	UIKit.glassBody(frame)
	UIKit.corner(frame, radius or UIKit.RADIUS_LG)
	UIKit.goldStroke(frame)
	UIKit.ornate(frame)
	return frame
end

-- A left-aligned gold serif section heading (uppercase) for list headers and card titles.
function UIKit.heading(parent: Instance, text: string, props: { [string]: any }?): any
	return UIKit.makeLabel(
		string.upper(text),
		parent,
		with({
			Font = UIKit.FONT_DISPLAY,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			TextSize = 18,
		}, props)
	)
end

-- A gold serif heading (uppercase by default). Use inside panel headers.
function UIKit.title(parent: Instance, text: string, props: { [string]: any }?): any
	local label = UIKit.make(
		"TextLabel",
		with({
			Text = string.upper(text),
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
	local label = UIKit.makeLabel(string.upper(text), pill, {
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
		UIKit.makeLabel(string.upper(title), header, {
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

-- A small square close button for a panel header. ASCII "X" on purpose (the gothic display font
-- has no heavy multiplication glyph).
function UIKit.closeButton(parent: Instance, onClose: () -> (), order: number?): any
	local button = UIKit.make("TextButton", {
		Text = "X",
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		Font = UIKit.FONT_TITLE,
		TextSize = 18,
		AutoButtonColor = false,
		LayoutOrder = order or 99,
		Size = UDim2.fromOffset(30, 30),
	}, parent)
	UIKit.corner(button, UIKit.RADIUS_SM)
	UIKit.stroke(button, UIKit.COLOR_TRIM, 1, 0.35)
	button.MouseButton1Click:Connect(onClose)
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
		local size = UIKit.touchHeight(32, gui)
		closeButton = UIKit.make("TextButton", {
			Name = "Close",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -2, 0, 2),
			Size = UDim2.fromOffset(size, size),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Font = UIKit.FONT_TITLE,
			TextSize = 18,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			Text = "X",
			ZIndex = 30,
		}, panel)
		UIKit.corner(closeButton, UIKit.RADIUS_SM)
		UIKit.stroke(closeButton, UIKit.COLOR_TRIM, 1, 0.3)
		UIKit.hover(closeButton)
		closeButton.Activated:Connect(onClose)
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
			Text = string.upper(text),
			Font = UIKit.FONT_TITLE,
			TextSize = 17,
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
	UIKit.stroke(button, UIKit.COLOR_GOLD_BRIGHT, 1.5, 0.15)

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
			UIKit.stroke(button, UIKit.COLOR_GOLD_BRIGHT, 1.2, 0.15)
		else
			UIKit.stroke(button, UIKit.COLOR_EDGE, 1, 0.55)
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

-- A centred gold serif title with a thin fading rule on each side (panel / section header).
function UIKit.flourishTitle(parent: Instance, text: string, props: { [string]: any }?): any
	local row = UIKit.make(
		"Frame",
		with({
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 26),
		}, props),
		parent
	)
	local label = UIKit.makeLabel(string.upper(text), row, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(0.6, 0, 1, 0),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD,
		TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 18, MinTextSize = 10 }, label)
	for _, side in { 0, 1 } do
		local line = UIKit.make("Frame", {
			AnchorPoint = Vector2.new(if side == 0 then 0 else 1, 0.5),
			Position = UDim2.new(if side == 0 then 0 else 1, 0, 0.5, 0),
			Size = UDim2.new(0.18, 0, 0, 1),
			BackgroundColor3 = UIKit.COLOR_TRIM,
			BackgroundTransparency = 0.4,
			BorderSizePixel = 0,
		}, row)
		UIKit.make("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, if side == 0 then 1 else 0.25),
				NumberSequenceKeypoint.new(1, if side == 0 then 0.25 else 1),
			}),
		}, line)
	end
	return row
end

-- ---------------------------------------------------------------- menu layout

-- Every top-level menu toggle lives in one of two grids so nothing overlaps the phase box
-- (top centre), the compass or the panels below. `col`/`row` are 0-based; on the right side
-- col 0 is the rightmost column (anchored to the screen edge).
UIKit.MENU_W = 122
UIKit.MENU_H = 44 -- keeps the >= 44px touch target after applyScale (GDD 16)
UIKit.MENU_COL_GAP = 6
UIKit.MENU_ROW_GAP = 6
UIKit.MENU_TOP = 64 -- below Objectives (right) / the status line (left)
UIKit.MENU_EDGE = 10

function UIKit.menuPos(side: string, col: number, row: number, gui: Instance?): UDim2
	local height = UIKit.touchHeight(UIKit.MENU_H, gui)
	local y = UIKit.MENU_TOP + row * (height + UIKit.MENU_ROW_GAP)
	local x = UIKit.MENU_EDGE + col * (UIKit.MENU_W + UIKit.MENU_COL_GAP)
	if side == "right" then
		return UDim2.new(1, -x, 0, y)
	end
	return UDim2.fromOffset(x, y)
end

-- Menu plaques live in one shared ScreenGui at DisplayOrder 8: above the world and HUDs, below
-- every centered station panel (9) and the lobby modal (10), so a panel never gets covered by
-- another menu button (or by its own toggle) and no toggle is left above a panel's close button.
local function sharedMenuGui(owner: Instance): ScreenGui
	local container: Instance? = if owner:IsA("ScreenGui") then owner.Parent else owner
	if not container then
		container = owner
	end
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

-- The standard menu toggle: a dark glass plaque with a gold rune medallion (first letter of the
-- label, or the optional `rune`), a gothic gold label, gold rim and a hover/press response that
-- brightens the rim, lifts a soft sheen and gently scales the plaque.
function UIKit.menuButton(
	parent: Instance,
	text: string,
	side: string,
	col: number,
	row: number,
	onClick: (() -> ())?,
	rune: string?
): TextButton
	local host = sharedMenuGui(parent)
	local height = UIKit.touchHeight(UIKit.MENU_H, host)
	local button = UIKit.make("TextButton", {
		Text = "",
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		AnchorPoint = if side == "right" then Vector2.new(1, 0) else nil,
		Position = UIKit.menuPos(side, col, row, host),
		Size = UDim2.fromOffset(UIKit.MENU_W, height),
	}, host)
	UIKit.glassBody(button)
	UIKit.corner(button, 12)
	local stroke = UIKit.stroke(button, UIKit.COLOR_TRIM, 1.2, 0.38)

	-- Soft lavender glow overlay (never intercepts clicks); brightened on hover.
	local tint = UIKit.make("Frame", {
		Name = "Tint",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -2, 1, -2),
		BackgroundColor3 = Color3.fromRGB(96, 132, 224),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = false,
		ZIndex = 0,
	}, button)
	UIKit.corner(tint, 10)

	-- Rune medallion: round gold seal carrying the button initial.
	local medallion = math.clamp(math.floor(height * 0.64), 24, 34)
	local seal = UIKit.make("Frame", {
		Name = "Seal",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 6, 0.5, 0),
		Size = UDim2.fromOffset(medallion, medallion),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 2,
	}, button)
	UIKit.corner(seal, UIKit.RADIUS_PILL)
	UIKit.goldGradient(seal, 90)
	UIKit.stroke(seal, UIKit.COLOR_GOLD_BRIGHT, 1, 0.15)

	local runeText = if rune and rune ~= "" then string.sub(rune, 1, 1) else string.sub(text, 1, 1)
	UIKit.make("TextLabel", {
		Text = string.upper(runeText),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_TEXT_DARK,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		ZIndex = 3,
	}, seal)
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 20 }, seal)

	local label = UIKit.make("TextLabel", {
		Name = "Label",
		Text = text,
		Position = UDim2.fromOffset(medallion + 10, 0),
		Size = UDim2.new(1, -(medallion + 15), 1, 0),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextWrapped = true,
		ZIndex = 2,
	}, button)
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 17, MinTextSize = 10 }, label)

	local scale = UIKit.make("UIScale", {}, button)
	local info = TweenInfo.new(UIKit.TRANSITION, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local function tweenTo(
		border: Color3,
		borderTransparency: number,
		borderWidth: number,
		glow: number,
		zoom: number
	)
		TweenService:Create(stroke, info, {
			Color = border,
			Transparency = borderTransparency,
			Thickness = borderWidth,
		}):Play()
		TweenService:Create(tint, info, { BackgroundTransparency = glow }):Play()
		TweenService:Create(scale, info, { Scale = zoom }):Play()
	end
	button.MouseEnter:Connect(function()
		tweenTo(UIKit.COLOR_GOLD_BRIGHT, 0.05, 1.9, 0.84, 1.04)
	end)
	button.MouseLeave:Connect(function()
		tweenTo(UIKit.COLOR_TRIM, 0.38, 1.2, 1, 1)
	end)
	button.MouseButton1Down:Connect(function()
		tweenTo(UIKit.COLOR_GOLD_BRIGHT, 0, 2.2, 0.72, 0.97)
	end)
	button.MouseButton1Up:Connect(function()
		tweenTo(UIKit.COLOR_GOLD_BRIGHT, 0.05, 1.9, 0.84, 1.04)
	end)
	if onClick then
		button.MouseButton1Click:Connect(onClick)
	end
	return button
end

-- Turns an existing TextButton into an action plaque: midnight glass, gold hairline rim, a soft
-- top gloss and the gothic gold label. Active states may recolour `BackgroundColor3` afterwards.
function UIKit.plaque(button: any, height: number?): any
	button.BackgroundColor3 = UIKit.COLOR_PANEL
	button.TextColor3 = UIKit.COLOR_GOLD_BRIGHT
	button.Font = UIKit.FONT_TITLE
	button.AutoButtonColor = false
	UIKit.corner(button, 12)
	UIKit.goldStroke(button, 1.2, 0.4)
	local h = height or (if button.Size.Y.Offset > 0 then button.Size.Y.Offset else 44)
	if not button:FindFirstChild("Gloss") then
		local gloss = UIKit.make("Frame", {
			Name = "Gloss",
			Position = UDim2.fromOffset(1, 1),
			Size = UDim2.new(1, -2, 0, math.floor(h * 0.45)),
			BackgroundColor3 = Color3.fromRGB(160, 190, 255),
			BackgroundTransparency = 0.94,
			BorderSizePixel = 0,
			Active = false,
		}, button)
		UIKit.corner(gloss, 10)
	end
	return button
end

-- Chrome for an existing panel container (Frame or ScrollingFrame): rounded body, bronze-gold
-- border, inner hairline + corner ornaments (when the frame has no list layout of its own) and
-- inner padding, so every panel matches the same theme.
function UIKit.panelChrome(frame: any, padding: number?)
	UIKit.glassBody(frame)
	UIKit.corner(frame, UIKit.RADIUS_LG)
	local existing = frame:FindFirstChildWhichIsA("UIStroke", false)
	if existing then
		existing.Color = UIKit.COLOR_TRIM
		existing.Thickness = 1.5
		existing.Transparency = 0.05
		existing.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	else
		UIKit.goldStroke(frame)
	end
	UIKit.ornate(frame)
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

-- True on phones/tablets where the Roblox thumbstick sits in the bottom-left corner.
function UIKit.isTouch(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
end

-- Bottom-left action button position (0 = Base, 1 = Craft, 2 = Build). Desktop stacks the
-- column above the EmoteBar; touch moves it right of the thumbstick so both stay usable.
function UIKit.actionButtonPos(gui: Instance?, index: number): UDim2
	local buttonHeight = UIKit.touchHeight(40, gui)
	if UIKit.isTouch() then
		return UDim2.new(0, 210, 1, -(12 + index * (buttonHeight + 6)))
	end
	local emoteBarHeight = UIKit.touchHeight(44, gui)
	return UDim2.new(0, 12, 1, -(emoteBarHeight + 18 + index * (buttonHeight + 6)))
end

-- X offset of the panel that opens beside the action column (Crafting / Build).
function UIKit.actionPanelX(_gui: Instance?): number
	if UIKit.isTouch() then
		return 330
	end
	-- Clear of the survival vitals panel (left edge 10 + 216 wide) so opening Craft/Build never
	-- covers the health/hunger bars and the Eat/Drink buttons.
	return 236
end

-- "07:05" style clock from a number of seconds (rounded up so 0:00 only shows at zero).
function UIKit.formatClock(seconds: number): string
	local total = math.max(0, math.ceil(seconds))
	return string.format("%02d:%02d", total // 60, total % 60)
end

return UIKit
