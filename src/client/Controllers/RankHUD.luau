--!strict
-- RankHUD (L3): own level, tier, XP and Coins as a compact fantasy crest in the top-left corner.
-- Display only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CONFIG = require(ReplicatedStorage.Shared.ProgressionConfig)
local RankMath = require(ReplicatedStorage.Shared.RankMath)
local ProgressionController = require(script.Parent.ProgressionController)
local UIKit = require(script.Parent.UIKit)

local RankHUD = {}

function RankHUD.Start()
	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "RankHUD", ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling },
		Players.LocalPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)

	local root = UIKit.make("Frame", {
		Name = "Crest",
		Position = UDim2.fromOffset(10, 8),
		Size = UDim2.fromOffset(306, 50),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.corner(root, 12)
	UIKit.goldStroke(root, 1.2, 0.3)
	local gloss = UIKit.make("Frame", {
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 0, 18),
		BackgroundColor3 = Color3.fromRGB(160, 190, 255),
		BackgroundTransparency = 0.93,
		BorderSizePixel = 0,
		Active = false,
	}, root)
	UIKit.corner(gloss, 9)

	-- Level medallion: gold seal with the number.
	local medallion = UIKit.make("Frame", {
		Name = "LevelSeal",
		Position = UDim2.fromOffset(6, 6),
		Size = UDim2.fromOffset(38, 38),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
	}, root)
	UIKit.corner(medallion, UIKit.RADIUS_PILL)
	UIKit.goldGradient(medallion, 90)
	UIKit.stroke(medallion, UIKit.COLOR_GOLD_BRIGHT, 1.3, 0.15)
	UIKit.make("TextLabel", {
		Text = "LV",
		Position = UDim2.fromOffset(0, 4),
		Size = UDim2.new(1, 0, 0, 10),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_BODY,
		TextColor3 = Color3.fromRGB(96, 68, 28),
		TextSize = 8,
		TextXAlignment = Enum.TextXAlignment.Center,
	}, medallion)
	local levelLabel = UIKit.make("TextLabel", {
		Text = "1",
		Position = UDim2.fromOffset(0, 12),
		Size = UDim2.new(1, 0, 0, 22),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_TEXT_DARK,
		TextSize = 20,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
	}, medallion)
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 20, MinTextSize = 11 }, levelLabel)

	-- Tier name in gothic gold.
	local nameLabel = UIKit.make("TextLabel", {
		Text = "",
		Position = UDim2.fromOffset(52, 5),
		Size = UDim2.fromOffset(140, 20),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
	}, root)
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 17, MinTextSize = 10 }, nameLabel)

	-- XP bar with a glowing amber-gold fill.
	local xpBack = UIKit.make("Frame", {
		Position = UDim2.fromOffset(52, 29),
		Size = UDim2.fromOffset(96, 7),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
	}, root)
	UIKit.corner(xpBack, 4)
	UIKit.stroke(xpBack, UIKit.COLOR_EDGE, 1, 0.35)
	local xpFill = UIKit.make("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
	}, xpBack)
	UIKit.corner(xpFill, 4)
	UIKit.goldGradient(xpFill, 0)
	UIKit.make("Frame", {
		Position = UDim2.fromOffset(1, 1),
		Size = UDim2.new(1, -2, 0, 2),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 0.7,
		BorderSizePixel = 0,
		Active = false,
	}, xpFill)

	local xpLabel = UIKit.make("TextLabel", {
		Text = "",
		Position = UDim2.fromOffset(152, 23),
		Size = UDim2.fromOffset(46, 18),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_BODY,
		TextColor3 = UIKit.COLOR_MUTED,
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
	}, root)

	-- Coin pill: gold coin token + amount.
	local coinPill = UIKit.make("Frame", {
		Position = UDim2.fromOffset(200, 11),
		Size = UDim2.fromOffset(100, 28),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
	}, root)
	UIKit.corner(coinPill, UIKit.RADIUS_PILL)
	UIKit.stroke(coinPill, UIKit.COLOR_TRIM, 1, 0.35)
	local coin = UIKit.make("Frame", {
		Position = UDim2.fromOffset(5, 5),
		Size = UDim2.fromOffset(18, 18),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
	}, coinPill)
	UIKit.corner(coin, UIKit.RADIUS_PILL)
	UIKit.goldGradient(coin, 90)
	UIKit.stroke(coin, UIKit.COLOR_GOLD_BRIGHT, 1, 0.1)
	UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(8, 8),
		BackgroundColor3 = Color3.fromRGB(210, 168, 88),
		BorderSizePixel = 0,
		Rotation = 45,
		Active = false,
	}, coin)
	local coinLabel = UIKit.make("TextLabel", {
		Text = "0",
		Position = UDim2.fromOffset(28, 0),
		Size = UDim2.new(1, -34, 1, 0),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_STRONG,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
	}, coinPill)
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 14, MinTextSize = 9 }, coinLabel)

	local lastLevel: number? = nil
	local token = 0
	local function render(payload: any)
		local data = if payload and payload.available then payload.progression else nil
		root.Visible = data ~= nil
		if not data then
			return
		end
		local level, into, need = RankMath.FromXp(data.xp, CONFIG)
		local tier = RankMath.Tier(level, CONFIG.Tiers)
		local ratio = if need > 0 then math.clamp(into / need, 0, 1) else 1
		levelLabel.Text = tostring(level)
		xpFill.Size = UDim2.fromScale(ratio, 1)
		xpLabel.Text = if need > 0 then `{into}/{need}` else "MAX"
		coinLabel.Text = tostring(data.coins)

		token += 1
		local mine = token
		if lastLevel and level > lastLevel then
			nameLabel.Text = "LEVEL UP!"
			nameLabel.TextColor3 = UIKit.COLOR_GOLD_BRIGHT
			task.delay(4, function()
				if mine == token then
					nameLabel.Text = tier
					nameLabel.TextColor3 = UIKit.COLOR_GOLD_BRIGHT
				end
			end)
		else
			nameLabel.Text = tier
		end
		lastLevel = level
	end
	ProgressionController.Changed:Connect(render)
	render(ProgressionController.Get())
end

return RankHUD
