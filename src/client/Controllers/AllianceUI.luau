--!strict
-- AllianceUI (docs/DISTRICTS.md): the boss alliance. The button (H) only exists at night, and not in Solo Mode. When a boss appears the offer
-- opens by itself; joining means a truce between all teams that joined and a share of the boss. Requests only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local AllianceUI = {}

function AllianceUI.Start()
	local remote = Remotes.get("AllianceUpdated")
	local me = Players.LocalPlayer
	local state: Types.AlliancePayload = { teams = {} }

	local gui = UIKit.make("ScreenGui", {
		Name = "AllianceUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9,
	}, me:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)
	local markers = UIKit.make("Folder", { Name = "Markers" }, gui)
	local toggle = UIKit.menuButton(gui, Locale.get("ally.title"), "Alliance")

	local panel = UIKit.stationPanel(gui, {
		Name = "Panel",
		Width = 0.7,
		Height = 0.7,
		MaxW = 460,
		MaxH = 330,
		MinH = 300,
		OnClose = function()
			UIState.set("panel", nil)
		end,
	})
	UIKit.flourishTitle(panel, Locale.get("ally.title"), {
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -72, 0, 32),
	})
	local headline = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(16, 46),
		Size = UDim2.new(1, -32, 0, 28),
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local body = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(16, 80),
		Size = UDim2.new(1, -32, 0, 84),
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	local teams = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(16, 168),
		Size = UDim2.new(1, -32, 0, 44),
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = UIKit.COLOR_RARITY_RARE,
	})
	local height = UIKit.touchHeight(46, gui)
	local accept = UIKit.primaryButton(panel, Locale.get("ally.accept"), function()
		Remotes.get("AllianceRespond"):FireServer(true)
	end, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0.5, 6, 1, -10),
		Size = UDim2.new(0.5, -22, 0, height),
	})
	local decline = UIKit.dangerButton(panel, Locale.get("ally.decline"), function()
		Remotes.get("AllianceRespond"):FireServer(false)
		UIState.set("panel", nil)
	end, {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(0.5, -6, 1, -10),
		Size = UDim2.new(0.5, -22, 0, height),
	})
	local leave = UIKit.dangerButton(panel, Locale.get("ally.leave"), function()
		Remotes.get("AllianceLeave"):FireServer()
	end, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -10),
		Size = UDim2.new(0.6, 0, 0, height),
	})

	local function render()
		local boss, answer = state.boss, state.answer
		local label = toggle:FindFirstChild("Label")
		if label and label:IsA("TextLabel") then
			label.Text = Locale.get("ally.title") .. (if boss and not answer then " (!)" else "")
		end
		headline.Text = if boss
			then Locale.format("ally.boss", Locale.get("monster." .. boss))
			else Locale.get("ally.noBoss")
		body.Text =
			Locale.get(if not boss then "ally.body.none" else "ally.body." .. (answer or "Ask"))
		teams.Text = if boss and #state.teams > 0
			then Locale.format("ally.teams", table.concat(state.teams, ", "))
			else ""
		accept.Visible = boss ~= nil and (answer == nil or answer == "Declined")
		decline.Visible = boss ~= nil and answer == nil
		accept.Position = if decline.Visible
			then UDim2.new(0.5, 6, 1, -10)
			else UDim2.new(0.25, 11, 1, -10)
		leave.Visible = boss ~= nil and answer == "Joined"
	end

	local function mark()
		markers:ClearAllChildren()
		if me:GetAttribute("Allied") ~= true then
			return
		end
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local head = if character then character:FindFirstChild("Head") else nil
			if player ~= me and player:GetAttribute("Allied") == true and head then
				local board = UIKit.make("BillboardGui", {
					Adornee = head,
					AlwaysOnTop = true,
					Size = UDim2.fromOffset(160, 24),
					StudsOffset = Vector3.new(0, 3, 0),
				}, markers)
				UIKit.makeLabel(player.DisplayName, board, {
					Size = UDim2.fromScale(1, 1),
					TextColor3 = UIKit.COLOR_RARITY_RARE,
					TextXAlignment = Enum.TextXAlignment.Center,
				})
			end
		end
	end

	-- Night only: nothing to join by day. Never in Solo Mode: there is no other team.
	local function isAvailable(): boolean
		local phase = PhaseController.GetPhase()
		return PhaseController.GetSessionState() == "InSession"
			and phase ~= nil
			and phase.name ~= "Day"
			and workspace:GetAttribute("SoloMode") ~= true
	end
	local function refreshVisibility()
		local available = isAvailable()
		toggle:SetAttribute("Shown", available)
		if not available and panel.Visible then
			UIState.set("panel", nil)
		end
	end
	local function flip()
		if isAvailable() then
			UIState.set("panel", if panel.Visible then nil else "Alliance")
		end
	end
	toggle.Activated:Connect(flip)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == Enum.KeyCode.H then
			flip()
		end
	end)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" then
			panel.Visible = value == "Alliance"
			render()
		end
	end)
	PhaseController.Changed:Connect(refreshVisibility)
	PhaseController.SessionChanged:Connect(refreshVisibility)
	remote.OnClientEvent:Connect(function(payload: Types.AlliancePayload)
		local isNew = payload.boss ~= nil and state.boss == nil and payload.answer == nil
		state = payload
		refreshVisibility()
		render()
		mark()
		if isNew then
			UIState.set("panel", "Alliance")
		end
	end)
	render()
	while true do
		task.wait(2) -- characters change
		refreshVisibility()
		mark()
	end
end

return AllianceUI
