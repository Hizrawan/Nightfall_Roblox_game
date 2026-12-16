--!strict
-- RankHUD (L3): own level, tier, XP and Coins, plus a level-up line. Display only.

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
		{ Name = "RankHUD", ResetOnSpawn = false },
		Players.LocalPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)
	local label = UIKit.makeLabel("", gui, {
		Position = UDim2.fromOffset(12, 6),
		Size = UDim2.fromOffset(280, 28),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.25,
		Visible = false,
	})
	local lastLevel: number? = nil
	local token = 0
	local function render(payload: any)
		local data = if payload and payload.available then payload.progression else nil
		label.Visible = data ~= nil
		if not data then
			return
		end
		local level, into, need = RankMath.FromXp(data.xp, CONFIG)
		local progress = if need > 0 then `{into}/{need} XP` else "MAX"
		local text =
			`Lv {level} {RankMath.Tier(level, CONFIG.Tiers)} | {progress} | {data.coins} Coins`
		token += 1
		local mine = token
		if lastLevel and level > lastLevel then
			label.Text = `LEVEL UP! Lv {level}`
			task.delay(4, function()
				if mine == token then
					label.Text = text
				end
			end)
		else
			label.Text = text
		end
		lastLevel = level
	end
	ProgressionController.Changed:Connect(render)
	render(ProgressionController.Get())
end

return RankHUD
