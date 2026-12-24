--!strict
-- LobbyUI: Gathering Point screen (GDD Bab 5.1). One panel: on the left what the player can do now (play alone or
-- create a team; with a group: its members), on the right the open teams, at the bottom the status and the two start
-- buttons. It only renders server state and sends requests through GroupController; the server decides every outcome.
-- It opens when the local character walks into the magic circle (part tagged `LobbyZone`) and goes away when the
-- player walks out, presses X, or leaves their group (X and Leave also ask the server to walk the character out).
-- While it is closed a small pill says what to do next or shows the running countdown.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Types = require(ReplicatedStorage.Shared.Types)
local GroupController = require(script.Parent.GroupController)
local PhaseController = require(script.Parent.PhaseController)
local PadInput = require(script.Parent.PadInput)
local HudKit = require(script.Parent.HudKit)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

-- Theme tokens (kept under their local names so the layout code below reads the same).
local COLOR_PANEL = UIKit.COLOR_PANEL
local COLOR_CARD = UIKit.COLOR_CARD
local COLOR_ACCENT = UIKit.COLOR_ACCENT
local COLOR_DANGER = UIKit.COLOR_DANGER_SOFT -- destructive fills (Leave, Kick, Close)
local COLOR_TEXT = UIKit.COLOR_TEXT
local COLOR_MUTED = UIKit.COLOR_MUTED

local FADE_INFO = TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local PRESS_INFO = TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local ERROR_DURATION = 4

local localPlayer = Players.LocalPlayer

local main: any
local mainScale: any
local banner: any
local statusLabel: any
local teamList: any
local myTeamContent: any
local modeButtons: { view: any, solo: any, create: any, nameBox: any }
local startImmediateButton: any
local waitForPlayersButton: any
local hint: any
local hintLabel: any
local hintKey: string? = nil
local hintDismissedKey: string? = nil
local zonePart: BasePart? = nil
local inZone = false
local dismissed = false -- Close was pressed; stays true until the player has left the box
local dismissedAt = 0
local retriedExit = false
local EXIT_RETRY_AFTER = 1.5 -- seconds: ask the server again if we are still inside the box
local EXIT_GIVE_UP_AFTER = 3.5 -- then reopen the panel rather than leave the player stuck
local fadeTween: Tween? = nil
local errorText: string? = nil
local errorUntil = 0

local LobbyUI = {}

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end

local function setEnabled(button: any, enabled: boolean)
	button:SetAttribute("Disabled", not enabled)
	button.BackgroundTransparency = if enabled then 0 else 0.6
	button.TextTransparency = if enabled then 0 else 0.5
end

-- Themed action button: card fill (accent for a panel's primary action, danger fill for a
-- destructive one), theme radius, hairline border, hover feedback and the press-scale bounce.
local function makeButton(text: string, color: Color3, parent: Instance, onActivated: () -> ()): any
	local primary = color == COLOR_ACCENT
	local danger = color == COLOR_DANGER
	local textColor = COLOR_TEXT
	if primary then
		textColor = UIKit.COLOR_TEXT_DARK
	elseif danger then
		textColor = Color3.fromRGB(255, 190, 182)
	end
	local button = make("TextButton", {
		Text = text,
		Font = UIKit.FONT_TITLE,
		TextSize = 17,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = textColor,
		BackgroundColor3 = color,
		AutoButtonColor = false,
		BorderSizePixel = 0,
	}, parent)
	UIKit.corner(button, UIKit.RADIUS_MD)
	make("UIPadding", {
		PaddingLeft = UDim.new(0, 6),
		PaddingRight = UDim.new(0, 6),
		PaddingTop = UDim.new(0, 4),
		PaddingBottom = UDim.new(0, 4),
	}, button)
	local scale = make("UIScale", {}, button)

	local function release()
		TweenService:Create(scale, PRESS_INFO, { Scale = 1 }):Play()
	end
	button.MouseButton1Down:Connect(function()
		if button:GetAttribute("Disabled") ~= true then
			TweenService:Create(scale, PRESS_INFO, { Scale = 0.95 }):Play()
		end
	end)
	button.MouseButton1Up:Connect(release)
	button.MouseLeave:Connect(release)
	if primary then
		UIKit.hover(button, COLOR_ACCENT, UIKit.COLOR_GOLD_BRIGHT, UIKit.COLOR_ACCENT_DEEP)
	elseif danger then
		UIKit.hover(button, COLOR_DANGER, Color3.fromRGB(104, 46, 46), Color3.fromRGB(70, 30, 32))
	else
		UIKit.hover(button)
	end
	button.Activated:Connect(function()
		if button:GetAttribute("Disabled") ~= true then
			onActivated()
		end
	end)
	return button
