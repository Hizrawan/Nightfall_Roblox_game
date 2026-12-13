--!strict
-- RaidUI (M11): banner for the raid warning, start and end. Display only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local UIKit = require(script.Parent.UIKit)

local BANNER_SECONDS = 6

local RaidUI = {}

function RaidUI.Start()
	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "RaidUI", ResetOnSpawn = false },
		Players.LocalPlayer:WaitForChild("PlayerGui")
	)
	local banner = UIKit.makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.18),
		Size = UDim2.new(0.8, 0, 0, 40),
		BackgroundColor3 = UIKit.COLOR_DANGER,
		BackgroundTransparency = 0.15,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
	local token = 0
	Remotes.get("RaidAlert").OnClientEvent:Connect(function(event: string)
		token += 1
		local mine = token
		banner.Text = Locale.get("raid." .. event)
		banner.Visible = true
		task.delay(BANNER_SECONDS, function()
			if mine == token then
				banner.Visible = false
			end
		end)
	end)
end

return RaidUI
