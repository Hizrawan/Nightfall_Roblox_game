--!strict
-- ShopUI (L8, GDD Phase 2 Bab 8.2): the lobby shop panel. Opened by the "Shop" button or the lobby Shop Kiosk
-- prompt (StationId "ShopKiosk"). Tabs: Pilihan (the rotating Featured items) and one per cosmetic category. Each row
-- shows the server's price; [Coba] previews the item on a copy of your character (ShopPreview, client only);
-- [Beli] buys. Coins purchases need a second tap ("Yakin?") so a stray touch on a phone never spends Coins; Robux
-- offers open the Roblox purchase prompt (the server decides and grants after the receipt). Display and requests
-- only: price, currency, ownership and the lobby rule are all re-checked by the server.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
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
local COLOR_OFF = Color3.fromRGB(60, 66, 80)
local COLOR_OWNED = Color3.fromRGB(46, 110, 80)
local COLOR_BUY = Color3.fromRGB(200, 150, 50)
local COLOR_ROBUX = Color3.fromRGB(60, 160, 90)
local RARITY_COLORS: { [string]: Color3 } = {
	Common = Color3.fromRGB(200, 205, 215),
	Rare = Color3.fromRGB(110, 170, 240),
	Epic = Color3.fromRGB(200, 140, 240),
}
local RARITY_ORDER: { [string]: number } = { Common = 1, Rare = 2, Epic = 3 }
local TAB_NAMES: { [string]: string } = {
	[FEATURED_TAB] = "Pilihan",
	Skin = "Skin",
	Nametag = "Gelar",
	Effect = "Efek",
	Emote = "Emote",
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

type Row = { offer: any, item: CosmeticConfig.Item }

local ShopUI = {}

local function formatCountdown(seconds: number): string
	local hours = seconds // 3600
	local minutes = (seconds % 3600) // 60
	return string.format("%02d:%02d:%02d", hours, minutes, seconds % 60)
end

function ShopUI.Start()
	local localPlayer = Players.LocalPlayer
	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "ShopUI", ResetOnSpawn = false },
		localPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)

	local toggle = UIKit.make("TextButton", {
		Position = UDim2.fromOffset(524, 100),
		Size = UDim2.fromOffset(120, UIKit.touchHeight(44, gui)),
		BackgroundColor3 = UIKit.COLOR_ACCENT,
		TextColor3 = UIKit.COLOR_TEXT,
		TextSize = 16,
		Font = Enum.Font.GothamMedium,
		Text = "Shop",
	}, gui)

	local panel = UIKit.make("Frame", {
		Position = UDim2.fromOffset(12, 160),
		Size = UDim2.fromOffset(420, 600),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		Visible = false,
	}, gui)

	local balance = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(10, 8),
		Size = UDim2.new(0.5, -10, 0, 20),
		Font = Enum.Font.GothamBold,
		TextColor3 = UIKit.COLOR_DAY,
	})
	local countdown = UIKit.makeLabel("", panel, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 8),
		Size = UDim2.new(0.5, -10, 0, 20),
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = UIKit.COLOR_MUTED,
	})

	local previewBox = UIKit.make("Frame", {
		Position = UDim2.fromOffset(10, 34),
		Size = UDim2.new(1, -20, 0, 150),
		BackgroundTransparency = 1,
	}, panel)
	local preview = ShopPreview.new(previewBox)
	preview.Frame.Size = UDim2.fromOffset(140, 150)
	local previewName = UIKit.makeLabel("Pilih item lalu tekan Coba", previewBox, {
		Position = UDim2.fromOffset(150, 6),
		Size = UDim2.new(1, -150, 0, 40),
		Font = Enum.Font.GothamBold,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	local previewInfo = UIKit.makeLabel("Pratinjau hanya terlihat olehmu.", previewBox, {
		Position = UDim2.fromOffset(150, 50),
		Size = UDim2.new(1, -150, 0, 80),
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = UIKit.COLOR_MUTED,
	})

	local tabHeight = UIKit.touchHeight(38, gui)
	local tabs = UIKit.make("Frame", {
		Position = UDim2.fromOffset(6, 192),
		Size = UDim2.new(1, -12, 0, tabHeight),
		BackgroundTransparency = 1,
	}, panel)
	UIKit.make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, tabs)
	local list = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(6, 192 + tabHeight + 6),
		Size = UDim2.new(1, -12, 1, -(192 + tabHeight + 6 + 30)),
		BackgroundTransparency = 1,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
	}, panel)
	UIKit.make(
		"UIListLayout",
		{ Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder },
		list
	)
	local footer = UIKit.makeLabel("", panel, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 10, 1, -6),
		Size = UDim2.new(1, -20, 0, 20),
		TextColor3 = UIKit.COLOR_MUTED,
	})

	local selectedTab = FEATURED_TAB
	local tabButtons: { [string]: any } = {}
	local message = ""
	local armedItem: string? = nil -- Coins item waiting for the second tap
	local armedAt = 0

	local function coins(): number
		local progression = ProgressionController.Get()
		return if progression
				and progression.available
				and progression.progression
			then progression.progression.coins
			else 0
	end

	local function showPreview(item: CosmeticConfig.Item)
		preview:Show(item)
		previewName.Text = item.Name
		previewName.TextColor3 = RARITY_COLORS[item.Rarity]
		previewInfo.Text = if item.Category == "Emote"
			then "Emote dimainkan pada pratinjau."
			elseif item.Category == "Effect" then "Jejak langkah muncul saat kamu berjalan."
			elseif item.Category == "Nametag" then "Gelar tampil di bawah namamu."
			else "Hanya tampilan, tidak mengubah kekuatan."
	end

	local function render()
		for id, button in tabButtons do
			button.BackgroundColor3 = if id == selectedTab then UIKit.COLOR_ACCENT else COLOR_OFF
		end
		for _, child in list:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		balance.Text = `Coins: {coins()}`
		local snapshot = ShopController.Get()
		if not snapshot then
			footer.Text = "Memuat..."
			return
		end
		if not snapshot.enabled then
			footer.Text = "Shop sedang ditutup."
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

		local rowHeight = UIKit.touchHeight(52, gui)
		for order, row in rows do
			local offer, item = row.offer, row.item
			local owned = CosmeticController.Owns(item.Id)
			local frame = UIKit.make("Frame", {
				Size = UDim2.new(1, -8, 0, rowHeight),
				BackgroundColor3 = if owned then COLOR_OWNED else COLOR_OFF,
				BackgroundTransparency = if owned then 0.3 else 0.2,
				LayoutOrder = order,
			}, list)
			UIKit.makeLabel((if offer.featured then "* " else "") .. item.Name, frame, {
				Position = UDim2.fromOffset(8, 4),
				Size = UDim2.new(1, -170, 0, 22),
				Font = Enum.Font.GothamBold,
				TextColor3 = RARITY_COLORS[item.Rarity],
			})
			local priceText: string
			if owned then
				priceText = "Dimiliki"
			elseif not offer.forSale then
				priceText = "Segera hadir"
			elseif offer.currency == "Robux" then
				priceText = `R$ {offer.price}`
			elseif offer.featured and offer.price < offer.basePrice then
				priceText = `{offer.price} Coins (dari {offer.basePrice})`
			else
				priceText = `{offer.price} Coins`
			end
			UIKit.makeLabel(priceText, frame, {
				Position = UDim2.fromOffset(8, 28),
				Size = UDim2.new(1, -170, 0, 18),
				TextColor3 = if owned then UIKit.COLOR_TEXT else UIKit.COLOR_MUTED,
			})

			local try = UIKit.make("TextButton", {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -92, 0.5, 0),
				Size = UDim2.fromOffset(60, rowHeight - 12),
				BackgroundColor3 = COLOR_OFF,
				TextColor3 = UIKit.COLOR_TEXT,
				TextSize = 14,
				Font = Enum.Font.GothamMedium,
				Text = "Coba",
			}, frame)
			try.Activated:Connect(function()
				showPreview(item)
			end)

			if not owned and offer.forSale then
				local armed = armedItem == item.Id and os.clock() - armedAt < CONFIRM_SECONDS
				local buy = UIKit.make("TextButton", {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, -6, 0.5, 0),
					Size = UDim2.fromOffset(80, rowHeight - 12),
					BackgroundColor3 = if offer.currency == "Robux" then COLOR_ROBUX else COLOR_BUY,
					TextColor3 = UIKit.COLOR_TEXT,
					TextSize = 14,
					Font = Enum.Font.GothamMedium,
					Text = if armed then "Yakin?" else "Beli",
				}, frame)
				buy.Activated:Connect(function()
					if offer.currency == "Robux" then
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
							if panel.Visible then
								render()
							end
						end)
					end
				end)
			end
		end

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
			Size = UDim2.new(0.2, -4, 1, 0),
			BackgroundColor3 = COLOR_OFF,
			TextColor3 = UIKit.COLOR_TEXT,
			TextSize = 13,
			Font = Enum.Font.GothamMedium,
			Text = TAB_NAMES[id],
			LayoutOrder = index,
		}, tabs)
		tabButtons[id] = button
		button.Activated:Connect(function()
			selectedTab = id
			message = ""
			armedItem = nil
			render()
		end)
	end

	local function open()
		panel.Visible = true
		UIState.set("panel", PANEL)
		message = ""
		armedItem = nil
		ShopController.Refresh()
		preview:Show(nil)
		render()
		-- keep the countdown ticking while the panel is open
		task.spawn(function()
			while panel.Visible do
				countdown.Text = "Pilihan berganti: "
					.. formatCountdown(ShopController.SecondsToRotation())
				task.wait(1)
			end
		end)
	end
	local function close()
		panel.Visible = false
		preview:Hide()
	end

	toggle.Activated:Connect(function()
		if panel.Visible then
			close()
		else
			open()
		end
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		local station = prompt.Parent
		if
			player == localPlayer
			and station
			and station:GetAttribute("StationId") == "ShopKiosk"
		then
			open()
		end
	end)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= PANEL and panel.Visible then
			close()
		end
	end)
	ShopController.Changed:Connect(function()
		if panel.Visible then
			render()
		end
	end)
	CosmeticController.Changed:Connect(function()
		if panel.Visible then
			render()
		end
	end)
	ProgressionController.Changed:Connect(function()
		if panel.Visible then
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
		if panel.Visible then
			render()
		end
	end)
end

return ShopUI
