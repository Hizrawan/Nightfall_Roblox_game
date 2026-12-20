--!strict
-- LockerUI (L7, restyled like the Shop): the Locker as a big centered panel with a preview stage on
-- its left (ShopPreview shows a clone wearing the highlighted item), tabs per category (Skin, Gelar,
-- Efek, Emote) and a card grid using the same rarity-tinted card art as the Shop. Every catalog item
-- is listed; owned ones can be equipped / removed from the card's bottom pill, locked ones show how
-- to get them. Opened by the "Locker" button or the lobby Locker station prompt (StationId
-- "Locker"). Display and requests only: the server decides ownership, slots and that loadout edits
-- happen in the lobby (it answers on LoadoutResult), and the new look appears on the character right
-- away because the server applies it.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local CosmeticArt = require(script.Parent.CosmeticArt)
local CosmeticController = require(script.Parent.CosmeticController)
local PhaseController = require(script.Parent.PhaseController)
local ShopPreview = require(script.Parent.ShopPreview)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local PANEL = "Locker"
local GAP = 10
local CARD_H = 248
local COLOR_OFF = UIKit.COLOR_OFF
local COLOR_DANGER_HOVER = Color3.fromRGB(242, 118, 120)
local RARITY_ORDER: { [string]: number } = { Common = 1, Rare = 2, Epic = 3 }
local TAB_NAMES: { [string]: string } = {
	Skin = "SKIN",
	Nametag = "GELAR",
	Effect = "EFEK",
	Emote = "EMOTE",
}
local SLOT_OF: { [string]: string } = {
	Skin = "Skin",
	Nametag = "Nametag",
	Effect = "Effect",
	Emote = "Emote",
}
local REASONS: { [string]: string } = {
	NotInLobby = "Loadout hanya bisa diubah di lobby.",
	NotOwned = "Item ini belum kamu miliki.",
	Full = `Slot emote penuh ({CosmeticConfig.MaxEmotes}), lepas satu dulu.`,
	Duplicate = "Emote itu sudah terpasang.",
	Unavailable = "Data kosmetik belum tersedia, coba lagi sebentar.",
}

local LockerUI = {}

