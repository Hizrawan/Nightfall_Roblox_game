--!strict
-- CombatHUD: action input (gather / light combo / heavy / bow draw) + combat notices and loot
-- pickup notices. On PC a plain left click on the world acts: clicking a resource node swings
-- at it (GatherRequest), anything else swings the weapon at the cursor point (AttackRequest);
-- right click (or Q) is the heavy attack. Holding the HuntingBow turns left click into
-- hold-to-draw / release-to-fire (BowDraw / BowRelease, BowCancel on interruption). The
-- on-screen buttons stay for touch, R is still a light-attack fallback and a small charge bar
-- under the crosshair shows the draw.
-- The server decides every hit and every yield; this only asks and displays.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local CombatConfig = require(ReplicatedStorage.Shared.CombatConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local BuildController = require(script.Parent.BuildController)
local InventoryController = require(script.Parent.InventoryController)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)

local make = UIKit.make
local makeLabel = UIKit.makeLabel

local MESSAGE_DURATION = 2
local AIM_RAY_DISTANCE = 600
local AIM_FALLBACK_DISTANCE = 300
local NODE_TAG = "ResourceNode"

local button: any
local heavyButton: any
local messageLabel: any
local hitMarker: any
local chargeBar: any
local chargeFill: any
local attackRemote: RemoteEvent
local heavyRemote: RemoteEvent
local gatherRemote: RemoteEvent
local bowDrawRemote: RemoteEvent
local bowReleaseRemote: RemoteEvent
local bowCancelRemote: RemoteEvent
local messageToken = 0
local markerTween: Tween? = nil
local drawing = false
local drawStartedAt = 0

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

local function facePoint(point: Vector3?)
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if point and root and root:IsA("BasePart") then
		local flat = Vector3.new(point.X - root.Position.X, 0, point.Z - root.Position.Z)
		if flat.Magnitude > 0.05 then
			faceAim(flat.Unit)
		end
	end
end

