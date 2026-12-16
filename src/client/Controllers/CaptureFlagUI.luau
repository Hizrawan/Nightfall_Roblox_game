--!strict
-- CaptureFlagUI (M14): event banner, "your flag is away" alert, carrier panel with capture
-- progress, and Capture Point markers. Display only: the server owns every flag state.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local BANNER_SECONDS = 6
local REFRESH_SECONDS = 0.25

local CaptureFlagUI = {}

local function eventText(event: Types.FlagEvent): string
	local actor = event.actor or "?"
	local owner = event.owner or "?"
	if event.kind == "Taken" then
		return Locale.format("ctf.Taken", actor, owner)
	elseif event.kind == "Dropped" then
		return Locale.format("ctf.Dropped", actor, owner)
	elseif event.kind == "Returned" then
		return Locale.format("ctf.Returned", owner)
	elseif event.kind == "Captured" then
		return "" -- announced by VictoryUI (victory.CTF)
	elseif event.kind == "Defeated" then
		return Locale.get("ctf.Defeated")
	elseif event.kind == "Denied" then
		return Locale.get("ctf.err." .. (event.reason or "NotAvailable"))
	end
	return ""
end

function CaptureFlagUI.Start()
	local latest: Types.FlagUpdatePayload? = nil
	local bannerToken = 0
	local anchors: { Attachment } = {}
	local markers: { BillboardGui } = {}
	local markerLabels: { TextLabel } = {}

	-- Connect first: the server answers the controllers' snapshot request quickly.
	local remote = Remotes.get("FlagUpdate")

	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "CaptureFlagUI", ResetOnSpawn = false, DisplayOrder = 8 },
		Players.LocalPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)

	local banner = UIKit.makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.34),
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
	local alert = UIKit.makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.4),
		Size = UDim2.new(0.8, 0, 0, 34),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_TEXT,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
	UIKit.corner(alert, UIKit.RADIUS_SM)
	UIKit.stroke(alert, UIKit.COLOR_DANGER)
	local panel = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.62),
		Size = UDim2.fromOffset(380, 64),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.corner(panel, UIKit.RADIUS_LG)
	UIKit.stroke(panel)
	local panelLabel = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(8, 4),
		Size = UDim2.new(1, -16, 0, 30),
		Font = UIKit.FONT_TITLE,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local barBack = UIKit.make("Frame", {
		Position = UDim2.new(0, 8, 0, 42),
		Size = UDim2.new(1, -16, 0, 14),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
	}, panel)
	UIKit.corner(barBack, UIKit.RADIUS_SM)
	UIKit.stroke(barBack, nil, UIKit.STROKE, 0.6)
	local barFill = UIKit.make("Frame", {
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = UIKit.COLOR_DAY,
		BorderSizePixel = 0,
	}, barBack)
	UIKit.corner(barFill, UIKit.RADIUS_SM)

	local function clearMarkers()
		for _, marker in markers do
			marker:Destroy()
		end
		for _, anchor in anchors do
			anchor:Destroy()
		end
		table.clear(markers)
		table.clear(anchors)
		table.clear(markerLabels)
	end

	local function buildMarkers(points: { Vector3 })
		clearMarkers()
		for _, point in points do
			local anchor = UIKit.make("Attachment", {}, workspace.Terrain)
			anchor.WorldPosition = point + Vector3.new(0, 12, 0)
			local marker = UIKit.make("BillboardGui", {
				Adornee = anchor,
				AlwaysOnTop = true,
				Size = UDim2.fromOffset(200, 24),
				Enabled = false,
			}, gui)
			local label = UIKit.makeLabel(Locale.get("ctf.capturePoint"), marker, {
				Size = UDim2.fromScale(1, 1),
				TextXAlignment = Enum.TextXAlignment.Center,
				TextColor3 = UIKit.COLOR_DAY,
			})
			table.insert(anchors, anchor)
			table.insert(markers, marker)
			table.insert(markerLabels, label)
		end
	end

	local function refresh()
		local payload = latest
		if not payload then
			panel.Visible = false
			alert.Visible = false
			return
		end

		-- Carrier panel + Capture Point markers.
		local carryingId = payload.carrying
		local carriedName = "?"
		for _, info in payload.flags do
			if info.id == carryingId then
				carriedName = info.ownerName
			end
		end
		panel.Visible = carryingId ~= nil
		if carryingId then
			local progress = payload.captureProgress
			if progress then
				panelLabel.Text = Locale.format("ctf.capturing", math.floor(progress * 100))
			else
				panelLabel.Text = Locale.format("ctf.carrying", carriedName)
			end
			barFill.Size = UDim2.fromScale(progress or 0, 1)
		end
		local character = Players.LocalPlayer.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		for index, marker in markers do
			marker.Enabled = carryingId ~= nil
			local anchor = anchors[index]
			local label = markerLabels[index]
			if carryingId and root and root:IsA("BasePart") and anchor and label then
				local distance = (anchor.WorldPosition - root.Position).Magnitude
				label.Text = Locale.format(
					"ctf.distance",
					Locale.get("ctf.capturePoint"),
					math.floor(distance)
				)
			end
		end

		-- Alert while my group's flag is away from home.
		local alertText: string? = nil
		for _, info in payload.flags do
			if info.mine and info.state == "Carried" then
				alertText = Locale.format("ctf.myFlagCarried", info.carrierName or "?")
			elseif info.mine and info.state == "Dropped" then
				local left = if info.returnsAt
					then info.returnsAt - workspace:GetServerTimeNow()
					else 0
				alertText = Locale.format("ctf.myFlagDropped", UIKit.formatClock(left))
			end
		end
		alert.Visible = alertText ~= nil
		if alertText then
			alert.Text = alertText
		end
	end

	remote.OnClientEvent:Connect(function(payload: Types.FlagUpdatePayload)
		local previous = latest
		latest = payload
		UIState.set("flags", payload)
		if not previous or #previous.capturePoints ~= #payload.capturePoints then
			buildMarkers(payload.capturePoints)
		end
		local event = payload.event
		if event then
			local text = eventText(event)
			if text ~= "" then
				bannerToken += 1
				local mine = bannerToken
				banner.Text = text
				banner.Visible = true
				task.delay(BANNER_SECONDS, function()
					if mine == bannerToken then
						banner.Visible = false
					end
				end)
			end
		end
		refresh()
	end)

	while true do
		task.wait(REFRESH_SECONDS)
		refresh()
	end
end

return CaptureFlagUI