end

local function makeLabel(text: string, parent: Instance, props: { [string]: any }?): any
	return make(
		"TextLabel",
		UIKit.with({
			Text = text,
			Font = UIKit.FONT_BODY,
			TextSize = 16,
			TextColor3 = COLOR_TEXT,
			BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, props),
		parent
	)
end

local function makeList(parent: Instance, position: UDim2, size: UDim2): any
	local list = make("ScrollingFrame", {
		Position = position,
		Size = size,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = UIKit.COLOR_TRIM,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, parent)
	make("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, list)
	return list
end

local function clearChildren(frame: Instance)
	for _, child in frame:GetChildren() do
		if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
			child:Destroy()
		end
	end
end

local function showError(reason: string?)
	local key = "err." .. (reason or "Unknown")
	local text = Locale.get(key)
	if text == key then
		text = Locale.get("err.Unknown")
	end
	errorText = text
	errorUntil = os.clock() + ERROR_DURATION
end

local function renderStatus()
	local sessionState = PhaseController.GetSessionState()
	local lobby = GroupController.GetLobbyStatus()
	local hasGroup = GroupController.GetState().mine ~= nil
	local text = ""
	local color = COLOR_TEXT

	if errorText and os.clock() < errorUntil then
		text = errorText
		color = UIKit.COLOR_ERROR
	elseif sessionState == "Lobby" then
		local endsAt = lobby.countdownEndsAt
		if endsAt then
			local remaining = math.max(0, math.ceil(endsAt - workspace:GetServerTimeNow()))
			if lobby.countdownMode == "Immediate" then
				text = Locale.format("status.countdownImmediate", remaining)
			else
				text = Locale.format("status.countdownWait", lobby.playersInZone, remaining)
			end
		elseif hasGroup == false then
			text = Locale.get("status.chooseMode")
		elseif lobby.waitingForPlayers then
			text = Locale.format("status.waitingInBox", lobby.playersInZone, lobby.waitForPlayers)
		else
			text = Locale.format("status.playersInBox", lobby.playersInZone, lobby.waitForPlayers)
		end
	elseif sessionState == "Starting" then
		text = Locale.get("status.starting")
	end
	statusLabel.Text = text
	statusLabel.TextColor3 = color
	waitForPlayersButton.Text = Locale.format("lobby.waitForPlayers", lobby.waitForPlayers)

	-- The server validates the request; this only greys the button when it would be refused.
	local canStart = sessionState == "Lobby"
		and hasGroup
		and inZone
		and lobby.countdownEndsAt == nil
		and lobby.playersInZone >= lobby.minPlayers
	setEnabled(startImmediateButton, canStart)
	setEnabled(waitForPlayersButton, canStart)
end

local function renderMyTeam()
	clearChildren(myTeamContent)
	local state = GroupController.GetState()
	local mine = state.mine
	myTeamContent.Visible = mine ~= nil
	if not mine then
		return
	end

	local isLeader = mine.leaderId == localPlayer.UserId
	makeLabel(
		if mine.kind == "Solo" then Locale.get("lobby.soloInfo") else mine.name,
		myTeamContent,
		{
			Size = UDim2.new(1, 0, 0, 24),
			Font = UIKit.FONT_TITLE,
			TextSize = 18,
		}
	)
	local roster = makeList(myTeamContent, UDim2.fromOffset(0, 32), UDim2.new(1, 0, 1, -84))
	for index, member in mine.members do
		local row = make("Frame", {
			Size = UDim2.new(1, -6, 0, 40),
			BackgroundColor3 = COLOR_CARD,
			BorderSizePixel = 0,
			LayoutOrder = index,
		}, roster)
		UIKit.corner(row, UIKit.RADIUS_MD)
		local suffix = if member.userId == mine.leaderId
			then ` ({Locale.get("lobby.leader")})`
			else ""
		makeLabel(member.name .. suffix, row, {
			Position = UDim2.fromOffset(12, 0),
			Size = UDim2.new(1, -106, 1, 0),
		})
		if isLeader and member.userId ~= localPlayer.UserId and state.formationOpen then
			local kick = makeButton(Locale.get("lobby.kick"), COLOR_DANGER, row, function()
				GroupController.Kick(member.userId)
			end)
			kick.AnchorPoint = Vector2.new(1, 0.5)
			kick.Position = UDim2.new(1, -4, 0.5, 0)
			kick.Size = UDim2.fromOffset(84, 32)
			kick.TextSize = 15
		end
	end

	local lockable = isLeader and mine.kind == "Team"
	local leave = makeButton(Locale.get("lobby.leave"), COLOR_DANGER, myTeamContent, function()
		GroupController.Leave()
	end)
	leave.AnchorPoint = Vector2.new(0, 1)
	leave.Position = UDim2.fromScale(0, 1)
	leave.Size = UDim2.new(if lockable then 0.5 else 1, if lockable then -4 else 0, 0, 44)
	setEnabled(leave, state.formationOpen)
	if lockable then
		local lock = makeButton(
			Locale.get(if mine.locked then "lobby.unlock" else "lobby.lock"),
			COLOR_CARD,
			myTeamContent,
			function()
				GroupController.SetLock(not mine.locked)
			end
		)
		lock.AnchorPoint = Vector2.new(1, 1)
		lock.Position = UDim2.fromScale(1, 1)
		lock.Size = UDim2.new(0.5, -4, 0, 44)
		setEnabled(lock, state.formationOpen)
	end
end

local function renderTeams()
	clearChildren(teamList)
	local state = GroupController.GetState()
	local hasGroup = state.mine ~= nil

	if #state.teams == 0 then
		makeLabel(Locale.get("lobby.noTeams"), teamList, {
			Size = UDim2.new(1, -6, 0, 48),
			TextColor3 = COLOR_MUTED,
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		return
	end

	for index, team in state.teams do
		local full = team.memberCount >= team.capacity
		local closed = team.locked or full
		local card = make("Frame", {
			Size = UDim2.new(1, -6, 0, 56),
			BackgroundColor3 = COLOR_CARD,
			BackgroundTransparency = if closed then 0.5 else 0,
			BorderSizePixel = 0,
			LayoutOrder = index,
		}, teamList)
		UIKit.corner(card, UIKit.RADIUS_MD)
		makeLabel(team.name, card, {
			Position = UDim2.fromOffset(12, 8),
			Size = UDim2.new(1, -120, 0, 20),
			Font = UIKit.FONT_TITLE,
			TextSize = 17,
		})
		makeLabel(`{team.leaderName}  -  {team.memberCount}/{team.capacity}`, card, {
			Position = UDim2.fromOffset(12, 30),
			Size = UDim2.new(1, -120, 0, 18),
			TextSize = 14,
			TextColor3 = COLOR_MUTED,
		})
		local joinKey = if team.locked
			then "lobby.locked"
			elseif full then "lobby.full"
			else "lobby.join"
		local join = makeButton(Locale.get(joinKey), UIKit.COLOR_CARD_HOVER, card, function()
			GroupController.Join(team.id)
		end)
		join.AnchorPoint = Vector2.new(1, 0.5)
		join.Position = UDim2.new(1, -8, 0.5, 0)
		join.Size = UDim2.fromOffset(96, 40)
		setEnabled(join, state.formationOpen and not hasGroup and not closed)
	end
end

local function renderMode()
	local state = GroupController.GetState()
	modeButtons.view.Visible = state.mine == nil
	setEnabled(modeButtons.solo, state.formationOpen)
	setEnabled(modeButtons.create, state.formationOpen)
	modeButtons.nameBox.TextEditable = state.formationOpen
end

local function setVisible(show: boolean)
	if fadeTween then
		fadeTween:Cancel()
	end
	if show then
		main.Visible = true
	end
	local tween = TweenService:Create(mainScale, FADE_INFO, { Scale = if show then 1 else 0.9 })
	fadeTween = tween
	tween:Play()
	if not show then
		main.Visible = false
	end
end

local lastShown = false

local function isPanelOpen(): boolean
	return PhaseController.GetSessionState() == "Lobby"
		and inZone
		and not dismissed
		and UIState.get("panel") == nil -- one panel at a time: this one comes back when the other closes
		and workspace:GetAttribute("MatchServer") ~= true
		and localPlayer:GetAttribute("MovingToMatch") ~= true
end

-- Small, closable pill while the panel is closed: the running countdown, or what to do next.
-- Non-countdown nudges share one dismissal key so closing "enter / start / join" keeps the pill
-- out of the way until the player steps into the box; the countdown has its own key (still
-- dismissible) and ticking it every second never makes a dismissed pill come back.
local function renderHint()
	local text: string? = nil
	local key: string? = nil
	if
		PhaseController.GetSessionState() == "Lobby"
		and workspace:GetAttribute("MatchServer") ~= true
		and localPlayer:GetAttribute("MovingToMatch") ~= true
		and not isPanelOpen()
		and not UIState.get("panel")
	then
		local lobby = GroupController.GetLobbyStatus()
		local endsAt = lobby.countdownEndsAt
		if endsAt then
			key = "countdown"
			local remaining = math.max(0, math.ceil(endsAt - workspace:GetServerTimeNow()))
			if lobby.countdownMode == "Immediate" then
				text = Locale.format("status.countdownImmediate", remaining)
			else
				text = Locale.format("status.countdownWait", lobby.playersInZone, remaining)
			end
		elseif not inZone and localPlayer:GetAttribute("InSoloZone") ~= true then
			key = "nudge"
			if lobby.circleFull then
				text = Locale.get("lobby.circleFull")
			elseif lobby.playersInZone > 0 then
				text =
					Locale.format("lobby.joinStartBox", lobby.playersInZone, lobby.waitForPlayers)
			elseif GroupController.GetState().mine == nil then
				text = Locale.get("lobby.hintEnter")
			else
				text = Locale.get("lobby.hintStart")
			end
		end
	end
	hintKey = key
	if text == nil or key == nil or hintDismissedKey == key then
		hint.Visible = false
		return
	end
	hintLabel.Text = text
	hint.Visible = true
end

local function renderVisibility()
	local sessionState = PhaseController.GetSessionState()
	local mine = GroupController.GetState().mine
	local show = isPanelOpen()
	if show ~= lastShown then
		lastShown = show
		setVisible(show)
	end
	local spectating = sessionState == "InSession" and mine == nil
	banner.Visible = spectating
	banner.Text = Locale.get("status.spectate")
	renderHint()
end

-- Close button and Leave: hide the panel now and have the server walk us out of the box.
local function closeAndExit()
	if not inZone then
		return
	end
	dismissed = true
	dismissedAt = os.clock()
	retriedExit = false
	renderVisibility()
	GroupController.ExitLobbyZone()
end

local function computeInZone(): boolean
	local zone = zonePart
	if not zone or zone.Parent == nil then
		return false
	end
	local character = localPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not root or not root:IsA("BasePart") then
		return false
	end
	local relative = zone.CFrame:PointToObjectSpace(root.Position)
	local half = zone.Size / 2
	return math.abs(relative.X) <= half.X
		and math.abs(relative.Y) <= half.Y
		and math.abs(relative.Z) <= half.Z
end

-- Display-only check (the server never trusts it): opens / closes the panel on enter / exit.
local function updateZone()
	local nowInside = computeInZone()
	if nowInside and dismissed then
		-- The server did not move us out (rate limit, respawning...): retry once, then reopen.
		local waited = os.clock() - dismissedAt
		if waited >= EXIT_GIVE_UP_AFTER then
			dismissed = false
			renderVisibility()
		elseif waited >= EXIT_RETRY_AFTER and not retriedExit then
			retriedExit = true
			GroupController.ExitLobbyZone()
		end
	end
	if nowInside == inZone then
		if isPanelOpen() ~= lastShown then
			renderVisibility() -- a move to a match server began or failed
		end
		return
	end
	inZone = nowInside
	if nowInside then
		hintDismissedKey = nil
		UIState.set("panel", nil) -- walking in closes whatever was open
	else
		dismissed = false
	end
	renderVisibility()
end

local function trackZone(instance: Instance)
	if instance:IsA("BasePart") then
		zonePart = instance
	end
end

local function renderAll()
	renderMode()
	renderTeams()
	renderMyTeam()
	renderStatus()
	renderVisibility()
end

local function build()
	local playerGui = localPlayer:WaitForChild("PlayerGui")
	local gui = make("ScreenGui", {
		Name = "RAXLobby",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 10,
	}, nil)
	UIKit.applyScale(gui)

	main = make("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.94, 0.92),
		BackgroundColor3 = COLOR_PANEL,
		BorderSizePixel = 0,
		Active = true,
		Visible = false,
	}, gui)
	make("UISizeConstraint", { MaxSize = Vector2.new(780, 470) }, main)
	mainScale = make("UIScale", { Scale = 0.9 }, main)
	UIKit.panelChrome(main, 18)
	UIKit.flourishTitle(main, Locale.get("lobby.title"))
	local closeButton = UIKit.closeButton(main, closeAndExit)
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, 6, 0, -8)

	-- Left: what the player can do now. Two views in the same place, one visible at a time.
	local left = make("Frame", {
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(0.42, -10, 1, -138),
		BackgroundTransparency = 1,
	}, main)
	local view = make("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 }, left)
	local solo = makeButton(Locale.get("lobby.playSolo"), COLOR_ACCENT, view, function()
		GroupController.PlaySolo()
	end)
	solo.Size = UDim2.new(1, 0, 0, 52)
	makeLabel(Locale.get("lobby.orTeam"), view, {
		Position = UDim2.fromOffset(0, 62),
		Size = UDim2.new(1, 0, 0, 22),
		TextColor3 = COLOR_MUTED,
		TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local nameBox = make("TextBox", {
		Position = UDim2.fromOffset(0, 94),
		Size = UDim2.new(1, 0, 0, 46),
		PlaceholderText = Locale.get("lobby.teamNamePlaceholder"),
		Text = "",
		ClearTextOnFocus = false,
		Font = UIKit.FONT_BODY,
		TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = COLOR_TEXT,
		PlaceholderColor3 = COLOR_MUTED,
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
	}, view)
	UIKit.corner(nameBox, UIKit.RADIUS_MD)
	UIKit.stroke(nameBox, nil, UIKit.STROKE, 0.45)
	make("UIPadding", { PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) }, nameBox)
	local create = makeButton(Locale.get("lobby.createTeam"), COLOR_CARD, view, function()
		GroupController.CreateTeam(nameBox.Text)
	end)
	create.Position = UDim2.fromOffset(0, 148)
	create.Size = UDim2.new(1, 0, 0, 52)
	modeButtons = { view = view, solo = solo, create = create, nameBox = nameBox }
	myTeamContent = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	}, left)

	-- Right: open teams.
	make("Frame", {
		Position = UDim2.new(0.42, 4, 0, 46),
		Size = UDim2.new(0, 1, 1, -138),
		BackgroundColor3 = UIKit.COLOR_TRIM,
		BackgroundTransparency = 0.7,
		BorderSizePixel = 0,
	}, main)
	makeLabel(Locale.get("lobby.teams"), main, {
		Position = UDim2.new(0.42, 20, 0, 46),
		Size = UDim2.new(0.58, -20, 0, 24),
		Font = UIKit.FONT_TITLE,
		TextSize = 18,
	})
	teamList = makeList(main, UDim2.new(0.42, 20, 0, 78), UDim2.new(0.58, -20, 1, -170))

	-- Bottom: status and start.
	statusLabel = makeLabel("", main, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -58),
		Size = UDim2.new(1, 0, 0, 24),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	waitForPlayersButton = makeButton("", COLOR_CARD, main, function()
		GroupController.StartSession("WaitForPlayers")
	end)
	waitForPlayersButton.AnchorPoint = Vector2.new(0, 1)
	waitForPlayersButton.Position = UDim2.fromScale(0, 1)
	waitForPlayersButton.Size = UDim2.new(0.42, -10, 0, 50)
	startImmediateButton = makeButton(
		Locale.format("lobby.startImmediate", GameConfig.Lobby.ImmediateCountdownDuration),
		COLOR_ACCENT,
		main,
		function()
			GroupController.StartSession("Immediate")
		end
	)
	startImmediateButton.AnchorPoint = Vector2.new(1, 1)
	startImmediateButton.Position = UDim2.fromScale(1, 1)
	startImmediateButton.Size = UDim2.new(0.58, 0, 0, 50)

	-- Shown over the game when the player waits for the next session.
	banner = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.04),
		Size = UDim2.fromScale(0.6, 0.06),
		Text = "",
		TextScaled = true,
		Font = UIKit.FONT_BODY,
		TextColor3 = COLOR_TEXT,
		BackgroundColor3 = COLOR_PANEL,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, banner)
	make("UITextSizeConstraint", { MaxTextSize = 22 }, banner)

	-- Small, closable pill while the panel is closed (outside the box): gathering notice or
	-- countdown. Kept compact and dismissible, and in its own LOW DisplayOrder screen so any
	-- panel, menu or HUD renders above it instead of being covered by it.
	local hintGui = make("ScreenGui", {
		Name = "RAXLobbyHint",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 0,
	}, playerGui)
	UIKit.applyScale(hintGui)
	hint = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -(UIKit.MENU_TILE + UIKit.MENU_EDGE + 10)), -- just above the dock
		Size = UDim2.new(0.5, 0, 0, 40),
		BackgroundColor3 = COLOR_PANEL,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Visible = false,
	}, hintGui)
	UIKit.corner(hint, UIKit.RADIUS_PILL)
	UIKit.stroke(hint, UIKit.COLOR_TRIM, 1.2, 0.5)
	make(
		"UISizeConstraint",
		{ MinSize = Vector2.new(280, 38), MaxSize = Vector2.new(600, 44) },
		hint
	)
	hintLabel = make("TextLabel", {
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -50, 1, 0),
		Text = "",
		TextScaled = true,
		TextWrapped = true,
		Font = UIKit.FONT_MEDIUM,
		TextColor3 = COLOR_TEXT,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
	}, hint)
	make("UITextSizeConstraint", { MaxTextSize = 15, MinTextSize = 10 }, hintLabel)
	local hintClose = UIKit.closeButton(hint, function()
		hintDismissedKey = hintKey
		hint.Visible = false
	end)
	PadInput.removePanel(hint) -- a line of text, not a panel
	hintClose.AnchorPoint = Vector2.new(1, 0.5)
	hintClose.Position = UDim2.new(1, -4, 0.5, 0)
	hintClose.Size = UDim2.fromOffset(28, 28)
	hintClose.TextSize = 14

	gui.Parent = playerGui
