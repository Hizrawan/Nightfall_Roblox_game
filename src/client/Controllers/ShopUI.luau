--!strict
-- ShopUI (L8, restyled): the lobby shop as a big right-hand panel over the living lobby, like the
-- reference mock: the world stays visible on the left where a spinning clone of your character
-- stands (ShopPreview, client only), the panel slides/fades in from the right edge, cards stagger
-- in, and closing reverses the slide. Tabs: Pilihan (rotating Featured) and one per cosmetic
-- category. Prices come from the server snapshot; [COBA] previews the item on the clone; the gold
-- price pill buys (Coins need a second tap "YAKIN?"; Robux opens the Roblox prompt). Display and
-- requests only: price, currency, ownership and the lobby rule are all re-checked by the server.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local CosmeticController = require(script.Parent.CosmeticController)
local PhaseController = require(script.Parent.PhaseController)
local ProgressionController = require(script.Parent.ProgressionController)
local ShopController = require(script.Parent.ShopController)
local ShopPreview = require(script.Parent.ShopPreview)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local PANEL = "Shop"
local FEATURED_TAB = "Featured"
local CONFIRM_SECONDS = 3
local COLOR_OFF = UIKit.COLOR_OFF
local COLOR_OWNED = Color3.fromRGB(32, 58, 50)
local COLOR_ROBUX = Color3.fromRGB(176, 42, 58)
local COLOR_ROBUX_HOVER = Color3.fromRGB(198, 62, 78)
local RARITY_ORDER: { [string]: number } = { Common = 1, Rare = 2, Epic = 3 }
local TAB_NAMES: { [string]: string } = {
	[FEATURED_TAB] = "PILIHAN",
	Skin = "SKIN",
	Nametag = "GELAR",
	Effect = "EFEK",
	Emote = "EMOTE",
}
local CATEGORY_NAMES: { [string]: string } = {
	Skin = "SKIN",
	Nametag = "GELAR",
	Effect = "EFEK",
	Emote = "EMOTE",
}
local TABS: { string } = { FEATURED_TAB, "Skin", "Nametag", "Effect", "Emote" }
local REASONS: { [string]: string } = {
	NotEnoughCoins = "Coins kamu belum cukup.",
	Owned = "Item ini sudah kamu miliki.",
	NotInLobby = "Shop hanya bisa dipakai di lobby.",
	NotForSale = "Item ini belum dijual (segera hadir).",
	Unavailable = "Data belum tersedia, coba lagi sebentar.",
	Busy = "Tunggu pembelian sebelumnya selesai.",
	Disabled = "Shop sedang ditutup.",
	BadItem = "Item tidak ditemukan.",
}

local PANEL_OPEN = UDim2.new(1, -14, 0.5, 0)
local PANEL_CLOSED = UDim2.new(1, 90, 0.5, 0)
local STAGE_OPEN = UDim2.fromScale(0.02, 0.5)
local STAGE_CLOSED = UDim2.fromScale(-0.05, 0.5)
local GAP = 10
local CARD_H = 248
local BIG_H = 264

type Row = { offer: any, item: CosmeticConfig.Item }

local ShopUI = {}

local function formatCountdown(seconds: number): string
	local hours = seconds // 3600
	local minutes = (seconds % 3600) // 60
	return string.format("%02d:%02d:%02d", hours, minutes, seconds % 60)
end

local function rgb(values: { number }?): Color3
	if values then
		return Color3.fromRGB(values[1], values[2], values[3])
	end
	return Color3.fromRGB(120, 130, 140)
end

local function smallLabel(text: string, parent: Instance, props: { [string]: any }): any
	return UIKit.make(
		"TextLabel",
		UIKit.with({
			Text = text,
			Font = Enum.Font.GothamMedium,
			TextSize = 13,
			TextColor3 = UIKit.COLOR_MUTED,
			BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextWrapped = true,
		}, props),
		parent
	)
end

