--!strict
-- ProfileUI: the "Profil" panel (menu button, left column row 2). One screen over the data the
-- player already receives: coins / level / XP (ProgressionController), the equipped title and the
-- owned cosmetics (CosmeticController), the achievement badges (progression.achievements against
-- AchievementConfig) and the daily-login streak (DailyRewardController). Display only: it never
-- changes a value, and the asset/title sections hand over to the Locker panel (UIState panel =
-- "Locker", optionally pre-selecting a tab through UIState "lockerTab").

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AchievementConfig = require(ReplicatedStorage.Shared.AchievementConfig)
local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local CosmeticController = require(script.Parent.CosmeticController)
local CosmeticArt = require(script.Parent.CosmeticArt)
local DailyRewardController = require(script.Parent.DailyRewardController)
local ClassConfig = require(ReplicatedStorage.Shared.ClassConfig)
local ProgressionConfig = require(ReplicatedStorage.Shared.ProgressionConfig)
local RankMath = require(ReplicatedStorage.Shared.RankMath)
local LeaderboardMath = require(ReplicatedStorage.Shared.LeaderboardMath)
local Locale = require(ReplicatedStorage.Shared.Locale)
local BadgeInfo = require(script.Parent.BadgeInfo)
local BadgeNews = require(script.Parent.BadgeNews)
local ClassController = require(script.Parent.ClassController)
local LobbyTravel = require(script.Parent.LobbyTravel)
local PanelKit = require(script.Parent.PanelKit)
local PhaseController = require(script.Parent.PhaseController)
local ProgressionController = require(script.Parent.ProgressionController)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local PANEL = "Profile"

local ProfileUI = {}