end

function LobbyUI.Start()
	build()

	GroupController.Updated:Connect(renderAll)
	GroupController.LobbyChanged:Connect(renderStatus)
	GroupController.Result:Connect(function(result: Types.GroupResultPayload)
		if result.ok then
			-- Leaving the group also leaves the box and hides the panel.
			if result.action == "LeaveGroup" then
				closeAndExit()
			end
		else
			if result.reason == "CircleFull" then
				HudKit.message(Locale.get("err.CircleFull"), true, 4) -- outside the circle: the panel is closed
				return
			end
			showError(result.reason)
			renderStatus()
		end
	end)
	UIState.Changed:Connect(function(key: string)
		if key == "panel" then
			renderVisibility()
		end
	end)
	PhaseController.SessionChanged:Connect(function()
		if PhaseController.GetSessionState() ~= "Lobby" then
			-- The character leaves the lobby platform: forget where we stood.
			inZone = false
			dismissed = false
			hintDismissedKey = nil
		end
		renderAll()
	end)

	for _, instance in CollectionService:GetTagged("LobbyZone") do
		trackZone(instance)
	end
	CollectionService:GetInstanceAddedSignal("LobbyZone"):Connect(trackZone)
	CollectionService:GetInstanceRemovedSignal("LobbyZone"):Connect(function(instance: Instance)
		if instance == zonePart then
			zonePart = nil
		end
	end)

	renderAll()

	-- Watches the box, and keeps the countdown and error text fresh.
	task.spawn(function()
		while true do
			task.wait(0.1)
			-- Nothing to watch once a session runs (SessionChanged resets the state).
			if PhaseController.GetSessionState() == "Lobby" then
				updateZone()
				renderStatus()
				renderHint()
			end
		end
	end)
end

return LobbyUI
