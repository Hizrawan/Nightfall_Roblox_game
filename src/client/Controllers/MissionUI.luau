--!strict
-- MissionUI (L5): the mission board as a button + centered panel (GDD Phase 2 Bab 9: stations may be
-- plain UI buttons, and mobile has no physical board). Lists the daily and weekly missions with a
-- progress bar, a Claim pill for finished ones and a Swap pill (one per day) for unfinished
-- dailies. Display and requests only: the server owns progress, rewards and the reroll rule
-- (MissionService); this file never computes them. The missions arrive inside ProgressionUpdated
-- (ProgressionController), the answers in MissionResult.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MissionConfig = require(ReplicatedStorage.Shared.MissionConfig)
local MissionMath = require(ReplicatedStorage.Shared.MissionMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Locale = require(ReplicatedStorage.Shared.Locale)
local ProgressionController = require(script.Parent.ProgressionController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local SETTINGS = MissionConfig.Settings
local COLOR_DONE = UIKit.COLOR_SUCCESS
local COLOR_OFF = UIKit.COLOR_OFF
local COLOR_ARCANE_DEEP = UIKit.COLOR_ARCANE_DEEP
local CARD_HEIGHT = 92

local MESSAGES: { [string]: string } = {
	Claimed = "Hadiah diklaim.",
	Rerolled = "Misi diganti.",
	NotReady = "Misi belum selesai.",
	NoReroll = "Jatah ganti misi hari ini sudah dipakai.",
	NoCandidate = "Tidak ada misi pengganti.",
	Unavailable = "Data belum siap, coba lagi sebentar.",
	UnknownMission = "Misi tidak dikenal.",
	Invalid = "Permintaan tidak valid.",
}

local MissionUI = {}

function MissionUI.Start()
	local claimRemote = Remotes.get("MissionClaim")
	local rerollRemote = Remotes.get("MissionReroll")
	local resultRemote = Remotes.get("MissionResult")

	local gui = UIKit.make("ScreenGui", {
		Name = "MissionUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9, -- above the HUD/menu buttons, below the lobby modal (10)
	}, Players.LocalPlayer:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)

	local toggle = UIKit.menuButton(gui, Locale.get("menu.mission"), "left", 1, 0)
	toggle.ZIndex = 10
	local dot = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -4, 0, 4),
		Size = UDim2.fromOffset(12, 12),
		BackgroundColor3 = UIKit.COLOR_DANGER,
		Visible = false,
		ZIndex = 2,
	}, toggle)
	UIKit.corner(dot, UDim.new(1, 0))
	UIKit.stroke(dot, UIKit.COLOR_GOLD_BRIGHT, 1, 0.2)

	local closePanel: () -> () = function() end
	local panel = UIKit.stationPanel(gui, {
		Name = "Panel",
		Width = 0.62,
		Height = 0.88,
		MaxW = 820,
		MaxH = 720,
		MinW = 320,
		MinH = 340,
		OnClose = function()
			closePanel()
		end,
	})
	closePanel = function()
		panel.Visible = false
	end

	UIKit.flourishTitle(panel, Locale.get("menu.mission"), {
		Position = UDim2.fromOffset(36, 2),
		Size = UDim2.new(1, -72, 0, 32),
	})

	local list = UIKit.make("ScrollingFrame", {
		Name = "List",
		Position = UDim2.fromOffset(4, 38),
		Size = UDim2.new(1, -8, 1, -44),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 6,
	}, panel)
	UIKit.make(
		"UIListLayout",
		{ Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder },
		list
	)
	UIKit.make("UIPadding", { PaddingTop = UDim.new(0, 4) }, list)

	local toast = UIKit.makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -150),
		Size = UDim2.fromOffset(340, 40),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		Font = UIKit.FONT_MEDIUM,
		TextSize = 14,
		TextColor3 = UIKit.COLOR_TEXT,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		ZIndex = 12,
	})
	UIKit.corner(toast, UIKit.RADIUS_PILL)
	UIKit.stroke(toast, UIKit.COLOR_TRIM, 1, 0.2)
	local toastToken = 0
	local function say(text: string)
		toastToken += 1
		local token = toastToken
		toast.Text = text
		toast.Visible = true
		task.delay(3, function()
			if token == toastToken then
				toast.Visible = false
			end
		end)
	end

	local dayLabel: any = nil
	local weekLabel: any = nil
	local nextOrder = 0
	local function order(): number
		nextOrder += 1
		return nextOrder
	end

	local function header(text: string): any
		return UIKit.makeLabel(string.upper(text), list, {
			Size = UDim2.new(1, 0, 0, 30),
			Font = UIKit.FONT_DISPLAY,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			TextSize = 20,
			TextXAlignment = Enum.TextXAlignment.Left,
			LayoutOrder = order(),
		})
	end

	local function addCard(scope: string, mission: any, def: any, state: any)
		local done = mission.progress >= mission.target
		local card = UIKit.make("Frame", {
			Size = UDim2.new(1, 0, 0, CARD_HEIGHT),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			LayoutOrder = order(),
		}, list)
		UIKit.corner(card, UIKit.RADIUS_MD)
		UIKit.stroke(
			card,
			if done and not mission.claimed then UIKit.COLOR_GOLD else UIKit.COLOR_EDGE,
			1.2,
			0.35
		)
		UIKit.glassBody(card)
		UIKit.corner(card, UIKit.RADIUS_MD)

		local carried = mission.period ~= 0
			and mission.period < (if scope == "Daily" then state.dayKey else state.weekKey)
		UIKit.makeLabel(`{def.Name}{if carried then " (periode lalu)" else ""}`, card, {
			Position = UDim2.fromOffset(12, 6),
			Size = UDim2.new(1, -150, 0, 24),
			Font = UIKit.FONT_TITLE,
			TextSize = 18,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		})
		UIKit.makeLabel(`{def.Text}  |  +{def.Coins} Coins`, card, {
			Position = UDim2.fromOffset(12, 30),
			Size = UDim2.new(1, -150, 0, 18),
			TextSize = 13,
			TextColor3 = UIKit.COLOR_MUTED,
		})

		local barBack = UIKit.make("Frame", {
			Position = UDim2.fromOffset(12, 54),
			Size = UDim2.new(1, -160, 0, 12),
			BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
			BorderSizePixel = 0,
		}, card)
		UIKit.corner(barBack, UIKit.RADIUS_PILL)
		local ratio = math.clamp(mission.progress / math.max(1, mission.target), 0, 1)
		local fill = UIKit.make("Frame", {
			Size = UDim2.fromScale(ratio, 1),
			BackgroundColor3 = if done then COLOR_DONE else UIKit.COLOR_ARCANE,
			BorderSizePixel = 0,
		}, barBack)
		UIKit.corner(fill, UIKit.RADIUS_PILL)

		UIKit.makeLabel(`{mission.progress}/{mission.target}`, card, {
			Position = UDim2.fromOffset(12, 70),
			Size = UDim2.new(1, -150, 0, 16),
			Font = UIKit.FONT_STRONG,
			TextSize = 12,
			TextColor3 = if done then COLOR_DONE else UIKit.COLOR_MUTED,
		})

		local height = UIKit.touchHeight(34, gui)
		local button = UIKit.make("TextButton", {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.fromOffset(120, height),
			BorderSizePixel = 0,
			TextColor3 = UIKit.COLOR_TEXT,
			TextSize = 14,
			Font = UIKit.FONT_STRONG,
			AutoButtonColor = false,
			Text = "",
		}, card)
		UIKit.corner(button, UIKit.RADIUS_PILL)
		if mission.claimed then
			button.Text = "DIKLAIM"
			button.BackgroundColor3 = COLOR_OFF
			button.TextColor3 = UIKit.COLOR_MUTED
		elseif done then
			button.Text = "KLAIM"
			button.BackgroundColor3 = Color3.new(1, 1, 1)
			button.TextColor3 = UIKit.COLOR_TEXT_DARK
			UIKit.goldGradient(button, 90)
			UIKit.stroke(button, UIKit.COLOR_GOLD_BRIGHT, 1.2, 0.15)
			UIKit.hover(button, UIKit.COLOR_GOLD, UIKit.COLOR_GOLD_BRIGHT, UIKit.COLOR_GOLD_DEEP)
			button.Activated:Connect(function()
				button.Active = false
				claimRemote:FireServer(scope, mission.missionId)
			end)
		elseif scope == "Daily" and not carried and state.rerollUsedDay ~= state.dayKey then
			button.Text = "GANTI (1x)"
			button.BackgroundColor3 = COLOR_ARCANE_DEEP
			button.TextColor3 = Color3.fromRGB(232, 244, 255)
			UIKit.stroke(button, UIKit.COLOR_ARCANE, 1, 0.45)
			UIKit.hover(
				button,
				COLOR_ARCANE_DEEP,
				Color3.fromRGB(48, 98, 168),
				Color3.fromRGB(26, 60, 108)
			)
			button.Activated:Connect(function()
				button.Active = false
				rerollRemote:FireServer(mission.missionId)
			end)
		else
			button.Text = "BERJALAN"
			button.BackgroundColor3 = COLOR_OFF
			button.TextColor3 = UIKit.COLOR_MUTED
		end
	end

	local function render()
		for _, child in list:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		nextOrder = 0
		dayLabel, weekLabel = nil, nil
		local payload: any = ProgressionController.Get()
		local data = if payload and payload.available then payload.progression else nil
		if not data then
			UIKit.makeLabel(
				"Data misi belum tersedia.",
				list,
				{ Size = UDim2.new(1, 0, 0, 30), LayoutOrder = order() }
			)
			dot.Visible = false
			return
		end
		local state = data.missions
		local claimable = false
		dayLabel = header("Misi Harian")
		for _, mission in state.daily do
			local def = MissionConfig.ById[mission.missionId]
			if def then
				addCard("Daily", mission, def, state)
				claimable = claimable
					or (not mission.claimed and mission.progress >= mission.target)
			end
		end
		weekLabel = header("Misi Mingguan")
		for _, mission in state.weekly do
			local def = MissionConfig.ById[mission.missionId]
			if def then
				addCard("Weekly", mission, def, state)
				claimable = claimable
					or (not mission.claimed and mission.progress >= mission.target)
			end
		end
		dot.Visible = claimable
	end

	-- "5 hari 03:12" / "07:45" (hours:minutes) until a reset
	local function clock(seconds: number): string
		local total = math.max(0, math.floor(seconds))
		local days = total // 86400
		local rest = total - days * 86400
		local text = string.format("%02d:%02d", rest // 3600, (rest % 3600) // 60)
		return if days > 0 then `{days} hari {text}` else text
	end
	local function tick()
		if dayLabel then
			local now = os.time()
			dayLabel.Text = `Misi Harian  (reset {clock(
				MissionMath.SecondsToDayReset(now, SETTINGS.UtcOffsetHours)
			)})`
			weekLabel.Text = `Misi Mingguan  (reset {clock(
				MissionMath.SecondsToWeekReset(now, SETTINGS.UtcOffsetHours)
			)})`
		end
	end

	toggle.Activated:Connect(function()
		panel.Visible = not panel.Visible
		if panel.Visible then
			UIState.set("panel", "Missions")
			tick()
		end
	end)
	-- The lobby Mission Board (a part tagged LobbyStation with StationId "MissionBoard", see LobbyBuilder) opens the panel.
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		local station = prompt.Parent
		if
			player == Players.LocalPlayer
			and station
			and station:GetAttribute("StationId") == "MissionBoard"
		then
			panel.Visible = true
			UIState.set("panel", "Missions")
			tick()
		end
	end)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= "Missions" then
			panel.Visible = false
		end
	end)

	ProgressionController.Changed:Connect(function()
		render()
		tick()
	end)
	resultRemote.OnClientEvent:Connect(function(result: any)
		if type(result) ~= "table" then
			return
		end
		local def = if type(result.missionId) == "string"
			then MissionConfig.ById[result.missionId]
			else nil
		local name = if def then def.Name else "misi"
		if result.code == "Completed" then
			say(`Misi selesai: {name}. Buka panel Misi untuk klaim.`)
		elseif result.code == "Claimed" then
			say(`+{result.coins or 0} Coins ({name})`)
		else
			say(MESSAGES[result.code] or "Gagal.")
		end
		render() -- also re-enables a button that was pressed
		tick()
	end)

	render()
	task.spawn(function()
		while gui.Parent do
			task.wait(1)
			if panel.Visible then
				tick()
			end
		end
	end)
end

return MissionUI
