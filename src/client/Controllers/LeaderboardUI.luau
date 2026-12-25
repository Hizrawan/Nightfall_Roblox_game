--!strict
-- LeaderboardUI: the "Papan Legenda" full panel (opened by the Papan button or the prompt on the
-- stone relic's signboard). One tab per board: the monument's boards first in MonumentBoards
-- order, then the remaining tracked boards from LeaderboardConfig; the server owns every number
-- through LeaderboardRequest / LeaderboardData. Display and requests only: the panel just asks
-- for the selected board on open, on tab change and every REFRESH_SECONDS while it stays open.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local LeaderboardConfig = require(ReplicatedStorage.Shared.LeaderboardConfig)
local LeaderboardMath = require(ReplicatedStorage.Shared.LeaderboardMath)
local Locale = require(ReplicatedStorage.Shared.Locale)
local MissionConfig = require(ReplicatedStorage.Shared.MissionConfig)
local MissionMath = require(ReplicatedStorage.Shared.MissionMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local PANEL = "Leaderboard"
local REFRESH_SECONDS = 30
local VISIBLE_ROWS = 10 -- top 10 on screen; outside the top 10 the last slot is replaced by my pinned row
local ROW_HEIGHT = 40
local COLOR_ME = UIKit.COLOR_ACCENT_SOFT
local RANK_COLORS: { [number]: Color3 } = {
	[1] = Color3.fromRGB(245, 205, 118), -- gold
	[2] = Color3.fromRGB(202, 210, 218), -- silver
	[3] = Color3.fromRGB(206, 146, 96), -- bronze
}

local TABS: { any } = {}
do
	local seen: { [string]: boolean } = {}
	for _, id in GameConfig.Leaderboard.MonumentBoards do
		local board = LeaderboardConfig.ById[id]
		if board and not seen[id] then
			seen[id] = true
			table.insert(TABS, board)
		end
	end
	for _, board in LeaderboardConfig.Boards do
		if not seen[board.Id] then
			seen[board.Id] = true
			table.insert(TABS, board)
		end
	end
end

local LeaderboardUI = {}

local function formatAge(updatedAt: number): string
	local minutes = math.max(0, math.floor((os.time() - updatedAt) / 60))
	if minutes < 1 then
		return Locale.get("time.justNow")
	elseif minutes < 60 then
		return Locale.format("time.minAgo", minutes)
	end
	return Locale.format("time.hourAgo", minutes // 60)
end

function LeaderboardUI.Start()
	local requestRemote = Remotes.get("LeaderboardRequest")
	local dataRemote = Remotes.get("LeaderboardData")
	local localPlayer = Players.LocalPlayer

	local gui = UIKit.make("ScreenGui", {
		Name = "LeaderboardUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9, -- above the HUD/menu buttons, below the lobby modal (10)
	}, localPlayer:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)

	local toggle = UIKit.menuButton(gui, Locale.get("menu.leaderboard"), "Leaderboard")

	-- Center panel: readable at a glance, closes with the X, Papan again, or opening another panel.
	local compact = false
	local panel = UIKit.make("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.58, 0.86),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.make(
		"UISizeConstraint",
		{ MaxSize = Vector2.new(760, 700), MinSize = Vector2.new(300, 340) },
		panel
	)
	UIKit.panelChrome(panel, 12)

	local tabHeight = math.max(30, UIKit.touchHeight(30, gui))
	local tabsHeight = (tabHeight + 4) * math.ceil(#TABS / 4) - 4
	local headerHeight = 42
	local infoHeight = 56
	local topList = headerHeight + 4 + tabsHeight + infoHeight + 4

	UIKit.flourishTitle(panel, Locale.get("boards.legend"), {
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -70, 0, 32),
	})

	local tabs = UIKit.make("Frame", {
		Position = UDim2.fromOffset(0, headerHeight),
		Size = UDim2.new(1, 0, 0, tabsHeight),
		BackgroundTransparency = 1,
	}, panel)
	UIKit.make("UIGridLayout", {
		CellSize = UDim2.new(0.25, -3, 0, tabHeight),
		CellPadding = UDim2.fromOffset(4, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, tabs)

	local boardTitle = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(2, headerHeight + tabsHeight + 6),
		Size = UDim2.new(1, -4, 0, 24),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextSize = 18,
	})
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 20, MinTextSize = 12 }, boardTitle)
	local boardHint = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(2, headerHeight + tabsHeight + 30),
		Size = UDim2.new(1, -4, 0, 18),
		TextColor3 = UIKit.COLOR_MUTED,
		TextSize = 12,
	})
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 14, MinTextSize = 10 }, boardHint)

	local list = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(0, topList),
		Size = UDim2.new(1, 0, 1, -(topList + 52)),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 6,
	}, panel)
	UIKit.make("UIListLayout", {
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, list)

	local mineLabel = UIKit.makeLabel("", panel, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 2, 1, -36),
		Size = UDim2.new(1, -4, 0, 20),
		Font = UIKit.FONT_STRONG,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextSize = 13,
	})
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 15, MinTextSize = 10 }, mineLabel)
	local footer = UIKit.makeLabel("", panel, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 2, 1, -16),
		Size = UDim2.new(1, -4, 0, 16),
		TextColor3 = UIKit.COLOR_MUTED,
		TextSize = 11,
	})
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 13, MinTextSize = 9 }, footer)

	local selected = if TABS[1] then TABS[1].Id else LeaderboardConfig.Boards[1].Id
	local tabButtons: { [string]: any } = {}
	local isOpen = false

	local function setTabColors()
		for id, button in tabButtons do
			local active = id == selected
			button.BackgroundColor3 = if active then UIKit.COLOR_ACCENT else UIKit.COLOR_CARD
			button.TextColor3 = if active then UIKit.COLOR_TEXT_DARK else UIKit.COLOR_TEXT
			button.BackgroundTransparency = if active then 0 else 0.25
		end
	end

	local function clearRows()
		for _, child in list:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
	end

	local function addRow(index: number, data: any, meId: number, unit: string)
		local isMe = type(data) == "table"
			and (
				data.userId == meId
				or (type(data.memberIds) == "table" and table.find(data.memberIds, meId) ~= nil)
			)
		local row = UIKit.make("Frame", {
			Size = UDim2.new(1, -6, 0, ROW_HEIGHT),
			BackgroundColor3 = if isMe
				then COLOR_ME
				elseif index % 2 == 0 then UIKit.COLOR_CARD
				else UIKit.COLOR_PANEL_DEEP,
			BackgroundTransparency = if isMe then 0 else 0.25,
			BorderSizePixel = 0,
			LayoutOrder = index,
		}, list)
		UIKit.corner(row, UIKit.RADIUS_SM)
		if isMe then
			UIKit.stroke(row, UIKit.COLOR_GOLD, 1, 0.5)
		end
		local rankNumber = tonumber(data.rank)
		local rankColor = if rankNumber and RANK_COLORS[rankNumber]
			then RANK_COLORS[rankNumber]
			else UIKit.COLOR_MUTED
		local rank = UIKit.makeLabel(tostring(data.rank), row, {
			Position = UDim2.fromOffset(8, 0),
			Size = UDim2.fromOffset(38, ROW_HEIGHT),
			TextColor3 = rankColor,
			Font = UIKit.FONT_STRONG,
			TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		UIKit.make("UITextSizeConstraint", { MaxTextSize = 16, MinTextSize = 10 }, rank)
		if rankNumber and RANK_COLORS[rankNumber] then
			-- Top three: the number on a medal.
			local medal = UIKit.make("Frame", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0, 27, 0.5, 0),
				Size = UDim2.fromOffset(28, 28),
				BackgroundColor3 = rankColor,
				BorderSizePixel = 0,
			}, row)
			UIKit.corner(medal, UIKit.RADIUS_PILL)
			UIKit.stroke(medal, rankColor:Lerp(Color3.new(1, 1, 1), 0.5), 2, 0.2)
			rank.ZIndex = 2
			rank.TextColor3 = UIKit.COLOR_TEXT_DARK
		end
		if type(data.userId) == "number" and data.userId > 0 then
			local face = UIKit.make("ImageLabel", {
				AnchorPoint = Vector2.new(0, 0.5),
				Position = UDim2.new(0, 52, 0.5, 0),
				Size = UDim2.fromOffset(32, 32),
				BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
				BorderSizePixel = 0,
				Image = `rbxthumb://type=AvatarHeadShot&id={data.userId}&w=48&h=48`,
			}, row)
			UIKit.corner(face, UIKit.RADIUS_PILL)
			UIKit.stroke(face, rankColor, 1.5, 0.3)
		end
		local nameText = tostring(data.name)
		if type(data.members) == "table" and #data.members > 0 then
			nameText ..= ` ({table.concat(data.members, ", ")})`
		end
		local name = UIKit.makeLabel(nameText, row, {
			Position = UDim2.fromOffset(94, 0),
			Size = UDim2.new(1, -206, 1, 0),
			TextColor3 = if isMe then UIKit.COLOR_GOLD_BRIGHT else UIKit.COLOR_TEXT,
			Font = if isMe then UIKit.FONT_STRONG else UIKit.FONT_BODY,
			TextSize = 13,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		UIKit.make("UITextSizeConstraint", { MaxTextSize = 15, MinTextSize = 9 }, name)
		local rawValue = if type(data.value) == "number" then data.value else 0
		local value = UIKit.makeLabel(LeaderboardMath.FormatValue(unit, rawValue), row, {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -10, 0, 0),
			Size = UDim2.fromOffset(110, ROW_HEIGHT),
			TextColor3 = if isMe then UIKit.COLOR_GOLD_BRIGHT else UIKit.COLOR_GOLD,
			Font = UIKit.FONT_STRONG,
			TextSize = 13,
			TextXAlignment = Enum.TextXAlignment.Right,
		})
		UIKit.make("UITextSizeConstraint", { MaxTextSize = 15, MinTextSize = 10 }, value)
	end

	local function isMyRow(data: any): boolean
		return type(data) == "table"
			and (
				data.userId == localPlayer.UserId
				or (
					type(data.memberIds) == "table"
					and table.find(data.memberIds, localPlayer.UserId) ~= nil
				)
			)
	end

	local function render(payload: any)
		local def = LeaderboardConfig.ById[selected]
		if not def then
			return
		end
		boardTitle.Text = Locale.get(`board.{def.Id}.title`)
		boardHint.Text = Locale.get(`board.{def.Id}.hint`)
		local rows = if type(payload) == "table" and type(payload.rows) == "table"
			then payload.rows
			else {}
		local available = type(payload) == "table" and payload.available == true
		local mine = if type(payload) == "table" then payload.mine else nil
		local mineHasScore = type(mine) == "table"
			and (type(mine.rank) == "number" or type(mine.value) == "number")
		-- Where am I inside the visible top 10? Outside it, the 10th slot is hidden and my row
		-- is pinned at the very bottom of the list instead, so my position is always on screen.
		local shownCount = math.min(#rows, VISIBLE_ROWS)
		local mineVisible = false
		for index = 1, shownCount do
			if isMyRow(rows[index]) then
				mineVisible = true
				break
			end
		end
		local pinMine = mineHasScore and not mineVisible
		if pinMine and #rows >= VISIBLE_ROWS then
			shownCount = VISIBLE_ROWS - 1 -- hide the last (10th) row to make room
		end
		clearRows()
		for index = 1, shownCount do
			local data = rows[index]
			if type(data) == "table" then
				addRow(index, data, localPlayer.UserId, def.Unit)
			end
		end
		if pinMine then
			local divider = UIKit.make("Frame", {
				Size = UDim2.new(1, -6, 0, 1),
				BackgroundColor3 = UIKit.COLOR_TRIM,
				BackgroundTransparency = 0.35,
				BorderSizePixel = 0,
				LayoutOrder = 900,
			}, list)
			divider.Name = "MineDivider"
			addRow(999, {
				rank = if type(mine.rank) == "number" then mine.rank else "?",
				userId = localPlayer.UserId,
				name = localPlayer.DisplayName,
				value = if type(mine.value) == "number" then mine.value else 0,
				memberIds = { localPlayer.UserId },
			}, localPlayer.UserId, def.Unit)
		end
		local shown = shownCount

		if type(mine) == "table" and type(mine.rank) == "number" then
			mineLabel.Text = Locale.format("boards.rank", mine.rank)
				.. if type(mine.value) == "number"
					then ` · {LeaderboardMath.FormatValue(def.Unit, mine.value)}`
					else ""
		elseif type(mine) == "table" and type(mine.value) == "number" then
			mineLabel.Text = Locale.format("boards.outside", VISIBLE_ROWS)
				.. ` · {LeaderboardMath.FormatValue(def.Unit, mine.value)}`
		else
			mineLabel.Text = Locale.get("boards.absent")
		end

		if not available then
			footer.Text = Locale.get("boards.unavailable")
		elseif shown == 0 then
			footer.Text = Locale.get("boards.empty")
		elseif def.Kind == "Weekly" then
			footer.Text = Locale.format(
				"boards.reset",
				Locale.duration(
					MissionMath.SecondsToWeekReset(os.time(), MissionConfig.Settings.UtcOffsetHours)
				)
			)
		elseif type(payload.updatedAt) == "number" and payload.updatedAt > 0 then
			footer.Text = Locale.format("boards.updated", formatAge(payload.updatedAt))
		else
			footer.Text = ""
		end
	end

	local function request()
		requestRemote:FireServer(selected)
	end

	local function chooseBoard(id: string)
		selected = id
		setTabColors()
		local def = LeaderboardConfig.ById[id]
		if def then
			boardTitle.Text = Locale.get(`board.{def.Id}.title`)
			boardHint.Text = Locale.get(`board.{def.Id}.hint`)
		end
		mineLabel.Text = ""
		footer.Text = Locale.get("common.loading")
		clearRows()
		request()
	end

	for index, board in TABS do
		local button = UIKit.make("TextButton", {
			Size = UDim2.new(0.25, -3, 0, tabHeight),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BackgroundTransparency = 0.25,
			BorderSizePixel = 0,
			TextColor3 = UIKit.COLOR_TEXT,
			TextSize = 12,
			Font = UIKit.FONT_MEDIUM,
			Text = Locale.get(`board.{board.Id}.title`),
			TextScaled = true,
			TextWrapped = true,
			AutoButtonColor = false,
			LayoutOrder = index,
		}, tabs)
		UIKit.make("UITextSizeConstraint", { MaxTextSize = 12, MinTextSize = 8 }, button)
		UIKit.corner(button, UIKit.RADIUS_SM)
		UIKit.stroke(button, UIKit.COLOR_TRIM, 1, 0.55)
		tabButtons[board.Id] = button
		button.Activated:Connect(function()
			if selected ~= board.Id then
				chooseBoard(board.Id)
			end
		end)
	end
	setTabColors()

	local function updateCompact()
		local size = gui.AbsoluteSize
		local nowCompact = size.X < size.Y * 1.05
		if nowCompact == compact then
			return
		end
		compact = nowCompact
		panel.Size = if compact then UDim2.fromScale(0.94, 0.9) else UDim2.fromScale(0.58, 0.86)
	end

	local function open()
		if not PhaseController.IsLobby() then
			return
		end
		if isOpen then
			request()
			return
		end
		updateCompact()
		isOpen = true
		panel.Visible = true
		UIState.set("panel", PANEL)
		chooseBoard(selected)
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
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		if player ~= localPlayer then
			return
		end
		if PhaseController.IsLobby() and prompt:GetAttribute("Panel") == "Leaderboard" then
			open()
		end
	end)
	UIState.track(PANEL, panel)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= PANEL and isOpen then
			close()
		elseif key == "panel" and value == PANEL and not isOpen then
			open() -- from the Rank panel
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
	dataRemote.OnClientEvent:Connect(function(payload: any)
		if isOpen and type(payload) == "table" and payload.boardId == selected then
			render(payload)
		end
	end)

	task.spawn(function()
		while true do
			task.wait(REFRESH_SECONDS)
			if isOpen then
				request()
			end
		end
	end)
end

return LeaderboardUI
