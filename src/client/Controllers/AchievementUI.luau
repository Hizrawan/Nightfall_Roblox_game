--!strict
-- AchievementUI (L4): the badge panel. Every badge is a card with its medal, what to do, a tip, how far you are and what it
-- pays. A new badge also shows a short announcement, in the lobby and during a match. Display only: AchievementService
-- decides and pays; it sends the counters for the progress bars (BadgeProgress).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local LIST = require(ReplicatedStorage.Shared.AchievementConfig)
local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local LeaderboardMath = require(ReplicatedStorage.Shared.LeaderboardMath)
local Locale = require(ReplicatedStorage.Shared.Locale)
local BadgeInfo = require(script.Parent.BadgeInfo)
local BadgeNews = require(script.Parent.BadgeNews)
local PanelKit = require(script.Parent.PanelKit)
local PhaseController = require(script.Parent.PhaseController)
local ProgressionController = require(script.Parent.ProgressionController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local PANEL = "Achievements"
local CARD_H = 158
local POP_SECONDS = 4.5

local AchievementUI = {}

function AchievementUI.Start()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = UIKit.make("ScreenGui", {
		Name = "AchievementUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9,
	}, playerGui)
	UIKit.applyScale(gui)
	local toggle = UIKit.menuButton(gui, Locale.get("menu.badge"), "Badge")
	BadgeNews.watch(toggle)

	local closePanel: () -> () = function() end
	local panel = UIKit.stationPanel(gui, {
		Name = "Panel",
		Width = 0.7,
		Height = 0.92,
		MaxW = 900,
		MaxH = 720,
		MinW = 340,
		MinH = 420,
		OnClose = function()
			closePanel()
		end,
	})
	closePanel = function()
		panel.Visible = false
	end
	UIKit.flourishTitle(panel, Locale.get("menu.badge"), {
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -72, 0, 32),
	})
	PanelKit.text(panel, Locale.get("badge.ui.intro"), {
		Position = UDim2.fromOffset(8, 36),
		Size = UDim2.new(1, -16, 0, 20),
		TextColor3 = UIKit.COLOR_MUTED,
		TextSize = 15,
		TextWrapped = false,
	})
	local _, setTotal = PanelKit.bar(panel, {
		Position = UDim2.fromOffset(8, 60),
		Size = UDim2.new(1, -16, 0, 22),
	})
	local list = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(4, 90),
		Size = UDim2.new(1, -8, 1, -94),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 6,
	}, panel)
	local grid = UIKit.make("UIGridLayout", {
		CellPadding = UDim2.fromOffset(8, 8),
		CellSize = UDim2.new(0.5, -10, 0, CARD_H),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, list)
	UIKit.make("UIPadding", {
		PaddingTop = UDim.new(0, 3),
		PaddingLeft = UDim.new(0, 3),
		PaddingBottom = UDim.new(0, 3),
	}, list)

	type Card = {
		frame: any,
		stroke: any,
		view: any,
		name: any,
		bar: any,
		set: (number, string, Color3?) -> (),
		once: any,
		done: any,
		new: any,
	}
	local cards: { [string]: Card } = {}
	for order, def in LIST do
		local frame = UIKit.make("Frame", {
			Name = def.Id,
			LayoutOrder = order,
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
		}, list)
		UIKit.corner(frame, 14)
		local stroke = UIKit.stroke(frame, UIKit.COLOR_EDGE, 1.5, 0.4)
		local view = PanelKit.icon(frame, "IconBadge" .. def.Id, {
			Position = UDim2.fromOffset(4, 8),
			Size = UDim2.fromOffset(118, 142),
		})
		local name = PanelKit.text(frame, Locale.get(`badge.{def.Id}.name`), {
			Position = UDim2.fromOffset(126, 8),
			Size = UDim2.new(1, -136, 0, 22),
			Font = UIKit.FONT_DISPLAY,
			TextSize = 19,
			TextWrapped = false,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		PanelKit.text(frame, Locale.format(`badge.{def.Id}.text`, def.Goal), {
			Position = UDim2.fromOffset(126, 30),
			Size = UDim2.new(1, -136, 0, 36),
			Font = UIKit.FONT_STRONG,
			TextSize = 15,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		PanelKit.text(frame, Locale.get(`badge.{def.Id}.tip`), {
			Position = UDim2.fromOffset(126, 66),
			Size = UDim2.new(1, -136, 0, 32),
			TextColor3 = UIKit.COLOR_MUTED,
			TextSize = 13,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		local bar, set = PanelKit.bar(frame, {
			Position = UDim2.fromOffset(126, 101),
			Size = UDim2.new(1, -138, 0, 18),
		})
		local onceKey = if BadgeInfo.comingSoon(def) then "badge.ui.soon" else "badge.ui.oneMatch"
		local once = PanelKit.text(frame, Locale.get(onceKey), {
			Position = UDim2.fromOffset(126, 100),
			Size = UDim2.new(1, -138, 0, 20),
			Font = UIKit.FONT_STRONG,
			TextColor3 = UIKit.COLOR_ARCANE,
			TextSize = 13,
			TextWrapped = false,
		})
		local rewards = UIKit.make("Frame", {
			Position = UDim2.fromOffset(126, 125),
			Size = UDim2.new(1, -132, 0, 26),
			BackgroundTransparency = 1,
			ClipsDescendants = true,
		}, frame)
		UIKit.hList(rewards, 6)
		PanelKit.chip(rewards, `+{def.Coins} Coins`, UIKit.COLOR_GOLD, true, { LayoutOrder = 1 })
		local extra = CosmeticConfig.AchievementRewards[def.Id]
		local item = if extra then CosmeticConfig.ById[extra] else nil
		if item then
			PanelKit.chip(
				rewards,
				`{Locale.get("cos.cat." .. item.Category)}: {Locale.get("cosmetic." .. item.Id)}`,
				UIKit.COLOR_VIOLET,
				false,
				{ LayoutOrder = 2, TextSize = 13 }
			)
		end
		local done = PanelKit.text(frame, Locale.get("badge.ui.done"), {
			Position = UDim2.fromOffset(126, 100),
			Size = UDim2.new(1, -138, 0, 20),
			Font = UIKit.FONT_STRONG,
			TextColor3 = UIKit.COLOR_SUCCESS,
			TextSize = 14,
			TextWrapped = false,
		})
		local new = PanelKit.text(frame, Locale.get("badge.ui.newTag"), {
			Position = UDim2.fromOffset(10, 8),
			Size = UDim2.fromOffset(52, 22),
			BackgroundTransparency = 0,
			BackgroundColor3 = UIKit.COLOR_DANGER,
			Font = UIKit.FONT_STRONG,
			TextSize = 13,
			TextXAlignment = Enum.TextXAlignment.Center,
			Visible = false,
			ZIndex = 5,
		})
		UIKit.corner(new, UIKit.RADIUS_PILL)
		cards[def.Id] = {
			new = new,
			frame = frame,
			stroke = stroke,
			view = view,
			name = name,
			bar = bar,
			set = set,
			once = once,
			done = done,
		}
	end

	-- ------------------------------------------------------------ announcement
	local popGui = UIKit.make("ScreenGui", {
		Name = "BadgePopup",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 13,
	}, playerGui)
	UIKit.applyScale(popGui)
	local pop = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, -140),
		Size = UDim2.fromOffset(380, 104),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BorderSizePixel = 0,
		Visible = false,
	}, popGui)
	UIKit.gilded(pop, 14)
	local popView = PanelKit.icon(pop, "IconBadgeFirstNight", {
		Position = UDim2.fromOffset(6, 4),
		Size = UDim2.fromOffset(96, 96),
	})
	PanelKit.text(pop, Locale.get("badge.ui.new"), {
		Position = UDim2.fromOffset(108, 10),
		Size = UDim2.new(1, -118, 0, 18),
		Font = UIKit.FONT_STRONG,
		TextColor3 = UIKit.COLOR_MUTED,
		TextSize = 14,
	})
	local popName = PanelKit.text(pop, "", {
		Position = UDim2.fromOffset(108, 28),
		Size = UDim2.new(1, -118, 0, 28),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextSize = 24,
		TextWrapped = false,
	})
	local popCoins =
		PanelKit.chip(pop, "", UIKit.COLOR_GOLD, true, { Position = UDim2.fromOffset(108, 64) })
	local queue: { string } = {}
	local popping = false
	local function announce(id: string)
		table.insert(queue, id)
		if popping then
			return
		end
		popping = true
		task.spawn(function()
			local info = TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			while #queue > 0 do
				local now = table.remove(queue, 1) :: string
				for _, def in LIST do
					if def.Id == now then
						PanelKit.show(popView, "IconBadge" .. now)
						popName.Text = Locale.get(`badge.{now}.name`)
						popCoins.Text = `+{def.Coins} Coins`
						pop.Position = UDim2.new(0.5, 0, 0, -140)
						pop.Visible = true
						TweenService:Create(pop, info, { Position = UDim2.new(0.5, 0, 0, 96) })
							:Play()
						task.wait(POP_SECONDS)
						TweenService:Create(pop, info, { Position = UDim2.new(0.5, 0, 0, -140) })
							:Play()
						task.wait(0.4)
						pop.Visible = false
					end
				end
			end
			popping = false
		end)
	end

	-- ------------------------------------------------------------ content
	local known: { [string]: boolean }? = nil -- badges already seen on this visit

	local function render()
		local payload: any = ProgressionController.Get()
		local data = if payload and payload.available then payload.progression else nil
		local earned: { [string]: any } = if data then data.achievements else {}
		local count, coins, all = 0, 0, 0
		for _, def in LIST do
			local got = earned[def.Id] ~= nil -- id -> the time it was earned
			local card = cards[def.Id]
			all += def.Coins
			if got then
				count += 1
				coins += def.Coins
			end
			PanelKit.light(card.view, got)
			card.frame.BackgroundColor3 = if got
				then UIKit.COLOR_GOLD:Lerp(UIKit.COLOR_PANEL_DEEP, 0.86)
				else UIKit.COLOR_CARD
			card.stroke.Color = if got then UIKit.COLOR_GOLD else UIKit.COLOR_EDGE
			card.stroke.Transparency = if got then 0.1 else 0.4
			card.name.TextColor3 = if got then UIKit.COLOR_GOLD_BRIGHT else UIKit.COLOR_TEXT
			local have, goal, oneMatch = BadgeInfo.progress(def)
			card.done.Visible = got
			card.bar.Visible = not got and have ~= nil
			card.once.Visible = not got and have == nil
			if have then
				card.set(have / goal, BadgeInfo.text(def, have, goal, oneMatch), UIKit.COLOR_ARCANE)
			end
		end
		setTotal(
			count / #LIST,
			Locale.format(
				"badge.ui.total",
				count,
				#LIST,
				LeaderboardMath.GroupDigits(coins),
				LeaderboardMath.GroupDigits(all)
			)
		)
	end

	local function layout()
		local narrow = gui.AbsoluteSize.X < gui.AbsoluteSize.Y * 1.05
		panel.Size = if narrow then UDim2.fromScale(0.95, 0.9) else UDim2.fromScale(0.7, 0.92)
		grid.CellSize = if narrow
			then UDim2.new(1, -12, 0, CARD_H)
			else UDim2.new(0.5, -10, 0, CARD_H)
	end
	layout()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)

	toggle.Activated:Connect(function()
		UIState.set("panel", if panel.Visible then nil else PANEL)
	end)
	UIState.track(PANEL, panel)
	UIState.Changed:Connect(function(key: string, value: any)
		if key ~= "panel" then
			return
		end
		local open = value == PANEL and PhaseController.IsLobby()
		if open and not panel.Visible then
			panel.Visible = true
			for id, card in cards do
				card.new.Visible = BadgeNews.isNew(id) -- stays while the panel is open
			end
			render()
			BadgeNews.markSeen()
			BadgeInfo.request()
		elseif not open then
			panel.Visible = false
		end
	end)
	PhaseController.SessionChanged:Connect(function()
		if not PhaseController.IsLobby() then
			panel.Visible = false
		end
	end)
	BadgeInfo.Changed:Connect(function()
		if panel.Visible then
			render()
		end
	end)
	local function onProgression(payload: any)
		if payload and payload.available and payload.progression then
			local before = known
			local now: { [string]: boolean } = {}
			for id in payload.progression.achievements do
				now[id] = true
				if before and not before[id] then
					announce(id)
				end
			end
			known = now
		end
		if panel.Visible then
			render()
		end
	end
	ProgressionController.Changed:Connect(onProgression)
	onProgression(ProgressionController.Get())
end

return AchievementUI
