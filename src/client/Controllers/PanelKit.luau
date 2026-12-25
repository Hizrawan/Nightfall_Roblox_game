--!strict
-- PanelKit: small pieces shared by the Class, Rank and Badge panels: fixed-size text, picture tiles, chips and progress
-- bars. Not a controller.

local ItemIcon = require(script.Parent.ItemIcon)
local UIKit = require(script.Parent.UIKit)

local PanelKit = {}

-- Text with one fixed size that wraps (UIKit.makeLabel scales its text to the box).
function PanelKit.text(parent: Instance, text: string, props: { [string]: any }?): any
	return UIKit.make(
		"TextLabel",
		UIKit.with({
			Text = text,
			BackgroundTransparency = 1,
			Font = UIKit.FONT_BODY,
			TextColor3 = UIKit.COLOR_TEXT,
			TextSize = 16,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Center,
		}, props),
		parent
	)
end

-- A 3D picture. The models come from the server, so it keeps trying until the model is there.
function PanelKit.show(view: any, id: string)
	view:SetAttribute("Wanted", id)
	if ItemIcon.set(view, id) then
		return
	end
	task.spawn(function()
		while view.Parent and view:GetAttribute("Wanted") == id and not ItemIcon.set(view, id) do
			task.wait(1)
		end
	end)
end

function PanelKit.icon(parent: Instance, id: string, props: { [string]: any }?): any
	local view = ItemIcon.new(parent, props)
	PanelKit.show(view, id)
	return view
end

-- Lit = full colour, else dimmed but still readable: it is what the player plays for.
function PanelKit.light(view: any, lit: boolean)
	view.ImageColor3 = if lit then Color3.new(1, 1, 1) else Color3.fromRGB(140, 150, 184)
end

-- A soft round glow in one colour, behind a picture.
function PanelKit.glow(parent: Instance, color: Color3, position: UDim2, size: number)
	for ring = 1, 3 do
		local part = UIKit.make("Frame", {
			Name = "Glow",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = position,
			Size = UDim2.fromOffset(size * (0.45 + ring * 0.2), size * (0.45 + ring * 0.2)),
			BackgroundColor3 = color,
			BackgroundTransparency = 0.88,
			BorderSizePixel = 0,
			ZIndex = 0,
		}, parent)
		UIKit.corner(part, UIKit.RADIUS_PILL)
	end
end

function PanelKit.coin(parent: Instance, props: { [string]: any }?): any
	local coin = UIKit.make(
		"Frame",
		UIKit.with({
			Name = "Coin",
			AnchorPoint = Vector2.new(0, 0.5),
			Size = UDim2.fromOffset(16, 16),
			BackgroundColor3 = UIKit.COLOR_GOLD,
			BorderSizePixel = 0,
		}, props),
		parent
	)
	UIKit.corner(coin, UIKit.RADIUS_PILL)
	UIKit.stroke(coin, UIKit.COLOR_GOLD_DEEP, 2, 0)
	return coin
end

-- [ (o) 250 Coins ]  A pill as wide as its text; `coin` puts a coin in front.
function PanelKit.chip(
	parent: Instance,
	text: string,
	color: Color3,
	coin: boolean?,
	props: { [string]: any }?
): any
	local chip = UIKit.make(
		"TextLabel",
		UIKit.with({
			Text = text,
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 26),
			BackgroundColor3 = color:Lerp(UIKit.COLOR_PANEL_DEEP, 0.8),
			BorderSizePixel = 0,
			Font = UIKit.FONT_STRONG,
			TextColor3 = color,
			TextSize = 14,
		}, props),
		parent
	)
	UIKit.corner(chip, UIKit.RADIUS_PILL)
	UIKit.stroke(chip, color, 1, 0.55)
	UIKit.make("UIPadding", {
		PaddingLeft = UDim.new(0, if coin then 30 else 12),
		PaddingRight = UDim.new(0, 12),
	}, chip)
	if coin then
		PanelKit.coin(chip, { Position = UDim2.new(0, -22, 0.5, 0) })
	end
	return chip
end

-- Bar with the numbers on it. Returns set(ratio, text, color?).
function PanelKit.bar(
	parent: Instance,
	props: { [string]: any }?
): (any, (number, string, Color3?) -> ())
	local back = UIKit.make(
		"Frame",
		UIKit.with({
			Name = "Progress",
			Size = UDim2.new(1, 0, 0, 18),
			BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
			BorderSizePixel = 0,
		}, props),
		parent
	)
	UIKit.corner(back, UIKit.RADIUS_PILL)
	UIKit.stroke(back, UIKit.COLOR_EDGE, 1, 0.4)
	local fill = UIKit.make("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = UIKit.COLOR_GOLD,
		BorderSizePixel = 0,
	}, back)
	UIKit.corner(fill, UIKit.RADIUS_PILL)
	local label = PanelKit.text(back, "", {
		Size = UDim2.fromScale(1, 1),
		Font = UIKit.FONT_STRONG,
		TextSize = 13,
		TextWrapped = false,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeColor3 = Color3.fromRGB(8, 10, 20),
		TextStrokeTransparency = 0,
		ZIndex = 2,
	})
	return back,
		function(ratio: number, text: string, color: Color3?)
			local clamped = math.clamp(ratio, 0, 1)
			fill.Visible = clamped > 0
			fill.Size = UDim2.fromScale(clamped, 1)
			fill.BackgroundColor3 = color or UIKit.COLOR_GOLD
			label.Text = text
		end
end

-- Gold = the main action, plain = a second one, off = tells why it is not possible now.
function PanelKit.style(button: any, style: "gold" | "plain" | "off" | "robux")
	local gradient = button:FindFirstChildWhichIsA("UIGradient")
	if gradient then
		gradient:Destroy()
	end
	button.Active = style ~= "off"
	button.AutoButtonColor = style ~= "off"
	if style == "gold" then
		button.BackgroundColor3 = Color3.new(1, 1, 1)
		button.TextColor3 = UIKit.COLOR_TEXT_DARK
		UIKit.goldGradient(button, 90)
	elseif style == "robux" then
		button.BackgroundColor3 = Color3.fromRGB(176, 42, 58)
		button.TextColor3 = Color3.new(1, 1, 1)
	else
		button.BackgroundColor3 = if style == "off" then UIKit.COLOR_OFF else UIKit.COLOR_CARD_HOVER
		button.TextColor3 = if style == "off" then UIKit.COLOR_MUTED else UIKit.COLOR_TEXT
	end
end

function PanelKit.button(parent: Instance, props: { [string]: any }?): any
	local button = UIKit.make(
		"TextButton",
		UIKit.with({
			Text = "",
			BorderSizePixel = 0,
			Font = UIKit.FONT_STRONG,
			TextSize = 17,
			TextWrapped = true,
		}, props),
		parent
	)
	UIKit.corner(button, UIKit.RADIUS_MD)
	return button
end

return PanelKit
