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
	local gui = UIKit.make("ScreenGui", { Name = "AllianceUI", ResetOnSpawn = false }, playerGui)
	local markers = UIKit.make("Folder", { Name = "Markers" }, gui)
	local state: any = { allies = {}, invites = {} }

	local toggle = UIKit.make("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 80),
		Size = UDim2.fromOffset(120, 44),
		BackgroundColor3 = UIKit.COLOR_ACCENT,
		TextColor3 = UIKit.COLOR_TEXT,
		TextSize = 16,
	}, gui)
	local panel = UIKit.make("ScrollingFrame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 130),
		Size = UDim2.fromOffset(260, 260),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Visible = false,
	}, gui)
	UIKit.make("UIListLayout", { Padding = UDim.new(0, 4) }, panel)

	local function row(text: string, onClick: (() -> ())?)
		local button = UIKit.make("TextButton", {
			Size = UDim2.new(1, -8, 0, 44),
			BackgroundColor3 = UIKit.COLOR_CARD,
			TextColor3 = UIKit.COLOR_TEXT,
			TextSize = 15,
			TextWrapped = true,
			Text = text,
		}, panel)
		if onClick then
			button.Activated:Connect(onClick)
		end
	end

	local function render()
		toggle.Text = Locale.get("ally.title") .. (if #state.invites > 0 then " (!)" else "")
		for _, child in panel:GetChildren() do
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
					TextColor3 = Color3.fromRGB(80, 170, 255),
					TextXAlignment = Enum.TextXAlignment.Center,
				})
			end
		end
	end

	local function flip()
		panel.Visible = not panel.Visible
		render()
	end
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
