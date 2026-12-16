--!strict
-- ExtractionUI (M13): countdown banner and a marker on the terminal. Display only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local ExtractionUI = {}

function ExtractionUI.Start()
	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "ExtractionUI", ResetOnSpawn = false, DisplayOrder = 8 },
		Players.LocalPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)
	local banner = UIKit.makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.26),
		Size = UDim2.new(0.8, 0, 0, 40),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_TEXT,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
	UIKit.corner(banner, UIKit.RADIUS_SM)
	UIKit.stroke(banner)
	local anchor = UIKit.make("Attachment", {}, workspace.Terrain)
	local marker = UIKit.make("BillboardGui", {
		Adornee = anchor,
		AlwaysOnTop = true,
		Size = UDim2.fromOffset(120, 24),
		Enabled = false,
	}, gui)
	UIKit.makeLabel("EXTRACTION", marker, {
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_DANGER,
	})

	local endsAt: number? = nil
	local token = 0
	Remotes.get("ExtractionUpdate").OnClientEvent:Connect(function(payload: any)
		if payload.state == "Busy" or payload.state == "Missing" then
			if endsAt then
				return
			end
		end
		UIState.set("extraction", payload)
		token += 1
		local mine = token
		endsAt = payload.endsAt
		marker.Enabled = endsAt ~= nil
		if payload.position then
			anchor.WorldPosition = payload.position + Vector3.new(0, 8, 0)
		end
		if payload.state == "Reset" then
			banner.Visible = false
			return
		end
		banner.Visible = true
		if payload.state == "Missing" then
			local parts = {}
			for itemId, qty in payload.cost do
				table.insert(parts, `{Locale.get("item." .. itemId)} {qty}`)
			end
			banner.Text = Locale.format("flee.Missing", table.concat(parts, ", "))
		elseif not endsAt then
			banner.Text = Locale.get("flee." .. payload.state)
		end
		if not endsAt then
			task.delay(8, function()
				if mine == token then
					banner.Visible = false
				end
			end)
		end
	end)
	while true do
		task.wait(0.25)
		if endsAt then
			banner.Text = Locale.format(
				"flee.Active",
				UIKit.formatClock(endsAt - workspace:GetServerTimeNow())
			)
		end
	end
end

return ExtractionUI
