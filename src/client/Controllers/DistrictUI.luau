--!strict
-- DistrictUI (docs/DISTRICTS.md): the map on which every team leader picks a district before the match. A district that is
-- taken shows the team; teams that do not pick get a free one. The server decides, this only asks.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DistrictConfig = require(ReplicatedStorage.Shared.DistrictConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local PadInput = require(script.Parent.PadInput)
local UIKit = require(script.Parent.UIKit)

local DistrictUI = {}

local function rgb(color: { number }): Color3
	return Color3.fromRGB(color[1], color[2], color[3])
end

function DistrictUI.Start()
	local remote = Remotes.get("DistrictUpdated")
	local endsAt: number? = nil

	local gui = UIKit.make("ScreenGui", {
		Name = "DistrictUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 13,
		IgnoreGuiInset = true,
		Enabled = false,
	}, Players.LocalPlayer:WaitForChild("PlayerGui"))
	UIKit.make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = UIKit.COLOR_BACKDROP,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
	}, gui)
	local title = UIKit.makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.025),
		Size = UDim2.fromScale(0.9, 0.055),
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = true,
	})
	local hint = UIKit.makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.085),
		Size = UDim2.fromScale(0.9, 0.035),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = true,
	})

	-- The island, seen from above: north (castle) up, dock down.
	local sea = UIKit.make("Frame", {
		Name = "Map",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.985),
		Size = UDim2.fromScale(0.95, 0.85),
		BackgroundColor3 = Color3.fromRGB(28, 78, 104),
		BorderSizePixel = 0,
	}, gui)
	UIKit.make("UIAspectRatioConstraint", { AspectRatio = 1 }, sea)
	UIKit.corner(sea, UIKit.RADIUS_LG)
	UIKit.goldStroke(sea, 2, 0.2)
	local size = WorldConfig.Size
	local function disc(
		x: number,
		z: number,
		radius: number,
		color: Color3,
		z0: number,
		class: string?
	): any
		local frame = UIKit.make(class or "Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5 + x / size, 0.5 + z / size),
			Size = UDim2.fromScale(radius * 2 / size, radius * 2 / size),
			BackgroundColor3 = color,
			BorderSizePixel = 0,
			ZIndex = z0,
		}, sea)
		UIKit.make("UICorner", { CornerRadius = UDim.new(0.5, 0) }, frame)
		return frame
	end
	PadInput.addPanel({ frame = sea }) -- no way out: a district has to be picked
	disc(0, 0, WorldConfig.IslandRadius, Color3.fromRGB(196, 178, 132), 1)
	disc(0, 0, WorldConfig.IslandRadius - 25, Color3.fromRGB(86, 128, 70), 2)
	disc(0, 0, 205, Color3.fromRGB(58, 132, 160), 3)
	disc(0, 0, 165, Color3.fromRGB(150, 128, 92), 4)
	local function place(id: string, key: string, radius: number)
		local zone = WorldConfig.GetZone(id)
		if zone then
			local mark =
				disc(zone.Center.X, zone.Center.Y, radius, Color3.fromRGB(110, 112, 124), 5)
			UIKit.makeLabel(Locale.get(key), mark, {
				Size = UDim2.fromScale(1, 1),
				TextXAlignment = Enum.TextXAlignment.Center,
				TextScaled = true,
				ZIndex = 6,
			})
		end
	end
	place("Arena", "map.arena", 90)
	place("Castle", "map.castle", 80)
	place("Dock", "map.dock", 60)

	local buttons: { [number]: { button: any, owner: any, stroke: any } } = {}
	for _, district in DistrictConfig.List do
		local x, z = DistrictConfig.Point(district.Angle, DistrictConfig.Ring)
		local button = disc(x, z, 100, rgb(district.Color), 7, "TextButton")
		button.Text = ""
		button.AutoButtonColor = true
		local stroke = UIKit.make("UIStroke", {
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			Color = Color3.fromRGB(20, 24, 36),
			Thickness = 2,
		}, button)
		UIKit.makeLabel(Locale.get("district." .. district.Theme), button, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.38),
			Size = UDim2.fromScale(0.92, 0.32),
			Font = UIKit.FONT_STRONG,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextScaled = true,
			TextColor3 = Color3.new(1, 1, 1),
			TextStrokeColor3 = Color3.fromRGB(10, 12, 20),
			TextStrokeTransparency = 0.1,
			ZIndex = 8,
		})
		local owner = UIKit.makeLabel("", button, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.68),
			Size = UDim2.fromScale(0.86, 0.24),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextScaled = true,
			TextColor3 = Color3.new(1, 1, 1),
			TextStrokeColor3 = Color3.fromRGB(10, 12, 20),
			TextStrokeTransparency = 0.1,
			ZIndex = 8,
		})
		button.Activated:Connect(function()
			Remotes.get("DistrictPick"):FireServer(district.Index)
		end)
		buttons[district.Index] = { button = button, owner = owner, stroke = stroke }
	end

	remote.OnClientEvent:Connect(function(payload: Types.DistrictPayload)
		endsAt = payload.endsAt
		gui.Enabled = endsAt ~= nil
		for _, slot in payload.districts do
			local entry = buttons[slot.index]
			local mine = payload.mine == slot.index
			local free = slot.takenBy == nil
			entry.owner.Text = slot.takenBy or Locale.get("district.free")
			entry.button.Active = payload.canPick and free
			entry.button.BackgroundTransparency = if free or mine then 0 else 0.55
			entry.stroke.Color = if mine
				then UIKit.COLOR_GOLD_BRIGHT
				else Color3.fromRGB(20, 24, 36)
			entry.stroke.Thickness = if mine then 5 else 2
		end
		hint.Text = Locale.get(
			if payload.mine
				then "district.hint.mine"
				elseif payload.canPick then "district.hint.pick"
				else "district.hint.wait"
		)
	end)

	while true do
		task.wait(0.2)
		local ends = endsAt
		if ends then
			title.Text = Locale.format(
				"district.title",
				math.max(0, math.ceil(ends - workspace:GetServerTimeNow()))
			)
		end
	end
end

return DistrictUI