function ProfileUI.Start()
	local localPlayer = Players.LocalPlayer

	local gui = UIKit.make("ScreenGui", {
		Name = "ProfileUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9, -- above the HUD/menu buttons, below the lobby modal (10)
	}, localPlayer:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)

	local toggle = UIKit.menuButton(gui, Locale.get("menu.profile"), "Profile")
	BadgeNews.watch(toggle)

	local compact = false
	local panel = UIKit.make("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.44, 0.8),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.make(
		"UISizeConstraint",
		{ MaxSize = Vector2.new(560, 680), MinSize = Vector2.new(300, 360) },
		panel
	)
	UIKit.panelChrome(panel, 12)

	UIKit.flourishTitle(panel, Locale.get("menu.profile"), {
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -70, 0, 32),
	})

	local list = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(4, 46),
		Size = UDim2.new(1, -8, 1, -58),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 6,
	}, panel)
	UIKit.make("UIListLayout", {
		Padding = UDim.new(0, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, list)

	local isOpen = false
	local dailyResult = ""

	local function openLocker(tab: string?)
		-- LockerUI reads "lockerTab" when it opens; setting the panel also closes this one.
		if tab then
			UIState.set("lockerTab", tab)
		end
		LobbyTravel.open("Locker", "Locker")
	end

	local function makeSection(order: number, title: string): any
		local section = UIKit.make("Frame", {
			Size = UDim2.new(1, -6, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
			BackgroundTransparency = 0.35,
			BorderSizePixel = 0,
			LayoutOrder = order,
		}, list)
		UIKit.corner(section, UIKit.RADIUS_MD)
		UIKit.pad(section, 10)
		UIKit.vList(section, 4, { HorizontalAlignment = Enum.HorizontalAlignment.Left })
		UIKit.heading(section, title, {
			Size = UDim2.new(1, 0, 0, 22),
			LayoutOrder = 0,
		})
		return section
	end

	local function addLine(parent: any, text: string, order: number, color: Color3?, size: number?)
		local label = UIKit.makeLabel(text, parent, {
			Size = UDim2.new(1, 0, 0, size or 18),
			AutomaticSize = Enum.AutomaticSize.Y,
			TextColor3 = color or UIKit.COLOR_TEXT,
			LayoutOrder = order,
		})
		UIKit.make("UITextSizeConstraint", { MaxTextSize = 16, MinTextSize = 9 }, label)
		return label
	end

	local function addAction(parent: any, text: string, order: number, onClick: () -> ())
		local button = UIKit.make("TextButton", {
			Text = text,
			Font = UIKit.FONT_TITLE,
			TextSize = 16,
			TextColor3 = UIKit.COLOR_TEXT_DARK,
			BackgroundColor3 = UIKit.COLOR_GOLD,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Size = UDim2.new(1, 0, 0, 36),
			LayoutOrder = order,
		}, parent)
		UIKit.corner(button, UIKit.RADIUS_MD)
		button.Activated:Connect(onClick)
		return button
	end

	local function clearRows()
		for _, child in list:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
	end

	local function itemName(itemId: string?): string?
		if not itemId then
			return nil
		end
		local item = CosmeticConfig.ById[itemId]
		return if item then CosmeticArt.name(item) else itemId
	end

	local function render()
		clearRows()
		local progPayload = ProgressionController.Get()
		local prog = if progPayload and progPayload.available then progPayload.progression else nil

		-- Header: who am I (display name is local-only presentation).
		local header = makeSection(0, localPlayer.DisplayName)
		addLine(header, `@{localPlayer.Name}`, 1, UIKit.COLOR_MUTED, 15)
		if not prog then
			addLine(header, Locale.get("profile.noData"), 2, UIKit.COLOR_MUTED, 15)
		end

		-- Rank and class: a picture, a name and one line each; the button opens the full panel.
		local function pictureSection(
			order: number,
			title: string,
			icon: string,
			name: string,
			line: string,
			color: Color3,
			action: string,
			run: () -> ()
		): any
			local section = makeSection(order, title)
			local body = UIKit.make("Frame", {
				LayoutOrder = 1,
				Size = UDim2.new(1, 0, 0, 78),
				BackgroundTransparency = 1,
			}, section)
			PanelKit.icon(body, icon, {
				Position = UDim2.fromOffset(-6, -6),
				Size = UDim2.fromOffset(90, 90),
			})
			PanelKit.text(body, name, {
				Position = UDim2.fromOffset(92, 6),
				Size = UDim2.new(1, -94, 0, 26),
				Font = UIKit.FONT_DISPLAY,
				TextColor3 = color,
				TextSize = 22,
				TextWrapped = false,
			})
			PanelKit.text(body, line, {
				Position = UDim2.fromOffset(92, 32),
				Size = UDim2.new(1, -94, 0, 40),
				TextColor3 = UIKit.COLOR_MUTED,
				TextSize = 15,
				TextYAlignment = Enum.TextYAlignment.Top,
			})
			addAction(section, action, 3, run)
			return section, body
		end
		if prog then
			local level, into, need = RankMath.FromXp(prog.xp, ProgressionConfig)
			local tier = RankMath.Tier(level, ProgressionConfig.Tiers)
			local _, body = pictureSection(
				1,
				Locale.get("menu.rank"),
				"IconTier" .. tier,
				tier,
				Locale.format("rank.level", level),
				UIKit.COLOR_GOLD_BRIGHT,
				Locale.get("profile.openRank"),
				function()
					LobbyTravel.open("Rank", "Rank")
				end
			)
			local _, set = PanelKit.bar(body, {
				Position = UDim2.fromOffset(92, 56),
				Size = UDim2.new(1, -96, 0, 18),
			})
			set(
				if need > 0 then into / need else 1,
				if need > 0 then `{into} / {need} XP` else "MAX"
			)
		end
		local class = ClassController.Get()
		local active = class.activeClass
		local def = if active then ClassConfig.Classes[active] else nil
		if active and def then
			pictureSection(
				2,
				Locale.get("menu.class"),
				"IconClass" .. active,
				`{def.Name} · {Locale.format("rank.level", class.classes[active] or 1)}`,
				Locale.get(`class.{active}.tag`),
				UIKit.COLOR_GOLD_BRIGHT,
				Locale.get("profile.openClass"),
				function()
					LobbyTravel.open("Class", "Class")
				end
			)
		else
			local none = makeSection(2, Locale.get("menu.class"))
			addLine(none, Locale.get("class.ui.firstFree"), 1, UIKit.COLOR_MUTED, 15)
			addAction(none, Locale.get("class.ui.title"), 2, function()
				LobbyTravel.open("Class", "Class")
			end)
		end

		-- Uang: the Coins balance.
		local money = makeSection(4, Locale.get("profile.money"))
		if prog then
			addLine(
				money,
				`{LeaderboardMath.GroupDigits(prog.coins)} Coins`,
				1,
				UIKit.COLOR_GOLD_BRIGHT,
				24
			)
			addLine(money, Locale.get("profile.moneyHint"), 2, UIKit.COLOR_MUTED, 14)
		else
			addLine(money, Locale.get("profile.noMoney"), 1, UIKit.COLOR_MUTED, 15)
		end

		-- Gelar yang dipakai: the equipped Nametag title; changing it happens in the Locker.
		local cosPayload = CosmeticController.Get()
		local cosmetics = if cosPayload and cosPayload.available then cosPayload.cosmetics else nil
		local title = makeSection(5, Locale.get("profile.title"))
		local equippedTitle = if cosmetics then itemName(cosmetics.loadout.nametag) else nil
		if equippedTitle then
			addLine(title, equippedTitle, 1, UIKit.COLOR_GOLD_BRIGHT, 20)
		else
			addLine(title, Locale.get("profile.noTitle"), 1, UIKit.COLOR_MUTED, 15)
		end
		addAction(title, Locale.get("profile.changeTitle"), 2, function()
			openLocker("Nametag")
		end)

		-- Badge: every achievement, owned ones lit up.
		local badges = makeSection(3, Locale.get("profile.badges"))
		local ownedCount = 0
		local owned: { [string]: boolean } = {}
		if prog then
			for id in prog.achievements do
				owned[id] = true
			end
		end
		local defById: { [string]: any } = {}
		for _, def in AchievementConfig do
			defById[def.Id] = def
		end
		for id in owned do
			if defById[id] then
				ownedCount += 1
			end
		end
		addLine(
			badges,
			Locale.format("profile.badgeCount", ownedCount, #AchievementConfig),
			1,
			UIKit.COLOR_GOLD,
			16
		)
		local medals = UIKit.make("Frame", {
			LayoutOrder = 2,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
		}, badges)
		UIKit.make("UIGridLayout", {
			CellSize = UDim2.new(1 / 8, -4, 0, 62),
			CellPadding = UDim2.fromOffset(4, 4),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}, medals)
		for order, def in AchievementConfig do
			local medal = PanelKit.icon(medals, "IconBadge" .. def.Id, { LayoutOrder = order })
			PanelKit.light(medal, owned[def.Id] == true)
			BadgeNews.dot(medal).Visible = BadgeNews.isNew(def.Id)
			local touch = UIKit.make("TextButton", {
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Text = "",
				ZIndex = 8,
			}, medal)
			BadgeInfo.attach(touch, def.Id, function()
				LobbyTravel.open("Achievements", "Badge")
			end)
		end
		addAction(badges, Locale.get("profile.openBadges"), 3, function()
			LobbyTravel.open("Achievements", "Badge")
		end)

		-- Streak: the daily login reward streak, with a claim shortcut while today is claimable.
		local streakSection = makeSection(6, Locale.get("profile.streak"))
		local daily = DailyRewardController.Get()
		if daily then
			addLine(
				streakSection,
				Locale.format("daily.days", daily.days),
				1,
				UIKit.COLOR_GOLD_BRIGHT,
				18
			)
			if daily.claimable then
				addLine(streakSection, Locale.get("profile.ready"), 2, UIKit.COLOR_TEXT, 15)
				addAction(streakSection, Locale.get("profile.claim"), 3, function()
					DailyRewardController.Claim()
				end)
			else
				addLine(
					streakSection,
					Locale.format(
						"profile.next",
						Locale.duration(DailyRewardController.SecondsToReset())
					),
					2,
					UIKit.COLOR_MUTED,
					15
				)
			end
		elseif prog then
			addLine(
				streakSection,
				Locale.format("daily.days", prog.dailyReward.total),
				1,
				UIKit.COLOR_TEXT,
				16
			)
		else
			addLine(streakSection, Locale.get("profile.noStreak"), 1, UIKit.COLOR_MUTED, 15)
		end
		if dailyResult ~= "" then
			addLine(streakSection, dailyResult, 9, UIKit.COLOR_MUTED, 14)
		end

		-- Aset saya: owned cosmetics per category + what is equipped. The button opens the Locker.
		local assets = makeSection(7, Locale.get("profile.assets"))
		if cosmetics then
			local ownedPerCategory: { [string]: number } =
				{ Skin = 0, Nametag = 0, Effect = 0, Emote = 0 }
			for _, item in CosmeticConfig.Items do
				if CosmeticController.Owns(item.Id) then
					ownedPerCategory[item.Category] = (ownedPerCategory[item.Category] or 0) + 1
				end
			end
			addLine(
				assets,
				Locale.format(
					"profile.skin",
					itemName(cosmetics.loadout.skin) or Locale.get("cos.default"),
					ownedPerCategory.Skin
				),
				1,
				UIKit.COLOR_TEXT,
				15
			)
			addLine(
				assets,
				Locale.format(
					"profile.effect",
					itemName(cosmetics.loadout.effect) or Locale.get("cos.none"),
					ownedPerCategory.Effect
				),
				2,
				UIKit.COLOR_TEXT,
				15
			)
			addLine(
				assets,
				Locale.format(
					"profile.emotes",
					#cosmetics.loadout.emotes,
					CosmeticConfig.MaxEmotes,
					ownedPerCategory.Emote
				),
				3,
				UIKit.COLOR_TEXT,
				15
			)
			addLine(assets, Locale.get("profile.assetHint"), 4, UIKit.COLOR_MUTED, 14)
		else
			addLine(assets, Locale.get("profile.noAssets"), 1, UIKit.COLOR_MUTED, 15)
		end
		addAction(assets, Locale.get("profile.openLocker"), 9, function()
			openLocker(nil)
		end)
	end

	local function updateCompact()
		local size = gui.AbsoluteSize
		local nowCompact = size.X < size.Y * 1.05
		if nowCompact == compact then
			return
		end
		compact = nowCompact
		panel.Size = if compact then UDim2.fromScale(0.94, 0.9) else UDim2.fromScale(0.44, 0.8)
	end

	local function open()
		if isOpen or not PhaseController.IsLobby() then
			return
		end
		updateCompact()
		isOpen = true
		panel.Visible = true
		UIState.set("panel", PANEL)
		dailyResult = ""
		render()
		-- Fresh snapshots (all three are plain display requests, rate limited server-side).
		Remotes.get("RequestProgression"):FireServer()
		Remotes.get("RequestCosmetics"):FireServer()
		DailyRewardController.Request()
	end

	local function close()
		if not isOpen then
			return
		end
		isOpen = false
		panel.Visible = false
	end

	local closeButton = UIKit.closeButton(panel, close)
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, -10, 0, 8)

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
	UIState.track(PANEL, panel)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= PANEL and isOpen then
			close()
		end
	end)
	local function updateLobby()
		local inLobby = PhaseController.IsLobby()
		if not inLobby then
			close()
		end
	end
	PhaseController.SessionChanged:Connect(updateLobby)
	updateLobby()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		updateCompact()
	end)
	ProgressionController.Changed:Connect(function()
		if isOpen then
			render()
		end
	end)
	ClassController.Changed:Connect(function()
		if isOpen then
			render()
		end
	end)
	BadgeNews.Changed:Connect(function()
		if isOpen then
			render()
		end
	end)
	CosmeticController.Changed:Connect(function()
		if isOpen then
			render()
		end
	end)
	DailyRewardController.Changed:Connect(function()
		if isOpen then
			render()
		end
	end)
	DailyRewardController.Result:Connect(function(result: any)
		dailyResult = if type(result) == "table" and result.ok == true
			then Locale.get("profile.claimed")
			else Locale.get("profile.claimFailed")
		if isOpen then
			render()
		end
	end)
end

return ProfileUI
