--!strict
-- DailyRewardUI (L13 / GDD Phase 3 P3-14): the daily login reward panel (art reference 3).
-- "HADIAH HARIAN" gold serif crest panel with a 7-day card track, progress bar and one gold
-- claim button. Display and requests only: the server re-checks the WIB day and the payment on
-- every claim, and closing / reopening the panel never claims or loses anything.
-- Opened by the "Hadiah" menu button and automatically once per WIB day when a claim is available.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DailyRewardConfig = require(ReplicatedStorage.Shared.DailyRewardConfig)
local DailyRewardMath = require(ReplicatedStorage.Shared.DailyRewardMath)
local Locale = require(ReplicatedStorage.Shared.Locale)
local DailyRewardController = require(script.Parent.DailyRewardController)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local PANEL = "DailyReward"
local CARD_W = 80
local CARD_H = 174
local CARD_GAP = 8
local ROW_Y = 150

local ICON_GLYPHS: { [string]: string } = {
	Gold = "$",
	Shard = "*",
	Key = "K",
	Potion = "+",
	Ore = "O",
	Banner = "B",
	Chest = "C",
}

local COLOR_CLAIMED = Color3.fromRGB(34, 63, 52)
local COLOR_CLAIMED_EDGE = Color3.fromRGB(98, 170, 128)
local COLOR_GRAND = Color3.fromRGB(48, 42, 30)
local COLOR_LOCKED = Color3.fromRGB(20, 31, 38)

local RESULT_TEXT: { [string]: string } = {
	AlreadyClaimed = "Hadiah hari ini sudah diklaim.",
	Disabled = "Hadiah harian sedang dinonaktifkan.",
	Unavailable = "Data hadiah belum tersedia. Coba lagi sebentar.",
	SaveFailed = "Hadiah sudah dikirim, tapi penyimpanan tertunda. Tekan klaim lagi.",
	Invalid = "Hadiah hari ini tidak valid. Hubungi admin.",
	CapReached = "Batas hadiah sesi ini sudah tercapai.",
	NoSession = "Sesi belum siap. Coba lagi sebentar.",
	UnknownSource = "Sumber hadiah tidak dikenal. Hubungi admin.",
	Timeout = "Tidak ada jawaban dari server. Coba lagi.",
}

local DailyRewardUI = {}

local function formatCountdown(seconds: number): string
	local total = math.max(0, math.floor(seconds))
	local hours = total // 3600
	local minutes = (total % 3600) // 60
	return string.format("%02d:%02d:%02d", hours, minutes, total % 60)
end

local function amountLines(def: DailyRewardConfig.DailyRewardDay): { string }
	local lines: { string } = {}
	if def.Coins then
		table.insert(lines, `+{def.Coins} Coins`)
	end
	if def.Xp then
		table.insert(lines, `+{def.Xp} XP`)
	end
	return lines
end

