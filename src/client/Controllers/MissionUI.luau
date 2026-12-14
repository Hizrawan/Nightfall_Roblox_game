--!strict
-- MissionUI (L5): the mission board as a button + panel (GDD Phase 2 Bab 9: stations may be plain UI buttons,
-- and mobile has no physical board). Lists the daily and weekly missions with a progress bar, a Claim button
-- for finished ones and a Swap button (one per day) for unfinished dailies. Display and requests only:
-- the server owns progress, rewards and the reroll rule (MissionService); this file never computes them.
-- The missions arrive inside ProgressionUpdated (ProgressionController), the answers in MissionResult.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MissionConfig = require(ReplicatedStorage.Shared.MissionConfig)
local MissionMath = require(ReplicatedStorage.Shared.MissionMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local ProgressionController = require(script.Parent.ProgressionController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local SETTINGS = MissionConfig.Settings
local COLOR_DONE = Color3.fromRGB(70, 170, 110)
local COLOR_OFF = Color3.fromRGB(90, 96, 110)
local CARD_HEIGHT = 84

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

	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "MissionUI", ResetOnSpawn = false },
		Players.LocalPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)

	local toggle = UIKit.make("TextButton", {
		Position = UDim2.fromOffset(140, 100),
		Size = UDim2.fromOffset(120, UIKit.touchHeight(44, gui)),
		BackgroundColor3 = UIKit.COLOR_ACCENT,
		TextColor3 = UIKit.COLOR_TEXT,
		TextSize = 16,
		Font = Enum.Font.GothamMedium,
		Text = "Misi",
	}, gui)
	local dot = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -4, 0, 4),
		Size = UDim2.fromOffset(12, 12),
		BackgroundColor3 = UIKit.COLOR_DANGER,
		Visible = false,
	}, toggle)
	UIKit.make("UICorner", { CornerRadius = UDim.new(1, 0) }, dot)

	local panel = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(12, 160),
		Size = UDim2.fromOffset(330, 400),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
		Visible = false,
	}, gui)
	UIKit.make(
		"UIListLayout",
		{ Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder },
		panel
	)
	UIKit.make("UIPadding", {
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 6),
		PaddingLeft = UDim.new(0, 6),
		PaddingRight = UDim.new(0, 6),
	}, panel)

	local toast = UIKit.makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -150),
		Size = UDim2.fromOffset(340, 40),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.15,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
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
		return UIKit.makeLabel(text, panel, {
			Size = UDim2.new(1, 0, 0, 26),
			Font = Enum.Font.GothamBold,
			LayoutOrder = order(),
		})
	end

	local function addCard(scope: string, mission: any, def: any, state: any)
		local done = mission.progress >= mission.target
		local card = UIKit.make("Frame", {
			Size = UDim2.new(1, 0, 0, CARD_HEIGHT),
			BackgroundColor3 = UIKit.COLOR_CARD,
			LayoutOrder = order(),
		}, panel)
		local carried = mission.period ~= 0
			and mission.period < (if scope == "Daily" then state.dayKey else state.weekKey)
		UIKit.makeLabel(`{def.Name}{if carried then " (periode lalu)" else ""}`, card, {
			Position = UDim2.fromOffset(8, 4),
			Size = UDim2.new(1, -16, 0, 20),
			Font = Enum.Font.GothamBold,
		})
		UIKit.makeLabel(`{def.Text}  |  +{def.Coins} Coins`, card, {
			Position = UDim2.fromOffset(8, 24),
			Size = UDim2.new(1, -16, 0, 18),
			TextColor3 = UIKit.COLOR_MUTED,
		})
		local bar = UIKit.make("Frame", {
			Position = UDim2.fromOffset(8, 48),
			Size = UDim2.new(1, -130, 0, 14),
			BackgroundColor3 = UIKit.COLOR_PANEL,
		}, card)
		UIKit.make("Frame", {
			Size = UDim2.fromScale(
				math.clamp(mission.progress / math.max(1, mission.target), 0, 1),
				1
			),
			BackgroundColor3 = if done then COLOR_DONE else UIKit.COLOR_ACCENT,
		}, bar)
		UIKit.makeLabel(`{mission.progress}/{mission.target}`, card, {
			Position = UDim2.fromOffset(8, 64),
			Size = UDim2.new(1, -130, 0, 16),
			TextColor3 = UIKit.COLOR_MUTED,
		})

		local height = UIKit.touchHeight(34, gui)
		local button = UIKit.make("TextButton", {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -8, 0, 44),
			Size = UDim2.fromOffset(108, math.min(height, CARD_HEIGHT - 48)),
			TextColor3 = UIKit.COLOR_TEXT,
			TextSize = 15,
			Font = Enum.Font.GothamMedium,
			AutoButtonColor = true,
		}, card)
		if mission.claimed then
			button.Text = "Diklaim"
			button.BackgroundColor3 = COLOR_OFF
			button.AutoButtonColor = false
		elseif done then
			button.Text = "Klaim"
			button.BackgroundColor3 = COLOR_DONE
			button.Activated:Connect(function()
				button.Active = false
				claimRemote:FireServer(scope, mission.missionId)
			end)
		elseif scope == "Daily" and not carried and state.rerollUsedDay ~= state.dayKey then
			button.Text = "Ganti (1x)"
			button.BackgroundColor3 = UIKit.COLOR_ACCENT
			button.Activated:Connect(function()
				button.Active = false
				rerollRemote:FireServer(mission.missionId)
			end)
		else
			button.Text = "Berjalan"
			button.BackgroundColor3 = COLOR_OFF
			button.AutoButtonColor = false
		end
	end

	local function render()
		for _, child in panel:GetChildren() do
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
				panel,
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
