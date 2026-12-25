--!strict
-- ShopUI (L8, restyled): the lobby shop as a big centered panel (UIKit.stationPanel layout) with
-- a preview stage on its left where a spinning clone of your character stands (ShopPreview, client
-- only). The panel pops in with a UIScale, cards stagger in, and closing reverses it. Tabs:
-- Pilihan (rotating Featured) and one per cosmetic category. Coins prices come from the server snapshot, Robux prices from Roblox (RobuxPrices);
-- [COBA] previews the item on the clone; the gold price pill buys (Coins need a second tap
-- "YAKIN?"; Robux opens the Roblox prompt). Display and requests only: price, currency, ownership
-- and the lobby rule are all re-checked by the server.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local ShopConfig = require(ReplicatedStorage.Shared.ShopConfig)
local CosmeticArt = require(script.Parent.CosmeticArt)
local CosmeticController = require(script.Parent.CosmeticController)
local PhaseController = require(script.Parent.PhaseController)
local ProgressionController = require(script.Parent.ProgressionController)
local ItemIcon = require(script.Parent.ItemIcon)
local RobuxPrices = require(script.Parent.RobuxPrices)
local ShopController = require(script.Parent.ShopController)
local ShopPreview = require(script.Parent.ShopPreview)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local PANEL = "Shop"
local FEATURED_TAB = "Featured"
local CONFIRM_SECONDS = 3
local COLOR_OFF = UIKit.COLOR_OFF
local COLOR_OWNED = Color3.fromRGB(32, 58, 50)
local COLOR_SHINE = Color3.fromRGB(96, 226, 190)
local COLOR_ROBUX = Color3.fromRGB(176, 42, 58)
local COLOR_ROBUX_HOVER = Color3.fromRGB(198, 62, 78)
local RARITY_ORDER: { [string]: number } = { Common = 1, Rare = 2, Epic = 3 }
local TABS: { string } = { FEATURED_TAB, "Weapon", "Skin", "Nametag", "Effect", "Emote", "Revive" }
-- Not a cosmetic: a Revive Now token (ShopConfig.ReviveId). Drawn like the other cards.
local MEDKIT: any = { Id = ShopConfig.ReviveId, Category = "Revive", Rarity = "Rare" }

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

local smallLabel = CosmeticArt.smallLabel

-- The Developer Product of a shop item; 0 = not created yet.
local function productOf(itemId: string): number
	if itemId == ShopConfig.ReviveId then
		return GameConfig.Down.ReviveProductId
	end
	local offer = ShopConfig.ByItem[itemId]
	return if offer then offer.RobuxProductId or offer.ProductId or 0 else 0
end

