--!strict
-- VictoryUI (M17, GDD 16 "Victory screen"): announces every victory to everybody as it happens
-- (VictoryAnnounced) and shows the Victory Summary when the session ends (VictorySummary). The
-- summary stays until the session returns to the lobby or the player closes it. Display only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local PhaseController = require(script.Parent.PhaseController)
local PadInput = require(script.Parent.PadInput)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local BANNER_SECONDS = 8

local VictoryUI = {}

local function announceText(entry: Types.VictoryEntry): string
	if entry.type == "Flee" then
		return Locale.format("victory.Flee", entry.winnerName)
	end
	return Locale.format("victory." .. entry.type, entry.winnerName, entry.targetName or "?")
end

local function summaryLine(entry: Types.VictoryEntry): string
	if entry.type == "Flee" then
		return Locale.format("summary.entry.Flee", entry.winnerName, entry.night)
	end
	return Locale.format(
		"summary.entry." .. entry.type,
		entry.winnerName,
		entry.targetName or "?",
		entry.night
	)
end

function VictoryUI.Start()
	local announceRemote = Remotes.get("VictoryAnnounced")
	local summaryRemote = Remotes.get("VictorySummary")
	local me = Players.LocalPlayer
	local myVictories: { string } = {}
	local bannerToken = 0
	local wipeAt = 0

	local gui = UIKit.make("ScreenGui", {
		Name = "VictoryUI",
		ResetOnSpawn = false,
		DisplayOrder = 10,
	}, me:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)

	local banner = UIKit.makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 150),
		Size = UDim2.new(0.8, 0, 0, 44),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_DAY,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
	UIKit.corner(banner, UIKit.RADIUS_SM)
	UIKit.stroke(banner, UIKit.COLOR_DAY)

	local panel = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(540, 440),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.03,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.gilded(panel, UIKit.RADIUS_LG)
	UIKit.makeLabel(Locale.get("summary.title"), panel, {
		Position = UDim2.fromOffset(16, 10),
		Size = UDim2.new(1, -32, 0, 34),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
	})
	local stats = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(16, 48),
		Size = UDim2.new(1, -32, 0, 24),
		TextColor3 = UIKit.COLOR_MUTED,
	})
	local list = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(16, 80),
		Size = UDim2.new(1, -32, 0, 190),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BackgroundTransparency = 0.3,
		BorderSizePixel = 0,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
	}, panel)
	UIKit.corner(list, UIKit.RADIUS_MD)
	UIKit.stroke(list, nil, UIKit.STROKE, 0.55)
	UIKit.make("UIListLayout", { Padding = UDim.new(0, 2) }, list)
	local mineLabel = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(16, 282),
		Size = UDim2.new(1, -32, 0, 24),
		Font = UIKit.FONT_MEDIUM,
	})
	local mineStats = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(16, 310),
		Size = UDim2.new(1, -32, 0, 24),
	})
	local returning = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(16, 340),
		Size = UDim2.new(1, -32, 0, 22),
		TextColor3 = UIKit.COLOR_MUTED,
	})
	local closeButton = UIKit.primaryButton(panel, Locale.get("summary.close"), function()
		panel.Visible = false
	end, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -12),
		Size = UDim2.fromOffset(180, UIKit.touchHeight(44, gui)),
		TextScaled = true,
	})
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 20 }, closeButton)

	local function typeName(kind: string): string
		return Locale.get("obj." .. string.lower(kind) .. ".name")
	end

	PadInput.addPanel({
		frame = panel,
		passive = true,
		close = function()
			panel.Visible = false
		end,
	})
	PadInput.watch(function(pad: boolean)
		closeButton.Text = Locale.get("summary.close")
			.. (if pad then `  ({PadInput.name("Close")})` else "")
	end)
	announceRemote.OnClientEvent:Connect(function(entry: Types.VictoryEntry)
		bannerToken += 1
		local mine = bannerToken
		banner.Text = announceText(entry)
		banner.Visible = true
		task.delay(BANNER_SECONDS, function()
			if mine == bannerToken then
				banner.Visible = false
			end
		end)
		if table.find(entry.playerIds, me.UserId) then
			table.insert(myVictories, entry.type)
			UIState.set("myVictories", table.clone(myVictories))
		end
	end)

	summaryRemote.OnClientEvent:Connect(function(payload: Types.VictorySummaryPayload)
		for _, child in list:GetChildren() do
			if child:IsA("TextLabel") then
				child:Destroy()
			end
		end
		stats.Text =
			Locale.format("summary.stats", UIKit.formatClock(payload.duration), payload.nights)
		if #payload.victories == 0 then
			UIKit.makeLabel(Locale.get("summary.none"), list, { Size = UDim2.new(1, -8, 0, 24) })
		end
		for _, entry in payload.victories do
			UIKit.makeLabel(summaryLine(entry), list, { Size = UDim2.new(1, -8, 0, 24) })
		end
		local mine = payload.mine
		if mine and #mine.victories > 0 then
			local names: { string } = {}
			for _, kind in mine.victories do
				table.insert(names, typeName(kind))
			end
			mineLabel.Text = Locale.format("summary.mine", table.concat(names, ", "))
		else
			mineLabel.Text = Locale.get("summary.mineNone")
		end
		if mine then
			mineStats.Text =
				Locale.format("summary.mineStats", mine.nightsSurvived, mine.kills, mine.deaths)
		else
			mineStats.Text = ""
		end
		wipeAt = workspace:GetServerTimeNow() + GameConfig.Session.EndingDuration
		panel.Visible = true
	end)

	-- A new session wipes the personal victory list; the summary closes with the lobby.
	PhaseController.SessionChanged:Connect(function(state: Types.SessionStatePayload)
		if state.state == "Lobby" or state.state == "Starting" then
			panel.Visible = false
			table.clear(myVictories)
			UIState.set("myVictories", {})
		end
	end)

	while true do
		task.wait(0.5)
		if panel.Visible then
			local left = math.max(0, math.ceil(wipeAt - workspace:GetServerTimeNow()))
			returning.Text = Locale.format("summary.returning", left)
		end
	end
end

return VictoryUI
