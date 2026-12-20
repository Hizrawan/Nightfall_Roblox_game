--!strict
-- PhaseHUD: top-centre fantasy day/night plaque with a sun/moon medallion, phase title and the
-- two countdowns (GDD Bab 16, HUD "fase & timer"). Purely visual: it renders PhaseController
-- state derived from server timestamps and decides nothing.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Locale = require(ReplicatedStorage.Shared.Locale)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)

local make = UIKit.make
local makeLabel = UIKit.makeLabel

local frame: any
local accent: any
local titleLabel: any
local prefixLabel: any
local countdownLabel: any
local dayDisc: any
local nightDisc: any

-- Skip text writes when nothing changed (the countdown only changes once per second).
local lastTitle = ""
local lastCountdown = ""

local PhaseHUD = {}

-- Splits a "%s" Locale pattern (for example "Night falls in %s") into prefix and suffix around
-- the clock so the digits can be drawn large while the label stays small.
local function splitPattern(pattern: string): (string, string)
	local at = string.find(pattern, "%%s")
	if not at then
		return pattern, ""
	end
	return string.sub(pattern, 1, at - 1), string.sub(pattern, at + 2)
end

local function render()
	local phase = PhaseController.GetPhase()
	local countdowns = PhaseController.GetCountdowns()
	if not phase or not countdowns then
		frame.Visible = false
		return
	end
	frame.Visible = true

	local isDay = phase.name == "Day"
	local label = if isDay
		then Locale.format("hud.dayLabel", phase.day)
		else Locale.format("hud.nightLabel", phase.night)
	local title = string.upper(`{label} - {Locale.get("hud.phase." .. phase.name)}`)

	local clock = ""
	local pattern = ""
	if isDay and countdowns.untilNight then
		pattern = Locale.get("hud.untilNight")
		clock = UIKit.formatClock(countdowns.untilNight)
	elseif countdowns.untilDawn then
		pattern = Locale.get("hud.untilDawn")
		clock = UIKit.formatClock(countdowns.untilDawn)
	end
	local prefix = string.upper((splitPattern(pattern)))
	local countdownSignature = prefix .. "|" .. clock

	if title ~= lastTitle then
		lastTitle = title
		titleLabel.Text = title
		local tint = if isDay then UIKit.COLOR_GOLD_BRIGHT else Color3.fromRGB(226, 234, 255)
		titleLabel.TextColor3 = tint
		accent.BackgroundColor3 = if isDay then UIKit.COLOR_DAY else UIKit.COLOR_NIGHT
		dayDisc.Visible = isDay
		nightDisc.Visible = not isDay
	end
	if countdownSignature ~= lastCountdown then
		lastCountdown = countdownSignature
		prefixLabel.Text = prefix
		countdownLabel.Text = clock
	end
end

local function build()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = make("ScreenGui", {
		Name = "RAXHUD",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5, -- below the lobby screen (10)
	}, nil)

	UIKit.applyScale(gui)

	frame = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 10),
		Size = UDim2.fromScale(0.36, 0.09),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.06,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(0, 16) }, frame)
	UIKit.goldStroke(frame, 1.5, 0.15)
	-- Phones are narrow: keep the plaque readable instead of letting Scale shrink it.
	make(
		"UISizeConstraint",
		{ MinSize = Vector2.new(264, 58), MaxSize = Vector2.new(400, 74) },
		frame
	)
	local sheen = make("Frame", {
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 0, 22),
		BackgroundColor3 = Color3.fromRGB(150, 180, 255),
		BackgroundTransparency = 0.93,
		BorderSizePixel = 0,
		Active = false,
	}, frame)
	make("UICorner", { CornerRadius = UDim.new(0, 14) }, sheen)

	-- Sun / moon medallion on the left.
	local medallion = make("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 10, 0.5, 0),
		Size = UDim2.fromOffset(42, 42),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
	}, frame)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, medallion)
	UIKit.goldStroke(medallion, 1.3, 0.2)

	dayDisc = make("Frame", {
		Name = "DayDisc",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(24, 24),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
	}, medallion)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, dayDisc)
	UIKit.goldGradient(dayDisc, 90)
	local core = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(10, 10),
		BackgroundColor3 = Color3.fromRGB(255, 248, 224),
		BorderSizePixel = 0,
	}, dayDisc)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, core)

	nightDisc = make("Frame", {
		Name = "NightDisc",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(24, 24),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		Visible = false,
	}, medallion)
	UIKit.corner(nightDisc, UIKit.RADIUS_PILL)
	UIKit.gradient(nightDisc, Color3.fromRGB(214, 226, 255), Color3.fromRGB(132, 158, 242), 90)
	-- Dark offset circle carves a crescent out of the moon disc.
	local cut = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 5, 0.5, -4),
		Size = UDim2.fromOffset(20, 20),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
	}, nightDisc)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, cut)

	titleLabel = makeLabel("", frame, {
		Position = UDim2.new(0, 62, 0, 5),
		Size = UDim2.new(1, -74, 0, 17),
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		Font = UIKit.FONT_TITLE,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	make("UITextSizeConstraint", { MaxTextSize = 15, MinTextSize = 8 }, titleLabel)

	prefixLabel = make("TextLabel", {
		Text = "",
		Position = UDim2.new(0, 62, 0, 22),
		Size = UDim2.new(1, -74, 0, 11),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_BODY,
		TextColor3 = UIKit.COLOR_MUTED,
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextScaled = true,
	}, frame)
	make("UITextSizeConstraint", { MaxTextSize = 10, MinTextSize = 7 }, prefixLabel)

	countdownLabel = makeLabel("", frame, {
		Position = UDim2.new(0, 62, 0, 31),
		Size = UDim2.new(1, -74, 0, 23),
		TextColor3 = Color3.fromRGB(255, 248, 232),
		Font = UIKit.FONT_TITLE,
		TextSize = 22,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	make("UITextSizeConstraint", { MaxTextSize = 24, MinTextSize = 13 }, countdownLabel)

	-- Day (amber) / night (moonlight) underline.
	accent = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -2),
		Size = UDim2.new(0.88, 0, 0, 2),
		BackgroundColor3 = UIKit.COLOR_DAY,
		BorderSizePixel = 0,
	}, frame)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, accent)

	gui.Parent = playerGui
end

function PhaseHUD.Start()
	build()
	PhaseController.Changed:Connect(function()
		lastTitle = ""
		lastCountdown = ""
		render()
	end)
	RunService.Heartbeat:Connect(render)
	render()
end

return PhaseHUD
