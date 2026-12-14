--!strict
-- LeaderboardUI (L6): the leaderboards as a button + panel with one tab per board (GDD Phase 2 Bab 7.2; also
-- opened by the lobby Leaderboard Wall prompt, StationId "LeaderboardWall"). Display and requests only: the server
-- owns the lists (LeaderboardService), this file just asks for a board and prints the answer. The panel asks for the
-- selected board when it opens, when a tab is picked and every REFRESH_SECONDS while it stays open; the server
-- answers from its cache, so this costs no DataStore calls.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LeaderboardConfig = require(ReplicatedStorage.Shared.LeaderboardConfig)
local LeaderboardMath = require(ReplicatedStorage.Shared.LeaderboardMath)
local MissionConfig = require(ReplicatedStorage.Shared.MissionConfig)
local MissionMath = require(ReplicatedStorage.Shared.MissionMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local PANEL = "Leaderboard"
local REFRESH_SECONDS = 30
local MAX_ROWS = 50
local ROW_HEIGHT = 28
local COLOR_ME = Color3.fromRGB(70, 110, 170)
local COLOR_OFF = Color3.fromRGB(60, 66, 80)

local LeaderboardUI = {}

function LeaderboardUI.Start()
	local requestRemote = Remotes.get("LeaderboardRequest")
	local dataRemote = Remotes.get("LeaderboardData")
	local localPlayer = Players.LocalPlayer

	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "LeaderboardUI", ResetOnSpawn = false },
		localPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)

	local toggle = UIKit.make("TextButton", {
		Position = UDim2.fromOffset(268, 100),
		Size = UDim2.fromOffset(120, UIKit.touchHeight(44, gui)),
		BackgroundColor3 = UIKit.COLOR_ACCENT,
		TextColor3 = UIKit.COLOR_TEXT,
		TextSize = 16,
		Font = Enum.Font.GothamMedium,
		Text = "Papan",
	}, gui)

	local panel = UIKit.make("Frame", {
		Position = UDim2.fromOffset(12, 160),
		Size = UDim2.fromOffset(360, 440),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		Visible = false,
	}, gui)

	-- Tabs: one button per board, scrolling sideways.
	local tabs = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(6, 6),
		Size = UDim2.new(1, -12, 0, UIKit.touchHeight(40, gui) + 8),
		BackgroundTransparency = 1,
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = 4,
	}, panel)
	UIKit.make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, tabs)
	local tabsHeight = UIKit.touchHeight(40, gui) + 8

	local title = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(10, tabsHeight + 10),
		Size = UDim2.new(1, -20, 0, 24),
		Font = Enum.Font.GothamBold,
	})
	local hint = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(10, tabsHeight + 36),
		Size = UDim2.new(1, -20, 0, 18),
		TextColor3 = UIKit.COLOR_MUTED,
	})

	local list = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(6, tabsHeight + 60),
		Size = UDim2.new(1, -12, 1, -(tabsHeight + 60 + 58)),
		BackgroundTransparency = 1,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
	}, panel)
	UIKit.make(
		"UIListLayout",
		{ Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder },
		list
	)

	local mineLabel = UIKit.makeLabel("", panel, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 10, 1, -30),
		Size = UDim2.new(1, -20, 0, 24),
		Font = Enum.Font.GothamMedium,
	})
	local footer = UIKit.makeLabel("", panel, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 10, 1, -6),
		Size = UDim2.new(1, -20, 0, 18),
		TextColor3 = UIKit.COLOR_MUTED,
	})

	local selected = LeaderboardConfig.Boards[1].Id
	local tabButtons: { [string]: any } = {}
	local rowPool: { { frame: any, rank: any, name: any, value: any } } = {}

	local function row(index: number)
		local existing = rowPool[index]
		if existing then
			return existing
		end
		local frame = UIKit.make("Frame", {
			Size = UDim2.new(1, -8, 0, ROW_HEIGHT),
			BackgroundColor3 = COLOR_OFF,
			BackgroundTransparency = 0.6,
			LayoutOrder = index,
			Visible = false,
		}, list)
		local rank = UIKit.makeLabel("", frame, {
			Position = UDim2.fromOffset(6, 0),
			Size = UDim2.fromOffset(34, ROW_HEIGHT),
		})
		local name = UIKit.makeLabel("", frame, {
			Position = UDim2.fromOffset(42, 0),
			Size = UDim2.new(1, -142, 1, 0),
		})
		local value = UIKit.makeLabel("", frame, {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -6, 0, 0),
			Size = UDim2.fromOffset(92, ROW_HEIGHT),
			TextXAlignment = Enum.TextXAlignment.Right,
			Font = Enum.Font.GothamMedium,
		})
		local made = { frame = frame, rank = rank, name = name, value = value }
		rowPool[index] = made
		return made
	end

	local function setTabColors()
		for id, button in tabButtons do
			button.BackgroundColor3 = if id == selected then UIKit.COLOR_ACCENT else COLOR_OFF
		end
	end

	local function render(payload: any)
		local def = LeaderboardConfig.ById[selected]
		if not def then
			return
		end
		title.Text = def.Title
		hint.Text = def.Hint
		local rows = if type(payload) == "table" and type(payload.rows) == "table"
			then payload.rows
			else {}
		local available = type(payload) == "table" and payload.available == true
		local meId = localPlayer.UserId
		local shown = math.min(#rows, MAX_ROWS)
		for index = 1, math.max(shown, #rowPool) do
			local entry = row(index)
			local data = rows[index]
			if index <= shown and type(data) == "table" then
				local isMe = data.userId == meId
				if not isMe and type(data.memberIds) == "table" then
					isMe = table.find(data.memberIds, meId) ~= nil
				end
				entry.frame.Visible = true
				entry.frame.BackgroundColor3 = if isMe then COLOR_ME else COLOR_OFF
				entry.frame.BackgroundTransparency = if isMe then 0.2 else 0.6
				entry.rank.Text = tostring(data.rank)
				local name = tostring(data.name)
				if type(data.members) == "table" and #data.members > 0 then
					name ..= ` ({table.concat(data.members, ", ")})`
				end
				entry.name.Text = name
				entry.value.Text = LeaderboardMath.FormatValue(def.Unit, data.value)
			else
				entry.frame.Visible = false
			end
		end

		local mine = if type(payload) == "table" then payload.mine else nil
		if type(mine) == "table" and type(mine.rank) == "number" then
			mineLabel.Text = `Kamu: peringkat {mine.rank}`
				.. if type(mine.value) == "number"
					then ` · {LeaderboardMath.FormatValue(def.Unit, mine.value)}`
					else ""
		elseif type(mine) == "table" and type(mine.value) == "number" then
			mineLabel.Text = `Kamu: di luar {MAX_ROWS} besar · {LeaderboardMath.FormatValue(
				def.Unit,
				mine.value
			)}`
		else
			mineLabel.Text = "Kamu: belum masuk papan"
		end

		if not available then
			footer.Text = "Papan belum tersedia, coba lagi sebentar."
		elseif shown == 0 then
			footer.Text = "Belum ada data."
		elseif def.Kind == "Weekly" then
			footer.Text = `Reset dalam {UIKit.formatClock(
				MissionMath.SecondsToWeekReset(os.time(), MissionConfig.Settings.UtcOffsetHours)
			)}`
		elseif type(payload.updatedAt) == "number" and payload.updatedAt > 0 then
			local age = math.max(0, os.time() - payload.updatedAt)
			footer.Text = `Diperbarui {math.floor(age / 60)} menit lalu`
		else
			footer.Text = ""
		end
	end

	local function request()
		requestRemote:FireServer(selected)
	end

	local function select(id: string)
		selected = id
		setTabColors()
		title.Text = LeaderboardConfig.ById[id].Title
		hint.Text = LeaderboardConfig.ById[id].Hint
		mineLabel.Text = ""
		footer.Text = "Memuat..."
		for _, entry in rowPool do
			entry.frame.Visible = false
		end
		request()
	end

	for index, board in LeaderboardConfig.Boards do
		local button = UIKit.make("TextButton", {
			Size = UDim2.fromOffset(112, UIKit.touchHeight(40, gui)),
			BackgroundColor3 = COLOR_OFF,
			TextColor3 = UIKit.COLOR_TEXT,
			TextSize = 14,
			TextWrapped = true,
			Font = Enum.Font.GothamMedium,
			Text = board.Title,
			LayoutOrder = index,
		}, tabs)
		tabButtons[board.Id] = button
		button.Activated:Connect(function()
			select(board.Id)
		end)
	end
	setTabColors()

	local function open()
		panel.Visible = true
		UIState.set("panel", PANEL)
		select(selected)
	end

	toggle.Activated:Connect(function()
		if panel.Visible then
			panel.Visible = false
		else
			open()
		end
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		local station = prompt.Parent
		if
			player == localPlayer
			and station
			and station:GetAttribute("StationId") == "LeaderboardWall"
		then
			open()
		end
	end)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= PANEL then
			panel.Visible = false
		end
	end)

	dataRemote.OnClientEvent:Connect(function(payload: any)
		-- Ignore answers for a tab that is no longer selected.
		if type(payload) == "table" and payload.boardId == selected then
			render(payload)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(REFRESH_SECONDS)
			if panel.Visible then
				request()
			end
		end
	end)
end

return LeaderboardUI
