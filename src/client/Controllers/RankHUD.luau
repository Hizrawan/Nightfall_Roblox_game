--!strict
-- RankHUD (L3): own level, tier, XP and Coins in the top-left corner.
-- A click opens the Rank panel. Lobby only: in a session the screen belongs to the match, and a new level is one line above the health bar.
-- Display only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local CONFIG = require(ReplicatedStorage.Shared.ProgressionConfig)
local RankMath = require(ReplicatedStorage.Shared.RankMath)
local HudKit = require(script.Parent.HudKit)
local PhaseController = require(script.Parent.PhaseController)
local ProgressionController = require(script.Parent.ProgressionController)
local LobbyTravel = require(script.Parent.LobbyTravel)
local PanelKit = require(script.Parent.PanelKit)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local RankHUD = {}

function RankHUD.Start()
	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "RankHUD", ResetOnSpawn = false, ZIndexBehavior = Enum.ZIndexBehavior.Sibling },
		Players.LocalPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)

	local function text(props: { [string]: any }): any
		return UIKit.make(
			"TextLabel",
			UIKit.with({
				Text = "",
				BackgroundTransparency = 1,
				Font = UIKit.FONT_STRONG,
				TextColor3 = UIKit.COLOR_TEXT,
				TextSize = 16,
				TextXAlignment = Enum.TextXAlignment.Left,
			}, props),
			props.Parent
		)
	end

	-- [ 12 ]  Adventurer          (o) 1250
	--         ======------  40/120
	local root = UIKit.make("Frame", {
		Name = "Crest",
		Position = UDim2.fromOffset(UIKit.MENU_EDGE, UIKit.MENU_EDGE),
		Size = UDim2.fromOffset(280, 52),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.12,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.corner(root, 12)
	UIKit.stroke(root, UIKit.COLOR_TRIM, 1.2, 0.5)

	local crest = PanelKit.icon(root, "IconTierCastaway", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.fromOffset(54, 54),
	})
	local seal = UIKit.make("Frame", {
		Name = "LevelSeal",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0, 27, 1, 5),
		Size = UDim2.fromOffset(30, 18),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
		ZIndex = 3,
	}, root)
	UIKit.corner(seal, UIKit.RADIUS_PILL)
	UIKit.stroke(seal, UIKit.COLOR_GOLD, 1.2, 0)
	local levelLabel = text({
		Text = "1",
		Size = UDim2.fromScale(1, 1),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 4,
		Parent = seal,
	})
	local open = UIKit.make("TextButton", {
		Text = "",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 5,
	}, root)
	open.Activated:Connect(function()
		UIState.set("panel", "Rank")
		LobbyTravel.go("Rank")
	end)
	local nameLabel = text({
		Position = UDim2.fromOffset(54, 7),
		Size = UDim2.fromOffset(130, 18),
		TextTruncate = Enum.TextTruncate.AtEnd,
		Parent = root,
	})
	local xpBack = UIKit.make("Frame", {
		Position = UDim2.fromOffset(54, 33),
		Size = UDim2.fromOffset(84, 6),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
	}, root)
	UIKit.corner(xpBack, 3)
	local xpFill = UIKit.make("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = UIKit.COLOR_GOLD,
		BorderSizePixel = 0,
	}, xpBack)
	UIKit.corner(xpFill, 3)
	local xpLabel = text({
		Position = UDim2.fromOffset(144, 28),
		Size = UDim2.fromOffset(50, 16),
		Font = UIKit.FONT_BODY,
		TextColor3 = UIKit.COLOR_MUTED,
		TextSize = 12,
		Parent = root,
	})
	local coin = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 200, 0.5, 0),
		Size = UDim2.fromOffset(18, 18),
		BackgroundColor3 = UIKit.COLOR_GOLD,
		BorderSizePixel = 0,
	}, root)
	UIKit.corner(coin, UIKit.RADIUS_PILL)
	UIKit.stroke(coin, UIKit.COLOR_GOLD_DEEP, 2, 0)
	local coinLabel = text({
		Text = "0",
		Position = UDim2.fromOffset(224, 0),
		Size = UDim2.new(1, -230, 1, 0),
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		Parent = root,
	})

	local lastLevel: number? = nil
	local token = 0
	local function render(payload: any)
		local data = if payload and payload.available then payload.progression else nil
		root.Visible = data ~= nil and PhaseController.IsLobby()
		if not data then
			return
		end
		local level, into, need = RankMath.FromXp(data.xp, CONFIG)
		local tier = RankMath.Tier(level, CONFIG.Tiers)
		local ratio = if need > 0 then math.clamp(into / need, 0, 1) else 1
		levelLabel.Text = tostring(level)
		PanelKit.show(crest, "IconTier" .. tier)
		xpFill.Size = UDim2.fromScale(ratio, 1)
		xpLabel.Text = if need > 0 then `{into}/{need}` else "MAX"
		coinLabel.Text = tostring(data.coins)

		token += 1
		local mine = token
		if lastLevel and level > lastLevel then
			nameLabel.Text = "Level up!"
			HudKit.message(Locale.format("hud.levelUp", level), false, 4)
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
	PhaseController.SessionChanged:Connect(function()
		render(ProgressionController.Get())
	end)
	render(ProgressionController.Get())
end

return RankHUD
