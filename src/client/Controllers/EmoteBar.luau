--!strict
-- EmoteBar (L7): up to three buttons for the emotes in the player's loadout, keys Z / X / Y (GDD Phase 2 Bab 8.1:
-- emotes work in the lobby and in a session). Display and requests only: the server checks the loadout, cooldown
-- and that the player is alive. Hidden while the loadout has no emote or the cosmetics are unavailable.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Players = game:GetService("Players")

local Locale = require(ReplicatedStorage.Shared.Locale)
local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local BuildController = require(script.Parent.BuildController)
local CosmeticController = require(script.Parent.CosmeticController)
local HudKit = require(script.Parent.HudKit)
local PhaseController = require(script.Parent.PhaseController)
local PadInput = require(script.Parent.PadInput)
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
	local touch = UIKit.isTouch() -- once: position and visibility must agree
	local height = UIKit.touchHeight(40, gui)
	local bar = UIKit.make("Frame", {
		AnchorPoint = if touch then Vector2.zero else Vector2.new(0, 1),
		Position = if touch
			then UDim2.fromOffset(10, 70) -- below the rank crest, clear of the thumbstick
			else UDim2.new(0, 10, 1, -10),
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
	local labels: { any } = {}
	for index = 1, CosmeticConfig.MaxEmotes do
		local button = UIKit.make("TextButton", {
			Size = UDim2.fromOffset(112, height),
			BackgroundColor3 = UIKit.COLOR_PANEL,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = "",
			LayoutOrder = index,
			Visible = false,
		}, bar)
		UIKit.plaque(button)
		UIKit.hover(button, UIKit.COLOR_PANEL, UIKit.COLOR_CARD_HOVER, UIKit.COLOR_ACCENT_SOFT)

		if not touch then
			local chip = HudKit.keyChip(button, KEY_NAMES[index], "Emote" .. index)
			chip.AnchorPoint = Vector2.new(0, 0.5)
			chip.Position = UDim2.new(0, 8, 0.5, 0)
			chip.Size = UDim2.fromOffset(20, 20)
		end
		local label = UIKit.make("TextLabel", {
			Name = "Label",
			Text = "",
			Position = UDim2.fromOffset(if touch then 6 else 32, 0),
			Size = UDim2.new(1, if touch then -12 else -38, 1, 0),
			BackgroundTransparency = 1,
			Font = UIKit.FONT_TITLE,
			TextColor3 = UIKit.COLOR_TEXT,
			TextSize = 15,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 2,
		}, button)
		labels[index] = label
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
				labels[index].Text = Locale.get("cosmetic." .. item.Id)
			end
		end
		-- In a session only the keys work, the screen stays free.
		bar.Visible = #emotes > 0 and PhaseController.IsLobby()
	end
	CosmeticController.Changed:Connect(refresh)
	PhaseController.SessionChanged:Connect(refresh)
	refresh()

	for index = 1, CosmeticConfig.MaxEmotes do
		PadInput.on("Emote" .. index, function()
			CosmeticController.PlayEmote(index)
		end)
	end
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or BuildController.IsActive() then -- X removes a piece there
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
