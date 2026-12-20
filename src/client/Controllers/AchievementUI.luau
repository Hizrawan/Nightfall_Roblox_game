--!strict
-- AchievementUI (L4): button with a list of all achievements, earned ones marked. Display only.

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
	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "AchievementUI", ResetOnSpawn = false },
		Players.LocalPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)
	local toggle = UIKit.menuButton(gui, Locale.get("menu.badge"), "left", 0, 0)
	local panel = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(12, 160),
		Size = UDim2.fromOffset(300, 320),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		Visible = false,
	}, gui)
	UIKit.panelChrome(panel)
	UIKit.make("UIListLayout", { Padding = UDim.new(0, 4) }, panel)

	local function render()
		local payload: any = ProgressionController.Get()
		local data = if payload then payload.progression else nil
		local earned = if data then data.achievements else {}
		for _, child in panel:GetChildren() do
			if child:IsA("TextLabel") then
				child:Destroy()
			end
		end
		for _, def in LIST do
			UIKit.makeLabel(
				`{if earned[def.Id] then "[OK]" else "[  ]"} {def.Name} (+{def.Coins})\n{def.Text}`,
				panel,
				{
					Size = UDim2.new(1, -8, 0, 48),
					BackgroundColor3 = UIKit.COLOR_CARD,
					BackgroundTransparency = if earned[def.Id] then 0 else 0.5,
					TextWrapped = true,
				}
			)
		end
	end
	toggle.Activated:Connect(function()
		if not PhaseController.IsLobby() then
			return
		end
		panel.Visible = not panel.Visible
		if panel.Visible then
			UIState.set("panel", "Achievements") -- other panels that share this corner close themselves
		end
	end)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= "Achievements" then
			panel.Visible = false
		end
	end)
	local function updateLobby()
		local inLobby = PhaseController.IsLobby()
		toggle.Visible = inLobby
		if not inLobby then
			panel.Visible = false
		end
	end
	PhaseController.SessionChanged:Connect(updateLobby)
	updateLobby()
	ProgressionController.Changed:Connect(render)
	render()
end

return AchievementUI
