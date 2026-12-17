--!strict
-- PhaseHUD: top-centre phase label and the two countdowns (GDD Bab 16, HUD "fase & timer").
-- Day shows "night falls in mm:ss"; every night phase shows "dawn in mm:ss". Purely visual:
-- it renders PhaseController state derived from server timestamps and decides nothing.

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
local countdownLabel: any

-- Skip text writes when nothing changed (the countdown only changes once per second).
local lastTitle = ""
local lastCountdown = ""

local PhaseHUD = {}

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
	local title = `{label} - {Locale.get("hud.phase." .. phase.name)}`

	local countdownText = ""
	if isDay and countdowns.untilNight then
		countdownText = Locale.format("hud.untilNight", UIKit.formatClock(countdowns.untilNight))
	elseif countdowns.untilDawn then
		countdownText = Locale.format("hud.untilDawn", UIKit.formatClock(countdowns.untilDawn))
	end

	if title ~= lastTitle then
		lastTitle = title
		titleLabel.Text = title
		accent.BackgroundColor3 = if isDay then UIKit.COLOR_DAY else UIKit.COLOR_NIGHT
	end
	if countdownText ~= lastCountdown then
		lastCountdown = countdownText
		countdownLabel.Text = countdownText
	end
end

local function build()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = make("ScreenGui", {
		Name = "NightfallHUD",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5, -- below the lobby screen (10)
	}, nil)

	UIKit.applyScale(gui)

	frame = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 8),
		Size = UDim2.fromScale(0.36, 0.09),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(0, UIKit.RADIUS_LG) }, frame)
	UIKit.stroke(frame, nil, UIKit.STROKE, 0.35)
	-- Phones are narrow: keep the pill readable instead of letting Scale shrink it.
	make(
		"UISizeConstraint",
		{ MinSize = Vector2.new(220, 56), MaxSize = Vector2.new(380, 76) },
		frame
	)

	-- Colour strip plus the text labels: phase is never conveyed by colour alone.
	accent = make("Frame", {
		Size = UDim2.new(0, 5, 1, -12),
		Position = UDim2.new(0, 6, 0, 6),
		BackgroundColor3 = UIKit.COLOR_DAY,
		BorderSizePixel = 0,
	}, frame)
	make("UICorner", { CornerRadius = UDim.new(0, 3) }, accent)

	titleLabel = makeLabel("", frame, {
		Position = UDim2.fromScale(0.06, 0.08),
		Size = UDim2.fromScale(0.9, 0.34),
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		Font = UIKit.FONT_TITLE,
	})
	countdownLabel = makeLabel("", frame, {
		Position = UDim2.fromScale(0.06, 0.44),
		Size = UDim2.fromScale(0.9, 0.48),
		Font = Enum.Font.GothamBold,
	})
	make("UITextSizeConstraint", { MaxTextSize = 24 }, countdownLabel)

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