function ShopUI.Start()
	local localPlayer = Players.LocalPlayer
	local gui = UIKit.make("ScreenGui", {
		Name = "ShopUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9, -- above the HUD/menu buttons, below the lobby modal (10)
	}, localPlayer:WaitForChild("PlayerGui"))
	local uiScale = UIKit.applyScale(gui)

	-- Soft dim over the world (fades out toward the panel side); the lobby stays readable.
	local dim = UIKit.make("Frame", {
		Name = "Dim",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BorderSizePixel = 0,
		Active = false,
		Visible = false,
		ZIndex = 1,
	}, gui)
	UIKit.make("UIGradient", {
		Rotation = 0,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.35),
			NumberSequenceKeypoint.new(0.55, 0.72),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, dim)

	-- Left stage: the character clone stands in the world side of the screen. A plain Frame, NOT a
	-- CanvasGroup: ViewportFrames do not render inside canvas groups, and this stage only slides.
	local stage = UIKit.make("Frame", {
		Name = "PreviewStage",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = STAGE_CLOSED,
		Size = UDim2.fromScale(0.34, 0.68),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 2,
	}, gui)
	local preview = ShopPreview.new(stage)
	preview.Frame.Position = UDim2.fromOffset(0, 0)
	preview.Frame.Size = UDim2.new(1, 0, 1, -96)
	preview.Frame.BackgroundTransparency = 1
	local stageName = UIKit.makeLabel("", stage, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -56),
		Size = UDim2.new(1, 0, 0, 30),
		Font = UIKit.FONT_TITLE,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local stageInfo = UIKit.makeLabel("", stage, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -6),
		Size = UDim2.new(1, 0, 0, 46),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = UIKit.COLOR_MUTED,
	})

	-- The panel itself: anchored to the right edge, height follows the screen.
	local panel = UIKit.make("CanvasGroup", {
		Name = "Panel",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = PANEL_CLOSED,
		Size = UDim2.fromScale(0.47, 0.94),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 2,
	}, gui)
	UIKit.panelChrome(panel)

	UIKit.flourishTitle(panel, "SHOP", {
		Position = UDim2.fromOffset(0, 6),
		Size = UDim2.new(1, 0, 0, 32),
	})

	local countdown = smallLabel("", panel, {
		Position = UDim2.fromOffset(16, 50),
		Size = UDim2.new(0.48, 0, 0, 20),
	})

	local balancePill = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 44),
		Size = UDim2.fromOffset(176, 30),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
	}, panel)
	UIKit.corner(balancePill, UIKit.RADIUS_PILL)
	UIKit.stroke(balancePill, UIKit.COLOR_TRIM, 1, 0.35)
	local coinDot = UIKit.make("Frame", {
		Position = UDim2.fromOffset(9, 9),
		Size = UDim2.fromOffset(12, 12),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
	}, balancePill)
	UIKit.corner(coinDot, UIKit.RADIUS_PILL)
	UIKit.goldGradient(coinDot, 90)
	local balance = smallLabel("Coins: 0", balancePill, {
		Position = UDim2.fromOffset(28, 0),
		Size = UDim2.new(1, -32, 1, 0),
		Font = UIKit.FONT_STRONG,
		TextSize = 14,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextYAlignment = Enum.TextYAlignment.Center,
	})

	local tabsBar = UIKit.make("Frame", {
		Position = UDim2.fromOffset(10, 82),
		Size = UDim2.new(1, -20, 0, 36),
		BackgroundTransparency = 1,
	}, panel)
	local list = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(10, 126),
		Size = UDim2.new(1, -20, 1, -172),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
	}, panel)
	local footer = smallLabel("", panel, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 16, 1, -8),
		Size = UDim2.new(1, -32, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Bottom,
	})
	UIKit.make("Frame", {
		Position = UDim2.new(0, 16, 1, -36),
		Size = UDim2.new(1, -32, 0, 1),
		BackgroundColor3 = UIKit.COLOR_TRIM,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
	}, panel)

	-- Created last and above the dim/stage/panel siblings.
	local toggle = UIKit.menuButton(gui, Locale.get("menu.shop"), "left", 1, 1)
	toggle.ZIndex = 10

	local selectedTab = FEATURED_TAB
	local tabButtons: { [string]: any } = {}
	local tabUnderlines: { [string]: any } = {}
	local message = ""
	local armedItem: string? = nil -- Coins item waiting for the second tap
	local armedAt = 0
	local isOpen = false
	local animToken = 0
	local layoutWidth = 0
	local compact = false

	local function coins(): number
		local progression = ProgressionController.Get()
		return if progression
				and progression.available
				and progression.progression
			then progression.progression.coins
			else 0
	end

	local function stageText(item: CosmeticConfig.Item?)
		if not item then
			stageName.Text = localPlayer.DisplayName
			stageName.TextColor3 = UIKit.COLOR_GOLD_BRIGHT
			stageInfo.Text = "Klik COBA pada kartu untuk mencoba item pada karaktermu."
			return
		end
		stageName.Text = item.Name
		stageName.TextColor3 = UIKit.rarityColor(item.Rarity)
		stageInfo.Text = if item.Category == "Emote"
			then "Emote dimainkan pada pratinjau."
			elseif item.Category == "Effect" then "Jejak langkah muncul saat kamu berjalan."
			elseif item.Category == "Nametag" then "Gelar tampil di bawah namamu."
			else "Hanya tampilan, tidak mengubah kekuatan."
	end

	local function showPreview(item: CosmeticConfig.Item)
		preview:Show(item)
		stageText(item)
		-- Small nudge so switching items reads as a reaction, not a silent swap.
		stage.Position = STAGE_OPEN + UDim2.fromOffset(-16, 0)
		TweenService:Create(
			stage,
			TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = STAGE_OPEN }
		):Play()
	end

	-- Item art inside a card: colour blocks / title / trail comet / emote word, no extra
	-- ViewportFrames (the one big preview lives on the stage).
	local function buildArt(parent: any, item: CosmeticConfig.Item, width: number, height: number)
		local art = UIKit.make("Frame", {
			Size = UDim2.fromOffset(width, height),
			BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
		}, parent)
		UIKit.corner(art, UIKit.RADIUS_MD)
		local rarity = UIKit.rarityColor(item.Rarity)
		if item.Category == "Skin" then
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
			block(-13, 0, 26, 26, rgb(item.Head))
			block(-28, 30, 56, 44, rgb(item.Torso))
			block(-44, 30, 14, 44, rgb(item.Arms))
			block(30, 30, 14, 44, rgb(item.Arms))
			block(-24, 76, 20, 40, rgb(item.Legs))
			block(4, 76, 20, 40, rgb(item.Legs))
		elseif item.Category == "Nametag" then
			local titleColor = rgb(item.TitleColor)
			if not item.TitleColor then
				titleColor = rarity
			end
			UIKit.makeLabel(item.Title or item.Name, art, {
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
			smallLabel("GELAR DI BAWAH NAMAMU", art, {
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0.44, 24),
				Size = UDim2.fromOffset(220, 16),
				TextXAlignment = Enum.TextXAlignment.Center,
			})
		elseif item.Category == "Effect" then
			local trail = rgb(item.Trail)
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
					Position = UDim2.fromOffset(
						width * 0.5 - 60 + (i - 1) * 34,
						height * 0.42 + 22
					),
					Size = UDim2.fromOffset(13 * scale, 9 * scale),
					BackgroundColor3 = trail,
					BackgroundTransparency = 0.25 + (i - 1) * 0.18,
					BorderSizePixel = 0,
				}, art)
				UIKit.corner(dot, UIKit.RADIUS_PILL)
			end
			smallLabel("JEJAK LANGKAH", art, {
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0.42, 44),
				Size = UDim2.fromOffset(180, 16),
				TextXAlignment = Enum.TextXAlignment.Center,
			})
		else -- Emote
			UIKit.makeLabel("EMOTE", art, {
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

	local render: () -> ()
	render = function()
		for id, underline in tabUnderlines do
			underline.Visible = id == selectedTab
		end
		for id, button in tabButtons do
			button.TextColor3 = if id == selectedTab
				then UIKit.COLOR_GOLD_BRIGHT
				else UIKit.COLOR_MUTED
		end
		for _, child in list:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		balance.Text = `Coins: {coins()}`
		local snapshot = ShopController.Get()
		if not snapshot then
			footer.Text = "Memuat..."
			list.CanvasSize = UDim2.new()
			return
		end
		if not snapshot.enabled then
			footer.Text = "Shop sedang ditutup."
			countdown.Text = ""
			list.CanvasSize = UDim2.new()
			return
		end
		countdown.Text = "Pilihan berganti: " .. formatCountdown(ShopController.SecondsToRotation())

		local rows: { Row } = {}
		for _, offer in snapshot.offers do
			local item = CosmeticConfig.ById[offer.itemId]
			if
				item
				and (selectedTab == FEATURED_TAB and offer.featured or item.Category == selectedTab)
			then
				table.insert(rows, { offer = offer, item = item })
			end
		end
		table.sort(rows, function(a: Row, b: Row)
			if a.offer.featured ~= b.offer.featured then
				return a.offer.featured
			end
			if a.item.Rarity ~= b.item.Rarity then
				return RARITY_ORDER[a.item.Rarity] < RARITY_ORDER[b.item.Rarity]
			end
			return a.item.Name < b.item.Name
		end)

		-- list.AbsoluteSize is in rendered pixels while card sizes/positions are offsets that
		-- UIScale multiplies, so lay out in the logical (offset) space of the ScrollingFrame.
		local physicalWidth = list.AbsoluteSize.X
		local scale = if uiScale then uiScale.Scale else 1
		if scale <= 0 then
			scale = 1
		end
		local width = physicalWidth / scale
		if width < 50 then
			width = 760
		end
		layoutWidth = physicalWidth
		local columns = if width < 460 then 2 else 3
		local cardW = (width - (columns - 1) * GAP) / columns
		local y = 0
		local order = 0

		local function makeCard(
			row: Row,
			x: number,
			cardY: number,
			w: number,
			h: number,
			big: boolean
		)
			order += 1
			local offer, item = row.offer, row.item
			local owned = CosmeticController.Owns(item.Id)
			local rarity = UIKit.rarityColor(item.Rarity)
			local group = UIKit.make("CanvasGroup", {
				Position = UDim2.fromOffset(x, cardY),
				Size = UDim2.fromOffset(w, h),
				BackgroundColor3 = UIKit.COLOR_PANEL_DEEP:Lerp(rarity, 0.16),
				BorderSizePixel = 0,
				LayoutOrder = order,
			}, list)
			UIKit.corner(group, UIKit.RADIUS_MD)
			UIKit.stroke(
				group,
				if big then UIKit.COLOR_GOLD else rarity,
				if big then 2 else 1.5,
				0.35
			)
			group.BackgroundColor3 = UIKit.COLOR_PANEL_DEEP
			-- A background frame carries the rarity gradient: a UIGradient on the CanvasGroup itself
			-- would tint every child (text and art) dark.
			local cardBg = UIKit.make("Frame", {
				Name = "CardBg",
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = Color3.new(1, 1, 1),
				BorderSizePixel = 0,
				ZIndex = 0,
			}, group)
			UIKit.corner(cardBg, UIKit.RADIUS_MD)
			UIKit.gradient(
				cardBg,
				UIKit.COLOR_PANEL_DEEP:Lerp(rarity, 0.42),
				UIKit.COLOR_PANEL_DEEP:Lerp(rarity, 0.08),
				90
			)

			if offer.featured then
				local ribbon = UIKit.make("Frame", {
					Position = UDim2.fromOffset(8, 8),
					Size = UDim2.fromOffset(108, 20),
					BackgroundColor3 = Color3.new(1, 1, 1),
					BorderSizePixel = 0,
					ZIndex = 3,
				}, group)
				UIKit.corner(ribbon, UIKit.RADIUS_SM)
				UIKit.goldGradient(ribbon, 90)
				smallLabel("FEATURED", ribbon, {
					Size = UDim2.fromScale(1, 1),
					Font = UIKit.FONT_STRONG,
					TextSize = 11,
					TextColor3 = UIKit.COLOR_TEXT_DARK,
					TextXAlignment = Enum.TextXAlignment.Center,
					TextYAlignment = Enum.TextYAlignment.Center,
				})
			end

			local artTop = if offer.featured then 36 else 12
			local artH = math.floor(h * 0.46)
			local art = buildArt(group, item, w - 16, artH)
			art.Position = UDim2.fromOffset(8, artTop)
			art.ZIndex = 1
			local artButton = UIKit.make("TextButton", {
				Position = UDim2.fromOffset(8, artTop),
				Size = UDim2.fromOffset(w - 16, artH),
				BackgroundTransparency = 1,
				Text = "",
				AutoButtonColor = false,
				ZIndex = 2,
			}, group)
			artButton.Activated:Connect(function()
				showPreview(item)
			end)

			local try = UIKit.make("TextButton", {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -8, 0, 8),
				Size = UDim2.fromOffset(66, 28),
				BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
				BackgroundTransparency = 0.25,
				TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
				TextSize = 13,
				Font = UIKit.FONT_STRONG,
				Text = "COBA",
				AutoButtonColor = false,
				ZIndex = 4,
			}, group)
			UIKit.corner(try, UIKit.RADIUS_PILL)
			UIKit.stroke(try, UIKit.COLOR_TRIM, 1, 0.35)
			try.Activated:Connect(function()
				showPreview(item)
			end)

			UIKit.makeLabel(string.upper(item.Name), group, {
				Position = UDim2.fromOffset(8, artTop + artH + 4),
				Size = UDim2.new(1, -16, 0, 26),
				Font = UIKit.FONT_TITLE,
				TextColor3 = UIKit.COLOR_TEXT,
				TextXAlignment = Enum.TextXAlignment.Center,
			})
			smallLabel(
				`{CATEGORY_NAMES[item.Category] or item.Category} · {string.upper(item.Rarity)}`,
				group,
				{
					Position = UDim2.fromOffset(8, artTop + artH + 30),
					Size = UDim2.new(1, -16, 0, 16),
					TextColor3 = rarity,
					TextXAlignment = Enum.TextXAlignment.Center,
				}
			)
			local discounted = offer.featured and offer.price < offer.basePrice
			if discounted then
				smallLabel(`dari {offer.basePrice} Coins`, group, {
					Position = UDim2.fromOffset(8, artTop + artH + 44),
					Size = UDim2.new(1, -16, 0, 11),
					TextSize = 11,
					TextXAlignment = Enum.TextXAlignment.Center,
				})
			end

			local pillProps = {
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, -10),
				Size = UDim2.new(1, -24, 0, 38),
				BorderSizePixel = 0,
				Font = UIKit.FONT_STRONG,
				TextSize = 15,
				ZIndex = 3,
			}
			if owned then
				local pill = UIKit.make(
					"TextButton",
					UIKit.with(pillProps, {
						BackgroundColor3 = COLOR_OWNED,
						TextColor3 = UIKit.COLOR_SUCCESS,
						Text = "DIMILIKI",
						Active = false,
					}),
					group
				)
				UIKit.corner(pill, UIKit.RADIUS_PILL)
				UIKit.stroke(pill, UIKit.COLOR_SUCCESS, 1, 0.5)
			elseif not offer.forSale then
				local pill = UIKit.make(
					"TextButton",
					UIKit.with(pillProps, {
						BackgroundColor3 = COLOR_OFF,
						TextColor3 = UIKit.COLOR_MUTED,
						Text = "SEGERA HADIR",
						Active = false,
					}),
					group
				)
				UIKit.corner(pill, UIKit.RADIUS_PILL)
			else
				local armed = armedItem == item.Id and os.clock() - armedAt < CONFIRM_SECONDS
				local isRobux = offer.currency == "Robux"
				local pill = UIKit.make(
					"TextButton",
					UIKit.with(pillProps, {
						BackgroundColor3 = if isRobux then COLOR_ROBUX else Color3.new(1, 1, 1),
						TextColor3 = if isRobux
							then Color3.new(1, 1, 1)
							elseif armed then UIKit.COLOR_ERROR
							else UIKit.COLOR_TEXT_DARK,
						AutoButtonColor = false,
						Text = if isRobux
							then `R$ {offer.price}`
							elseif armed then `YAKIN? {offer.price}`
							else `{offer.price} COINS`,
					}),
					group
				)
				UIKit.corner(pill, UIKit.RADIUS_PILL)
				if isRobux then
					UIKit.stroke(pill, Color3.new(1, 1, 1), 1, 0.55)
					UIKit.hover(pill, COLOR_ROBUX, COLOR_ROBUX_HOVER, COLOR_ROBUX)
				elseif armed then
					pill.BackgroundColor3 = UIKit.COLOR_DANGER_SOFT
					UIKit.stroke(pill, UIKit.COLOR_DANGER, 1.5, 0.1)
				else
					UIKit.goldGradient(pill, 90)
					UIKit.stroke(pill, UIKit.COLOR_GOLD_BRIGHT, 1.5, 0.15)
					UIKit.hover(
						pill,
						UIKit.COLOR_GOLD,
						UIKit.COLOR_GOLD_BRIGHT,
						UIKit.COLOR_GOLD_DEEP
					)
				end
				pill.Activated:Connect(function()
					if isRobux then
						ShopController.Purchase(item.Id)
						return
					end
					if coins() < offer.price then
						message = REASONS.NotEnoughCoins
						render()
						return
					end
					if armedItem == item.Id and os.clock() - armedAt < CONFIRM_SECONDS then
						armedItem = nil
						ShopController.Purchase(item.Id)
					else
						armedItem = item.Id
						armedAt = os.clock()
						message = ""
						render()
						task.delay(CONFIRM_SECONDS + 0.1, function()
							if isOpen then
								render()
							end
						end)
					end
				end)
			end

			-- Staggered entrance: rise + fade, later cards a beat behind.
			group.GroupTransparency = 1
			local target = group.Position
			group.Position = target + UDim2.fromOffset(0, 16)
			TweenService:Create(
				group,
				TweenInfo.new(
					0.3,
					Enum.EasingStyle.Quad,
					Enum.EasingDirection.Out,
					0,
					false,
					math.min(0.4, (order - 1) * 0.05)
				),
				{ GroupTransparency = 0, Position = target }
			):Play()
			return group
		end

		if selectedTab == FEATURED_TAB and #rows > 0 then
			-- Hero row: the first (featured) offer spans two columns, like the reference bundle.
			local bigW = cardW * 2 + GAP -- with 2 columns this is the full list width
			makeCard(rows[1], 0, y, bigW, BIG_H, true)
			local index
			if columns >= 3 then
				if rows[2] then
					makeCard(rows[2], bigW + GAP, y, cardW, BIG_H, false)
				end
				y += BIG_H + GAP
				index = 3
			else
				y += BIG_H + GAP
				index = 2
			end
			while index <= #rows do
				for col = 0, columns - 1 do
					if rows[index] then
						makeCard(rows[index], col * (cardW + GAP), y, cardW, CARD_H, false)
						index += 1
					end
				end
				y += CARD_H + GAP
			end
		else
			local index = 1
			while index <= #rows do
				for col = 0, columns - 1 do
					if rows[index] then
						makeCard(rows[index], col * (cardW + GAP), y, cardW, CARD_H, false)
						index += 1
					end
				end
				y += CARD_H + GAP
			end
		end
		list.CanvasSize = UDim2.fromOffset(0, y + 4)

		if message ~= "" then
			footer.Text = message
		elseif PhaseController.GetSessionState() ~= "Lobby" then
			footer.Text = "Sesi berjalan: pembelian hanya bisa di lobby."
		elseif #rows == 0 then
			footer.Text = "Belum ada item di sini."
		else
			footer.Text = ""
		end
	end

	for index, id in TABS do
		local button = UIKit.make("TextButton", {
			Position = UDim2.fromScale((index - 1) / #TABS, 0),
			Size = UDim2.fromScale(1 / #TABS, 1),
			BackgroundTransparency = 1,
			TextColor3 = UIKit.COLOR_MUTED,
			TextSize = 15,
			Font = UIKit.FONT_STRONG,
			Text = TAB_NAMES[id],
			AutoButtonColor = false,
		}, tabsBar)
		local underline = UIKit.make("Frame", {
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -2),
			Size = UDim2.new(0.55, 0, 0, 3),
			BackgroundColor3 = UIKit.COLOR_GOLD,
			BorderSizePixel = 0,
			Visible = id == selectedTab,
		}, button)
		UIKit.corner(underline, UIKit.RADIUS_PILL)
		tabButtons[id] = button
		tabUnderlines[id] = underline
		button.Activated:Connect(function()
			selectedTab = id
			message = ""
			armedItem = nil
			render()
		end)
	end

	local function updateCompact()
		local size = gui.AbsoluteSize
		local nowCompact = size.X < size.Y * 1.05
		if nowCompact == compact then
			return
		end
		compact = nowCompact
		panel.Size = if compact then UDim2.fromScale(0.94, 0.92) else UDim2.fromScale(0.47, 0.94)
		if isOpen then
			stage.Visible = not compact
			render()
		end
	end

	local function open()
		if not PhaseController.IsLobby() then
			return
		end
		if isOpen then
			ShopController.Refresh()
			return
		end
		updateCompact()
		isOpen = true
		animToken += 1
		panel.Visible = true
		dim.Visible = true
		stage.Visible = not compact
		panel.Position = PANEL_CLOSED
		panel.GroupTransparency = 1
		stage.Position = STAGE_CLOSED
		UIState.set("panel", PANEL)
		message = ""
		armedItem = nil
		ShopController.Refresh()
		preview:Show(nil)
		stageText(nil)
		render()
		TweenService:Create(
			panel,
			TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = PANEL_OPEN, GroupTransparency = 0 }
		):Play()
		TweenService:Create(
			stage,
			TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, 0.06),
			{ Position = STAGE_OPEN }
		):Play()
		-- Keep the rotation countdown ticking while the panel is open.
		task.spawn(function()
			while isOpen do
				countdown.Text = "Pilihan berganti: "
					.. formatCountdown(ShopController.SecondsToRotation())
				task.wait(1)
			end
		end)
	end

	local function close()
		if not isOpen then
			return
		end
		isOpen = false
		animToken += 1
		local token = animToken
		TweenService:Create(
			panel,
			TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ Position = PANEL_CLOSED, GroupTransparency = 1 }
		):Play()
		TweenService:Create(
			stage,
			TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ Position = STAGE_CLOSED }
		):Play()
		task.delay(0.3, function()
			if token == animToken and not isOpen then
				panel.Visible = false
				dim.Visible = false
				stage.Visible = false
				preview:Hide()
			end
		end)
	end

	local closeButton = UIKit.closeButton(panel, close)
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, -10, 0, 10)
	closeButton.ZIndex = 5

	toggle.Activated:Connect(function()
		if not PhaseController.IsLobby() then
			return
		end
		if isOpen then
			close()
		else
			open()
		end
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		local station = prompt.Parent
		if
			player == localPlayer
			and PhaseController.IsLobby()
			and station
			and station:GetAttribute("StationId") == "ShopKiosk"
		then
			open()
		end
	end)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= PANEL and isOpen then
			close()
		end
	end)
	local function updateLobby()
		local inLobby = PhaseController.IsLobby()
		toggle.Visible = inLobby
		if not inLobby and isOpen then
			close()
		end
	end
	PhaseController.SessionChanged:Connect(updateLobby)
	updateLobby()
	ShopController.Changed:Connect(function()
		if isOpen then
			render()
		end
	end)
	CosmeticController.Changed:Connect(function()
		if isOpen then
			render()
		end
	end)
	ProgressionController.Changed:Connect(function()
		if isOpen then
			balance.Text = `Coins: {coins()}`
		end
	end)
	ShopController.Result:Connect(function(result: any)
		if result.ok == true then
			if result.kind == "Prompted" then
				message = "Selesaikan pembelian di jendela Roblox."
			elseif result.saved == false then
				message = "Dibeli. Penyimpanan tertunda, jangan keluar dulu."
			else
				message = "Pembelian berhasil!"
			end
		else
			message = REASONS[tostring(result.reason)] or "Pembelian gagal."
		end
		armedItem = nil
		if isOpen then
			render()
		end
	end)
	-- Cards are laid out in offsets from the list width: re-render (only) when it really changes.
	list:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if isOpen and math.abs(list.AbsoluteSize.X - layoutWidth) > 4 then
			render()
		end
	end)
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		updateCompact()
		if isOpen and math.abs(list.AbsoluteSize.X - layoutWidth) > 4 then
			render()
		end
	end)
end

return ShopUI
