--!strict
-- AchievementUI (L4): button with a centered list of all achievements, earned ones marked. Display only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LIST = require(ReplicatedStorage.Shared.AchievementConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local PhaseController = require(script.Parent.PhaseController)
local ProgressionController = require(script.Parent.ProgressionController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local AchievementUI = {}

function AchievementUI.Start()
	local gui = UIKit.make("ScreenGui", {
		Name = "AchievementUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9,
	}, Players.LocalPlayer:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)
	local toggle = UIKit.menuButton(gui, Locale.get("menu.badge"), "Badge")

	local closePanel: () -> () = function() end
	local panel = UIKit.stationPanel(gui, {
		Name = "Panel",
		Width = 0.52,
		Height = 0.84,
		MaxW = 660,
		MaxH = 700,
		MinW = 300,
		MinH = 320,
		OnClose = function()
			closePanel()
		end,
	})
	closePanel = function()
		panel.Visible = false
	end
	UIKit.flourishTitle(panel, Locale.get("menu.badge"), {
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -72, 0, 32),
	})
	local list = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(4, 46),
		Size = UDim2.new(1, -8, 1, -52),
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

	local function render()
		local payload: any = ProgressionController.Get()
		local data = if payload then payload.progression else nil
		local earned = if data then data.achievements else {}
		for _, child in list:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		for order, def in LIST do
			local got = earned[def.Id] == true
			local card = UIKit.make("Frame", {
				LayoutOrder = order,
				Size = UDim2.new(1, -4, 0, 56),
				BackgroundColor3 = UIKit.COLOR_CARD,
				BorderSizePixel = 0,
			}, list)
			UIKit.corner(card, UIKit.RADIUS_MD)
			UIKit.glassBody(card)
			UIKit.corner(card, UIKit.RADIUS_MD)
			UIKit.stroke(
				card,
				if got then UIKit.COLOR_GOLD else UIKit.COLOR_EDGE,
				1,
				if got then 0.25 else 0.5
			)
			UIKit.makeLabel(
				`{if got then "[x]" else "[ ]"} {Locale.get(`badge.{def.Id}.name`)}   ·   +{def.Coins} Coins`,
				card,
				{
					Position = UDim2.fromOffset(10, 4),
					Size = UDim2.new(1, -20, 0, 26),
					Font = UIKit.FONT_TITLE,
					TextSize = 16,
					TextColor3 = if got then UIKit.COLOR_GOLD_BRIGHT else UIKit.COLOR_TEXT,
				}
			)
			UIKit.makeLabel(Locale.format(`badge.{def.Id}.text`, def.Goal), card, {
				Position = UDim2.fromOffset(10, 29),
				Size = UDim2.new(1, -20, 0, 24),
				TextSize = 12,
				TextWrapped = true,
				TextColor3 = UIKit.COLOR_MUTED,
			})
		end
	end
	toggle.Activated:Connect(function()
		if not PhaseController.IsLobby() then
			return
		end
		panel.Visible = not panel.Visible
		if panel.Visible then
			render()
			UIState.set("panel", "Achievements") -- other panels that share this corner close themselves
		end
	end)
	UIState.track("Achievements", panel)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= "Achievements" then
			panel.Visible = false
		end
	end)
	local function updateLobby()
		local inLobby = PhaseController.IsLobby()
		if not inLobby then
			panel.Visible = false
		end
	end
	PhaseController.SessionChanged:Connect(updateLobby)
	updateLobby()
	ProgressionController.Changed:Connect(function()
		if panel.Visible then
			render()
		end
	end)
	render()
end

return AchievementUI
