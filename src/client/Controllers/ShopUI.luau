--!strict
-- ShopUI (L8, restyled): the lobby shop as a big centered panel (UIKit.stationPanel layout) with
-- a preview stage on its left where a spinning clone of your character stands (ShopPreview, client
-- only). The panel pops in with a UIScale, cards stagger in, and closing reverses it. Tabs:
-- Pilihan (rotating Featured) and one per cosmetic category. Prices come from the server snapshot;
-- [COBA] previews the item on the clone; the gold price pill buys (Coins need a second tap
-- "YAKIN?"; Robux opens the Roblox prompt). Display and requests only: price, currency, ownership
-- and the lobby rule are all re-checked by the server.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local CosmeticArt = require(script.Parent.CosmeticArt)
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
		Size = UDim2.fromScale(1, 1),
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

	UIKit.flourishTitle(panel, "SHOP", {
		Position = UDim2.fromOffset(36, 2),
		Size = UDim2.new(1, -72, 0, 32),
	})

	local tabsBar = UIKit.make("Frame", {
		Position = UDim2.fromOffset(4, 40),
		Size = UDim2.new(1, -8, 0, 34),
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
			local art = CosmeticArt.draw(group, item, w - 16, artH)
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
