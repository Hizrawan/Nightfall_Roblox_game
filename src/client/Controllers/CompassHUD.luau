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
		-- Just below the phase plaque (top 10 + 0.09 height) at any aspect ratio.
		Position = UDim2.new(0.5, 0, 0.09, 20),
		Size = UDim2.new(0.42, 0, 0, 28),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		ClipsDescendants = true,
		Visible = false,
	}, gui)
	UIKit.make("UICorner", { CornerRadius = UDim.new(0, 10) }, strip)
	local stripStroke = UIKit.stroke(strip, UIKit.COLOR_TRIM, 1, 0.22)
	stripStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	UIKit.make(
		"UISizeConstraint",
		{ MinSize = Vector2.new(272, 28), MaxSize = Vector2.new(540, 28) },
		strip
	)
	-- Fades both ends of the ribbon into the world so the strip reads like a floating compass.
	local fade = UIKit.make("UIGradient", {
		Rotation = 0,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.55),
			NumberSequenceKeypoint.new(0.12, 0),
			NumberSequenceKeypoint.new(0.88, 0),
			NumberSequenceKeypoint.new(1, 0.55),
		}),
	}, strip)
	fade.Name = "RibbonFade"

	-- Subtle centre line and a gold diamond marking "straight ahead".
	UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -24, 0, 1),
		BackgroundColor3 = UIKit.COLOR_GOLD,
		BackgroundTransparency = 0.78,
		BorderSizePixel = 0,
	}, strip)
	local needle = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(7, 7),
		BackgroundColor3 = UIKit.COLOR_GOLD_BRIGHT,
		BorderSizePixel = 0,
		Rotation = 45,
		ZIndex = 3,
	}, strip)
	UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(3, 3),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
		ZIndex = 4,
	}, needle)

	local pool: { TextLabel } = {}
	local function labelAt(index: number): TextLabel
		local label = pool[index]
		if not label then
			label = UIKit.make("TextLabel", {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Size = UDim2.fromOffset(98, 22),
				BackgroundTransparency = 1,
				Font = UIKit.FONT_STRONG,
				TextSize = 14,
				TextStrokeColor3 = Color3.fromRGB(8, 10, 20),
				TextStrokeTransparency = 0.15,
			}, strip)
			pool[index] = label
		end
		return label
	end

	local function collect(): { Marker }
		local markers: { Marker } = {}
		for _, cardinal in CARDINALS do
			table.insert(markers, {
				label = cardinal.label,
				bearing = cardinal.bearing,
				color = Color3.fromRGB(236, 242, 255),
			})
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
