--!strict
-- NightReportUI (M16): the Night Report panel shown after Night Ending (GDD 15.1) with the
-- player's own row and, when it could be loaded, their permanent statistics. Display only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local UIKit = require(script.Parent.UIKit)

local AUTO_HIDE_SECONDS = 30

local NightReportUI = {}

function NightReportUI.Start()
	local remote = Remotes.get("NightReport")
	local token = 0

	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "NightReportUI", ResetOnSpawn = false },
		Players.LocalPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)
	local panel = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(500, 410),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.make("UICorner", { CornerRadius = UDim.new(0, 8) }, panel)

	local title = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(16, 10),
		Size = UDim2.new(1, -32, 0, 34),
		Font = Enum.Font.GothamBold,
		TextColor3 = UIKit.COLOR_NIGHT,
	})
	local lines: { TextLabel } = {}
	for index = 1, 9 do
		lines[index] = UIKit.makeLabel("", panel, {
			Position = UDim2.fromOffset(16, 48 + (index - 1) * 28),
			Size = UDim2.new(1, -32, 0, 24),
		})
	end
	local closeButton = UIKit.make("TextButton", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -12),
		Size = UDim2.fromOffset(160, UIKit.touchHeight(44, gui)),
		BackgroundColor3 = UIKit.COLOR_ACCENT,
		BorderSizePixel = 0,
		Text = Locale.get("night.close"),
		TextColor3 = UIKit.COLOR_TEXT,
		Font = Enum.Font.GothamBold,
		TextScaled = true,
	}, panel)
	UIKit.make("UICorner", { CornerRadius = UDim.new(0, 6) }, closeButton)
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 20 }, closeButton)
	closeButton.Activated:Connect(function()
		panel.Visible = false
	end)

	remote.OnClientEvent:Connect(function(payload: Types.NightReportPayload)
		local record = payload.record
		title.Text = Locale.format("night.title", record.nightNumber)

		local text: { string } = {
			if record.partial then Locale.get("night.partial") else "",
			Locale.format(
				"night.deaths",
				record.deaths.pvp + record.deaths.monster + record.deaths.environment,
				record.deaths.pvp,
				record.deaths.monster,
				record.deaths.environment
			),
			Locale.format("night.monsterKills", record.monsterKills),
			Locale.format("night.bases", record.basesRaided, record.basesDefended),
			Locale.format("night.escapes", record.escapes),
			Locale.format("night.defeated", record.playersDefeated),
			Locale.format("night.resources", record.resourcesGathered),
		}
		local mine = payload.mine
		if mine then
			table.insert(
				text,
				Locale.get(if mine.survived then "night.mine.survived" else "night.mine.died")
					.. "  "
					.. Locale.format("night.mine.stats", mine.kills, mine.deaths)
			)
		else
			table.insert(text, Locale.get("night.mine.absent"))
		end
		local lifetime = payload.lifetime
		if payload.statsAvailable and lifetime then
			table.insert(
				text,
				Locale.format(
					"night.lifetime.line1",
					lifetime.nightsSurvived,
					lifetime.successfulEscapes,
					lifetime.ctfVictories,
					lifetime.surrenderVictories
				)
			)
			table.insert(
				text,
				Locale.format(
					"night.lifetime.line2",
					lifetime.playersDefeated,
					lifetime.timesSurrendered,
					lifetime.totalDeaths,
					lifetime.totalResourcesGathered
				)
			)
		else
			table.insert(text, Locale.get("night.lifetime.unavailable"))
		end
		for index, label in lines do
			label.Text = text[index] or ""
		end

		panel.Visible = true
		token += 1
		local mineToken = token
		task.delay(AUTO_HIDE_SECONDS, function()
			if mineToken == token then
				panel.Visible = false
			end
		end)
	end)
end

return NightReportUI