function LockerUI.Start()
	local localPlayer = Players.LocalPlayer
	local gui = UIKit.make("ScreenGui", {
		Name = "LockerUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9, -- above the HUD/menu buttons, below the lobby modal (10)
	}, localPlayer:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)

	local toggle = UIKit.menuButton(gui, Locale.get("menu.locker"), "left", 0, 1)
	toggle.ZIndex = 10

	-- Soft dim behind the centered panel.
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

	-- Centered panel: plain Frame so the ViewportFrame preview renders inside it.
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

	UIKit.flourishTitle(panel, Locale.get("menu.locker"), {
		Position = UDim2.fromOffset(36, 2),
		Size = UDim2.new(1, -72, 0, 32),
	})

	local tabsBar = UIKit.make("Frame", {
		Position = UDim2.fromOffset(4, 40),
		Size = UDim2.new(1, -8, 0, 34),
		BackgroundTransparency = 1,
	}, panel)

	local hint = CosmeticArt.smallLabel("", panel, {
		Position = UDim2.fromOffset(8, 82),
		Size = UDim2.new(1, -16, 0, 20),
		TextYAlignment = Enum.TextYAlignment.Center,
	})

	-- Left preview stage: the clone stands on a deep inset plate.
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
	local footer = CosmeticArt.smallLabel("", panel, {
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

	local selected: string = "Skin"
	local tabButtons: { [string]: any } = {}
	local tabUnderlines: { [string]: any } = {}
	local message = "" -- last answer from the server, cleared when the tab changes
	local isOpen = false
	local animToken = 0
	local layoutWidth = 0
	local compact = false

	local function equippedIn(loadout: any, category: string, itemId: string): number?
		if category == "Emote" then
			return table.find(loadout.emotes, itemId)
		end
		local field = if category == "Skin"
			then loadout.skin
			elseif category == "Nametag" then loadout.nametag
			else loadout.effect
		return if field == itemId then 1 else nil
	end

	local function stageText(item: CosmeticConfig.Item?)
		local payload = CosmeticController.Get()
		local cosmetics = if payload and payload.available then payload.cosmetics else nil
		if not item then
			stageName.Text = localPlayer.DisplayName
			stageName.TextColor3 = UIKit.COLOR_GOLD_BRIGHT
			stageInfo.Text = "Klik COBA pada kartu untuk mencoba item pada karaktermu."
			return
		end
		stageName.Text = item.Name
		stageName.TextColor3 = UIKit.rarityColor(item.Rarity)
		if not CosmeticController.Owns(item.Id) then
			stageInfo.Text = item.Hint
		elseif item.Category == "Emote" then
			local equipped = if cosmetics then #cosmetics.loadout.emotes else 0
			stageInfo.Text =
				`Emote terpasang: {equipped}/{CosmeticConfig.MaxEmotes} (tombol Z, X, Y)`
		elseif item.Category == "Effect" then
			stageInfo.Text = "Jejak langkah muncul saat kamu berjalan."
		elseif item.Category == "Nametag" then
			stageInfo.Text = "Gelar tampil di bawah namamu."
		else
			stageInfo.Text = "Hanya tampilan, tidak mengubah kekuatan."
		end
	end

	local function showPreview(item: CosmeticConfig.Item)
		preview:Show(item)
		stageText(item)
	end

	local render: () -> ()

	local function makeCard(
		item: CosmeticConfig.Item,
		cosmetics: any,
		x: number,
		cardY: number,
		w: number,
		h: number,
		order: number
	)
		local owned = CosmeticController.Owns(item.Id)
		local equippedAt = equippedIn(cosmetics.loadout, item.Category, item.Id)
		local rarity = UIKit.rarityColor(item.Rarity)
		local group = UIKit.make("CanvasGroup", {
			Position = UDim2.fromOffset(x, cardY),
			Size = UDim2.fromOffset(w, h),
			BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
			BorderSizePixel = 0,
			LayoutOrder = order,
		}, list)
		UIKit.corner(group, UIKit.RADIUS_MD)
		UIKit.stroke(
			group,
			if equippedAt then UIKit.COLOR_GOLD else rarity,
			if equippedAt then 2 else 1.5,
			0.35
		)
		-- Background frame carries the rarity gradient: no UIGradient on the CanvasGroup itself.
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

		if equippedAt then
			local ribbon = UIKit.make("Frame", {
				Position = UDim2.fromOffset(8, 8),
				Size = UDim2.fromOffset(92, 20),
				BackgroundColor3 = Color3.new(1, 1, 1),
				BorderSizePixel = 0,
				ZIndex = 3,
			}, group)
			UIKit.corner(ribbon, UIKit.RADIUS_SM)
			UIKit.goldGradient(ribbon, 90)
			CosmeticArt.smallLabel("DIPAKAI", ribbon, {
				Size = UDim2.fromScale(1, 1),
				Font = UIKit.FONT_STRONG,
				TextSize = 11,
				TextColor3 = UIKit.COLOR_TEXT_DARK,
				TextXAlignment = Enum.TextXAlignment.Center,
				TextYAlignment = Enum.TextYAlignment.Center,
			})
		end

		local artTop = if equippedAt then 36 else 12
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
			TextSize = 16,
			TextColor3 = UIKit.COLOR_TEXT,
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		CosmeticArt.smallLabel(
			`{TAB_NAMES[item.Category] or item.Category} · {string.upper(item.Rarity)}`,
			group,
			{
				Position = UDim2.fromOffset(8, artTop + artH + 30),
				Size = UDim2.new(1, -16, 0, 16),
				TextColor3 = rarity,
				TextXAlignment = Enum.TextXAlignment.Center,
			}
		)
		if not owned then
			CosmeticArt.smallLabel(item.Hint, group, {
				Position = UDim2.fromOffset(8, artTop + artH + 46),
				Size = UDim2.new(1, -16, 0, 14),
				TextSize = 11,
				TextColor3 = UIKit.COLOR_MUTED,
				TextXAlignment = Enum.TextXAlignment.Center,
				TextWrapped = false,
				TextTruncate = Enum.TextTruncate.AtEnd,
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
		if not owned then
			local pill = UIKit.make(
				"TextButton",
				UIKit.with(pillProps, {
					BackgroundColor3 = COLOR_OFF,
					TextColor3 = UIKit.COLOR_MUTED,
					Text = "BELUM DIMILIKI",
					Active = false,
					AutoButtonColor = false,
				}),
				group
			)
			UIKit.corner(pill, UIKit.RADIUS_PILL)
		elseif equippedAt then
			local pill = UIKit.make(
				"TextButton",
				UIKit.with(pillProps, {
					BackgroundColor3 = UIKit.COLOR_DANGER,
					TextColor3 = UIKit.COLOR_TEXT,
					Text = "LEPAS",
					AutoButtonColor = false,
				}),
				group
			)
			UIKit.corner(pill, UIKit.RADIUS_PILL)
			UIKit.stroke(pill, UIKit.COLOR_DANGER, 1, 0.25)
			UIKit.hover(pill, UIKit.COLOR_DANGER, COLOR_DANGER_HOVER, UIKit.COLOR_DANGER_SOFT)
			pill.Activated:Connect(function()
				local slot = SLOT_OF[item.Category]
				if item.Category == "Emote" then
					CosmeticController.SetLoadout(slot, nil, equippedAt)
				else
					CosmeticController.SetLoadout(slot, nil, nil)
				end
			end)
		else
			local pill = UIKit.make(
				"TextButton",
				UIKit.with(pillProps, {
					BackgroundColor3 = Color3.new(1, 1, 1),
					TextColor3 = UIKit.COLOR_TEXT_DARK,
					Text = "PAKAI",
					AutoButtonColor = false,
				}),
				group
			)
			UIKit.corner(pill, UIKit.RADIUS_PILL)
			UIKit.goldGradient(pill, 90)
			UIKit.stroke(pill, UIKit.COLOR_GOLD_BRIGHT, 1.5, 0.15)
			UIKit.hover(pill, UIKit.COLOR_GOLD, UIKit.COLOR_GOLD_BRIGHT, UIKit.COLOR_GOLD_DEEP)
			pill.Activated:Connect(function()
				CosmeticController.SetLoadout(SLOT_OF[item.Category], item.Id, nil)
			end)
		end

		-- Staggered entrance like the Shop cards.
		group.GroupTransparency = 1
		local target = group.Position
		group.Position = target + UDim2.fromOffset(0, 14)
		TweenService:Create(
			group,
			TweenInfo.new(
				0.26,
				Enum.EasingStyle.Quad,
				Enum.EasingDirection.Out,
				0,
				false,
				math.min(0.24, (order - 1) * 0.035)
			),
			{ GroupTransparency = 0, Position = target }
		):Play()
		return group
	end

	render = function()
		for id, underline in tabUnderlines do
			underline.Visible = id == selected
		end
		for id, button in tabButtons do
			button.TextColor3 = if id == selected
				then UIKit.COLOR_GOLD_BRIGHT
				else UIKit.COLOR_MUTED
		end
		for _, child in list:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		local payload = CosmeticController.Get()
		local cosmetics = if payload and payload.available then payload.cosmetics else nil
		if not cosmetics then
			hint.Text = ""
			footer.Text = if payload == nil
				then "Memuat..."
				else "Kosmetik belum tersedia kali ini."
			list.CanvasSize = UDim2.new()
			return
		end
		if selected == "Emote" then
			hint.Text =
				`Emote terpasang: {#cosmetics.loadout.emotes}/{CosmeticConfig.MaxEmotes} (tombol Z, X, Y)`
		else
			hint.Text = "Satu item per kategori. Hanya tampilan, tidak mengubah kekuatan."
		end
		local items: { CosmeticConfig.Item } = {}
		for _, item in CosmeticConfig.Items do
			if item.Category == selected then
				table.insert(items, item)
			end
		end
		table.sort(items, function(a, b)
			local ownedA = CosmeticController.Owns(a.Id)
			local ownedB = CosmeticController.Owns(b.Id)
			if ownedA ~= ownedB then
				return ownedA
			end
			if a.Rarity ~= b.Rarity then
				return RARITY_ORDER[a.Rarity] < RARITY_ORDER[b.Rarity]
			end
			return a.Name < b.Name
		end)

		-- Lay out in the logical (offset) space of the ScrollingFrame; UIScale multiplies both.
		local physicalWidth = list.AbsoluteSize.X
		local scale = 1
		local guiScale = gui:FindFirstChildOfClass("UIScale")
		if guiScale then
			scale = guiScale.Scale
		end
		if scale <= 0 then
			scale = 1
		end
		local width = physicalWidth / scale
		if width < 40 then
			width = 640
		end
		layoutWidth = physicalWidth
		local columns = if width < 720 then 2 else 3
		local cardW = (width - (columns - 1) * GAP) / columns
		local y = 0
		local index = 1
		while index <= #items do
			for col = 0, columns - 1 do
				local item = items[index]
				if item then
					makeCard(item, cosmetics, col * (cardW + GAP), y, cardW, CARD_H, index)
					index += 1
				end
			end
			y += CARD_H + GAP
		end
		list.CanvasSize = UDim2.fromOffset(0, math.max(0, y - GAP + 4))

		if message ~= "" then
			footer.Text = message
		elseif PhaseController.GetSessionState() ~= "Lobby" then
			footer.Text = "Sesi berjalan: loadout hanya bisa diubah di lobby."
		else
			footer.Text = ""
		end
	end

	for index, category in CosmeticConfig.Categories do
		local button = UIKit.make("TextButton", {
			Position = UDim2.fromScale((index - 1) / #CosmeticConfig.Categories, 0),
			Size = UDim2.fromScale(1 / #CosmeticConfig.Categories, 1),
			BackgroundTransparency = 1,
			TextColor3 = UIKit.COLOR_MUTED,
			TextSize = 15,
			Font = UIKit.FONT_STRONG,
			Text = TAB_NAMES[category] or category,
			AutoButtonColor = false,
		}, tabsBar)
		local underline = UIKit.make("Frame", {
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -2),
			Size = UDim2.new(0.55, 0, 0, 3),
			BackgroundColor3 = UIKit.COLOR_GOLD,
			BorderSizePixel = 0,
			Visible = category == selected,
		}, button)
		UIKit.corner(underline, UIKit.RADIUS_PILL)
		tabButtons[category] = button
		tabUnderlines[category] = underline
		button.Activated:Connect(function()
			selected = category
			message = ""
			preview:Show(nil)
			stageText(nil)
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
			return
		end
		-- Another panel (ProfileUI) may ask for a specific tab before opening us.
		local wantedTab = UIState.get("lockerTab")
		if type(wantedTab) == "string" and TAB_NAMES[wantedTab] then
			selected = wantedTab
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
			and station:GetAttribute("StationId") == "Locker"
		then
			open()
		end
	end)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value == PANEL and not isOpen then
			open() -- opened by another panel (ProfileUI's asset / title shortcuts)
		elseif key == "panel" and value ~= PANEL and isOpen then
			close()
		elseif key == "lockerTab" and type(value) == "string" and TAB_NAMES[value] then
			selected = value
			if isOpen then
				render()
			end
		end
	end)
	local function updateLobby()
		local inLobby = PhaseController.IsLobby()
		toggle.Visible = inLobby
		if not inLobby then
			close()
		end
	end
	PhaseController.SessionChanged:Connect(updateLobby)
	updateLobby()
	CosmeticController.Changed:Connect(function()
		if isOpen then
			render()
		end
	end)
	CosmeticController.Result:Connect(function(result: any)
		message = if result.ok == true
			then ""
			else (REASONS[tostring(result.reason)] or "Tidak bisa mengubah loadout.")
		if isOpen then
			render()
		end
	end)
	-- Cards are laid out from the list width in offsets: re-render only when it really changes.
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

return LockerUI
