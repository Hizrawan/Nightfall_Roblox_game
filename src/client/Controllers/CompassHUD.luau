--!strict
-- CompassHUD (M17, GDD 16 "kompas/marker"): a strip under the phase timer showing where north is
-- and the bearing and distance of what matters: my base [B], the shop in the middle [$], the
-- dock [D] and my group's flag when it is away from base [F]. Every teammate is a round picture of their face with
-- the distance below it; a teammate who is behind you waits, faded, at the edge you should turn to, and a teammate who is
-- down has a red blinking ring. Only while a session is running. Display only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local BaseController = require(script.Parent.BaseController)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local FIELD_OF_VIEW = 180 -- degrees shown across the strip
local HERE = 45 -- studs; a place this close needs no marker
local CLEAR = 22 -- degrees between two markers with a distance; the later one is left out
local FACE = 28 -- size of a teammate's picture
local CARDINALS: { { label: string, bearing: number } } = {
	{ label = "N", bearing = 0 },
	{ label = "E", bearing = 90 },
	{ label = "S", bearing = 180 },
	{ label = "W", bearing = 270 },
}

type Face = { frame: any, ring: any, image: any, initial: any, distance: any }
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
	local scale = UIKit.applyScale(gui)

	local strip = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 46), -- just below the phase line
		Size = UDim2.new(0.34, 0, 0, 28),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.make("UICorner", { CornerRadius = UDim.new(0, 10) }, strip)
	local stripStroke = UIKit.stroke(strip, UIKit.COLOR_TRIM, 1, 0.22)
	stripStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	UIKit.make(
		"UISizeConstraint",
		{ MinSize = Vector2.new(272, 28), MaxSize = Vector2.new(440, 28) },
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
	-- On the lower edge, so it never covers a label.
	local needle = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 1),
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

	local taken: { number } = {} -- degrees from straight ahead that are already in use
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
		local flags = UIState.get("flags") :: Types.FlagUpdatePayload?
		if flags then
			for _, info in flags.flags do
				if info.mine and info.state == "Dropped" then
					table.insert(
						markers,
						{ label = "F", position = info.position, color = UIKit.COLOR_DANGER }
					)
				end
			end
		end
		local base = BaseController.GetBase()
		if base and base.state == "Active" then
			table.insert(
				markers,
				{ label = "B", position = base.position, color = UIKit.COLOR_ACCENT }
			)
		end
		local boss = workspace:GetAttribute("BossPosition")
		if typeof(boss) == "Vector3" then
			table.insert(markers, { label = "!", position = boss, color = UIKit.COLOR_DANGER })
		end
		for _, zone in WorldConfig.Zones do
			local label = if zone.Kind == "Dock"
				then "D"
				elseif zone.Kind == "Arena" then "$"
				else nil
			if label then
				table.insert(markers, {
					label = label,
					position = Vector3.new(zone.Center.X, 0, zone.Center.Y),
					color = UIKit.COLOR_DAY,
				})
			end
		end
		for _, cardinal in CARDINALS do
			table.insert(markers, {
				label = cardinal.label,
				bearing = cardinal.bearing,
				color = Color3.fromRGB(236, 242, 255),
			})
		end
		return markers
	end

	-- ------------------------------------------------------------ teammates
	local mates: { [number]: Types.TeamMatePosition } = {}
	local faces: { [number]: Face } = {}
	local function newFace(mate: Types.TeamMatePosition): Face
		local frame = UIKit.make("Frame", {
			Name = "Mate",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(FACE, FACE),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			ZIndex = 5,
		}, strip)
		UIKit.corner(frame, UIKit.RADIUS_PILL)
		local ring = UIKit.stroke(frame, UIKit.COLOR_GOLD_BRIGHT, 2, 0)
		-- Seen only until the picture has loaded, or when an account has none.
		local initial = UIKit.make("TextLabel", {
			Text = string.upper(string.sub(mate.name, 1, 1)),
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Font = UIKit.FONT_STRONG,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			TextSize = 15,
			ZIndex = 5,
		}, frame)
		local image = UIKit.make("ImageLabel", {
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Image = if mate.userId > 0
				then `rbxthumb://type=AvatarHeadShot&id={mate.userId}&w=100&h=100`
				else "",
			ZIndex = 6,
		}, frame)
		UIKit.corner(image, UIKit.RADIUS_PILL)
		local distance = UIKit.make("TextLabel", {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 1, 2),
			Size = UDim2.fromOffset(60, 13),
			BackgroundTransparency = 1,
			Font = UIKit.FONT_STRONG,
			TextColor3 = Color3.new(1, 1, 1),
			TextStrokeColor3 = Color3.fromRGB(8, 10, 20),
			TextStrokeTransparency = 0.1,
			TextSize = 12,
			ZIndex = 6,
		}, frame)
		return { frame = frame, ring = ring, image = image, initial = initial, distance = distance }
	end

	Remotes.get("TeamPositions").OnClientEvent:Connect(function(list: { Types.TeamMatePosition })
		table.clear(mates)
		for _, mate in list do
			mates[mate.userId] = mate
		end
		for userId, face in faces do
			if not mates[userId] then
				face.frame:Destroy()
				faces[userId] = nil
			end
		end
	end)

	-- The server's list says who is there; the character itself, when it is loaded here, says it more smoothly.
	local function positionOf(mate: Types.TeamMatePosition): Vector3
		local player = Players:GetPlayerByUserId(mate.userId)
		local character = if player then player.Character else nil
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		return if root and root:IsA("BasePart") then root.Position else mate.position
	end

	local function drawMates(origin: Vector3, heading: number)
		local order: { { delta: number, x: number, away: number, mate: Types.TeamMatePosition } } =
			{}
		for _, mate in mates do
			local at = positionOf(mate)
			local delta = (bearingTo(origin, at) - heading + 540) % 360 - 180
			table.insert(order, {
				delta = delta,
				x = 0,
				away = Vector2.new(at.X - origin.X, at.Z - origin.Z).Magnitude,
				mate = mate,
			})
		end
		table.sort(order, function(a: any, b: any): boolean
			return a.delta < b.delta
		end)
		-- Side by side, never on top of each other; what is behind stays at the edge.
		local width = strip.AbsoluteSize.X / math.max(scale.Scale, 0.1)
		local half = width / 2 - FACE / 2
		for index, item in order do
			item.x = math.clamp(item.delta / FIELD_OF_VIEW * width, -half, half)
			if index > 1 then
				item.x = math.max(item.x, order[index - 1].x + FACE + 4)
			end
		end
		for index = #order, 1, -1 do
			local limit = if index == #order then half else order[index + 1].x - FACE - 4
			order[index].x = math.min(order[index].x, limit)
		end
		local blink = math.floor(os.clock() * 3) % 2 == 0
		for _, item in order do
			local id = item.mate.userId
			local face = faces[id]
			if not face then
				face = newFace(item.mate)
				faces[id] = face
			end
			local behind = math.abs(item.delta) > FIELD_OF_VIEW / 2
			face.frame.Position = UDim2.new(0.5, item.x, 0.5, 0)
			face.frame.BackgroundTransparency = if behind then 0.5 else 0
			face.image.ImageTransparency = if behind then 0.45 else 0
			face.ring.Transparency = if behind then 0.45 else 0
			face.ring.Color = if item.mate.down
				then (if blink then UIKit.COLOR_DANGER else Color3.new(1, 1, 1))
				else UIKit.COLOR_GOLD_BRIGHT
			face.distance.Text = `{math.floor(item.away)}m`
			face.distance.TextColor3 = if item.mate.down
				then UIKit.COLOR_ERROR
				else Color3.new(1, 1, 1)
			face.initial.Visible = not face.image.IsLoaded
		end
		for _, item in order do
			table.insert(taken, item.x / width * FIELD_OF_VIEW)
		end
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
		table.clear(taken)
		drawMates(origin, heading)
		-- Places first (the most important ones were collected first), then the letters of the wind rose in between.
		for _, marker in markers do
			local bearing = marker.bearing or bearingTo(origin, marker.position :: Vector3)
			local delta = (bearing - heading + 540) % 360 - 180
			local place = marker.position
			local free = place == nil
				or Vector2.new(place.X - origin.X, place.Z - origin.Z).Magnitude > HERE
			for _, other in taken do
				if math.abs(other - delta) < (if place then CLEAR else CLEAR / 2) then
					free = false
				end
			end
			if free and math.abs(delta) <= FIELD_OF_VIEW / 2 then
				if place then
					table.insert(taken, delta)
				end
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