-- The world point and instance under the cursor (or the screen centre when the mouse is locked):
-- a ray from the camera through the pointer, against everything except the local character.
local function aimRay(): (Vector3?, Instance?)
	local camera = workspace.CurrentCamera
	if not camera then
		return nil, nil
	end
	local location = UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(location.X, location.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local character = Players.LocalPlayer.Character
	params.FilterDescendantsInstances = if character then { character } else {}
	local result = workspace:Raycast(ray.Origin, ray.Direction * AIM_RAY_DISTANCE, params)
	if result then
		return result.Position, result.Instance
	end
	return ray.Origin + ray.Direction * AIM_FALLBACK_DISTANCE, nil
end

local function aimedAtNode(inst: Instance?): boolean
	local current: Instance? = inst
	while current do
		if CollectionService:HasTag(current, NODE_TAG) then
			return true
		end
		current = current.Parent
	end
	return false
end

-- The held hotbar weapon, if it is a ranged one (the bow): drives draw input + charge bar.
local function heldRangedSpec(): CombatConfig.WeaponSpec?
	local inventory = InventoryController.GetState()
	local index = inventory.selected or 0
	if index <= 0 then
		return nil
	end
	local stack = inventory.hotbar[index]
	if typeof(stack) ~= "table" then
		return nil
	end
	local spec = CombatConfig.Weapons[stack.id]
	if spec and spec.Ranged then
		return spec
	end
	return nil
end

local function canAct(): boolean
	if PhaseController.GetSessionState() ~= "InSession" then
		return false
	end
	if BuildController.IsActive() then
		return false -- build mode owns the click (BuildController.Confirm)
	end
	local character = Players.LocalPlayer.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	return humanoid ~= nil and humanoid.Health > 0
end

-- Hold-to-draw with a bow: asks the server to start the draw (it slows the player and announces
-- the pose; the release / cancel remotes finish it).
local function startDraw()
	if drawing or not canAct() then
		return
	end
	local spec = heldRangedSpec()
	if not spec then
		return
	end
	local point = aimRay()
	facePoint(point)
	drawing = true
	drawStartedAt = os.clock()
	bowDrawRemote:FireServer()
end

-- Left click: gather a resource node when the cursor is on one, start a bow draw with a bow,
-- otherwise ask for a light melee swing.
local function primaryAction()
	if not canAct() then
		return
	end
	if heldRangedSpec() then
		startDraw()
		return
	end
	local point, inst = aimRay()
	facePoint(point)
	if point and aimedAtNode(inst) then
		gatherRemote:FireServer(point)
	elseif point then
		attackRemote:FireServer(point)
	else
		attackRemote:FireServer()
	end
end

-- Right click / Q: heavy overhead swing at the cursor point (melee weapons only).
local function heavyAction()
	if not canAct() or heldRangedSpec() then
		return
	end
	local point = aimRay()
	facePoint(point)
	if point then
		heavyRemote:FireServer(point)
	else
		heavyRemote:FireServer()
	end
end

local function releaseDrawNow()
	if not drawing then
		return
	end
	drawing = false
	if canAct() and heldRangedSpec() then
		local point = aimRay()
		facePoint(point)
		if point then
			bowReleaseRemote:FireServer(point)
		else
			bowReleaseRemote:FireServer()
		end
	else
		bowCancelRemote:FireServer()
	end
end

local function cancelDraw()
	if not drawing then
		return
	end
	drawing = false
	bowCancelRemote:FireServer()
end

local function renderVisibility()
	local inSession = PhaseController.GetSessionState() == "InSession"
	button.Visible = inSession
	heavyButton.Visible = inSession
	if not inSession and drawing then
		cancelDraw()
	end
end

local function updateCharge()
	chargeBar.Visible = drawing
	if not drawing then
		return
	end
	local spec = heldRangedSpec()
	if not spec then
		chargeBar.Visible = false
		return
	end
	local charge =
		math.clamp((os.clock() - drawStartedAt) / GameConfig.Combat.Bow.FullDrawSeconds, 0, 1)
	chargeFill.Size = UDim2.fromScale(charge, 1)
	chargeFill.BackgroundColor3 = if charge >= 0.99
		then Color3.fromRGB(255, 226, 130)
		else Color3.fromRGB(230, 190, 96)
end

local function build()
	local gui = make("ScreenGui", {
		Name = "RAXCombat",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 4,
	}, nil)
	UIKit.applyScale(gui)

	-- Above the mobile jump button (touch uses these; PC clicks the world directly).
	heavyButton = make("TextButton", {
		Name = "HeavyButton",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -110, 1, -150),
		Size = UDim2.fromOffset(56, 56),
		BackgroundColor3 = Color3.fromRGB(140, 68, 60),
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		TextColor3 = UIKit.COLOR_TEXT,
		TextScaled = true,
		AutoButtonColor = false,
		Text = Locale.get("combat.heavy"),
		Visible = false,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, heavyButton)
	UIKit.stroke(heavyButton, nil, UIKit.STROKE_SELECTED, 0.3)
	UIKit.hover(
		heavyButton,
		Color3.fromRGB(140, 68, 60),
		Color3.fromRGB(170, 88, 78),
		Color3.fromRGB(110, 50, 44)
	)
	make("UITextSizeConstraint", { MaxTextSize = 12 }, heavyButton)
	heavyButton.Activated:Connect(heavyAction)

	button = make("TextButton", {
		Name = "AttackButton",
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
	-- Press / release so the same button draws and fires the bow on touch.
	button.InputBegan:Connect(function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.Touch
			or input.UserInputType == Enum.UserInputType.MouseButton1
		then
			primaryAction()
		end
	end)
	button.InputEnded:Connect(function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.Touch
			or input.UserInputType == Enum.UserInputType.MouseButton1
		then
			if drawing then
				releaseDrawNow()
			end
		end
	end)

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

	-- Bow draw charge bar under the crosshair.
	chargeBar = make("Frame", {
		Name = "ChargeBar",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.5, 58),
		Size = UDim2.fromOffset(96, 8),
		BackgroundColor3 = Color3.fromRGB(20, 22, 28),
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 4,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, chargeBar)
	UIKit.stroke(chargeBar, Color3.fromRGB(212, 175, 96), nil, 0.3)
	chargeFill = make("Frame", {
		Name = "Fill",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 2, 0.5, 0),
		Size = UDim2.new(0, 0, 1, -4),
		BackgroundColor3 = Color3.fromRGB(230, 190, 96),
		BorderSizePixel = 0,
		ZIndex = 5,
	}, chargeBar)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, chargeFill)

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

-- Local prediction of the cast so the exported function resolves to the module table.
function CombatHUD.Start()
	attackRemote = Remotes.get("AttackRequest")
	heavyRemote = Remotes.get("HeavyAttackRequest")
	gatherRemote = Remotes.get("GatherRequest")
	bowDrawRemote = Remotes.get("BowDraw")
	bowReleaseRemote = Remotes.get("BowRelease")
	bowCancelRemote = Remotes.get("BowCancel")
	local combatRemote = Remotes.get("CombatFeedback")
	local lootRemote = Remotes.get("LootFeedback")
	local bowStateRemote = Remotes.get("BowState")
	build()

	-- Server truth for the local draw: a cancel on its side (stagger, death, weapon switch)
	-- hides the charge bar, and an accepted BowDraw restarts the bar on the server's timing.
	bowStateRemote.OnClientEvent:Connect(function(player: unknown, isDrawing: unknown)
		if player ~= Players.LocalPlayer then
			return
		end
		if isDrawing == false and drawing then
			drawing = false
		elseif isDrawing == true and drawing then
			drawStartedAt = os.clock()
		end
	end)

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

	-- Mouse buttons / keys. `processed` already excludes every click that landed on a GUI.
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			primaryAction()
		elseif
			input.UserInputType == Enum.UserInputType.MouseButton2
			or (input.KeyCode == Enum.KeyCode.Q and not UserInputService.TouchEnabled)
		then
			heavyAction()
		elseif input.KeyCode == Enum.KeyCode.R and not UserInputService.TouchEnabled then
			if heldRangedSpec() then
				return
			end
			primaryAction()
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 and drawing then
			releaseDrawNow()
		end
	end)
	PhaseController.SessionChanged:Connect(renderVisibility)
	Players.LocalPlayer.CharacterAdded:Connect(function()
		drawing = false
	end)
	RunService.Heartbeat:Connect(function()
		-- Interruption safety: a draw ends when the bow is switched away, the character dies or
		-- the session ends (the server also cancels on its own side).
		if drawing then
			local character = Players.LocalPlayer.Character
			local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
			if not canAct() or not heldRangedSpec() or (humanoid and humanoid.Health <= 0) then
				drawing = false
				bowCancelRemote:FireServer()
			end
		end
		updateCharge()
	end)
	renderVisibility()
end

return CombatHUD
