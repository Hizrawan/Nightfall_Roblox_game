--!strict
-- GuidePointer: shows a player where to go and what to press, without words (Creator Hub: "Onboarding techniques").
--   World      a flowing Beam from the character to the target, sparkles (ParticleEmitter) rising around it, a light
--              column to find it from afar, an outline (Highlight) and a label with the distance
--   Button     a bouncing arrow and a pulsing frame at a button of the HUD
--   Celebrate  a burst of confetti particles and three rising chimes
-- Not a controller: TutorialUI drives it. Everything here exists only on this client.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local UIKit = require(script.Parent.UIKit)
local WorldSound = require(script.Parent.WorldSound)

export type Target = { position: Vector3, instance: Instance?, label: string }

local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"
-- Saturated amber: the pale UI gold reads almost white against the night sky.
local GOLD = Color3.fromRGB(255, 190, 74)
local GOLD_BRIGHT = Color3.fromRGB(255, 218, 128)
local BEAM_FROM = 9 -- studs; closer than this the sparkles are enough
local TURN = CFrame.Angles(0, 0, math.pi / 2) -- a beam bends along RightVector: turned like this it arcs up
local CONFETTI = {
	Color3.fromRGB(255, 206, 84),
	Color3.fromRGB(96, 200, 255),
	Color3.fromRGB(150, 230, 110),
	Color3.fromRGB(236, 104, 160),
}

local world: Target? = nil
local button: GuiObject? = nil

local GuidePointer = {}

function GuidePointer.World(target: Target?)
	world = target
end

local buttonText: any = nil
function GuidePointer.Button(object: GuiObject?, text: string?)
	button = object
	if buttonText then
		buttonText.Text = text or ""
		buttonText.Visible = text ~= nil and text ~= ""
	end
end

local function rootPart(): BasePart?
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	return if root and root:IsA("BasePart") then root else nil
end

function GuidePointer.Celebrate(big: boolean?)
	local root = rootPart()
	if not root then
		return
	end
	local at = Instance.new("Attachment")
	at.Name = "GuideConfetti"
	at.Position = Vector3.new(0, 1.5, 0)
	at.Parent = root
	for _, color in CONFETTI do
		local emitter = UIKit.make("ParticleEmitter", {
			Texture = SPARKLE,
			Color = ColorSequence.new(color),
			LightEmission = 0.6,
			Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1.3),
				NumberSequenceKeypoint.new(1, 0),
			}),
			Lifetime = NumberRange.new(0.8, 1.5),
			Speed = NumberRange.new(12, 22),
			SpreadAngle = Vector2.new(55, 55),
			Acceleration = Vector3.new(0, -26, 0),
			Drag = 1.5,
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-240, 240),
			Rate = 0,
		}, at)
		emitter:Emit(if big then 35 else 14)
	end
	task.delay(2, function()
		at:Destroy()
	end)
	for step = 0, if big then 3 else 2 do
		task.delay(step * 0.11, function()
			WorldSound.Play(
				GameConfig.Resources.Sounds.Ring,
				root.Position,
				0.35,
				1.5 * 1.26 ^ step -- major thirds upwards
			)
		end)
	end
end

local function anchor(name: string, parent: Instance): any
	return UIKit.make("Part", {
		Name = name,
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Transparency = 1,
		Size = Vector3.new(0.2, 0.2, 0.2),
	}, parent)
end

