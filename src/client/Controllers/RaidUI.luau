--!strict
-- RaidUI (M11): banner for the raid warning, start and end, and for bosses. Display only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local SoundConfig = require(ReplicatedStorage.Shared.SoundConfig)
local UIKit = require(script.Parent.UIKit)
local WorldSound = require(script.Parent.WorldSound)

local BANNER_SECONDS = 6

local RaidUI = {}

function RaidUI.Start()
	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "RaidUI", ResetOnSpawn = false, DisplayOrder = 8 },
		Players.LocalPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)
	local banner = UIKit.makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.18),
		Size = UDim2.new(0.8, 0, 0, 40),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_TEXT,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
	UIKit.corner(banner, UIKit.RADIUS_SM)
	UIKit.stroke(banner, UIKit.COLOR_DANGER)
	local token = 0
	local function show(text: string)
		token += 1
		local mine = token
		banner.Text = text
		banner.Visible = true
		task.delay(BANNER_SECONDS, function()
			if mine == token then
				banner.Visible = false
			end
		end)
	end
	Remotes.get("RaidAlert").OnClientEvent:Connect(function(event: string)
		show(Locale.get("raid." .. event))
		if event == "Started" then
			WorldSound.PlaySpec(SoundConfig.Combat.RaidStart)
		end
	end)
	Remotes.get("BossAlert").OnClientEvent
		:Connect(function(event: string, defId: string, teamName: string?)
			-- Solo Mode has no alliance to join or share with.
			local solo = workspace:GetAttribute("SoloMode") == true
				and (event == "Spawned" or event == "Defeated")
			show(
				Locale.format(
					(if solo then "boss.solo." else "boss.") .. event,
					Locale.get("monster." .. defId),
					teamName or ""
				)
			)
			if event == "Spawned" or event == "Marching" then
				WorldSound.PlaySpec(SoundConfig.Combat.BossRoar)
			end
		end)
end

return RaidUI
