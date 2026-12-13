--!strict
-- HubUI (lobby hub): one panel with three tabs - the Robux cosmetic Shop, the Daily missions and
-- the Leaderboards. Opened with the button at the bottom-left while the player is in the lobby.
-- Display only: every purchase, equip and number is decided by the server (ShopService,
-- MissionService, LeaderboardService); the client just sends "Buy" / "Equip" / "Unequip" for an
-- item id and "Refresh", and asks for a board by id.
-- A small toast (purchase, unlock, mission complete) also shows when the panel is closed, which
-- includes missions finished during a session.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ProximityPromptService = game:GetService("ProximityPromptService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local ShopConfig = require(ReplicatedStorage.Shared.ShopConfig)
local Types = require(ReplicatedStorage.Shared.Types)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)

local TOAST_SECONDS = 6
local BOARD_REFRESH_SECONDS = 30

local HubUI = {}

type Tab = "shop" | "missions" | "board"

function HubUI.Start()
	local stateRemote = Remotes.get("HubState")
	local actionRemote = Remotes.get("HubAction")
	local boardRequest = Remotes.get("LeaderboardRequest")
	local boardData = Remotes.get("LeaderboardData")
	local me = Players.LocalPlayer

	local hub: Types.HubStatePayload? = nil
	local stateAt = 0
	local tab: Tab = "shop"
	local board = ShopConfig.Boards[1].Id
	local boards: { [string]: Types.LeaderboardPayload } = {}
	local boardAt: { [string]: number } = {}
	local toastToken = 0

	local gui = UIKit.make("ScreenGui", {
		Name = "HubUI",
		ResetOnSpawn = false,
		DisplayOrder = 11,
	}, me:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)

	local function button(text: string, parent: Instance, props: { [string]: any }): TextButton
		local created = UIKit.make("TextButton", {
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			Text = text,
			TextColor3 = UIKit.COLOR_TEXT,
			Font = Enum.Font.GothamMedium,
			TextScaled = true,
		}, parent)
		for key, value in props do
			(created :: any)[key] = value
		end
		UIKit.make("UICorner", { CornerRadius = UDim.new(0, 6) }, created)
		UIKit.make("UITextSizeConstraint", { MaxTextSize = 18 }, created)
		return created
	end

	local openButton = button(Locale.get("hub.buttonHint"), gui, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -12),
		Size = UDim2.fromOffset(160, UIKit.touchHeight(44, gui)),
		BackgroundColor3 = UIKit.COLOR_ACCENT,
		Visible = PhaseController.GetSessionState() == "Lobby",
	})

	local toast = UIKit.makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 206),
		Size = UDim2.new(0.8, 0, 0, 40),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.1,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})

	local panel = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(680, 480),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.03,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.make("UICorner", { CornerRadius = UDim.new(0, 8) }, panel)
	UIKit.makeLabel(Locale.get("hub.title"), panel, {
		Position = UDim2.fromOffset(16, 10),
		Size = UDim2.new(0.5, 0, 0, 30),
		Font = Enum.Font.GothamBold,
		TextColor3 = UIKit.COLOR_DAY,
	})
	local closeButton = button(Locale.get("hub.close"), panel, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 8),
		Size = UDim2.fromOffset(100, UIKit.touchHeight(40, gui)),
	})

	local tabButtons: { [string]: TextButton } = {}
	local tabNames: { { id: Tab, key: string } } = {
		{ id = "shop", key = "hub.tab.shop" },
		{ id = "missions", key = "hub.tab.missions" },
		{ id = "board", key = "hub.tab.board" },
	}
	local tabTop = 12 + UIKit.touchHeight(40, gui)
	for index, entry in tabNames do
		tabButtons[entry.id] = button(Locale.get(entry.key), panel, {
			Position = UDim2.new(0, 12 + (index - 1) * 168, 0, tabTop),
			Size = UDim2.fromOffset(160, UIKit.touchHeight(40, gui)),
		})
	end
	local contentTop = tabTop + UIKit.touchHeight(40, gui) + 8

	local content = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(12, contentTop),
		Size = UDim2.new(1, -24, 1, -(contentTop + 40)),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BackgroundTransparency = 0.5,
		BorderSizePixel = 0,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
	}, panel)
	UIKit.make(
		"UIListLayout",
		{ Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder },
		content
	)
	UIKit.make("UIPadding", {
		PaddingTop = UDim.new(0, 4),
		PaddingBottom = UDim.new(0, 4),
		PaddingLeft = UDim.new(0, 4),
		PaddingRight = UDim.new(0, 8),
	}, content)
	local footer = UIKit.makeLabel("", panel, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 16, 1, -8),
		Size = UDim2.new(1, -32, 0, 24),
		TextColor3 = UIKit.COLOR_MUTED,
	})

	local function showToast(text: string)
		toastToken += 1
		local mine = toastToken
		toast.Text = text
		toast.Visible = true
		task.delay(TOAST_SECONDS, function()
			if mine == toastToken then
				toast.Visible = false
			end
		end)
	end

	local function itemName(id: string): string
		return Locale.get("shop.item." .. id)
	end

	local function describeNotice(notice: Types.HubNotice): string?
		if notice.kind == "Purchased" and notice.itemId then
			return Locale.format("shop.notice.Purchased", itemName(notice.itemId))
		elseif notice.kind == "Unlocked" and notice.itemId then
			return Locale.format("shop.notice.Unlocked", itemName(notice.itemId))
		elseif notice.kind == "MissionDone" and notice.missionId then
			local target = 0
			if hub then
				for _, mission in hub.missions do
					if mission.id == notice.missionId then
						target = mission.target
					end
				end
			end
			return Locale.format(
				"shop.notice.MissionDone",
				Locale.format("mission." .. notice.missionId, target)
			)
		elseif notice.kind == "Error" then
			return Locale.get("shop.err." .. (notice.reason or "Unknown"))
		end
		return nil
	end

	-- Rendering ------------------------------------------------------------------------------

	local order = 0
	local function addRow(height: number): Frame
		order += 1
		return UIKit.make("Frame", {
			Size = UDim2.new(1, 0, 0, height),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			LayoutOrder = order,
		}, content)
	end

	local function addMessage(text: string)
		local row = addRow(40)
		UIKit.makeLabel(text, row, {
			Position = UDim2.fromOffset(10, 0),
			Size = UDim2.new(1, -20, 1, 0),
			TextWrapped = true,
			TextColor3 = UIKit.COLOR_MUTED,
		})
	end

	local function renderShop(state: Types.HubStatePayload)
		addMessage(Locale.get("shop.note"))
		local height = math.max(64, UIKit.touchHeight(40, gui) + 16)
		for _, item in state.items do
			local config = ShopConfig.GetItem(item.id)
			local row = addRow(height)
			local name = itemName(item.id)
			if item.equipped then
				name ..= "  (" .. Locale.get("shop.equipped") .. ")"
			end
			UIKit.makeLabel(name, row, {
				Position = UDim2.fromOffset(10, 6),
				Size = UDim2.new(1, -190, 0, 24),
				Font = Enum.Font.GothamBold,
			})
			local detail = Locale.get("shop.kind." .. item.kind)
			if config and config.Text then
				detail ..= "  -  " .. config.Text
			end
			local detailLabel = UIKit.makeLabel(detail, row, {
				Position = UDim2.fromOffset(10, 32),
				Size = UDim2.new(1, -190, 0, 22),
			})
			if config then
				detailLabel.TextColor3 = config.Color -- preview of the title / trail colour
			end

			local action: string? = nil
			local text: string
			if item.equipped then
				action, text = "Unequip", Locale.get("shop.unequip")
			elseif item.owned then
				action, text = "Equip", Locale.get("shop.equip")
			elseif item.source == "Stars" then
				text = Locale.format("shop.needStars", item.starsRequired or 0)
			elseif not item.available then
				text = Locale.get("shop.soon")
				-- In Studio the server grants unconfigured items for free, so let the click through.
				if RunService:IsStudio() and state.profileAvailable then
					action = "Buy"
				end
			elseif item.priceRobux then
				action, text = "Buy", Locale.format("shop.buy", item.priceRobux)
			else
				action, text = "Buy", Locale.get("shop.buyNoPrice")
			end
			local actionButton = button(text, row, {
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -10, 0.5, 0),
				Size = UDim2.fromOffset(170, UIKit.touchHeight(40, gui)),
				BackgroundColor3 = if action == "Buy"
					then UIKit.COLOR_ACCENT
					else UIKit.COLOR_PANEL,
				Active = action ~= nil,
				AutoButtonColor = action ~= nil,
			})
			if action then
				local act = action
				actionButton.Activated:Connect(function()
					actionRemote:FireServer(act, item.id)
				end)
			end
		end
	end

	local function renderMissions(state: Types.HubStatePayload)
		for _, mission in state.missions do
			local row = addRow(78)
			UIKit.makeLabel(Locale.format("mission." .. mission.id, mission.target), row, {
				Position = UDim2.fromOffset(10, 6),
				Size = UDim2.new(1, -140, 0, 24),
				Font = Enum.Font.GothamBold,
			})
			UIKit.makeLabel(Locale.format("mission.reward", mission.stars), row, {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -10, 0, 6),
				Size = UDim2.fromOffset(120, 24),
				TextXAlignment = Enum.TextXAlignment.Right,
				TextColor3 = UIKit.COLOR_DAY,
			})
			local back = UIKit.make("Frame", {
				Position = UDim2.fromOffset(10, 38),
				Size = UDim2.new(1, -20, 0, 12),
				BackgroundColor3 = UIKit.COLOR_PANEL,
				BorderSizePixel = 0,
			}, row)
			UIKit.make("Frame", {
				Size = UDim2.fromScale(
					math.clamp(mission.progress / math.max(1, mission.target), 0, 1),
					1
				),
				BackgroundColor3 = if mission.done then UIKit.COLOR_DAY else UIKit.COLOR_ACCENT,
				BorderSizePixel = 0,
			}, back)
			UIKit.makeLabel(
				if mission.done
					then Locale.get("mission.done")
					else Locale.format("mission.todo", mission.progress, mission.target),
				row,
				{
					Position = UDim2.fromOffset(10, 54),
					Size = UDim2.new(1, -20, 0, 20),
					TextColor3 = if mission.done then UIKit.COLOR_DAY else UIKit.COLOR_MUTED,
				}
			)
		end
	end

	local function renderBoard()
		-- Board selector row.
		local selector = addRow(UIKit.touchHeight(40, gui) + 8)
		for index, def in ShopConfig.Boards do
			local entry = button(Locale.get("lb.board." .. def.Id), selector, {
				Position = UDim2.new(0, 4 + (index - 1) * 162, 0, 4),
				Size = UDim2.fromOffset(156, UIKit.touchHeight(40, gui)),
				BackgroundColor3 = if def.Id == board
					then UIKit.COLOR_ACCENT
					else UIKit.COLOR_PANEL,
			})
			local id = def.Id
			entry.Activated:Connect(function()
				board = id
				boardRequest:FireServer(id)
				HubUI._render()
			end)
		end
		local data = boards[board]
		if not data then
			addMessage(Locale.get("hub.loading"))
			return
		end
		if not data.available then
			addMessage(Locale.get("lb.error"))
			return
		end
		if #data.entries == 0 then
			addMessage(Locale.get("lb.empty"))
			return
		end
		for _, entry in data.entries do
			local row = addRow(34)
			local mine = entry.userId == me.UserId
			UIKit.makeLabel(
				Locale.format("lb.row", entry.rank, entry.name)
					.. (if mine then "  " .. Locale.get("lb.you") else ""),
				row,
				{
					Position = UDim2.fromOffset(10, 0),
					Size = UDim2.new(1, -120, 1, 0),
					Font = if mine then Enum.Font.GothamBold else Enum.Font.Gotham,
					TextColor3 = if mine then UIKit.COLOR_DAY else UIKit.COLOR_TEXT,
				}
			)
			UIKit.makeLabel(tostring(entry.score), row, {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -10, 0, 0),
				Size = UDim2.fromOffset(100, 34),
				TextXAlignment = Enum.TextXAlignment.Right,
			})
		end
	end

	function HubUI._render()
		for _, child in content:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		order = 0
		for id, entry in tabButtons do
			entry.BackgroundColor3 = if id == tab then UIKit.COLOR_ACCENT else UIKit.COLOR_CARD
		end
		local state = hub
		if tab == "board" then
			renderBoard()
		elseif not state then
			addMessage(Locale.get("hub.loading"))
		elseif not state.profileAvailable then
			addMessage(Locale.get("hub.unavailable"))
		elseif tab == "shop" then
			renderShop(state)
		else
			renderMissions(state)
		end
	end

	local function setTab(newTab: Tab)
		tab = newTab
		if newTab == "board" then
			boardRequest:FireServer(board)
		end
		HubUI._render()
	end
	local function bindTab(id: Tab)
		tabButtons[id].Activated:Connect(function()
			setTab(id)
		end)
	end
	bindTab("shop")
	bindTab("missions")
	bindTab("board")

	local function setOpen(open: boolean)
		panel.Visible = open
		if open then
			actionRemote:FireServer("Refresh")
			if tab == "board" then
				boardRequest:FireServer(board)
			end
			HubUI._render()
		end
	end
	openButton.Activated:Connect(function()
		setOpen(not panel.Visible)
	end)

	-- The 3D kiosk in the lobby (server-built ProximityPrompt) and the H key open the same panel.
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		if
			prompt:GetAttribute("HubKiosk") == true
			and PhaseController.GetSessionState() == "Lobby"
		then
			setOpen(true)
		end
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if
			not processed
			and input.KeyCode == Enum.KeyCode.H
			and PhaseController.GetSessionState() == "Lobby"
		then
			setOpen(not panel.Visible)
		end
	end)
	closeButton.Activated:Connect(function()
		setOpen(false)
	end)

	stateRemote.OnClientEvent:Connect(function(payload: Types.HubStatePayload)
		hub = payload
		stateAt = os.clock()
		if payload.notice then
			local text = describeNotice(payload.notice)
			if text then
				showToast(text)
			end
		end
		if panel.Visible and tab ~= "board" then
			HubUI._render()
		end
	end)

	boardData.OnClientEvent:Connect(function(payload: Types.LeaderboardPayload)
		boards[payload.board] = payload
		boardAt[payload.board] = os.clock()
		if panel.Visible and tab == "board" then
			HubUI._render()
		end
	end)

	actionRemote:FireServer("Refresh")
	print("[Nightfall] HubUI ready (button bottom-left, key H, kiosk in the lobby)")

	while true do
		task.wait(1)
		local inLobby = PhaseController.GetSessionState() == "Lobby"
		openButton.Visible = inLobby
		if not inLobby and panel.Visible then
			panel.Visible = false
		end
		if panel.Visible then
			local state = hub
			if state then
				local left = math.max(0, state.resetsIn - (os.clock() - stateAt))
				footer.Text = Locale.format("hub.stars", state.stars)
					.. "     "
					.. Locale.format("hub.resets", UIKit.formatClock(left))
			end
			if tab == "board" and os.clock() - (boardAt[board] or 0) > BOARD_REFRESH_SECONDS then
				boardRequest:FireServer(board)
			end
		end
	end
end

return HubUI
