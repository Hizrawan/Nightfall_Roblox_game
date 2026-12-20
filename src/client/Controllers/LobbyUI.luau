--!strict
-- LobbyUI: Gathering Point screen (GDD Bab 5.1): mode panel, team list, my group panel and a
-- status bar with the countdown and validation errors. It only renders server state and
-- sends requests through GroupController; the server decides every outcome.
-- The screen is not shown from the start: it opens when the local character walks into the
-- Gathering Point box on the lobby platform (part tagged `LobbyZone`) and goes away when the
-- player walks out, presses Close, or leaves their group (Close and Leave also ask the server to
-- walk the character out of the box). While outside, a small hint banner shows what to do or the
-- running countdown or a prompt to join the box. Start options require a chosen group and a
-- server-confirmed position inside the box.
-- Layout uses Scale + constraints so it holds on phones; rows use a fixed pixel height.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Types = require(ReplicatedStorage.Shared.Types)
local GroupController = require(script.Parent.GroupController)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)

-- Theme tokens (kept under their local names so the layout code below reads the same).
local COLOR_PANEL = UIKit.COLOR_PANEL
local COLOR_CARD = UIKit.COLOR_CARD
local COLOR_ACCENT = UIKit.COLOR_ACCENT
local COLOR_DANGER = UIKit.COLOR_DANGER_SOFT -- destructive fills (Leave, Kick, Close)
local COLOR_TEXT = UIKit.COLOR_TEXT
local COLOR_MUTED = UIKit.COLOR_MUTED

local FADE_INFO = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local PRESS_INFO = TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local ERROR_DURATION = 4

local localPlayer = Players.LocalPlayer