local function buildWorld(): (dt: number) -> ()
	local folder = UIKit.make("Folder", { Name = "TutorialPointer" }, workspace)
	local from, to = anchor("From", folder), anchor("To", folder)
	local base, top = anchor("Base", folder), anchor("Top", folder)
	local sparks = anchor("Sparks", folder)
	sparks.Size = Vector3.new(5, 0.4, 5)
	local fromPoint = UIKit.make("Attachment", {}, from)
	local toPoint = UIKit.make("Attachment", {}, to)
	local basePoint = UIKit.make("Attachment", {}, base)
	local topPoint = UIKit.make("Attachment", {}, top)

	local function beam(
		a: Attachment,
		b: Attachment,
		width: { number },
		clear: { number },
		props: any
	)
		local item = UIKit.make("Beam", {
			Attachment0 = a,
			Attachment1 = b,
			Color = ColorSequence.new(GOLD_BRIGHT, GOLD),
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, clear[1]),
				NumberSequenceKeypoint.new(0.7, clear[2]),
				NumberSequenceKeypoint.new(1, clear[3]),
			}),
			Width0 = width[1],
			Width1 = width[2],
			FaceCamera = true,
			LightEmission = 1,
			LightInfluence = 0,
			Brightness = 2, -- readable against a bright sky too
			Segments = 32,
			Enabled = false,
		}, folder)
		for key, value in props do
			item[key] = value
		end
		return item
	end
	local flow = {
		Texture = SPARKLE,
		TextureMode = Enum.TextureMode.Wrap,
		TextureLength = 3,
		TextureSpeed = 1.6, -- the sparkles run towards the target
	}
	local glow = beam(fromPoint, toPoint, { 0.5, 3 }, { 0.5, 0, 0.5 }, flow)
	local core = beam(
		fromPoint,
		toPoint,
		{ 0.2, 1 },
		{ 0.6, 0.1, 0.6 },
		{ ZOffset = 0.05, LightEmission = 0.3 }
	)
	local column = beam(basePoint, topPoint, { 2, 0.3 }, { 0.3, 0.6, 1 }, flow)

	local emitter = UIKit.make("ParticleEmitter", {
		Texture = SPARKLE,
		Color = ColorSequence.new(GOLD_BRIGHT, GOLD),
		LightEmission = 1,
		LightInfluence = 0,
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.2, 0.7),
			NumberSequenceKeypoint.new(1, 0),
		}),
		Lifetime = NumberRange.new(1, 1.8),
		Speed = NumberRange.new(2.5, 5),
		SpreadAngle = Vector2.new(6, 6),
		Rate = 16,
		RotSpeed = NumberRange.new(-90, 90),
		EmissionDirection = Enum.NormalId.Top,
		Enabled = false,
	}, sparks)
	local outline = UIKit.make("Highlight", {
		DepthMode = Enum.HighlightDepthMode.Occluded,
		FillColor = GOLD_BRIGHT,
		OutlineColor = GOLD,
		FillTransparency = 0.85,
		OutlineTransparency = 0,
		Enabled = false,
	}, folder)
	-- Depth-tested on purpose: AlwaysOnTop boards on client parts did not draw in Studio.
	local board = UIKit.make("BillboardGui", {
		Adornee = top,
		Size = UDim2.fromOffset(240, 46),
		MaxDistance = 1200,
		Enabled = false,
	}, folder)
	local label = UIKit.make("TextLabel", {
		Text = "",
		RichText = true,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_STRONG,
		TextColor3 = GOLD_BRIGHT,
		TextStrokeColor3 = UIKit.COLOR_BACKDROP,
		TextStrokeTransparency = 0.2,
		TextSize = 18,
	}, board)

	local shown = ""
	return function(_dt: number)
		local target, root = world, rootPart()
		local on = target ~= nil and root ~= nil
		emitter.Enabled = on
		board.Enabled = on
		if not target or not root then
			glow.Enabled, core.Enabled, column.Enabled, outline.Enabled = false, false, false, false
			outline.Adornee = nil
			return
		end
		local at = target.position
		local away = (at - root.Position).Magnitude
		local far = away > BEAM_FROM
		glow.Enabled, core.Enabled = far, far
		column.Enabled = away > 30
		from.CFrame = CFrame.new(root.Position - Vector3.new(0, 1, 0)) * TURN
		to.CFrame = CFrame.new(at + Vector3.new(0, 1.5, 0)) * TURN
		base.CFrame = CFrame.new(at)
		top.CFrame = CFrame.new(at + Vector3.new(0, 7 + math.sin(os.clock() * 3) * 0.4, 0))
		sparks.CFrame = CFrame.new(at)
		topPoint.Position = Vector3.new(0, 24, 0)
		local arc = math.clamp(away * 0.14, 1.5, 14)
		glow.CurveSize0, glow.CurveSize1 = arc, -arc
		core.CurveSize0, core.CurveSize1 = arc, -arc

		local instance = target.instance
		if instance and instance.Parent and away < 120 then
			outline.Adornee = instance
			outline.Enabled = true
		else
			outline.Enabled = false
			outline.Adornee = nil
		end
		local text = if far then `{target.label}\n{math.floor(away)}m` else target.label
		if text ~= shown then
			shown = text
			label.Text = text
		end
	end