-- Light behind the Medkit: turning rays, a breathing glow and rising sparks. Only plain frames moved by looping tweens:
-- nothing to download and no script per frame, so a cheap phone or a slow connection does not notice it. The tweens
-- end with the card. Still for players who switched on "reduce motion".
local function shine(card: Instance, width: number, height: number, centerY: number)
	local still = GuiService.ReducedMotionEnabled
	local function loop(
		target: Instance,
		seconds: number,
		goal: { [string]: any },
		back: boolean,
		wait: number?
	)
		if not still then
			local style = if back then Enum.EasingStyle.Sine else Enum.EasingStyle.Linear
			local info =
				TweenInfo.new(seconds, style, Enum.EasingDirection.InOut, -1, back, wait or 0)
			TweenService:Create(target, info, goal):Play()
		end
	end
	local center = UDim2.fromOffset(width / 2, centerY)
	local middle = Vector2.new(0.5, 0.5)
	local rays = UIKit.make("Frame", {
		Name = "Rays",
		AnchorPoint = middle,
		Position = center,
		Size = UDim2.fromOffset(height * 1.7, height * 1.7),
		BackgroundTransparency = 1,
	}, card)
	for index = 0, 3 do
		local ray = UIKit.make("Frame", {
			AnchorPoint = middle,
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.new(1, 0, 0, 16),
			Rotation = index * 45,
			BackgroundColor3 = COLOR_SHINE,
			BorderSizePixel = 0,
		}, rays)
		UIKit.make("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.5, 0.55),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}, ray)
	end
	loop(rays, 16, { Rotation = 360 }, false)
	for ring = 1, 2 do
		local size = height * (0.55 + ring * 0.3)
		local glow = UIKit.make("Frame", {
			Name = "Glow",
			AnchorPoint = middle,
			Position = center,
			Size = UDim2.fromOffset(size, size),
			BackgroundColor3 = COLOR_SHINE,
			BackgroundTransparency = 0.8,
			BorderSizePixel = 0,
		}, card)
		UIKit.corner(glow, UIKit.RADIUS_PILL)
		loop(glow, 1.6, {
			Size = UDim2.fromOffset(size * 1.12, size * 1.12),
			BackgroundTransparency = 0.9,
		}, true)
	end
	for index = 1, 5 do
		local spark = UIKit.make("Frame", {
			Name = "Spark",
			AnchorPoint = middle,
			Position = UDim2.fromOffset(width * (index * 0.16 + 0.02), centerY + height * 0.55),
			Size = UDim2.fromOffset(5, 5),
			Rotation = 45,
			BackgroundColor3 = UIKit.COLOR_GOLD_BRIGHT,
			BackgroundTransparency = 0.1,
			BorderSizePixel = 0,
			Visible = not still,
		}, card)
		loop(spark, 2 + index % 3 * 0.5, {
			Position = spark.Position - UDim2.fromOffset(0, height * 1.05),
			BackgroundTransparency = 1,
		}, false, index % 4 * 0.5)
	end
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

	-- Soft dim over the whole world behind the centered panel.
	local dim = UIKit.make("Frame", {
		Name = "Dim",
		Position = UDim2.fromOffset(0, -100), -- also behind the top bar
		Size = UDim2.new(1, 0, 1, 200),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Active = false,
		Visible = false,
		ZIndex = 1,
	}, gui)

	-- Centered shop panel. A plain Frame (not a CanvasGroup) so the ShopPreview ViewportFrame on
	-- its left stage renders; the pop-in scales the panel with a UIScale of its own.
	local panel = UIKit.make("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.62, 0.9),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 2,
	}, gui)
	UIKit.make(
		"UISizeConstraint",
		{ MaxSize = Vector2.new(880, 760), MinSize = Vector2.new(320, 280) },
		panel
	)
	UIKit.panelChrome(panel, 12)
	local panelScale = UIKit.make("UIScale", { Scale = 1 }, panel)

	UIKit.flourishTitle(panel, Locale.get("menu.shop"), {
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -72, 0, 32),
	})

	local tabsBar = UIKit.make("Frame", {
		Position = UDim2.fromOffset(4, 40),
		Size = UDim2.new(1, -60, 0, 34), -- the close button reaches down into this row
		BackgroundTransparency = 1,
	}, panel)

	local countdown = smallLabel("", panel, {
		Position = UDim2.fromOffset(8, 82),
		Size = UDim2.new(0.55, 0, 0, 20),
		TextYAlignment = Enum.TextYAlignment.Center,
	})

	local balancePill = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -6, 0, 78),
		Size = UDim2.fromOffset(176, 28),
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

	-- Left preview stage inside the panel: the clone stands on a deep inset plate.
	local stage = UIKit.make("Frame", {
		Name = "PreviewStage",
		Position = UDim2.fromOffset(8, 112),
		Size = UDim2.new(0.31, -10, 1, -158),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
		Visible = false,
	}, panel)
	UIKit.corner(stage, UIKit.RADIUS_MD)
	UIKit.stroke(stage, UIKit.COLOR_EDGE, 1, 0.4)
	local preview = ShopPreview.new(stage)
	preview.Frame.Position = UDim2.fromOffset(4, 4)
	preview.Frame.Size = UDim2.new(1, -8, 1, -88)
	preview.Frame.BackgroundTransparency = 1
	local stageName = UIKit.makeLabel("", stage, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -62),
		Size = UDim2.new(1, -12, 0, 26),
		Font = UIKit.FONT_TITLE,
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 20, MinTextSize = 12 }, stageName)
	local stageInfo = UIKit.makeLabel("", stage, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -6),
		Size = UDim2.new(1, -16, 0, 52),
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		TextColor3 = UIKit.COLOR_MUTED,
	}, stage)

	local list = UIKit.make("ScrollingFrame", {
		Position = UDim2.new(0.31, 8, 0, 112),
		Size = UDim2.new(0.69, -16, 1, -158),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
	}, panel)
	local footer = smallLabel("", panel, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 8, 1, -6),
		Size = UDim2.new(1, -16, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Bottom,
	})
	UIKit.make("Frame", {
		Position = UDim2.new(0, 8, 1, -32),
		Size = UDim2.new(1, -16, 0, 1),
		BackgroundColor3 = UIKit.COLOR_TRIM,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
	}, panel)

	-- Created last and above the dim/panel.
	local toggle = UIKit.menuButton(gui, Locale.get("menu.shop"), "Shop")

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

	local function reviveTokens(): number
		local progression = ProgressionController.Get()
		local data = if progression then progression.progression else nil
		return if data then data.reviveTokens else 0
	end

	local function stageText(item: CosmeticConfig.Item?)
		if not item then
			stageName.Text = localPlayer.DisplayName
			stageName.TextColor3 = UIKit.COLOR_GOLD_BRIGHT
			stageInfo.Text = Locale.get("cos.tryHint")
			return
		end
		stageName.Text = CosmeticArt.name(item)
		stageName.TextColor3 = UIKit.rarityColor(item.Rarity)
		stageInfo.Text = Locale.get("cos.info." .. item.Category)
	end

	local function showPreview(item: CosmeticConfig.Item)
		preview:Show(item)
		stageText(item)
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
			footer.Text = Locale.get("common.loading")
			list.CanvasSize = UDim2.new()
			return
		end
		if not snapshot.enabled then
			footer.Text = Locale.get("shop.msg.Disabled")
			countdown.Text = ""
			list.CanvasSize = UDim2.new()
			return
		end
		countdown.Text =
			Locale.format("shop.ui.rotation", formatCountdown(ShopController.SecondsToRotation()))

		local rows: { Row } = {}
		for _, offer in snapshot.offers do
			local kit = offer.itemId == MEDKIT.Id
			local item = if kit then MEDKIT else CosmeticConfig.ById[offer.itemId]
			if
				item
				and (
					selectedTab == FEATURED_TAB and (offer.featured or kit)
					or item.Category == selectedTab
				)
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
			return CosmeticArt.name(a.item) < CosmeticArt.name(b.item)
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
		local columns = if width < 760 then 2 else 3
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
			local owned = item ~= MEDKIT and CosmeticController.Owns(item.Id)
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
				smallLabel(Locale.get("cos.cat.Featured"), ribbon, {
					Size = UDim2.fromScale(1, 1),
					Font = UIKit.FONT_STRONG,
					TextSize = 13,
					TextColor3 = UIKit.COLOR_TEXT_DARK,
					TextXAlignment = Enum.TextXAlignment.Center,
					TextYAlignment = Enum.TextYAlignment.Center,
				})
			end

			local artTop = if offer.featured then 36 else 12
			local discounted = offer.featured and offer.price < offer.basePrice
			-- A discounted card has one more line (the old price): a lower picture keeps it clear of the buy button.
			local artH = math.floor(h * 0.46) - (if discounted then 16 else 0)
			local kit = item == MEDKIT
			if kit then
				shine(group, w, artH, artTop + artH / 2)
			end
			local art = if kit
				then ItemIcon.new(group, { Size = UDim2.fromOffset(w - 16, artH) })
				else CosmeticArt.draw(group, item, w - 16, artH)
			if kit then
				ItemIcon.set(art, "MedicalSupply")
			end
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
				if not kit then
					showPreview(item)
				end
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
				Text = Locale.get("cos.try"),
				AutoButtonColor = false,
				Visible = not kit, -- nothing to wear
				ZIndex = 4,
			}, group)
			UIKit.corner(try, UIKit.RADIUS_MD)
			UIKit.stroke(try, UIKit.COLOR_TRIM, 1, 0.35)
			try.Activated:Connect(function()
				showPreview(item)
			end)

			UIKit.makeLabel(CosmeticArt.name(item), group, {
				Position = UDim2.fromOffset(8, artTop + artH + 4),
				Size = UDim2.new(1, -16, 0, 26),
				Font = UIKit.FONT_TITLE,
				TextColor3 = UIKit.COLOR_TEXT,
				TextXAlignment = Enum.TextXAlignment.Center,
			})
			smallLabel(
				if kit
					then Locale.format("shop.ui.kits", reviveTokens())
					else CosmeticArt.kind(item),
				group,
				{
					Position = UDim2.fromOffset(8, artTop + artH + 30),
					Size = UDim2.new(1, -16, 0, 16),
					TextColor3 = rarity,
					TextXAlignment = Enum.TextXAlignment.Center,
				}
			)
			if discounted then
				smallLabel(Locale.format("shop.ui.from", offer.basePrice), group, {
					Position = UDim2.fromOffset(8, artTop + artH + 46),
					Size = UDim2.new(1, -16, 0, 14),
					TextSize = 13,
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
						Text = Locale.get("shop.ui.owned"),
						Active = false,
					}),
					group
				)
				UIKit.corner(pill, UIKit.RADIUS_MD)
				UIKit.stroke(pill, UIKit.COLOR_SUCCESS, 1, 0.5)
			elseif not offer.forSale then
				local pill = UIKit.make(
					"TextButton",
					UIKit.with(pillProps, {
						BackgroundColor3 = COLOR_OFF,
						TextColor3 = UIKit.COLOR_MUTED,
						Text = Locale.get("shop.ui.soon"),
						Active = false,
					}),
					group
				)
				UIKit.corner(pill, UIKit.RADIUS_MD)
			else
				local armed = armedItem == item.Id and os.clock() - armedAt < CONFIRM_SECONDS
				local both = offer.robuxPrice ~= nil -- Coins on the left half, Robux on the right
				local function buyPill(isRobux: boolean, props: { [string]: any })
					local text = if not isRobux
						then if armed
							then Locale.format("shop.ui.sure", offer.price)
							else `{offer.price} coins`
						else RobuxPrices.Text(productOf(item.Id))
					local pill = UIKit.make(
						"TextButton",
						UIKit.with(
							UIKit.with(pillProps, {
								BackgroundColor3 = if isRobux
									then COLOR_ROBUX
									else Color3.new(1, 1, 1),
								TextColor3 = if isRobux
									then Color3.new(1, 1, 1)
									elseif armed then UIKit.COLOR_ERROR
									else UIKit.COLOR_TEXT_DARK,
								AutoButtonColor = false,
								RichText = isRobux,
								Text = text,
							}),
							props
						),
						group
					)
					UIKit.corner(pill, UIKit.RADIUS_MD)
					if isRobux and both and not offer.robuxForSale then
						-- No Developer Product yet, so no price either: the button is off.
						pill.BackgroundColor3 = COLOR_OFF
						pill.TextColor3 = UIKit.COLOR_MUTED
						pill.Text = `R$<br/><font size="11">{Locale.get("shop.ui.soon")}</font>`
						pill.Active = false
						return
					end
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
							ShopController.Purchase(item.Id, if both then "Robux" else nil)
							return
						end
						if coins() < offer.price then
							message = Locale.get("shop.msg.NotEnoughCoins")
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
				if both then
					buyPill(false, {
						AnchorPoint = Vector2.new(0, 1),
						Position = UDim2.new(0, 12, 1, -10),
						Size = UDim2.new(0.56, -15, 0, 38),
					})
					buyPill(true, {
						AnchorPoint = Vector2.new(1, 1),
						Position = UDim2.new(1, -12, 1, -10),
						Size = UDim2.new(0.44, -15, 0, 38),
					})
				else
					buyPill(offer.currency == "Robux", {})
				end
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
			footer.Text = Locale.get("shop.ui.inSession")
		elseif #rows == 0 then
			footer.Text = Locale.get("shop.ui.empty")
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
			Text = Locale.get("cos.cat." .. id),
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
		panel.Size = if compact then UDim2.fromScale(0.94, 0.92) else UDim2.fromScale(0.62, 0.9)
		if compact then
			list.Position = UDim2.fromOffset(4, 108)
			list.Size = UDim2.new(1, -8, 1, -150)
		else
			list.Position = UDim2.new(0.31, 8, 0, 112)
			list.Size = UDim2.new(0.69, -16, 1, -158)
		end
		if isOpen then
			stage.Visible = not compact
			if compact then
				preview:Hide()
			else
				preview:Show(nil)
				stageText(nil)
			end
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
		dim.BackgroundTransparency = 1
		stage.Visible = not compact
		panelScale.Scale = 0.91
		UIState.set("panel", PANEL)
		message = ""
		armedItem = nil
		ShopController.Refresh()
		preview:Show(nil)
		stageText(nil)
		render()
		TweenService:Create(
			panelScale,
			TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Scale = 1 }
		):Play()
		TweenService:Create(
			dim,
			TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ BackgroundTransparency = 0.5 }
		):Play()
		-- Keep the rotation countdown ticking while the panel is open.
		task.spawn(function()
			while isOpen do
				countdown.Text = Locale.format(
					"shop.ui.rotation",
					formatCountdown(ShopController.SecondsToRotation())
				)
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
			panelScale,
			TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ Scale = 0.94 }
		):Play()
		TweenService:Create(
			dim,
			TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
			{ BackgroundTransparency = 1 }
		):Play()
		task.delay(0.24, function()
			if token == animToken and not isOpen then
				panel.Visible = false
				dim.Visible = false
				preview:Hide()
			end
		end)
	end

	local closeButton = UIKit.closeButton(panel, close)
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, -2, 0, 2)
	closeButton.Size = UDim2.fromOffset(UIKit.touchHeight(30, gui), UIKit.touchHeight(30, gui))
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
	UIState.track(PANEL, panel)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= PANEL and isOpen then
			close()
		end
	end)
	local function updateLobby()
		local inLobby = PhaseController.IsLobby()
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
	RobuxPrices.Changed:Connect(function()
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
			render()
		end
	end)
	ShopController.Result:Connect(function(result: any)
		if result.ok == true then
			if result.kind == "Prompted" then
				message = Locale.get("shop.msg.prompted")
			elseif result.saved == false then
				message = Locale.get("shop.msg.saveLater")
			else
				message = Locale.get("shop.msg.ok")
			end
		else
			message = Locale.reason("shop.msg.", result.reason)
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
