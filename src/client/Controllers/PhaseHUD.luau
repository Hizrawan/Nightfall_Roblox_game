--!strict
-- PhaseHUD: one slim line at the top centre: day or night, which one, and how long until it changes. The line turns
-- red while bases can be destroyed. Display only; the countdown comes from the server's phase timestamps.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Locale = require(ReplicatedStorage.Shared.Locale)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)

local HEIGHT = 32
local MOON = Color3.fromRGB(176, 196, 255)

local PhaseHUD = {}

function PhaseHUD.Start()
	local gui = UIKit.make("ScreenGui", {
		Name = "RAXHUD",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5, -- below the lobby screen (10)
	}, Players.LocalPlayer:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)

	local pill = UIKit.make("Frame", {
		Name = "Phase",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 8),
		Size = UDim2.fromOffset(0, HEIGHT),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.corner(pill, UIKit.RADIUS_PILL)
	local rim = UIKit.goldStroke(pill, 1.2, 0.35)
	UIKit.make("UIPadding", { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 16) }, pill)
	UIKit.hList(pill, 8)

	-- Sun, or a moon: the dark circle carves the crescent.
	local disc = UIKit.make("Frame", {
		LayoutOrder = 1,
		Size = UDim2.fromOffset(20, 20),
		BackgroundColor3 = UIKit.COLOR_DAY,
		BorderSizePixel = 0,
	}, pill)
	UIKit.corner(disc, UIKit.RADIUS_PILL)
	local cut = UIKit.make("Frame", {
		Position = UDim2.fromOffset(6, -2),
		Size = UDim2.fromOffset(17, 17),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BorderSizePixel = 0,
	}, disc)
	UIKit.corner(cut, UIKit.RADIUS_PILL)

	local label = UIKit.make("TextLabel", {
		LayoutOrder = 2,
		Text = "",
		RichText = true,
		Size = UDim2.new(0, 0, 1, 0),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Font = UIKit.FONT_MEDIUM,
		TextColor3 = UIKit.COLOR_TEXT,
		TextSize = 15,
	}, pill)

	local last = ""
	local function render()
		local phase = PhaseController.GetPhase()
		local countdowns = PhaseController.GetCountdowns()
		pill.Visible = phase ~= nil and countdowns ~= nil
		if not phase or not countdowns then
			return
		end
		local day = phase.name == "Day"
		local title = if day
			then Locale.format("hud.dayLabel", phase.day)
			else Locale.format("hud.nightLabel", phase.night)
		local seconds = if day then countdowns.untilNight else countdowns.untilDawn
		local clock = if seconds then `<b>{UIKit.formatClock(seconds)}</b>` else ""
		local rest = Locale.format(if day then "hud.untilNight" else "hud.untilDawn", clock)
		local text = `<b>{title}</b>   {rest}`
		if text == last then
			return -- the clock only changes once per second
		end
		last = text
		label.Text = text
		disc.BackgroundColor3 = if day then UIKit.COLOR_DAY else MOON
		cut.Visible = not day
		local raid = phase.name == "RaidActive"
		label.TextColor3 = if raid then UIKit.COLOR_ERROR else UIKit.COLOR_TEXT
		rim.Transparency = if raid then 0 else 0.35
	end
	PhaseController.Changed:Connect(render)
	RunService.Heartbeat:Connect(render)
	render()
end

return PhaseHUD
