--!strict
-- RewardUI (docs/BOSS_MONSTERS.md): "You got this!" - the reward of a boss, large in the middle of the screen.
-- The movement and the effect meshes are made in Blender (scene RAX_Reward -> RewardClip.json, ReplicatedStorage.Assets.Fx
-- Halo / Star / Shock). One small ViewportFrame for four seconds, no textures to load. It never takes clicks, and waits
-- until the player is standing.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local SoundConfig = require(ReplicatedStorage.Shared.SoundConfig)
local ItemIcon = require(script.Parent.ItemIcon)
local UIKit = require(script.Parent.UIKit)
local WorldSound = require(script.Parent.WorldSound)

type Node = { Mesh: string, At: number, K: { number } } -- K: scale, x, y, z, turn per frame, from frame At
type Clip = { Fps: number, Seconds: number, Nodes: { [string]: Node } }
type Actor = { node: Node, part: MeshPart, unit: Vector3 }

local CLIP: Clip = (require :: any)(script.Parent:WaitForChild("RewardClip"))
local VIEW = 460 -- px
local CAMERA_DISTANCE = 15 -- studs; at 28 degrees the view is 7.5 studs high
local ITEM_SIZE = 3.6 -- studs of its longest side
local HELD_SIZE = 5 -- the same for tools and weapons, which are thin
local STILL_TIME = 1.2 -- the moment shown when the player wants less motion
local GOLD = Color3.fromRGB(255, 176, 56)
local PALE = Color3.fromRGB(255, 232, 170)
-- Tools point along -Z: upright, broad side to the viewer, leaning a little.
local HELD = CFrame.Angles(0, 0, math.rad(-28))
	* CFrame.fromMatrix(Vector3.zero, Vector3.zAxis, -Vector3.xAxis, -Vector3.yAxis)
local THING = CFrame.Angles(math.rad(14), math.rad(160), 0) -- everything else looks along -Z

local RewardUI = {}

-- Scale, position and turn of a node at `t` seconds; nil while it is not there.
local function sample(node: Node, t: number): (number?, Vector3, number)
	local frame = t * CLIP.Fps - node.At
	local last = #node.K // 5 - 1
	if frame < 0 or frame > last then
		return nil, Vector3.zero, 0
	end
	local a = math.min(math.floor(frame), last - 1) * 5
	local k = frame - a / 5
	local function value(index: number): number
		return node.K[a + index] + (node.K[a + index + 5] - node.K[a + index]) * k
	end
	return math.max(value(1), 0.001), Vector3.new(value(2), value(3), value(4)), value(5)
end

