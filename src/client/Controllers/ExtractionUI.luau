--!strict
-- ExtractionUI (docs/DISTRICTS.md): the escape boat. Says what is missing, counts the building time down and marks the
-- dock while the boat matters. Display only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local HudKit = require(script.Parent.HudKit)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local ExtractionUI = {}

-- "80 Kayu, 30 Serat"
function ExtractionUI.CostText(cost: { [string]: number }): string
	local ids: { string } = {}
	for itemId in cost do
		table.insert(ids, itemId)
	end
	table.sort(ids, function(a, b)
		return cost[a] > cost[b]
	end)
	local parts: { string } = {}
	for _, itemId in ids do
		table.insert(parts, `{cost[itemId]} {Locale.get("item." .. itemId)}`)
	end
	return table.concat(parts, ", ")
end

function ExtractionUI.Start()
	local remote = Remotes.get("ExtractionUpdate")
	local gui = UIKit.make("ScreenGui", {
		Name = "ExtractionUI",
		ResetOnSpawn = false,
		DisplayOrder = 8,
	}, Players.LocalPlayer:WaitForChild("PlayerGui"))
	local anchor = UIKit.make("Attachment", {}, workspace.Terrain)
	local marker = UIKit.make("BillboardGui", {
		Adornee = anchor,
		AlwaysOnTop = true,
		Size = UDim2.fromOffset(220, 26),
		Enabled = false,
	}, gui)
	local label = UIKit.makeLabel("", marker, {
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextStrokeTransparency = 0.2,
	})

	local endsAt: number? = nil
	remote.OnClientEvent:Connect(function(payload: Types.BoatPayload)
		if payload.state == "Locked" then
			HudKit.message(Locale.format("boat.Locked", payload.teams or 0), true, 5)
			return
		elseif payload.state == "TooEarly" then
			HudKit.message(Locale.format("boat.TooEarly", payload.nights or 0), true, 5)
			return
		elseif payload.state == "Missing" then
			HudKit.message(
				Locale.format("boat.Missing", ExtractionUI.CostText(payload.cost)),
				true,
				7
			)
			return
		end
		UIState.set("boat", payload)
		endsAt = payload.endsAt
		marker.Enabled = payload.state == "Building" or payload.state == "Built"
		if payload.position then
			anchor.WorldPosition = payload.position + Vector3.new(0, 9, 0)
		end
		if payload.state ~= "Reset" then
			HudKit.message(Locale.get("boat." .. payload.state), false, 6)
		end
	end)
	while true do
		task.wait(0.25)
		if marker.Enabled then
			local ends = endsAt
			label.Text = if ends
				then Locale.format(
					"boat.marker.building",
					UIKit.formatClock(math.max(0, ends - workspace:GetServerTimeNow()))
				)
				else Locale.get("boat.marker.built")
		end
	end
end

return ExtractionUI