local main: any
local banner: any
local statusLabel: any
local teamList: any
local myTeamContent: any
local modeButtons: { solo: any, create: any, nameBox: any }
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
		TextScaled = true,
		Font = UIKit.FONT_TITLE,
		TextSize = 15,
		TextColor3 = textColor,
		BackgroundColor3 = color,
		AutoButtonColor = false,
		BorderSizePixel = 0,
	}, parent)
	UIKit.corner(button, UIKit.RADIUS_MD)
	UIKit.stroke(button, nil, UIKit.STROKE, 0.45)
	make("UITextSizeConstraint", { MaxTextSize = 15 }, button)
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
		UIKit.stroke(button, UIKit.COLOR_GOLD_BRIGHT, 1, 0.25)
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
	local label = make("TextLabel", {
		Text = text,
		TextScaled = true,
		Font = Enum.Font.Gotham,
		TextColor3 = COLOR_TEXT,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, nil)
	if props then
		for key, value in props do
			label[key] = value
		end
	end
	make("UITextSizeConstraint", { MaxTextSize = 20 }, label)
	label.Parent = parent
	return label
end

-- A titled panel; returns (panel, contentFrame below the title).
local function makePanel(parent: Instance, position: UDim2, size: UDim2, title: string): (any, any)
	local panel = make("Frame", {
		Position = position,
		Size = size,
		BackgroundColor3 = COLOR_PANEL,
		BorderSizePixel = 0,
	}, parent)
	UIKit.panelChrome(panel)
	makeLabel(string.upper(title), panel, {
		Size = UDim2.fromScale(0.94, 0.12),
		Position = UDim2.fromScale(0.03, 0.02),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
	})
	local content = make("Frame", {
		Position = UDim2.fromScale(0.03, 0.15),
		Size = UDim2.fromScale(0.94, 0.82),
		BackgroundTransparency = 1,
	}, panel)
	return panel, content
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

	if not mine then
		makeLabel(Locale.get("lobby.noGroup"), myTeamContent, {
			Size = UDim2.fromScale(1, 0.5),
			TextWrapped = true,
			TextScaled = true,
			TextColor3 = COLOR_MUTED,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		return
	end

	local isLeader = mine.leaderId == localPlayer.UserId
	local header = if mine.kind == "Solo" then Locale.get("lobby.soloInfo") else mine.name
	makeLabel(header, myTeamContent, {
		Size = UDim2.fromScale(1, 0.14),
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
	})

	local roster = make("ScrollingFrame", {
		Position = UDim2.fromScale(0, 0.16),
		Size = UDim2.fromScale(1, 0.56),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, myTeamContent)
	make(
		"UIListLayout",
		{ Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder },
		roster
	)

	for index, member in mine.members do
		local row = make("Frame", {
			Size = UDim2.new(1, -6, 0, 34),
			BackgroundColor3 = COLOR_CARD,
			BorderSizePixel = 0,
			LayoutOrder = index,
		}, roster)
		make("UICorner", { CornerRadius = UDim.new(0, 6) }, row)
		local suffix = if member.userId == mine.leaderId
			then ` ({Locale.get("lobby.leader")})`
			else ""
		makeLabel(member.name .. suffix, row, {
			Position = UDim2.fromScale(0.03, 0.1),
			Size = UDim2.fromScale(0.6, 0.8),
		})
		if isLeader and member.userId ~= localPlayer.UserId and state.formationOpen then
			local kick = makeButton(Locale.get("lobby.kick"), COLOR_DANGER, row, function()
				GroupController.Kick(member.userId)
			end)
			kick.Position = UDim2.fromScale(0.68, 0.12)
			kick.Size = UDim2.fromScale(0.3, 0.76)
		end
	end

	local buttons = make("Frame", {
		Position = UDim2.fromScale(0, 0.76),
		Size = UDim2.fromScale(1, 0.22),
		BackgroundTransparency = 1,
	}, myTeamContent)
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, buttons)

	local leave = makeButton(Locale.get("lobby.leave"), COLOR_DANGER, buttons, function()
		GroupController.Leave()
	end)
	leave.Size = UDim2.fromScale(0.45, 1)
	leave.LayoutOrder = 1
	setEnabled(leave, state.formationOpen)

	if isLeader and mine.kind == "Team" then
		local lockText = if mine.locked
			then Locale.get("lobby.unlock")
			else Locale.get("lobby.lock")
		local lock = makeButton(lockText, COLOR_CARD, buttons, function()
			GroupController.SetLock(not mine.locked)
		end)
		lock.Size = UDim2.fromScale(0.45, 1)
		lock.LayoutOrder = 2
		setEnabled(lock, state.formationOpen)
	end
end

local function renderTeams()
	clearChildren(teamList)
	local state = GroupController.GetState()
	local hasGroup = state.mine ~= nil

	if #state.teams == 0 then
		makeLabel(Locale.get("lobby.noTeams"), teamList, {
			Size = UDim2.new(1, 0, 0, 30),
			TextColor3 = COLOR_MUTED,
		})
		return
	end

	for index, team in state.teams do
		local full = team.memberCount >= team.capacity
		local dim = team.locked or full
		local card = make("Frame", {
			Size = UDim2.new(1, -6, 0, 56),
			BackgroundColor3 = COLOR_CARD,
			BackgroundTransparency = if dim then 0.5 else 0,
			BorderSizePixel = 0,
			LayoutOrder = index,
		}, teamList)
		make("UICorner", { CornerRadius = UDim.new(0, 8) }, card)

		makeLabel(team.name, card, {
			Position = UDim2.fromScale(0.03, 0.06),
			Size = UDim2.fromScale(0.6, 0.48),
			Font = UIKit.FONT_TITLE,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		})
		local slots = string.format("%d/%d", team.memberCount, team.capacity)
		makeLabel(`{team.leaderName}  -  {slots}`, card, {
			Position = UDim2.fromScale(0.03, 0.56),
			Size = UDim2.fromScale(0.6, 0.36),
			TextColor3 = COLOR_MUTED,
		})

		local joinText = Locale.get("lobby.join")
		if team.locked then
			joinText = Locale.get("lobby.locked")
		elseif full then
			joinText = Locale.get("lobby.full")
		end
		local join = makeButton(joinText, COLOR_CARD, card, function()
			GroupController.Join(team.id)
		end)
		join.Position = UDim2.fromScale(0.68, 0.15)
		join.Size = UDim2.fromScale(0.3, 0.7)
		setEnabled(join, state.formationOpen and not hasGroup and not dim)
	end
end

local function renderMode()
	local state = GroupController.GetState()
	local canChoose = state.formationOpen and state.mine == nil
	setEnabled(modeButtons.solo, canChoose)
	setEnabled(modeButtons.create, canChoose)
	modeButtons.nameBox.TextEditable = canChoose
end

local function setVisible(show: boolean)
	if fadeTween then
		fadeTween:Cancel()
	end
	if show then
		main.Visible = true
		local tween = TweenService:Create(main, FADE_INFO, { GroupTransparency = 0 })
		fadeTween = tween
		tween:Play()
	else
		local tween = TweenService:Create(main, FADE_INFO, { GroupTransparency = 1 })
		fadeTween = tween
		tween.Completed:Connect(function(playbackState: Enum.PlaybackState)
			if playbackState == Enum.PlaybackState.Completed then
				main.Visible = false
			end
		end)
		tween:Play()
	end
end

local lastShown = false

local function isPanelOpen(): boolean
	return PhaseController.GetSessionState() == "Lobby" and inZone and not dismissed
end

-- Small, closable pill while the panel is closed: the running countdown, or what to do next.
-- Non-countdown nudges share one dismissal key so closing "enter / start / join" keeps the pill
-- out of the way until the player steps into the box; the countdown has its own key (still
-- dismissible) and ticking it every second never makes a dismissed pill come back.
local function renderHint()
	local text: string? = nil
	local key: string? = nil
	if PhaseController.GetSessionState() == "Lobby" and not isPanelOpen() then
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
		elseif not inZone then
			key = "nudge"
			if lobby.playersInZone > 0 then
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
		return
	end
	inZone = nowInside
	if nowInside then
		hintDismissedKey = nil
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

	main = make("CanvasGroup", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.92, 0.88),
		BackgroundColor3 = UIKit.COLOR_BACKDROP,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		GroupTransparency = 1,
		Visible = false,
	}, gui)
	UIKit.gilded(main, 14)
	make(
		"UISizeConstraint",
		{ MaxSize = Vector2.new(1000, 620), MinSize = Vector2.new(320, 240) },
		main
	)

	makeLabel(Locale.get("lobby.title"), main, {
		Position = UDim2.fromScale(0.03, 0.015),
		Size = UDim2.fromScale(0.6, 0.08),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
	})

	local closeButton = makeButton(Locale.get("lobby.close"), COLOR_DANGER, main, closeAndExit)
	closeButton.Position = UDim2.fromScale(0.84, 0.015)
	closeButton.Size = UDim2.fromScale(0.14, 0.075)

	-- Left column: mode panel (top) and my group (bottom).
	local _, modeContent = makePanel(
		main,
		UDim2.fromScale(0.02, 0.11),
		UDim2.fromScale(0.38, 0.30),
		Locale.get("lobby.playSolo") .. " / " .. Locale.get("lobby.createTeam")
	)
	local solo = makeButton(Locale.get("lobby.playSolo"), COLOR_ACCENT, modeContent, function()
		GroupController.PlaySolo()
	end)
	solo.Size = UDim2.fromScale(1, 0.32)

	local nameBox = make("TextBox", {
		Position = UDim2.fromScale(0, 0.38),
		Size = UDim2.fromScale(1, 0.28),
		PlaceholderText = Locale.get("lobby.teamNamePlaceholder"),
		Text = "",
		ClearTextOnFocus = false,
		TextScaled = true,
		Font = Enum.Font.Gotham,
		TextColor3 = COLOR_TEXT,
		PlaceholderColor3 = COLOR_MUTED,
		BackgroundColor3 = COLOR_CARD,
		BorderSizePixel = 0,
	}, modeContent)
	UIKit.corner(nameBox, UIKit.RADIUS_MD)
	UIKit.stroke(nameBox, nil, UIKit.STROKE, 0.45)
	make("UITextSizeConstraint", { MaxTextSize = 20 }, nameBox)
	make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) }, nameBox)

	local create = makeButton(Locale.get("lobby.createTeam"), COLOR_ACCENT, modeContent, function()
		GroupController.CreateTeam(nameBox.Text)
	end)
	create.Position = UDim2.fromScale(0, 0.7)
	create.Size = UDim2.fromScale(1, 0.3)
	modeButtons = { solo = solo, create = create, nameBox = nameBox }

	local _, myContent = makePanel(
		main,
		UDim2.fromScale(0.02, 0.43),
		UDim2.fromScale(0.38, 0.36),
		Locale.get("lobby.myTeam")
	)
	myTeamContent = myContent

	-- Right column: team list.
	local _, teamsContent = makePanel(
		main,
		UDim2.fromScale(0.42, 0.11),
		UDim2.fromScale(0.56, 0.68),
		Locale.get("lobby.teams")
	)
	teamList = make("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, teamsContent)
	make(
		"UIListLayout",
		{ Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder },
		teamList
	)

	statusLabel = makeLabel("", main, {
		Position = UDim2.fromScale(0.03, 0.805),
		Size = UDim2.fromScale(0.94, 0.065),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
		Font = Enum.Font.GothamMedium,
	})

	startImmediateButton = makeButton(
		Locale.format("lobby.startImmediate", GameConfig.Lobby.ImmediateCountdownDuration),
		COLOR_ACCENT,
		main,
		function()
			GroupController.StartSession("Immediate")
		end
	)
	startImmediateButton.Position = UDim2.fromScale(0.03, 0.885)
	startImmediateButton.Size = UDim2.fromScale(0.455, 0.085)

	waitForPlayersButton = makeButton(
		Locale.format("lobby.waitForPlayers", GroupController.GetLobbyStatus().waitForPlayers),
		COLOR_ACCENT,
		main,
		function()
			GroupController.StartSession("WaitForPlayers")
		end
	)
	waitForPlayersButton.Position = UDim2.fromScale(0.515, 0.885)
	waitForPlayersButton.Size = UDim2.fromScale(0.455, 0.085)

	-- Shown over the game when the player waits for the next session.
	banner = make("TextLabel", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.04),
		Size = UDim2.fromScale(0.6, 0.06),
		Text = "",
		TextScaled = true,
		Font = Enum.Font.GothamMedium,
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
		Position = UDim2.new(0.5, 0, 1, -14), -- bottom centre: clear of the RankHUD and top menu buttons
		Size = UDim2.new(0.5, 0, 0, 40),
		BackgroundColor3 = COLOR_PANEL,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Visible = false,
	}, hintGui)
	UIKit.glassBody(hint)
	UIKit.corner(hint, 14)
	UIKit.goldStroke(hint, 1.2, 0.3)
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
		TextColor3 = Color3.fromRGB(244, 236, 220),
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
	}, hint)
	make("UITextSizeConstraint", { MaxTextSize = 15, MinTextSize = 10 }, hintLabel)
	local hintClose = UIKit.closeButton(hint, function()
		hintDismissedKey = hintKey
		hint.Visible = false
	end)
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
			showError(result.reason)
			renderStatus()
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
