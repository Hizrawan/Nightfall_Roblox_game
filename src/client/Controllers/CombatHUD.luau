--!strict
-- CombatHUD (M9): attack input + combat notices and loot pickup notices. On PC a plain left
-- click on the world attacks (no key needed); the on-screen button stays for touch, and R still
-- works as a keyboard fallback. The server decides every hit; this only asks and displays.
-- The aim is the world point under the cursor, so clicking ON a target is what the server
-- validates (the old camera-look aim missed targets that were not screen-centred).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local BuildController = require(script.Parent.BuildController)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)

local make = UIKit.make
local makeLabel = UIKit.makeLabel

local MESSAGE_DURATION = 2
local AIM_RAY_DISTANCE = 600
local AIM_FALLBACK_DISTANCE = 300

local button: any
local messageLabel: any
local hitMarker: any
local attackRemote: RemoteEvent
local messageToken = 0
local markerTween: Tween? = nil

local CombatHUD = {}

local function show(text: string, isBad: boolean)
	messageToken += 1
	local token = messageToken
	messageLabel.Text = text
	messageLabel.TextColor3 = if isBad then Color3.fromRGB(255, 130, 130) else UIKit.COLOR_TEXT
	messageLabel.Visible = true
	task.delay(MESSAGE_DURATION, function()
		if token == messageToken then
			messageLabel.Visible = false
		end
	end)
end

local function nameOf(payload: Types.CombatFeedbackPayload): string
	if payload.monster then
		return Locale.get("monster." .. payload.monster)
	end
	return payload.name or ""
end

-- Small crosshair marker that flashes when a hit lands (or a kill): instant feedback that the
-- server really accepted the hit, independent of the message line.
local function flashHitMarker(kill: boolean)
	if markerTween then
		markerTween:Cancel()
	end
	hitMarker.BackgroundColor3 = if kill
		then Color3.fromRGB(255, 90, 90)
		else Color3.fromRGB(255, 255, 255)
	hitMarker.Size = UDim2.fromOffset(8, 8)
	hitMarker.BackgroundTransparency = 0.1
	hitMarker.Visible = true
	local tween = TweenService:Create(
		hitMarker,
		TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = UDim2.fromOffset(22, 22), BackgroundTransparency = 1 }
	)
	markerTween = tween
	tween:Play()
end

-- Turns the local character toward the horizontal aim direction. Done on the client (the local
-- character is client-owned, so this replicates cleanly); the server must not write the root
-- CFrame, which used to fight the controller and snap the avatar sideways.
local function faceAim(direction: Vector3)
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") then
		root.CFrame = CFrame.lookAt(root.Position, root.Position + direction)
	end
end

-- The world point under the cursor (or the screen centre when the mouse is locked): a ray from
-- the camera through the pointer, against everything except the local character. Falls back to a
-- point far along the ray so the server always gets a sane direction.
local function aimPoint(): Vector3?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	local location = UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(location.X, location.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local character = Players.LocalPlayer.Character
	params.FilterDescendantsInstances = if character then { character } else {}
	local result = workspace:Raycast(ray.Origin, ray.Direction * AIM_RAY_DISTANCE, params)
	if result then
		return result.Position
	end
	return ray.Origin + ray.Direction * AIM_FALLBACK_DISTANCE
end

-- Sends the aim point; the server validates it and decides whether anything is hit.
local function attack()
	if PhaseController.GetSessionState() ~= "InSession" then
		return
	end
	if BuildController.IsActive() then
		return -- build mode owns the click (BuildController.Confirm)
	end
	local point = aimPoint()
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if point and root and root:IsA("BasePart") then
		local flat = Vector3.new(point.X - root.Position.X, 0, point.Z - root.Position.Z)
		if flat.Magnitude > 0.05 then
			faceAim(flat.Unit)
		end
	end
	if point then
		attackRemote:FireServer(point)
	else
		attackRemote:FireServer()
	end
end

local function renderVisibility()
	button.Visible = PhaseController.GetSessionState() == "InSession"
end

local function build()
	local gui = make("ScreenGui", {
		Name = "NightfallCombat",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 4,
	}, nil)
	UIKit.applyScale(gui)

	-- Above the mobile jump button (touch uses this; PC clicks the world directly).
	button = make("TextButton", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -24, 1, -150),
		Size = UDim2.fromOffset(72, 72),
		BackgroundColor3 = UIKit.COLOR_DANGER,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		TextColor3 = UIKit.COLOR_TEXT,
		TextScaled = true,
		AutoButtonColor = false,
		Text = Locale.get("combat.attack"),
		Visible = false,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, button)
	UIKit.stroke(button, nil, UIKit.STROKE_SELECTED, 0.3)
	UIKit.hover(
		button,
		UIKit.COLOR_DANGER,
		Color3.fromRGB(218, 92, 92),
		Color3.fromRGB(160, 54, 54)
	)
	make("UITextSizeConstraint", { MaxTextSize = 15 }, button)
	button.Activated:Connect(attack)

	-- Hit marker: centre of the screen, hidden until a hit lands.
	hitMarker = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(8, 8),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 5,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, hitMarker)

	messageLabel = makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.35),
		Size = UDim2.fromOffset(360, 28),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.4,
		Font = Enum.Font.GothamBold,
		Visible = false,
	})
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function CombatHUD.Start()
	attackRemote = Remotes.get("AttackRequest")
	local combatRemote = Remotes.get("CombatFeedback")
	local lootRemote = Remotes.get("LootFeedback")
	build()

	combatRemote.OnClientEvent:Connect(function(payload: Types.CombatFeedbackPayload)
		if payload.kind == "Blocked" then
			show(Locale.get("combat.blocked." .. (payload.reason or "SafeZone")), true)
		elseif payload.kind == "Kill" then
			show(Locale.format("combat.kill", nameOf(payload)), false)
			flashHitMarker(true)
		elseif payload.kind == "Hurt" then
			show(Locale.format("combat.hurt", payload.amount or 0, nameOf(payload)), true)
		else
			show(Locale.format("combat.hit", payload.amount or 0), false)
			flashHitMarker(false)
		end
	end)
	lootRemote.OnClientEvent:Connect(function(payload: Types.LootFeedbackPayload)
		if payload.ok then
			show(Locale.format("loot.taken", payload.taken, payload.remaining), false)
		else
			show(Locale.get("loot.full"), true)
		end
	end)
	-- Left click on the world = attack (PC). Touch is deliberately NOT handled here: taps are
	-- aimed at the on-screen button, and a tap on the world must not fire an attack. `processed`
	-- already excludes every click that landed on a GUI.
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or (not UserInputService.TouchEnabled and input.KeyCode == Enum.KeyCode.R)
		then
			attack()
		end
	end)
	PhaseController.SessionChanged:Connect(renderVisibility)
	renderVisibility()
end

return CombatHUD
