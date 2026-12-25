--!strict
-- CosmeticArt: shared procedural item art for cosmetic cards (ShopUI, LockerUI). Colour blocks per
-- category - a blocky mannequin for Skins, the title for Nametags, a trail for Effects, a big word
-- for Emotes - plus one helper for the small uppercase captions used across the lobby panels.
-- No ViewportFrames here: the one big 3D preview lives on ShopPreview.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local ItemIcon = require(script.Parent.ItemIcon)
local UIKit = require(script.Parent.UIKit)

local CosmeticArt = {}

function CosmeticArt.rgb(values: { number }?): Color3
	if values then
		return Color3.fromRGB(values[1], values[2], values[3])
	end
	return Color3.fromRGB(120, 130, 140)
end

function CosmeticArt.name(item: CosmeticConfig.Item): string
	return Locale.get("cosmetic." .. item.Id)
end

-- "Kapak · Epik": what the item is and how rare.
function CosmeticArt.kind(item: CosmeticConfig.Item): string
	local kind = if item.Weapon then "cos.weapon." .. item.Weapon else "cos.cat." .. item.Category
	return `{Locale.get(kind)} · {Locale.get("cos.rarity." .. item.Rarity)}`
end

-- How to get the item: read from the reward tables, so it cannot drift from what the server grants.
function CosmeticArt.hint(item: CosmeticConfig.Item): string
	if item.Source == "Rank" then
		for _, reward in CosmeticConfig.RankRewards do
			if reward.Item == item.Id then
				return Locale.format("cos.hint.Rank", reward.Level)
			end
		end
	elseif item.Source == "Achievement" then
		for id, itemId in CosmeticConfig.AchievementRewards do
			if itemId == item.Id then
				return Locale.format("cos.hint.Achievement", Locale.get(`badge.{id}.name`))
			end
		end
	end
	return Locale.get("cos.hint." .. item.Source)
end

-- Small left-aligned uppercase caption (13px body font, muted).
function CosmeticArt.smallLabel(text: string, parent: Instance, props: { [string]: any }?): any
	return UIKit.make(
		"TextLabel",
		UIKit.with({
			Text = text,
			Font = Enum.Font.BuilderSansMedium,
			TextSize = 13,
			TextColor3 = UIKit.COLOR_MUTED,
			BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextWrapped = true,
		}, props or {}),
		parent
	)
end