end

local function buildButton(playerGui: Instance): (dt: number) -> ()
	local gui = UIKit.make("ScreenGui", {
		Name = "GuidePointer",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 14,
	}, playerGui)
	local frame = UIKit.make("Frame", {
		BackgroundTransparency = 1,
		Visible = false,
	}, gui)
	UIKit.corner(frame, 14)
	local ring = UIKit.stroke(frame, GOLD_BRIGHT, 3, 0)
	-- The arrow: two rounded bars that meet in a point.
	local arrow = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.fromOffset(34, 24),
		BackgroundTransparency = 1,
		Visible = false,
	}, gui)
	for _, side in { -1, 1 } do
		local bar = UIKit.make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, side * 7, 0.5, 0),
			Size = UDim2.fromOffset(24, 8),
			Rotation = side * -45,
			BackgroundColor3 = GOLD_BRIGHT,
			BorderSizePixel = 0,
		}, arrow)
		UIKit.corner(bar, 4)
		UIKit.stroke(bar, UIKit.COLOR_BACKDROP, 1.5, 0.3)
	end
	buttonText = UIKit.make("TextLabel", {
		Text = "",
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.fromOffset(0, 28),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = GOLD_BRIGHT,
		BorderSizePixel = 0,
		Font = UIKit.FONT_STRONG,
		TextColor3 = UIKit.COLOR_TEXT_DARK,
		TextSize = 15,
		Visible = false,
	}, gui)
	UIKit.corner(buttonText, UIKit.RADIUS_PILL)
	UIKit.make(
		"UIPadding",
		{ PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12) },
		buttonText
	)

	return function(_dt: number)
		local object = button
		local on = object ~= nil and object.Parent ~= nil and object.AbsoluteSize.X > 0
		frame.Visible, arrow.Visible = on, on
		buttonText.Visible = on and buttonText.Text ~= ""
		if not object or not on then
			return
		end
		local at, size = object.AbsolutePosition, object.AbsoluteSize
		local wave = 0.5 + 0.5 * math.sin(os.clock() * 5)
		local grow = 3 + wave * 4
		frame.Position = UDim2.fromOffset(at.X - grow, at.Y - grow)
		frame.Size = UDim2.fromOffset(size.X + grow * 2, size.Y + grow * 2)
		ring.Transparency = 0.1 + wave * 0.4
		local x, y = at.X + size.X / 2, at.Y - 10 - wave * 12
		arrow.Position = UDim2.fromOffset(x, y)
		local half = buttonText.AbsoluteSize.X / 2 + 8
		buttonText.Position =
			UDim2.fromOffset(math.clamp(x, half, math.max(half, gui.AbsoluteSize.X - half)), y - 28)
	end
end

function GuidePointer.Build()
	local updateWorld = buildWorld()
	local updateButton = buildButton(Players.LocalPlayer:WaitForChild("PlayerGui"))
	WorldSound.Preload({ Ring = GameConfig.Resources.Sounds.Ring })
	RunService.RenderStepped:Connect(function(dt: number)
		updateWorld(dt)
		updateButton(dt)
	end)
end

return GuidePointer
