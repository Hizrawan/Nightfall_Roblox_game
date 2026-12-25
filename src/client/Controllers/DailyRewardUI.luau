--!strict
-- DailyRewardUI (L13 / GDD Phase 3 P3-14): the daily login reward panel (art reference 3).
-- "HADIAH HARIAN" gold serif crest panel with a 7-day card track, progress bar and one gold
-- claim button. Display and requests only: the server re-checks the WIB day and the payment on
-- every claim, and closing / reopening the panel never claims or loses anything.
-- Opened by the "Hadiah" menu button and automatically on the first lobby visit of a WIB day (while a claim is waiting). After
-- that automatic visit the missions of the day open by themselves. On top: the days in a row and the next 7-day bonus.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DailyRewardConfig = require(ReplicatedStorage.Shared.DailyRewardConfig)
local DailyRewardMath = require(ReplicatedStorage.Shared.DailyRewardMath)
local Locale = require(ReplicatedStorage.Shared.Locale)
local DailyRewardController = require(script.Parent.DailyRewardController)
local ItemIcon = require(script.Parent.ItemIcon)
local PanelKit = require(script.Parent.PanelKit)
local PhaseController = require(script.Parent.PhaseController)
local ProgressionController = require(script.Parent.ProgressionController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local PANEL = "DailyReward"
local CARD_W = 80
local CARD_H = 148
local CARD_GAP = 8
local ROW_Y = 134
local BELOW = ROW_Y + 172 -- everything under the cards
local MISSIONS_AFTER_CLAIM = 2.6 -- seconds to see what was paid before the missions open

local COLOR_CLAIMED = Color3.fromRGB(34, 63, 52)
local COLOR_CLAIMED_EDGE = Color3.fromRGB(98, 170, 128)
local COLOR_GRAND = Color3.fromRGB(48, 42, 30)
local COLOR_LOCKED = Color3.fromRGB(20, 31, 38)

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

	local toggle = UIKit.menuButton(gui, Locale.get("menu.daily"), "Daily")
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

	local panel = UIKit.make("Frame", {
		Name = "DailyRewardPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(680, 484),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 2,
	}, gui)
	UIKit.panelChrome(panel, 14)

	local close: () -> ()
	local closeButton = UIKit.closeButton(panel, function()
		close()
	end)
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, 0, 0, 0)
	closeButton.ZIndex = 5

	UIKit.flourishTitle(panel, Locale.get("daily.title"), { Position = UDim2.fromOffset(2, 0) })
	-- [flame]  Streak 8 days in a row            [ 6 days left: +1000 Coins ]
	local banner = UIKit.make("Frame", {
		Position = UDim2.fromOffset(4, 38),
		Size = UDim2.new(1, -8, 0, 84),
		BackgroundColor3 = Color3.fromRGB(58, 30, 24),
		BorderSizePixel = 0,
		ZIndex = 3,
	}, panel)
	UIKit.corner(banner, 14)
	UIKit.stroke(banner, Color3.fromRGB(255, 150, 60), 1.5, 0.35)
	local flame = PanelKit.icon(banner, "IconStreak", {
		Position = UDim2.fromOffset(2, -14),
		Size = UDim2.fromOffset(100, 100),
		ZIndex = 5,
	})
	local streakLabel = PanelKit.text(banner, "", {
		Position = UDim2.fromOffset(104, 8),
		Size = UDim2.new(1, -116, 0, 30),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = Color3.fromRGB(255, 214, 130),
		TextSize = 26,
		TextWrapped = false,
		ZIndex = 5,
	})
	local subtitle = PanelKit.text(banner, "", {
		Position = UDim2.fromOffset(104, 36),
		Size = UDim2.new(1, -116, 0, 18),
		TextSize = 15,
		TextWrapped = false,
		ZIndex = 5,
	})
	local weekBar, setWeek = PanelKit.bar(banner, {
		Position = UDim2.fromOffset(104, 58),
		Size = UDim2.new(1, -118, 0, 16),
		ZIndex = 5,
	})
	for _, piece in weekBar:GetDescendants() do
		if piece:IsA("GuiObject") then
			piece.ZIndex = if piece:IsA("TextLabel") then 7 else 6
		end
	end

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
		icon: any,
		amount1: TextLabel,
		amount2: TextLabel,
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

		local dayLabel = UIKit.makeLabel(Locale.format("daily.day", def.Day), cardFrame, {
			Position = UDim2.new(0, 0, 0, 7),
			Size = UDim2.new(1, 0, 0, 16),
			Font = UIKit.FONT_STRONG,
			TextColor3 = if isGrand then UIKit.COLOR_GOLD_BRIGHT else UIKit.COLOR_GOLD,
			TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextScaled = false,
			ZIndex = 5,
		})

		local icon = ItemIcon.new(cardFrame, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 28),
			Size = UDim2.fromOffset(52, 52),
			ZIndex = 5,
		})

		local lines = amountLines(def)
		local amount1 = UIKit.makeLabel(lines[1] or "", cardFrame, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 84),
			Size = UDim2.new(1, -4, 0, 16),
			Font = UIKit.FONT_STRONG,
			TextColor3 = UIKit.COLOR_TEXT,
			TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextScaled = false,
			ZIndex = 5,
		})
		local amount2 = UIKit.makeLabel(lines[2] or "", cardFrame, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 101),
			Size = UDim2.new(1, -4, 0, 16),
			Font = UIKit.FONT_STRONG,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextScaled = false,
			ZIndex = 5,
			Visible = lines[2] ~= nil,
		})

		local stateLabel = UIKit.makeLabel("", cardFrame, {
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -6),
			Size = UDim2.new(1, -6, 0, 14),
			Font = UIKit.FONT_STRONG,
			TextColor3 = UIKit.COLOR_MUTED,
			TextSize = 13,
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
			icon = icon,
			amount1 = amount1,
			amount2 = amount2,
			stateLabel = stateLabel,
			badge = badge,
		})
	end

	local countdownLabel = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(18, BELOW),
		Size = UDim2.new(1, -36, 0, 18),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = UIKit.FONT_MEDIUM,
		TextColor3 = UIKit.COLOR_MUTED,
		TextSize = 14,
		TextScaled = false,
		ZIndex = 3,
	})
	-- Claim button (gold gradient) and the disabled / claimed footer box.
	local claimButton = UIKit.primaryButton(panel, Locale.get("daily.claimNow"), nil, {
		Position = UDim2.fromOffset(18, BELOW + 28),
		Size = UDim2.new(1, -36, 0, 46),
		TextSize = 20,
		ZIndex = 4,
	})
	local claimedBox = UIKit.make("Frame", {
		Position = UDim2.fromOffset(18, BELOW + 28),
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
		Position = UDim2.new(0.5, 0, 0, BELOW + 82),
		Size = UDim2.new(1, -40, 0, 18),
		Font = UIKit.FONT_MEDIUM,
		TextColor3 = UIKit.COLOR_MUTED,
		TextSize = 14,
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
			subtitle.Text = Locale.get("daily.intro")
			streakLabel.Text = Locale.format("daily.days", 0)
			setWeek(0, "")
			claimButton.Visible = false
			claimedBox.Visible = true
			claimedText.Text = Locale.get("common.loading")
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
				card.amount1.TextTransparency = 0
				card.amount2.TextTransparency = 0
			end
			footer.Text = message
			return
		end

		-- The cards show the real day numbers: 8 to 14 in the second week.
		local weekStart = state.days - state.streak
		local canClaim = state.claimable
		-- Days in a row; today counts once it is claimed.
		local goal, bonus = DailyRewardMath.NextMilestone(state.days, DailyRewardConfig.Milestone)
		local left = goal - state.days
		streakLabel.Text = Locale.format("daily.days", state.days)
		PanelKit.light(flame, state.days > 0)
		subtitle.Text = if not state.available
			then Locale.get("daily.noData")
			elseif canClaim and left == 1 then Locale.format("daily.bonusToday", bonus)
			else Locale.format("daily.bonusIn", left, bonus)
		setWeek(
			1 - left / DailyRewardConfig.Milestone.Every,
			Locale.format("daily.bonusAt", goal),
			Color3.fromRGB(240, 120, 40)
		)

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
				card.dayLabel.Text = Locale.get("daily.today")
				card.dayLabel.TextColor3 = UIKit.COLOR_GOLD_BRIGHT
			elseif isGrand then
				card.dayLabel.Text = Locale.format("daily.day", weekStart + card.day)
				card.dayLabel.TextColor3 = UIKit.COLOR_GOLD_BRIGHT
			else
				card.dayLabel.Text = Locale.format("daily.day", weekStart + card.day)
				card.dayLabel.TextColor3 = if isClaimed
					then COLOR_CLAIMED_EDGE
					else UIKit.COLOR_GOLD
			end

			card.badge.Visible = isClaimed
			if isClaimed then
				card.stateLabel.Text = Locale.get("daily.claimed")
				card.stateLabel.TextColor3 = COLOR_CLAIMED_EDGE
			elseif showToday and state.available and canClaim then
				card.stateLabel.Text = Locale.get("daily.ready")
				card.stateLabel.TextColor3 = UIKit.COLOR_GOLD_BRIGHT
			else
				card.stateLabel.Text = Locale.get("daily.locked")
				card.stateLabel.TextColor3 = UIKit.COLOR_MUTED
			end

			-- Claimed cards fade a little; the icon and labels stay readable.
			card.frame.BackgroundTransparency = if isClaimed then 0.15 else 0
			card.icon.ImageTransparency = if isClaimed or not state.available then 0.4 else 0
			card.amount1.TextTransparency = if state.available
				then (if isClaimed then 0.25 else 0)
				else 0.5
			card.amount2.TextTransparency = if state.available
				then (if isClaimed then 0.25 else 0)
				else 0.5
		end

		local pending = DailyRewardController.IsPending()
		if not state.available then
			claimButton.Visible = false
			claimedBox.Visible = true
			claimedText.Text = Locale.get("daily.noData")
		elseif not state.enabled then
			claimButton.Visible = false
			claimedBox.Visible = true
			claimedText.Text = Locale.get("daily.off")
		elseif canClaim then
			claimButton.Visible = true
			claimedBox.Visible = false
			claimButton.Text = if pending
				then Locale.get("daily.processing")
				else Locale.get("daily.claimNow")
		else
			claimButton.Visible = false
			claimedBox.Visible = true
			claimedText.Text = Locale.get("daily.claimedToday")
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
			footer.Text = ""
			footer.TextColor3 = UIKit.COLOR_MUTED
		end

		-- Countdown line.
		local remaining = DailyRewardController.SecondsToReset()
		if state.available and state.enabled then
			local text = if canClaim
				then Locale.format("daily.resetIn", formatCountdown(remaining))
				else Locale.format("daily.nextIn", formatCountdown(remaining))
			countdownLabel.Text = text
		else
			countdownLabel.Text = ""
		end
	end

	-- The models of the pictures come from the server.
	task.spawn(function()
		for _, card in cards do
			local def = DailyRewardConfig.ByDay[card.day]
			local id = if def.GrandPrize
				then "IconDaily"
				elseif def.Coins then "IconShop"
				else "IconTutorial"
			while not ItemIcon.set(card.icon, id) do
				task.wait(1)
			end
		end
	end)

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

	-- The automatic visit of the day goes on to the missions, once.
	local missionsNext = false
	local function showMissions()
		if not missionsNext then
			return
		end
		missionsNext = false
		local progression = ProgressionController.Get()
		local data = if progression then progression.progression else nil
		-- Not over the beginner guide, and not over a panel the player opened.
		if
			PhaseController.IsLobby()
			and data
			and data.tutorialDone
			and (UIState.get("panel") == nil or UIState.get("panel") == PANEL)
		then
			UIState.set("panel", "Missions")
		end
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

	function close()
		panel.Visible = false
		toggle.BackgroundColor3 = UIKit.COLOR_CARD
		if UIState.get("panel") == PANEL then
			UIState.set("panel", nil)
		end
		showMissions()
	end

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

	UIState.track(PANEL, panel)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= PANEL and panel.Visible then
			if value ~= nil then
				missionsNext = false -- the player went on to another menu
			end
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
			missionsNext = true
			if not panel.Visible then
				open()
			end
		end
		render()
	end
	DailyRewardController.Changed:Connect(applyPayload)

	local function updateLobby()
		local inLobby = PhaseController.IsLobby()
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
			local rewardText = table.concat(parts, Locale.get("daily.and"))
			if missionsNext then
				task.delay(MISSIONS_AFTER_CLAIM, function()
					if panel.Visible then
						showMissions()
					end
				end)
			end
			setMessage(
				if (result.bonus or 0) > 0
					then Locale.format("daily.gotBonus", rewardText, result.bonus, result.days or 0)
					elseif rewardText ~= "" then Locale.format("daily.got", rewardText)
					else Locale.get("daily.gotPlain"),
				true
			)
		else
			local code = tostring(result.code)
			setMessage(Locale.reason("daily.msg.", code), false)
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