-- Procedural art for one cosmetic, `width` x `height` inside `parent`. Returns the art frame.
function CosmeticArt.draw(
	parent: Instance,
	item: CosmeticConfig.Item,
	width: number,
	height: number
): any
	local art = UIKit.make("Frame", {
		Size = UDim2.fromOffset(width, height),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
	}, parent)
	UIKit.corner(art, UIKit.RADIUS_MD)
	local rarity = UIKit.rarityColor(item.Rarity)
	if item.Category == "Weapon" then
		-- The real model on a soft light in its own colour.
		local tint = CosmeticArt.rgb(item.Swing)
		for ring = 1, 3 do
			local size = height * (0.45 + ring * 0.25)
			local glow = UIKit.make("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(size, size),
				BackgroundColor3 = tint,
				BackgroundTransparency = 0.86,
				BorderSizePixel = 0,
			}, art)
			UIKit.corner(glow, UIKit.RADIUS_PILL)
		end
		art.ClipsDescendants = true
		local icon = ItemIcon.new(art, { Size = UDim2.fromScale(1, 1), ZIndex = 2 })
		ItemIcon.set(icon, item.Id)
	elseif item.Category == "Skin" then
		local s = math.max(0.6, height / 150)
		local cx = width / 2
		local function block(dx: number, dy: number, w: number, h: number, color: Color3)
			local frame = UIKit.make("Frame", {
				Position = UDim2.fromOffset(cx + dx * s, 6 + dy * s),
				Size = UDim2.fromOffset(w * s, h * s),
				BackgroundColor3 = color,
				BorderSizePixel = 0,
			}, art)
			UIKit.corner(frame, 4)
			UIKit.stroke(frame, Color3.new(1, 1, 1), 1, 0.75)
			return frame
		end
		local shadow = UIKit.make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 1, -10),
			Size = UDim2.fromOffset(96 * s, 10 * s),
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 0.45,
			BorderSizePixel = 0,
		}, art)
		UIKit.corner(shadow, UIKit.RADIUS_PILL)
		block(-13, 0, 26, 26, CosmeticArt.rgb(item.Head))
		block(-28, 30, 56, 44, CosmeticArt.rgb(item.Torso))
		block(-44, 30, 14, 44, CosmeticArt.rgb(item.Arms))
		block(30, 30, 14, 44, CosmeticArt.rgb(item.Arms))
		block(-24, 76, 20, 40, CosmeticArt.rgb(item.Legs))
		block(4, 76, 20, 40, CosmeticArt.rgb(item.Legs))
	elseif item.Category == "Nametag" then
		local titleColor = CosmeticArt.rgb(item.TitleColor)
		if not item.TitleColor then
			titleColor = rarity
		end
		UIKit.makeLabel(CosmeticArt.name(item), art, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.44),
			Size = UDim2.new(0.9, 0, 0, 38),
			Font = UIKit.FONT_DISPLAY,
			TextColor3 = titleColor,
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		for _, side in { 0, 1 } do
			UIKit.make("Frame", {
				AnchorPoint = Vector2.new(if side == 0 then 0 else 1, 0.5),
				Position = UDim2.fromScale(if side == 0 then 0.06 else 0.94, 0.44),
				Size = UDim2.fromOffset(38, 1),
				BackgroundColor3 = UIKit.COLOR_TRIM,
				BackgroundTransparency = 0.3,
				BorderSizePixel = 0,
			}, art)
		end
		CosmeticArt.smallLabel(Locale.get("cos.tagCaption"), art, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0.44, 24),
			Size = UDim2.fromOffset(220, 16),
			TextXAlignment = Enum.TextXAlignment.Center,
		})
	elseif item.Category == "Effect" then
		local trail = CosmeticArt.rgb(item.Trail)
		local bar = UIKit.make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.42),
			Size = UDim2.new(0.68, 0, 0, 14),
			BackgroundColor3 = trail,
			BorderSizePixel = 0,
		}, art)
		UIKit.corner(bar, UIKit.RADIUS_PILL)
		UIKit.make("UIGradient", {
			Rotation = 0,
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.1),
				NumberSequenceKeypoint.new(0.7, 0.3),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, bar)
		for i, scale in { 1, 0.75, 0.55, 0.38 } do
			local dot = UIKit.make("Frame", {
				Position = UDim2.fromOffset(width * 0.5 - 60 + (i - 1) * 34, height * 0.42 + 22),
				Size = UDim2.fromOffset(13 * scale, 9 * scale),
				BackgroundColor3 = trail,
				BackgroundTransparency = 0.25 + (i - 1) * 0.18,
				BorderSizePixel = 0,
			}, art)
			UIKit.corner(dot, UIKit.RADIUS_PILL)
		end
		CosmeticArt.smallLabel(Locale.get("cos.trailCaption"), art, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0.42, 44),
			Size = UDim2.fromOffset(180, 16),
			TextXAlignment = Enum.TextXAlignment.Center,
		})
	else -- Emote
		UIKit.makeLabel("Emote", art, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.42),
			Size = UDim2.new(0.9, 0, 0, 40),
			Font = UIKit.FONT_DISPLAY,
			TextColor3 = rarity,
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		for i = 1, 3 do
			local dot = UIKit.make("Frame", {
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, (i - 2) * 26, 0.42, 30),
				Size = UDim2.fromOffset(8, 8),
				BackgroundColor3 = rarity,
				BackgroundTransparency = 0.2 * (i - 1),
				BorderSizePixel = 0,
			}, art)
			UIKit.corner(dot, UIKit.RADIUS_PILL)
		end
	end
	return art
end

return CosmeticArt
