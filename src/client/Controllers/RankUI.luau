--!strict
-- RankUI: "what is my rank, how do I get higher, what do I get for it". Own crest and XP on top, the six tiers as a road,
-- then two short lists: ways to earn XP and what the chosen tier gives. Opened by the Rank button, by the crest in the
-- top-left corner (UIState panel = "Rank"). Display only; every number comes from ProgressionConfig.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ClassConfig = require(ReplicatedStorage.Shared.ClassConfig)
local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local LeaderboardMath = require(ReplicatedStorage.Shared.LeaderboardMath)
local Locale = require(ReplicatedStorage.Shared.Locale)
local CONFIG = require(ReplicatedStorage.Shared.ProgressionConfig)
local RankMath = require(ReplicatedStorage.Shared.RankMath)
local LobbyTravel = require(script.Parent.LobbyTravel)
local PanelKit = require(script.Parent.PanelKit)
local PhaseController = require(script.Parent.PhaseController)
local ProgressionController = require(script.Parent.ProgressionController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local PANEL = "Rank"
local COLORS: { [string]: Color3 } = {
	Castaway = Color3.fromRGB(214, 164, 108),
	Scavenger = Color3.fromRGB(230, 150, 90),
	Forager = Color3.fromRGB(116, 206, 104),
	Raider = Color3.fromRGB(236, 92, 88),
	Warden = Color3.fromRGB(128, 188, 255),
	Apex = Color3.fromRGB(198, 132, 255),
}
-- What pays XP, best first: { ProgressionConfig.Xp key, picture }.
local SOURCES = {
	{ "Flee", "IconBadgeEscapist" },
	{ "CTF", "ClaimFlag" },
	{ "Session", "IconMission" },
	{ "Night", "IconBadgeFirstNight" },
	{ "Defeat", "IconTierRaider" },
	{ "BaseClaim", "Foundation" },
	{ "Craft", "Workbench" },
	{ "Monster", "AlphaFang" },
}

local RankUI = {}

function RankUI.Start()
	local gui = UIKit.make("ScreenGui", {
		Name = "RankUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9,
	}, Players.LocalPlayer:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)
	local toggle = UIKit.menuButton(gui, Locale.get("menu.rank"), "Rank")

	local closePanel: () -> () = function() end
	local panel = UIKit.stationPanel(gui, {
		Name = "Panel",
		Width = 0.7,
		Height = 0.92,
		MaxW = 900,
		MaxH = 640,
		MinW = 340,
		MinH = 420,
		OnClose = function()
			closePanel()
		end,
	})
	UIKit.flourishTitle(panel, Locale.get("rank.title"), {
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -72, 0, 32),
	})
	local body = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(2, 40),
		Size = UDim2.new(1, -4, 1, -42),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 6,
	}, panel)
	UIKit.vList(body, 10)

	-- ------------------------------------------------------------ own rank
	local hero = UIKit.make("Frame", {
		LayoutOrder = 1,
		Size = UDim2.new(1, -8, 0, 128),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, body)
	UIKit.corner(hero, 14)
	local heroStroke = UIKit.stroke(hero, UIKit.COLOR_GOLD, 1.5, 0.3)
	PanelKit.glow(hero, UIKit.COLOR_GOLD, UDim2.new(0, 74, 0.5, 0), 150)
	local heroCrest = PanelKit.icon(hero, "IconTierCastaway", {
		Position = UDim2.fromOffset(8, 0),
		Size = UDim2.fromOffset(132, 128),
		ZIndex = 2,
	})
	local heroName = PanelKit.text(hero, "", {
		Position = UDim2.fromOffset(152, 10),
		Size = UDim2.new(1, -280, 0, 32),
		Font = UIKit.FONT_DISPLAY,
		TextSize = 28,
		TextWrapped = false,
	})
	local heroLevel = PanelKit.chip(hero, "", UIKit.COLOR_GOLD, false, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 14),
		Size = UDim2.fromOffset(0, 28),
		TextSize = 16,
	})
	local _, setXp = PanelKit.bar(hero, {
		Position = UDim2.fromOffset(152, 50),
		Size = UDim2.new(1, -168, 0, 24),
	})
	local heroNext = PanelKit.text(hero, "", {
		Position = UDim2.fromOffset(152, 78),
		Size = UDim2.new(1, -168, 0, 42),
		TextSize = 16,
		TextColor3 = UIKit.COLOR_MUTED,
		RichText = true,
		TextYAlignment = Enum.TextYAlignment.Top,
	})

	-- ------------------------------------------------------------ the road of tiers
	local road = UIKit.make("Frame", {
		LayoutOrder = 2,
		Size = UDim2.new(1, -8, 0, 132),
		BackgroundTransparency = 1,
	}, body)
	local count = #CONFIG.Tiers
	local rail = UIKit.make("Frame", {
		Position = UDim2.new(0.5 / count, 0, 0, 44),
		Size = UDim2.new(1 - 1 / count, 0, 0, 6),
		BackgroundColor3 = UIKit.COLOR_OFF,
		BorderSizePixel = 0,
		ZIndex = 0,
	}, road)
	UIKit.corner(rail, 3)
	local railFill = UIKit.make("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = UIKit.COLOR_GOLD,
		BorderSizePixel = 0,
		ZIndex = 0,
	}, rail)
	UIKit.corner(railFill, 3)

	type Stop = { button: any, stroke: any, view: any, name: any, level: any }
	local stops: { Stop } = {}
	local chosen = 0 -- index of the tier whose rewards are shown; 0 = follow the player
	local render: () -> () = function() end
	for index, tier in CONFIG.Tiers do
		local button = UIKit.make("TextButton", {
			Text = "",
			AutoButtonColor = false,
			Position = UDim2.new((index - 1) / count, 3, 0, 0),
			Size = UDim2.new(1 / count, -6, 1, 0),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
		}, road)
		UIKit.corner(button, 12)
		local stroke = UIKit.stroke(button, COLORS[tier.Name], 1.5, 0.7)
		local view = PanelKit.icon(button, "IconTier" .. tier.Name, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, -10),
			Size = UDim2.fromOffset(110, 110),
			ZIndex = 2,
		})
		local name = PanelKit.text(button, tier.Name, {
			Position = UDim2.fromOffset(0, 88),
			Size = UDim2.new(1, 0, 0, 20),
			Font = UIKit.FONT_TITLE,
			TextSize = 15,
			TextWrapped = false,
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		local level = PanelKit.text(button, "", {
			Position = UDim2.fromOffset(0, 107),
			Size = UDim2.new(1, 0, 0, 18),
			Font = UIKit.FONT_STRONG,
			TextSize = 13,
			TextWrapped = false,
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		button.Activated:Connect(function()
			chosen = index
			render()
		end)
		stops[index] = { button = button, stroke = stroke, view = view, name = name, level = level }
	end

	-- ------------------------------------------------------------ two lists
	local function section(order: number, title: string): (any, any)
		local card = UIKit.make("Frame", {
			LayoutOrder = order,
			Size = UDim2.new(0.5, -5, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
			BackgroundTransparency = 0.2,
			BorderSizePixel = 0,
		}, nil)
		UIKit.corner(card, 12)
		UIKit.pad(card, 10)
		UIKit.vList(card, 4, { HorizontalAlignment = Enum.HorizontalAlignment.Left })
		local label = PanelKit.text(card, title, {
			Size = UDim2.new(1, 0, 0, 24),
			Font = UIKit.FONT_DISPLAY,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			TextSize = 18,
			TextWrapped = false,
		})
		return card, label
	end
	local lists = UIKit.make("Frame", {
		LayoutOrder = 3,
		Size = UDim2.new(1, -8, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, body)
	local listLayout = UIKit.hList(lists, 10, { VerticalAlignment = Enum.VerticalAlignment.Top })
	local ways = section(1, Locale.get("rank.ways"))
	ways.Parent = lists
	local gains, gainsTitle = section(2, "")
	gains.Parent = lists

	local function row(
		parent: any,
		order: number,
		icon: string,
		text: string,
		value: string,
		color: Color3
	)
		local line = UIKit.make("Frame", {
			Name = "Row",
			LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, 38),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
		}, parent)
		UIKit.corner(line, 8)
		if icon == "Coins" then
			PanelKit.coin(
				line,
				{ Position = UDim2.new(0, 11, 0.5, 0), Size = UDim2.fromOffset(18, 18) }
			)
		else
			PanelKit.icon(line, icon, {
				Position = UDim2.fromOffset(4, 3),
				Size = UDim2.fromOffset(32, 32),
			})
		end
		PanelKit.text(line, text, {
			Position = UDim2.fromOffset(44, 0),
			Size = UDim2.new(1, -140, 1, 0),
			TextSize = 15,
		})
		PanelKit.text(line, value, {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -10, 0, 0),
			Size = UDim2.new(0, 90, 1, 0),
			Font = UIKit.FONT_STRONG,
			TextColor3 = color,
			TextSize = 15,
			TextXAlignment = Enum.TextXAlignment.Right,
		})
		return line
	end
	for order, source in SOURCES do
		row(
			ways,
			order,
			source[2],
			Locale.get("rank.way." .. source[1]),
			`+{(CONFIG.Xp :: { [string]: number })[source[1]]} XP`,
			UIKit.COLOR_ARCANE
		)
	end
	local board = PanelKit.button(body, {
		LayoutOrder = 4,
		Size = UDim2.new(1, -8, 0, UIKit.touchHeight(42, gui)),
		Text = Locale.get("rank.boards"),
	})
	PanelKit.style(board, "plain")
	board.Activated:Connect(function()
		LobbyTravel.open("Leaderboard", "Leaderboard")
	end)

	local shownGains = 0
	render = function()
		if not panel.Visible then
			return
		end
		local payload = ProgressionController.Get()
		local data = if payload and payload.available then payload.progression else nil
		local xp = if data then data.xp else 0
		local level, into, need = RankMath.FromXp(xp, CONFIG)
		local mine = 1
		for index, tier in CONFIG.Tiers do
			if level >= tier.Level then
				mine = index
			end
		end
		local tier = CONFIG.Tiers[mine]
		local color = COLORS[tier.Name]
		PanelKit.show(heroCrest, "IconTier" .. tier.Name)
		heroName.Text = tier.Name
		heroName.TextColor3 = color
		heroStroke.Color = color
		for _, child in hero:GetChildren() do
			if child.Name == "Glow" then
				(child :: any).BackgroundColor3 = color
			end
		end
		heroLevel.Text = Locale.format("rank.level", level)
		setXp(
			if need > 0 then into / need else 1,
			if need > 0
				then `{LeaderboardMath.GroupDigits(into)} / {LeaderboardMath.GroupDigits(need)} XP`
				else "MAX",
			color
		)
		local nextTier = CONFIG.Tiers[mine + 1]
		if nextTier then
			heroNext.Text = Locale.format("rank.next", need - into, level + 1)
				.. "\n"
				.. Locale.format("rank.nextTier", nextTier.Name, nextTier.Level - level)
		elseif need > 0 then
			heroNext.Text = Locale.format("rank.next", need - into, level + 1)
		else
			heroNext.Text = Locale.get("rank.max")
		end

		local from, to = tier.Level, if nextTier then nextTier.Level else tier.Level + 1
		local part = if nextTier then (level - from) / (to - from) else 0
		railFill.Size = UDim2.fromScale(math.clamp((mine - 1 + part) / (count - 1), 0, 1), 1)
		local show = if chosen > 0 then chosen else math.min(mine + 1, count)
		for index, stop in stops do
			local at = CONFIG.Tiers[index]
			local reached = index <= mine
			PanelKit.light(stop.view, reached)
			stop.button.BackgroundColor3 = COLORS[at.Name]:Lerp(
				UIKit.COLOR_PANEL_DEEP,
				if index == mine then 0.7 elseif index == show then 0.82 else 0.92
			)
			stop.stroke.Transparency = if index == mine or index == show then 0 else 0.75
			stop.stroke.Thickness = if index == mine then 2.5 else 1.5
			stop.stroke.Color = if index == show and index ~= mine
				then UIKit.COLOR_GOLD_BRIGHT
				else COLORS[at.Name]
			stop.name.TextColor3 = if reached then COLORS[at.Name] else UIKit.COLOR_MUTED
			stop.level.Text = if index == mine
				then Locale.get("rank.here")
				else Locale.format("rank.level", at.Level)
			stop.level.TextColor3 = if index == mine
				then UIKit.COLOR_GOLD_BRIGHT
				else UIKit.COLOR_MUTED
		end

		if shownGains ~= show then
			shownGains = show
			local at = CONFIG.Tiers[show]
			local last = if CONFIG.Tiers[show + 1]
				then CONFIG.Tiers[show + 1].Level - 1
				else CONFIG.MaxLevel
			gainsTitle.Text = Locale.format("rank.gains", at.Name)
			for _, child in gains:GetChildren() do
				if child.Name == "Row" then
					child:Destroy()
				end
			end
			local order = 1
			local function gain(icon: string, text: string, value: string)
				row(gains, order, icon, text, value, UIKit.COLOR_GOLD)
				order += 1
			end
			gain("Coins", Locale.get("rank.gain.level"), `+{CONFIG.LevelCoins} Coins`)
			if show > 1 then
				gain(
					"IconTier" .. at.Name,
					Locale.format("rank.gain.tier", at.Level),
					`+{CONFIG.TierBonusCoins} Coins`
				)
			end
			for _, reward in CosmeticConfig.RankRewards do
				if reward.Level >= at.Level and reward.Level <= last then
					local item = CosmeticConfig.ById[reward.Item]
					gain(
						"IconLocker",
						`{Locale.get("cos.cat." .. item.Category)}: {Locale.get(
							"cosmetic." .. item.Id
						)}`,
						Locale.format("rank.level", reward.Level)
					)
				end
			end
			for index = 2, ClassConfig.MaxLevel do
				local needed = ClassConfig.Classes[ClassConfig.Order[1]].Levels[index].RequiredRank
				if needed >= at.Level and needed <= last then
					gain(
						"IconClass",
						Locale.format("rank.gain.class", index),
						Locale.format("rank.level", needed)
					)
				end
			end
		end
	end

	local function layout()
		local narrow = gui.AbsoluteSize.X < gui.AbsoluteSize.Y * 1.05
		panel.Size = if narrow then UDim2.fromScale(0.95, 0.9) else UDim2.fromScale(0.7, 0.92)
		listLayout.FillDirection = if narrow
			then Enum.FillDirection.Vertical
			else Enum.FillDirection.Horizontal
		for _, card in { ways, gains } do
			card.Size = if narrow then UDim2.new(1, 0, 0, 0) else UDim2.new(0.5, -5, 0, 0)
		end
	end
	layout()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)

	closePanel = function()
		panel.Visible = false
	end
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
			chosen = 0
			panel.Visible = true
			render()
		elseif not open then
			panel.Visible = false
		end
	end)
	PhaseController.SessionChanged:Connect(function()
		if not PhaseController.IsLobby() then
			panel.Visible = false
		end
	end)
	ProgressionController.Changed:Connect(render)
end

return RankUI