local function play(itemId: string, fits: boolean)
	local player = Players.LocalPlayer
	local item = ItemConfig.Get(itemId)
	local model, held = ItemIcon.model(itemId)
	if not item or not model then
		return
	end
	local still = GuiService.ReducedMotionEnabled
	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "RewardUI", ResetOnSpawn = false, DisplayOrder = 12, IgnoreGuiInset = true },
		player:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)
	local band = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1.5, 0, 0, VIEW + 120),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, gui)
	UIKit.make("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.3, 0.2),
			NumberSequenceKeypoint.new(0.7, 0.2),
			NumberSequenceKeypoint.new(1, 1),
		}),
	}, band)
	local view = UIKit.make("ViewportFrame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, -22),
		Size = UDim2.fromOffset(VIEW, VIEW),
		BackgroundTransparency = 1,
		Ambient = Color3.fromRGB(190, 190, 205),
		LightColor = Color3.fromRGB(255, 244, 224),
		LightDirection = Vector3.new(-0.5, -0.8, -1),
	}, gui)
	local camera = Instance.new("Camera")
	camera.FieldOfView = 28
	camera.CFrame = CFrame.new(0, 0, CAMERA_DISTANCE)
	camera.Parent = view
	view.CurrentCamera = camera

	local function text(y: number, height: number, content: string, props: { [string]: any })
		local label = UIKit.makeLabel(
			content,
			gui,
			UIKit.with({
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, 0, 0.5, y),
				Size = UDim2.fromOffset(620, height),
				TextXAlignment = Enum.TextXAlignment.Center,
				TextTransparency = 1,
			}, props)
		)
		local stroke = UIKit.make("UIStroke", { Thickness = 2, Transparency = 1 }, label)
		return function(shown: boolean)
			local info = TweenInfo.new(0.3)
			TweenService:Create(label, info, { TextTransparency = if shown then 0 else 1 }):Play()
			TweenService:Create(stroke, info, { Transparency = if shown then 0.35 else 1 }):Play()
		end
	end
	local texts = {
		text(-194, 34, Locale.get("reward.title"), { Font = UIKit.FONT_TITLE }),
		text(
			152,
			46,
			Locale.get("item." .. itemId),
			{ Font = UIKit.FONT_DISPLAY, TextColor3 = UIKit.rarityColor(item.Rarity) }
		),
		text(188, 24, Locale.get(if fits then "reward." .. itemId else "reward.full"), {}),
	}
	local function showTexts(shown: boolean)
		for _, set in texts do
			set(shown)
		end
		TweenService
			:Create(
				band,
				TweenInfo.new(0.35),
				{ BackgroundTransparency = if shown then 0.15 else 1 }
			)
			:Play()
	end

	-- The item, centred on its own middle and turned towards the viewer.
	local frame, size = model:GetBoundingBox()
	model.WorldPivot = CFrame.new(frame.Position)
	local fit = (if held then HELD_SIZE else ITEM_SIZE) / math.max(size.X, size.Y, size.Z)
	local facing = if held then HELD else THING
	model.Parent = view

	local actors: { Actor } = {}
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local fx = if assets then assets:FindFirstChild("Fx") else nil
	for name, node in CLIP.Nodes do
		local source = if fx then fx:FindFirstChild(node.Mesh) else nil
		if source and source:IsA("MeshPart") and (not still or node.Mesh == "Halo") then
			local part = source:Clone()
			part.Anchored = true
			part.Material = Enum.Material.Neon
			part.Color = if name == "HaloA" then GOLD else PALE
			table.insert(actors, { node = node, part = part, unit = source.Size })
		end
	end

	local function pose(t: number)
		local scale, at, turn = sample(CLIP.Nodes.Item, t)
		if scale then
			model:ScaleTo(math.max(fit * scale, 0.002))
			model:PivotTo(CFrame.new(at) * CFrame.Angles(0, turn, 0) * facing)
		end
		for _, actor in actors do
			local s, position, angle = sample(actor.node, t)
			if s then
				actor.part.Size = actor.unit * s
				actor.part.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, angle)
				-- Wide rings are gone before they reach the edge of the picture.
				actor.part.Transparency = if actor.node.Mesh == "Shock"
					then math.clamp((s - 1.2) / 2.2, 0, 1)
					elseif actor.node.Mesh == "Halo" then 0.2
					else 0
			end
			actor.part.Parent = if s then view else nil
		end
	end

	WorldSound.PlaySpec(SoundConfig.Reward)
	showTexts(true)
	if still then
		pose(STILL_TIME)
		task.wait(CLIP.Seconds - 0.35)
		showTexts(false)
		task.wait(0.35)
	else
		local started = os.clock()
		local leaving = false
		while true do
			local t = os.clock() - started
			if t >= CLIP.Seconds then
				break
			end
			if not leaving and t > CLIP.Seconds - 0.4 then
				leaving = true
				showTexts(false)
			end
			pose(t)
			RunService.RenderStepped:Wait()
		end
	end
	gui:Destroy()
	for _, actor in actors do
		actor.part:Destroy()
	end
end

function RewardUI.Start()
	local player = Players.LocalPlayer
	local waiting: { { itemId: string, fits: boolean } } = {}
	local busy = false
	local function run()
		if busy then
			return
		end
		busy = true
		while #waiting > 0 do
			while player:GetAttribute("Downed") == true do
				player:GetAttributeChangedSignal("Downed"):Wait()
			end
			local entry = table.remove(waiting, 1)
			if entry then
				play(entry.itemId, entry.fits)
			end
		end
		busy = false
	end
	Remotes.get("BossReward").OnClientEvent:Connect(function(itemId: string, fits: boolean)
		table.insert(waiting, { itemId = itemId, fits = fits })
		run()
	end)
end

return RewardUI
