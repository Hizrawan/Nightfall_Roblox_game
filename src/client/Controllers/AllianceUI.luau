--!strict
-- AllianceUI (M12): H or the button opens the panel (invite, accept/decline, leave).
-- Allies get a blue name marker. Display and requests only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local UIKit = require(script.Parent.UIKit)

local AllianceUI = {}

function AllianceUI.Start()
	local me = Players.LocalPlayer
	local playerGui = me:WaitForChild("PlayerGui")
	local gui = UIKit.make("ScreenGui", {
		Name = "AllianceUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9, -- above the HUD/menu buttons, below the lobby modal (10)
	}, playerGui)
	UIKit.applyScale(gui)
	local markers = UIKit.make("Folder", { Name = "Markers" }, gui)
	local state: any = { allies = {}, invites = {} }

	local toggle = UIKit.menuButton(gui, Locale.get("ally.title"), "left", 2, 1)
	local panel = UIKit.make("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.42, 0.52),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.make(
		"UISizeConstraint",
		{ MaxSize = Vector2.new(480, 480), MinSize = Vector2.new(280, 240) },
		panel
	)
	UIKit.panelChrome(panel, 10)
	UIKit.flourishTitle(panel, Locale.get("ally.title"), {
		Position = UDim2.fromOffset(36, 2),
		Size = UDim2.new(1, -72, 0, 32),
	})
	local closeButton = UIKit.closeButton(panel, function() end)
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, -2, 0, 2)
	closeButton.Size = UDim2.fromOffset(UIKit.touchHeight(30, gui), UIKit.touchHeight(30, gui))
	closeButton.ZIndex = 5
	local list = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(4, 40),
		Size = UDim2.new(1, -8, 1, -46),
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

	local function row(text: string, onClick: (() -> ())?)
		local button = UIKit.make("TextButton", {
			Size = UDim2.new(1, -4, 0, 46),
			BackgroundColor3 = if onClick then UIKit.COLOR_CARD else UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			Font = UIKit.FONT_MEDIUM,
			TextColor3 = UIKit.COLOR_TEXT,
			TextSize = 15,
			TextWrapped = true,
			Text = text,
			AutoButtonColor = false,
		}, list)
		UIKit.corner(button, UIKit.RADIUS_SM)
		UIKit.stroke(button, UIKit.COLOR_EDGE, 1, 0.45)
		if onClick then
			UIKit.hover(button)
			button.Activated:Connect(onClick)
		end
	end

	local function render()
		local label = toggle:FindFirstChild("Label")
		if label and label:IsA("TextLabel") then
			label.Text = Locale.get("ally.title") .. (if #state.invites > 0 then " (!)" else "")
		end
		for _, child in list:GetChildren() do
			if child:IsA("TextButton") then
				child:Destroy()
			end
		end
		if state.notice then
			row(Locale.get("ally." .. state.notice))
		end
		for _, pending in state.invites do
			for _, accept in { true, false } do
				local key = if accept then "ally.accept" else "ally.decline"
				row(Locale.format(key, pending.name), function()
					Remotes.get("AllianceRespond"):FireServer(pending.userId, accept)
				end)
			end
		end
		local allied: { [number]: boolean } = {}
		for _, ally in state.allies do
			allied[ally.userId] = true
			row(Locale.format("ally.member", ally.name))
		end
		if #state.allies > 0 then
			row(Locale.get("ally.leave"), function()
				Remotes.get("AllianceLeave"):FireServer()
			end)
		end
		-- The server rejects teammates and players who are already allied.
		for _, player in Players:GetPlayers() do
			if player ~= me and not allied[player.UserId] then
				row(Locale.format("ally.invite", player.DisplayName), function()
					Remotes.get("AllianceInvite"):FireServer(player.UserId)
				end)
			end
		end
	end

	local function mark()
		markers:ClearAllChildren()
		for _, ally in state.allies do
			local player = Players:GetPlayerByUserId(ally.userId)
			local character = if player then player.Character else nil
			local head = if character then character:FindFirstChild("Head") else nil
			if head then
				local board = UIKit.make("BillboardGui", {
					Adornee = head,
					AlwaysOnTop = true,
					Size = UDim2.fromOffset(160, 24),
					StudsOffset = Vector3.new(0, 3, 0),
				}, markers)
				UIKit.makeLabel(ally.name, board, {
					Size = UDim2.fromScale(1, 1),
					TextColor3 = UIKit.COLOR_RARITY_RARE,
					TextXAlignment = Enum.TextXAlignment.Center,
				})
			end
		end
	end

	local function flip()
		panel.Visible = not panel.Visible
		render()
	end
	closeButton.Activated:Connect(function()
		panel.Visible = false
	end)
	toggle.Activated:Connect(flip)
	UserInputService.InputBegan:Connect(function(input, processed)
		if not processed and input.KeyCode == Enum.KeyCode.H then
			flip()
		end
	end)
	Remotes.get("AllianceUpdated").OnClientEvent:Connect(function(payload)
		state = payload
		render()
		mark()
	end)
	render()
	while true do
		task.wait(2) -- allies respawn and get new heads
		mark()
	end
end

return AllianceUI