function DailyRewardUI.Start()
	local localPlayer = Players.LocalPlayer
	local gui = UIKit.make("ScreenGui", {
		Name = "DailyRewardUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9, -- above the HUD/menu buttons, below the lobby modal (10)
	}, localPlayer:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)

	local toggle = UIKit.menuButton(gui, Locale.get("menu.daily"), "right", 1, 0)
	local toggleDot = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -5, 0, 5),
		Size = UDim2.fromOffset(9, 9),
		BackgroundColor3 = UIKit.COLOR_GOLD_BRIGHT,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = toggle.ZIndex + 1,
	}, toggle)
	UIKit.corner(toggleDot, UIKit.RADIUS_PILL)
	UIKit.stroke(toggleDot, UIKit.COLOR_PANEL_DEEP, 1, 0.2)

	-- Main panel: deep slate body, bronze-gold double rim, horned corner ornaments.
	local panel = UIKit.make("Frame", {
		Name = "DailyRewardPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(660, 496),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 2,
	}, gui)
	UIKit.panelChrome(panel, 14)
	UIKit.gradient(panel, Color3.fromRGB(29, 44, 52), Color3.fromRGB(16, 26, 32), 90)

	local closeButton = UIKit.closeButton(panel, function() end)
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, 0, 0, 0)
	closeButton.ZIndex = 5

	-- Crest: round gold emblem with the 7-day cycle number.
	local crest = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 8),
		Size = UDim2.fromOffset(48, 48),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		ZIndex = 3,
	}, panel)
	UIKit.corner(crest, UIKit.RADIUS_PILL)
	UIKit.goldGradient(crest, 90)
	UIKit.stroke(crest, UIKit.COLOR_GOLD_BRIGHT, 2, 0.05)
	UIKit.makeLabel("7", crest, {
		Size = UDim2.fromScale(1, 1),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_TEXT_DARK,
		TextSize = 28,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = false,
		ZIndex = 4,
	})

	local title = UIKit.makeLabel("HADIAH HARIAN", panel, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 60),
		Size = UDim2.new(1, -40, 0, 38),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextSize = 30,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = false,
		ZIndex = 3,
	})
	UIKit.make("UIStroke", {
		Color = UIKit.COLOR_PANEL_DEEP,
		Thickness = 1,
		Transparency = 0.35,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
	}, title)
	local titleGradient = UIKit.make("UIGradient", {
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(252, 232, 184)),
			ColorSequenceKeypoint.new(0.55, UIKit.COLOR_GOLD),
			ColorSequenceKeypoint.new(1, UIKit.COLOR_GOLD_DEEP),
		}),
		Rotation = 90,
	}, title)
	titleGradient.Name = "TitleGradient"

	local subtitle = UIKit.makeLabel("LOGIN TIAP HARI UNTUK HADIAH", panel, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 98),
		Size = UDim2.new(1, -40, 0, 18),
		Font = UIKit.FONT_MEDIUM,
		TextColor3 = UIKit.COLOR_MUTED,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = false,
	})

	UIKit.flourishTitle(panel, "JALUR HADIAH 7 HARI", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 122),
		Size = UDim2.new(1, -64, 0, 18),
		ZIndex = 3,
	})

	-- 7 day cards.
	local row = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, ROW_Y),
		Size = UDim2.fromOffset(
			#DailyRewardConfig.Track * CARD_W + (#DailyRewardConfig.Track - 1) * CARD_GAP,
			CARD_H + 12
		),
		BackgroundTransparency = 1,
		ZIndex = 3,
	}, panel)

	type Card = {
		day: number,
		frame: Frame,
		stroke: UIStroke,
		dayLabel: TextLabel,
		iconBox: Frame,
		iconLabel: TextLabel,
		amount1: TextLabel,
		amount2: TextLabel,
		nameLabel: TextLabel,
		pill: Frame,
		stateLabel: TextLabel,
		badge: Frame,
	}
	local cards: { Card } = {}

	for index, def in DailyRewardConfig.Track do
		local x = (index - 1) * (CARD_W + CARD_GAP)
		local isGrand = def.GrandPrize == true
		local cardFrame = UIKit.make("Frame", {
			Name = `Day{def.Day}Card`,
			Position = UDim2.fromOffset(x, if isGrand then 0 else 6),
			Size = UDim2.fromOffset(CARD_W, if isGrand then CARD_H + 12 else CARD_H),
			BackgroundColor3 = if isGrand then COLOR_GRAND else UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			ZIndex = 4,
		}, row)
		UIKit.corner(cardFrame, UIKit.RADIUS_MD)
		local cardStroke = UIKit.stroke(cardFrame, UIKit.COLOR_EDGE, 1, 0.35)

		local dayLabel = UIKit.makeLabel(`HARI {def.Day}`, cardFrame, {
			Position = UDim2.new(0, 0, 0, 7),
			Size = UDim2.new(1, 0, 0, 14),
			Font = UIKit.FONT_STRONG,
			TextColor3 = if isGrand then UIKit.COLOR_GOLD_BRIGHT else UIKit.COLOR_GOLD,
			TextSize = 10,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextScaled = false,
			ZIndex = 5,
		})

		local iconBox = UIKit.make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 25),
			Size = UDim2.fromOffset(36, 36),
			BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
			BorderSizePixel = 0,
			ZIndex = 5,
		}, cardFrame)
		UIKit.corner(iconBox, UIKit.RADIUS_PILL)
		UIKit.stroke(iconBox, UIKit.rarityColor(def.ItemRarity), 1.5, 0.2)
		local iconLabel = UIKit.makeLabel(ICON_GLYPHS[def.Icon] or "?", iconBox, {
			Size = UDim2.fromScale(1, 1),
			Font = UIKit.FONT_DISPLAY,
			TextColor3 = UIKit.rarityColor(def.ItemRarity),
			TextSize = 20,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextScaled = false,
			ZIndex = 6,
		})

		local lines = amountLines(def)
		local amount1 = UIKit.makeLabel(lines[1] or "", cardFrame, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 66),
			Size = UDim2.new(1, -6, 0, 14),
			Font = UIKit.FONT_STRONG,
			TextColor3 = UIKit.COLOR_TEXT,
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextScaled = false,
			ZIndex = 5,
		})
		local amount2 = UIKit.makeLabel(lines[2] or "", cardFrame, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 80),
			Size = UDim2.new(1, -6, 0, 14),
			Font = UIKit.FONT_STRONG,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextScaled = false,
			ZIndex = 5,
			Visible = lines[2] ~= nil,
		})

		local nameLabel = UIKit.makeLabel(def.ItemName, cardFrame, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 97),
			Size = UDim2.new(1, -8, 0, 26),
			Font = UIKit.FONT_MEDIUM,
			TextColor3 = UIKit.rarityColor(def.ItemRarity),
			TextSize = 9,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextWrapped = true,
			TextScaled = false,
			ZIndex = 5,
		})

		local pill = UIKit.pill(
			cardFrame,
			DailyRewardConfig.Track[index].ItemRarity,
			UIKit.rarityColor(def.ItemRarity),
			{
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, -22),
				Size = UDim2.fromOffset(64, 14),
				ZIndex = 5,
			}
		)
		local stateLabel = UIKit.makeLabel("", cardFrame, {
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -6),
			Size = UDim2.new(1, -6, 0, 12),
			Font = UIKit.FONT_STRONG,
			TextColor3 = UIKit.COLOR_MUTED,
			TextSize = 8,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextScaled = false,
			ZIndex = 5,
		})

		local badge = UIKit.make("Frame", {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -4, 0, 4),
			Size = UDim2.fromOffset(9, 9),
			BackgroundColor3 = UIKit.COLOR_SUCCESS,
			BorderSizePixel = 0,
			Visible = false,
			ZIndex = 6,
		}, cardFrame)
		UIKit.corner(badge, UIKit.RADIUS_PILL)
		UIKit.stroke(badge, UIKit.COLOR_PANEL_DEEP, 1, 0.1)

		table.insert(cards, {
			day = def.Day,
			frame = cardFrame,
			stroke = cardStroke,
			dayLabel = dayLabel,
			iconBox = iconBox,
			iconLabel = iconLabel,
			amount1 = amount1,
			amount2 = amount2,
			nameLabel = nameLabel,
			pill = pill,
			stateLabel = stateLabel,
			badge = badge,
		})
	end

	-- Streak bar.
	local streakLabel = UIKit.makeLabel("STREAK: 0 / 7 HARI", panel, {
		Position = UDim2.fromOffset(18, 344),
		Size = UDim2.new(0.5, -18, 0, 16),
		Font = UIKit.FONT_STRONG,
		TextColor3 = UIKit.COLOR_GOLD,
		TextSize = 11,
		TextScaled = false,
		ZIndex = 3,
	})
	local countdownLabel = UIKit.makeLabel("", panel, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -18, 0, 344),
		Size = UDim2.new(0.5, -18, 0, 16),
		TextXAlignment = Enum.TextXAlignment.Right,
		Font = UIKit.FONT_MEDIUM,
		TextColor3 = UIKit.COLOR_MUTED,
		TextSize = 11,
		TextScaled = false,
		ZIndex = 3,
	})
	local bar = UIKit.bar(panel, UIKit.COLOR_GOLD, {
		Position = UDim2.fromOffset(18, 364),
		Size = UDim2.new(1, -36, 0, 10),
		ZIndex = 3,
	})
	bar.back.ZIndex = 3
	bar.fill.ZIndex = 4
	bar.fill.Size = UDim2.fromScale(0, 1)
	bar.label.Visible = false
	UIKit.goldGradient(bar.fill, 0)

	-- Claim button (gold gradient) and the disabled / claimed footer box.
	local claimButton = UIKit.primaryButton(panel, "KLAIM SEKARANG", nil, {
		Position = UDim2.fromOffset(18, 386),
		Size = UDim2.new(1, -36, 0, 46),
		TextSize = 20,
		ZIndex = 4,
	})
	local claimedBox = UIKit.make("Frame", {
		Position = UDim2.fromOffset(18, 386),
		Size = UDim2.new(1, -36, 0, 46),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 4,
	}, panel)
	UIKit.corner(claimedBox, UIKit.RADIUS_MD)
	UIKit.stroke(claimedBox, UIKit.COLOR_EDGE, 1, 0.35)
	local claimedText = UIKit.makeLabel("", claimedBox, {
		Size = UDim2.fromScale(1, 1),
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_MUTED,
		TextSize = 17,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = false,
		ZIndex = 5,
	})

	local footer = UIKit.makeLabel("", panel, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 442),
		Size = UDim2.new(1, -40, 0, 18),
		Font = UIKit.FONT_MEDIUM,
		TextColor3 = UIKit.COLOR_MUTED,
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = false,
		ZIndex = 3,
	})

	local payload: DailyRewardMath.Payload? = nil
	local message = ""
	local messageIsGood = true
	local messageAt = 0
	local tickRunning = false

	local function setMessage(text: string, good: boolean)
		message = text
		messageIsGood = good
		messageAt = os.clock()
	end

	local function render()
		local state = payload
		if not state then
			subtitle.Text = "LOGIN TIAP HARI UNTUK HADIAH"
			streakLabel.Text = "STREAK: 0 / 7 HARI"
			bar.fill.Size = UDim2.fromScale(0, 1)
			claimButton.Visible = false
			claimedBox.Visible = true
			claimedText.Text = "MEMUAT..."
			toggleDot.Visible = false
			for _, card in cards do
				card.frame.BackgroundColor3 = if DailyRewardConfig.ByDay[card.day].GrandPrize
					then COLOR_GRAND
					else UIKit.COLOR_CARD
				card.stroke.Color = UIKit.COLOR_EDGE
				card.stroke.Thickness = 1
				card.stroke.Transparency = 0.35
				card.stateLabel.Text = ""
				card.badge.Visible = false
				card.frame.BackgroundTransparency = 0
				card.iconBox.BackgroundTransparency = 0
				card.iconLabel.TextTransparency = 0
				card.amount1.TextTransparency = 0
				card.amount2.TextTransparency = 0
				card.nameLabel.TextTransparency = 0
			end
			footer.Text = message
			return
		end

		local cycle = math.max(1, state.cycleLength)
		local claimedToday = state.claimedToday
		local canClaim = state.claimable
		subtitle.Text = if not state.available
			then "DATA HADIAH BELUM TERSEDIA"
			elseif
				claimedToday
			then `HARI {state.todayDay} DARI {cycle} STREAK - SUDAH DIKLAIM HARI INI`
			else `HARI {state.todayDay} DARI {cycle} STREAK - LOGIN TIAP HARI UNTUK HADIAH`

		local fraction = math.clamp(state.streak / cycle, 0, 1)
		bar.fill.Size = UDim2.fromScale(fraction, 1)
		streakLabel.Text = `STREAK: {state.streak} / {cycle} HARI`
		toggleDot.Visible = state.available and state.enabled and canClaim

		for _, card in cards do
			local def = DailyRewardConfig.ByDay[card.day]
			local isGrand = def ~= nil and def.GrandPrize == true
			local isClaimed = state.available and card.day <= state.streak
			local isToday = card.day == state.todayDay
			local showToday = isToday and state.enabled

			-- Body / border by state: claimed green, today gold, grand prize warm gold, locked slate.
			if isClaimed then
				card.frame.BackgroundColor3 = COLOR_CLAIMED
				card.stroke.Color = COLOR_CLAIMED_EDGE
				card.stroke.Thickness = 1
				card.stroke.Transparency = 0.2
			elseif showToday and state.available then
				card.frame.BackgroundColor3 = UIKit.COLOR_ACCENT_SOFT
				card.stroke.Color = UIKit.COLOR_GOLD_BRIGHT
				card.stroke.Thickness = 2
				card.stroke.Transparency = 0.05
			elseif isGrand then
				card.frame.BackgroundColor3 = COLOR_GRAND
				card.stroke.Color = UIKit.COLOR_TRIM
				card.stroke.Thickness = 1.2
				card.stroke.Transparency = 0.25
			else
				card.frame.BackgroundColor3 = if state.available
					then UIKit.COLOR_CARD
					else COLOR_LOCKED
				card.stroke.Color = UIKit.COLOR_EDGE
				card.stroke.Thickness = 1
				card.stroke.Transparency = 0.35
			end

			if isToday and state.available and state.enabled and not isClaimed then
				card.dayLabel.Text = `HARI {card.day} - HARI INI`
				card.dayLabel.TextColor3 = UIKit.COLOR_GOLD_BRIGHT
			elseif isGrand then
				card.dayLabel.Text = `HARI {card.day}`
				card.dayLabel.TextColor3 = UIKit.COLOR_GOLD_BRIGHT
			else
				card.dayLabel.Text = `HARI {card.day}`
				card.dayLabel.TextColor3 = if isClaimed
					then COLOR_CLAIMED_EDGE
					else UIKit.COLOR_GOLD
			end

			card.badge.Visible = isClaimed
			if isClaimed then
				card.stateLabel.Text = "DIKLAIM"
				card.stateLabel.TextColor3 = COLOR_CLAIMED_EDGE
			elseif showToday and state.available and canClaim then
				card.stateLabel.Text = "SIAP"
				card.stateLabel.TextColor3 = UIKit.COLOR_GOLD_BRIGHT
			else
				card.stateLabel.Text = "TERKUNCI"
				card.stateLabel.TextColor3 = UIKit.COLOR_MUTED
			end

			-- Claimed cards fade a little; the icon and labels stay readable.
			card.frame.BackgroundTransparency = if isClaimed then 0.15 else 0
			card.iconBox.BackgroundTransparency = 0
			card.iconLabel.TextTransparency = if state.available then 0 else 0.45
			card.amount1.TextTransparency = if state.available
				then (if isClaimed then 0.25 else 0)
				else 0.5
			card.amount2.TextTransparency = if state.available
				then (if isClaimed then 0.25 else 0)
				else 0.5
			card.nameLabel.TextTransparency = if state.available
				then (if isClaimed then 0.25 else 0)
				else 0.55
			card.pill.BackgroundTransparency = if isClaimed then 0.25 else 0
		end

		local pending = DailyRewardController.IsPending()
		if not state.available then
			claimButton.Visible = false
			claimedBox.Visible = true
			claimedText.Text = "DATA BELUM TERSEDIA"
		elseif not state.enabled then
			claimButton.Visible = false
			claimedBox.Visible = true
			claimedText.Text = "HADIAH HARIAN DINONAKTIFKAN"
		elseif canClaim then
			claimButton.Visible = true
			claimedBox.Visible = false
			claimButton.Text = if pending then "MEMPROSES..." else "KLAIM SEKARANG"
		else
			claimButton.Visible = false
			claimedBox.Visible = true
			claimedText.Text = "SUDAH DIKLAIM HARI INI"
		end

		-- Footer: temporary toast lasts 5 s, then the default hint.
		if message ~= "" and os.clock() - messageAt > 5 then
			message = ""
		end
		if message ~= "" then
			footer.Text = message
			footer.TextColor3 = if messageIsGood
				then UIKit.COLOR_GOLD_BRIGHT
				else Color3.fromRGB(255, 156, 146)
		else
			footer.Text = if state.available and state.enabled
				then "Hadiah tidak diberikan otomatis: tekan Klaim."
				else ""
			footer.TextColor3 = UIKit.COLOR_MUTED
		end

		-- Countdown line.
		local remaining = DailyRewardController.SecondsToReset()
		if state.available and state.enabled then
			local text = if canClaim
				then "Reset dalam " .. formatCountdown(remaining)
				else "Hadiah berikutnya dalam " .. formatCountdown(remaining)
			countdownLabel.Text = text
		else
			countdownLabel.Text = ""
		end
	end

	local function updateTicking()
		if tickRunning then
			return
		end
		tickRunning = true
		task.spawn(function()
			while panel.Visible do
				render()
				task.wait(1)
			end
			tickRunning = false
		end)
	end

	local function open()
		if not PhaseController.IsLobby() then
			return
		end
		panel.Visible = true
		UIState.set("panel", PANEL)
		toggle.BackgroundColor3 = UIKit.COLOR_ACCENT_SOFT
		render()
		DailyRewardController.Request()
		updateTicking()
	end

	local function close()
		panel.Visible = false
		toggle.BackgroundColor3 = UIKit.COLOR_CARD
		if UIState.get("panel") == PANEL then
			UIState.set("panel", nil)
		end
	end

	closeButton.MouseButton1Click:Connect(close)
	toggle.MouseButton1Click:Connect(function()
		if not PhaseController.IsLobby() then
			return
		end
		if panel.Visible then
			close()
		else
			open()
		end
	end)

	claimButton.MouseButton1Click:Connect(function()
		local state = payload
		if not state or not state.available or not state.enabled or not state.claimable then
			return
		end
		if not DailyRewardController.Claim() then
			return
		end
		message = ""
		render()
	end)

	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= PANEL and panel.Visible then
			close()
		end
	end)

	local autoOpenedDay: number? = nil
	local function applyPayload(nextPayload: DailyRewardMath.Payload)
		payload = nextPayload
		-- Auto-show once per WIB day when a claim is waiting (lobby only; the button also hides outside it).
		if
			PhaseController.IsLobby()
			and nextPayload.available
			and nextPayload.enabled
			and nextPayload.claimable
			and autoOpenedDay ~= nextPayload.dayKey
		then
			autoOpenedDay = nextPayload.dayKey
			if not panel.Visible then
				open()
			end
		end
		render()
	end
	DailyRewardController.Changed:Connect(applyPayload)

	local function updateLobby()
		local inLobby = PhaseController.IsLobby()
		toggle.Visible = inLobby
		if not inLobby then
			if panel.Visible then
				close()
			end
		elseif payload then
			applyPayload(payload :: DailyRewardMath.Payload)
		end
	end
	PhaseController.SessionChanged:Connect(updateLobby)
	updateLobby()

	DailyRewardController.Result:Connect(function(result: DailyRewardMath.ResultPayload)
		if result.ok then
			local parts: { string } = {}
			if result.coins and result.coins > 0 then
				table.insert(parts, `+{result.coins} Coins`)
			end
			if result.xp and result.xp > 0 then
				table.insert(parts, `+{result.xp} XP`)
			end
			local rewardText = table.concat(parts, " dan ")
			setMessage(
				if rewardText ~= ""
					then "Klaim berhasil: " .. rewardText .. "!"
					else "Klaim berhasil!",
				true
			)
		else
			local code = tostring(result.code)
			setMessage(RESULT_TEXT[code] or `Klaim gagal ({code}).`, false)
			if code == "AlreadyClaimed" then
				DailyRewardController.Request()
			end
		end
		if panel.Visible then
			render()
		end
	end)

	-- Initial snapshot comes from DailyRewardController.Start; in case it arrived first (boot order),
	-- read the current one too (this still auto-opens once for a claimable day).
	local initial = DailyRewardController.Get()
	if initial then
		applyPayload(initial)
	end
end

return DailyRewardUI
