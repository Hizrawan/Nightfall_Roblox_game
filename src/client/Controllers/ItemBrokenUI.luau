--!strict
-- ItemBrokenUI: notice at the top centre when a tool, weapon or armor wears out. It names the item and
-- tells the player to craft or find another one. Display only: the server says what broke.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local ItemIcon = require(script.Parent.ItemIcon)
local UIKit = require(script.Parent.UIKit)

local SHOW_SECONDS = 5
local TOP = 88 -- just below the compass strip

local ItemBrokenUI = {}

function ItemBrokenUI.Start()
	local gui = UIKit.make("ScreenGui", {
		Name = "ItemBrokenUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 8,
	}, Players.LocalPlayer:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)

	local card = UIKit.make("Frame", {
		Name = "Card",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, TOP),
		Size = UDim2.fromOffset(400, 60),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.corner(card, UIKit.RADIUS_SM)
	UIKit.stroke(card, UIKit.COLOR_DANGER)
	local icon = ItemIcon.new(card, {
		Position = UDim2.fromOffset(8, 6),
		Size = UDim2.fromOffset(48, 48),
	})
	local title = UIKit.make("TextLabel", {
		Name = "Title",
		Text = "",
		Position = UDim2.fromOffset(66, 9),
		Size = UDim2.new(1, -76, 0, 20),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_STRONG,
		TextColor3 = UIKit.COLOR_ERROR,
		TextSize = 17,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, card)
	local hint = UIKit.make("TextLabel", {
		Name = "Hint",
		Text = "",
		Position = UDim2.fromOffset(66, 31),
		Size = UDim2.new(1, -76, 0, 18),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_BODY,
		TextColor3 = UIKit.COLOR_TEXT,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, card)

	local token = 0
	Remotes.get("ItemBroken").OnClientEvent:Connect(function(itemId: string)
		local def = ItemConfig.Get(itemId)
		if not def then
			return
		end
		token += 1
		local mine = token
		ItemIcon.set(icon, itemId)
		title.Text = Locale.format("broken.title", Locale.get("item." .. itemId))
		hint.Text = Locale.get("broken.hint." .. def.Kind)
		card.Visible = true
		task.delay(SHOW_SECONDS, function()
			if mine == token then
				card.Visible = false
			end
		end)
	end)
end

return ItemBrokenUI
