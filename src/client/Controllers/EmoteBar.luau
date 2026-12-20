--!strict
-- EmoteBar (L7): up to three buttons for the emotes in the player's loadout, keys Z / X / Y (GDD Phase 2 Bab 8.1:
-- emotes work in the lobby and in a session). Display and requests only: the server checks the loadout, cooldown
-- and that the player is alive. Hidden while the loadout has no emote or the cosmetics are unavailable.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Players = game:GetService("Players")

local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local CosmeticController = require(script.Parent.CosmeticController)
local UIKit = require(script.Parent.UIKit)

local KEYS = { Enum.KeyCode.Z, Enum.KeyCode.X, Enum.KeyCode.Y }
local KEY_NAMES = { "Z", "X", "Y" }

local EmoteBar = {}

function EmoteBar.Start()
	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "EmoteBar", ResetOnSpawn = false },
		Players.LocalPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)
	-- Height contract: the bottom-left action column (Base / Craft / Build) stacks itself above
	-- this bar on desktop and sits beside the thumbstick on touch - keep them in sync.
	local height = UIKit.touchHeight(44, gui)
	local bar = UIKit.make("Frame", {
		AnchorPoint = if UIKit.isTouch() then Vector2.new(0.5, 1) else Vector2.new(0, 1),
		Position = if UIKit.isTouch()
			then UDim2.new(0.5, 0, 1, -76) -- above the hotbar, clear of the thumbstick
			else UDim2.new(0, 12, 1, -12),
		Size = UDim2.fromOffset(3 * 112 + 8, height),
		BackgroundTransparency = 1,
		Visible = false,
	}, gui)
	UIKit.make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, bar)

	local buttons: { any } = {}
	for index = 1, CosmeticConfig.MaxEmotes do
		local button = UIKit.make("TextButton", {
			Size = UDim2.fromOffset(108, height),
			BackgroundColor3 = UIKit.COLOR_CARD,
			TextColor3 = UIKit.COLOR_TEXT,
			Font = UIKit.FONT_TITLE,
			TextSize = 15,
			TextScaled = true,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			LayoutOrder = index,
			Visible = false,
		}, bar)
		UIKit.corner(button, UIKit.RADIUS_MD)
		UIKit.stroke(button, nil, UIKit.STROKE, 0.45)
		UIKit.make("UITextSizeConstraint", { MaxTextSize = 15 }, button)
		UIKit.hover(button)
		button.Activated:Connect(function()
			CosmeticController.PlayEmote(index)
		end)
		buttons[index] = button
	end

	local function refresh()
		local payload = CosmeticController.Get()
		local emotes = if payload
				and payload.available
				and payload.cosmetics
			then payload.cosmetics.loadout.emotes
			else {}
		for index, button in buttons do
			local item = if emotes[index] then CosmeticConfig.ById[emotes[index]] else nil
			button.Visible = item ~= nil
			if item then
				button.Text = `[{KEY_NAMES[index]}] {item.Name}`
			end
		end
		bar.Visible = #emotes > 0
	end
	CosmeticController.Changed:Connect(refresh)
	refresh()

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		for index, key in KEYS do
			if input.KeyCode == key then
				CosmeticController.PlayEmote(index)
			end
		end
	end)
end

return EmoteBar
