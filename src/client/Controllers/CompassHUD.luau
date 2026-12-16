--!strict
-- CompassHUD (M17, GDD 16 "kompas/marker"): a strip under the phase timer showing where north is
-- and the bearing and distance of what matters: my base [B], the Capture Point [C], the
-- Extraction Point [X] and my group's flag when it is away from base [F]. Markers are letters,
-- not only colours. Only while a session is running. Display only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local BaseController = require(script.Parent.BaseController)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local FIELD_OF_VIEW = 180 -- degrees shown across the strip
local CARDINALS: { { label: string, bearing: number } } = {
	{ label = "N", bearing = 0 },
	{ label = "E", bearing = 90 },
	{ label = "S", bearing = 180 },
	{ label = "W", bearing = 270 },
}

type Marker = { label: string, position: Vector3?, bearing: number?, color: Color3 }

local CompassHUD = {}

local function bearingTo(from: Vector3, to: Vector3): number
	return math.deg(math.atan2(to.X - from.X, -(to.Z - from.Z))) % 360
end

function CompassHUD.Start()
	local gui = UIKit.make("ScreenGui", {
		Name = "CompassHUD",
		ResetOnSpawn = false,
		DisplayOrder = 3,
	}, Players.LocalPlayer:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)

	local strip = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		-- Just below the phase box (top 8 + 0.09 height) at any aspect ratio.
		Position = UDim2.new(0.5, 0, 0.09, 16),
		Size = UDim2.new(0.4, 0, 0, 28),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.45,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Visible = false,
	}, gui)
	UIKit.make("UICorner", { CornerRadius = UDim.new(0, 6) }, strip)
	UIKit.make(
		"UISizeConstraint",
		{ MinSize = Vector2.new(260, 28), MaxSize = Vector2.new(520, 28) },
		strip
	)
	-- A fixed tick in the middle marks "straight ahead".
	UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.fromOffset(2, 6),
		BackgroundColor3 = UIKit.COLOR_TEXT,
		BorderSizePixel = 0,
	}, strip)

	local pool: { TextLabel } = {}
	local function labelAt(index: number): TextLabel
		local label = pool[index]
		if not label then
			label = UIKit.make("TextLabel", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Size = UDim2.fromOffset(86, 20),
				BackgroundTransparency = 1,
				Font = Enum.Font.GothamBold,
				TextSize = 14,
			}, strip)
			pool[index] = label
		end
		return label
	end

	local function collect(): { Marker }
		local markers: { Marker } = {}
		for _, cardinal in CARDINALS do
			table.insert(
				markers,
				{ label = cardinal.label, bearing = cardinal.bearing, color = UIKit.COLOR_MUTED }
			)
		end
		local base = BaseController.GetBase()
		if base and base.state == "Active" then
			table.insert(
				markers,
				{ label = "B", position = base.position, color = UIKit.COLOR_ACCENT }
			)
		end
		local flags = UIState.get("flags") :: Types.FlagUpdatePayload?
		if flags then
			for _, point in flags.capturePoints do
				table.insert(markers, { label = "C", position = point, color = UIKit.COLOR_DAY })
			end
			for _, info in flags.flags do
				if info.mine and info.state == "Dropped" then
					table.insert(
						markers,
						{ label = "F", position = info.position, color = UIKit.COLOR_DANGER }
					)
				end
			end
		end
		for _, zone in WorldConfig.Zones do
			if zone.Kind == "ExtractionPoint" then
				table.insert(markers, {
					label = "X",
					position = Vector3.new(zone.Center.X, 0, zone.Center.Y),
					color = UIKit.COLOR_DANGER,
				})
			end
		end
		return markers
	end

	local markers: { Marker } = {}
	local markersAt = 0
	local lastText: { [TextLabel]: string } = {}
	local MARKER_REFRESH = 0.25 -- seconds; positions of base/flags change rarely

	RunService.RenderStepped:Connect(function()
		local camera = workspace.CurrentCamera
		local active = camera ~= nil and PhaseController.GetSessionState() == "InSession"
		strip.Visible = active
		if not active or not camera then
			return
		end
		local look = camera.CFrame.LookVector
		local heading = math.deg(math.atan2(look.X, -look.Z)) % 360
		local origin = camera.CFrame.Position

		local now = os.clock()
		if now - markersAt >= MARKER_REFRESH then
			markersAt = now
			markers = collect()
		end

		local used = 0
		for _, marker in markers do
			local bearing = marker.bearing or bearingTo(origin, marker.position :: Vector3)
			local delta = (bearing - heading + 540) % 360 - 180
			if math.abs(delta) <= FIELD_OF_VIEW / 2 then
				used += 1
				local label = labelAt(used)
				label.Visible = true
				label.Position = UDim2.fromScale(0.5 + delta / FIELD_OF_VIEW, 0.5)
				label.TextColor3 = marker.color
				local position = marker.position
				local text = marker.label
				if position then
					local dx, dz = position.X - origin.X, position.Z - origin.Z
					text = `{marker.label} {math.floor(math.sqrt(dx * dx + dz * dz))}m`
				end
				if lastText[label] ~= text then
					lastText[label] = text
					label.Text = text
				end
			end
		end
		for index = used + 1, #pool do
			pool[index].Visible = false
		end
	end)
end

return CompassHUD
