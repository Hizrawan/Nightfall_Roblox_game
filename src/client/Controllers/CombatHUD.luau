--!strict
-- CombatHUD: action input (gather / light combo / heavy / bow draw) + combat notices and loot
-- pickup notices. On PC a plain left click on the world acts: a tree / rock is ATTACKED with the
-- held weapon (AttackRequest; the server needs an axe for wood, a pickaxe for stone), other
-- resource nodes use the gather swing (GatherRequest), and anything else swings the weapon at
-- the cursor point (AttackRequest); right click (or Q) is the heavy attack. Holding the HuntingBow turns left click into
-- hold-to-draw / release-to-fire (BowDraw / BowRelease, BowCancel on interruption). The
-- on-screen buttons stay for touch, R is still a light-attack fallback and a small charge bar
-- under the pointer shows the draw. On PC a small crosshair sits on the pointer ONLY while a
-- ranged weapon (bow) is held during a live session; it is hidden in the lobby, on touch, in
-- build mode and while dead. Hit markers and the charge bar use the same pointer.
-- The server decides every hit and every yield; this only asks and displays.

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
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
local PadInput = require(script.Parent.PadInput)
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
local aimRoot: any
local reticle: any
local reticleShown = false
local lastAimX = math.huge
local lastAimY = math.huge
local hitMarker: any
local chargeBar: any
local chargeFill: any
local attackRemote: RemoteEvent
local heavyRemote: RemoteEvent
local bowDrawRemote: RemoteEvent
local bowReleaseRemote: RemoteEvent
local bowCancelRemote: RemoteEvent
local messageToken = 0
local markerTween: Tween? = nil
local drawing = false -- the server confirmed the draw (BowState)
local drawStartedAt = 0
local drawHeld = false -- the button is down (or a tap is still being turned into a quick shot)
local fireQueued = false -- released before the draw was long enough: fire as soon as it is
local nextDrawAskAt = 0 -- bow cooldown / retry time of the next BowDraw request
local facingLockedUntil = 0
local rotationLocked = false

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

-- Pointer position in the unscaled aim overlay's coordinate space (same coordinate space the
-- reticle is drawn in). GetMouseLocation is in full-screen pixels and ignores the top bar inset,
-- while the ScreenGui starts below it, so subtract the inset before comparing. `inside` is false
-- while the pointer is over the Roblox top bar / outside the game area.
local function pointerInRoot(): (number, number, boolean)
	local origin = aimRoot.AbsolutePosition
	local size = aimRoot.AbsoluteSize
	local location = UserInputService:GetMouseLocation()
	local inset = GuiService:GetGuiInset()
	local x = location.X - inset.X - origin.X
	local y = location.Y - inset.Y - origin.Y
	return x, y, x >= 0 and y >= 0 and x <= size.X and y <= size.Y
end

-- Small crosshair marker that flashes where the hit landed (the pointer on PC, screen centre on
-- touch / while outside) when a hit or kill is confirmed: instant feedback independent of the
-- message line.
-- Touch and controller have no pointer: they aim through the middle of the screen.
local function noPointer(): boolean
	return PadInput.isActive() or UserInputService:GetLastInputType() == Enum.UserInputType.Touch
end

local function flashHitMarker(kill: boolean)
	if markerTween then
		markerTween:Cancel()
	end
	local x, y, inside = pointerInRoot()
	if UserInputService.TouchEnabled or PadInput.isActive() or not inside then
		local size = aimRoot.AbsoluteSize
		x, y = size.X * 0.5, size.Y * 0.5
	end
	hitMarker.Position = UDim2.fromOffset(x, y)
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

-- While drawing and right after a swing the character keeps facing the aim: the walking direction would
-- otherwise turn it away again on the next frame.
local function updateRotationLock()
	local character = Players.LocalPlayer.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if not humanoid then
		rotationLocked = false
		return
	end
	local wanted = drawing or os.clock() < facingLockedUntil
	if wanted then
		rotationLocked = true
		humanoid.AutoRotate = false
	elseif rotationLocked then
		rotationLocked = false
		humanoid.AutoRotate = true
	end
end

-- The world point and instance under the cursor (or the screen centre when the mouse is locked):
-- a ray from the camera through the pointer, against everything except the local character.
-- GetMouseLocation and ViewportPointToRay both count from the real top of the screen: no inset here.
-- Touch has no pointer (the last touch is the attack button itself), so aim at the closest monster or
-- player in front of the camera, else level along the camera's facing.
local function touchAim(): Vector3?
	local camera = workspace.CurrentCamera
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not camera or not root or not root:IsA("BasePart") then
		return nil
	end
	local look = camera.CFrame.LookVector * Vector3.new(1, 0, 1)
	look = if look.Magnitude > 0.05 then look.Unit else root.CFrame.LookVector
	local best: Vector3? = nil
	local bestScore = math.huge
	local function consider(model: Instance)
		if not model:IsA("Model") or model == character then
			return
		end
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health <= 0 then
			return
		end
		local centre = model:GetBoundingBox().Position
		local delta = centre - root.Position
		local distance = delta.Magnitude
		if distance < 1 or distance > 90 then
			return
		end
		local facing = look:Dot((delta * Vector3.new(1, 0, 1)).Unit)
		if facing < 0.82 then -- about 35 degrees each side
			return
		end
		local score = distance * (2 - facing)
		if score < bestScore then
			best, bestScore = centre, score
		end
	end
	local runtime = workspace:FindFirstChild("Runtime")
	local monsters = if runtime then runtime:FindFirstChild("Monsters") else nil
	if monsters then
		for _, model in monsters:GetChildren() do
			consider(model)
		end
	end
	for _, other in Players:GetPlayers() do
		if other.Character then
			consider(other.Character)
		end
	end
	return best or (root.Position + Vector3.new(0, 1.5, 0) + look * 60)
end

local function aimRay(): (Vector3?, Instance?)
	local camera = workspace.CurrentCamera
	if not camera then
		return nil, nil
	end
	if noPointer() then
		return touchAim(), nil
	end
	-- GetMouseLocation is already in viewport space: subtracting the GUI inset aimed too high.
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

-- Aim point of an arrow. Scenery between the camera and the character (a bush behind the player's back) is
-- not a target: only a monster or a player may be closer to the camera than the archer.
local function arrowAim(): Vector3?
	local point, inst = aimRay()
	local camera = workspace.CurrentCamera
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if
		not point
		or not inst
		or not camera
		or not character
		or not root
		or not root:IsA("BasePart")
	then
		return point
	end
	local origin = camera.CFrame.Position
	local direction = (point - origin).Unit
	local depth = (root.Position - origin):Dot(direction)
	local model = inst:FindFirstAncestorOfClass("Model")
	if
		(point - origin).Magnitude > depth + 1
		or (model and model:FindFirstChildOfClass("Humanoid"))
	then
		return point
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	local start = origin + direction * (depth + 1)
	local result = workspace:Raycast(start, direction * AIM_RAY_DISTANCE, params)
	return if result then result.Position else start + direction * AIM_FALLBACK_DISTANCE
end

-- Trees and rocks are attack targets (the normal weapon swing does the work). Other nodes stay
-- on the gather path: click them and the server hands over their yield directly.
local ATTACK_NODE_TYPES: { [string]: boolean } = {
	Tree = true,
	PineTree = true,
	Rock = true,
}

-- Node type of the model under the cursor, or nil when the ray did not land on a node.
local function nodeTypeAt(inst: Instance?): string?
	local current: Instance? = inst
	while current do
		if CollectionService:HasTag(current, NODE_TAG) then
			local nodeType = current:GetAttribute("NodeType")
			return if typeof(nodeType) == "string" then nodeType else nil
		end
		current = current.Parent
	end
	return nil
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

-- The bow crosshair, the charge bar and hit markers all live in an unscaled full-screen overlay
-- and follow the pointer, which is the same point `aimRay` raycasts through. The crosshair is
-- shown ONLY on PC while a ranged weapon is held and the player can act (InSession, alive, not
-- building) with the pointer inside the game viewport: never in the lobby, never on touch.
local function updateAim()
	if not aimRoot or not reticle then
		return
	end
	local touch = UserInputService.TouchEnabled or PadInput.isActive()
	local x, y, inside = pointerInRoot()
	local showReticle = not touch and inside and canAct() and heldRangedSpec() ~= nil
	if reticleShown ~= showReticle then
		reticleShown = showReticle
		reticle.Visible = showReticle
	end
	if showReticle then
		local px = math.floor(x + 0.5)
		local py = math.floor(y + 0.5)
		if px ~= lastAimX or py ~= lastAimY then
			lastAimX, lastAimY = px, py
			reticle.Position = UDim2.fromOffset(px, py)
		end
	end
	local showCharge = drawing and heldRangedSpec() ~= nil and canAct()
	if chargeBar.Visible ~= showCharge then
		chargeBar.Visible = showCharge
	end
	if showCharge then
		local width, height = aimRoot.AbsoluteSize.X, aimRoot.AbsoluteSize.Y
		local cx, cy
		if touch then
			cx = width * 0.5
			cy = math.min(height * 0.5 + 58, math.max(16, height - 16))
		else
			cx = math.clamp(x, 54, math.max(54, width - 54))
			cy = math.clamp(y + 44, 16, math.max(16, height - 16))
		end
		chargeBar.Position = UDim2.fromOffset(math.floor(cx + 0.5), math.floor(cy + 0.5))
	end
end

local function forgetDraw()
	drawing = false
	drawHeld = false
	fireQueued = false
end

-- Hold to draw, release to fire. The server owns the draw: the bar and the charge start when it says so
-- (BowState). While the bow is still cooling down the held button simply asks again when it is ready.
local function startDraw()
	if drawHeld or not canAct() or not heldRangedSpec() then
		return
	end
	drawHeld = true
	fireQueued = false
end

local function fireArrow()
	local spec = heldRangedSpec()
	local point = arrowAim()
	facePoint(point)
	facingLockedUntil = os.clock() + 0.35
	forgetDraw()
	nextDrawAskAt = os.clock() + (if spec then spec.Cooldown else 0.5)
	if point then
		bowReleaseRemote:FireServer(point)
	else
		bowReleaseRemote:FireServer()
	end
end

local function updateDraw()
	if not drawHeld then
		return
	end
	local now = os.clock()
	if not canAct() or not heldRangedSpec() then
		-- Switched away, died, opened build mode or the session ended.
		forgetDraw()
		bowCancelRemote:FireServer()
	elseif not drawing then
		if now >= nextDrawAskAt then
			nextDrawAskAt = now + 0.35
			facePoint(arrowAim())
			bowDrawRemote:FireServer()
		end
	elseif fireQueued and now - drawStartedAt >= GameConfig.Combat.Bow.MinDrawSeconds + 0.03 then
		fireArrow()
	end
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
	facingLockedUntil = os.clock() + 0.4
	local nodeType = nodeTypeAt(inst)
	if point and not (nodeType and not ATTACK_NODE_TYPES[nodeType]) then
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
	facingLockedUntil = os.clock() + 0.7
	if point then
		heavyRemote:FireServer(point)
	else
		heavyRemote:FireServer()
	end
end

-- Button up: a draw that is long enough fires now, a quick tap fires as soon as the bow allows it.
local function releaseDrawNow()
	if not drawHeld then
		return
	end
	if drawing and os.clock() - drawStartedAt >= GameConfig.Combat.Bow.MinDrawSeconds + 0.03 then
		fireArrow()
	else
		fireQueued = true
	end
end

local function cancelDraw()
	if drawHeld then
		forgetDraw()
		bowCancelRemote:FireServer()
	end
end

local function renderVisibility()
	local inSession = PhaseController.GetSessionState() == "InSession"
	-- A mouse clicks the world itself; build mode has its own thumb buttons there.
	local onScreen = inSession and UIKit.isTouch() and not BuildController.IsActive()
	button.Visible = onScreen
	heavyButton.Visible = onScreen
	if not inSession and drawHeld then
		cancelDraw()
	end
end

local function updateCharge()
	if not drawing then
		return
	end
	local spec = heldRangedSpec()
	if not spec then
		return
	end
	local full = spec.DrawSeconds or GameConfig.Combat.Bow.FullDrawSeconds
	local charge = math.clamp((os.clock() - drawStartedAt) / full, 0, 1)
	chargeFill.Size = UDim2.fromScale(charge, 1)
	chargeFill.BackgroundColor3 = if charge >= 0.99
		then Color3.fromRGB(255, 226, 130)
		else Color3.fromRGB(230, 190, 96)
end

local function build()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = make("ScreenGui", {
		Name = "RAXCombat",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 4,
	}, nil)
	UIKit.applyScale(gui)

	-- Around the mobile jump button (touch uses these; PC clicks the world directly).
	heavyButton = make("TextButton", {
		Name = "HeavyButton",
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Visible = false,
	}, gui)
	UIKit.placeByJump(heavyButton, gui, 1, 1, 50)
	UIKit.corner(heavyButton, UIKit.RADIUS_PILL)
	UIKit.gradient(heavyButton, Color3.fromRGB(78, 102, 166), Color3.fromRGB(26, 38, 72), 90)
	UIKit.goldStroke(heavyButton, 2, 0.08)
	local heavyGloss = make("Frame", {
		Position = UDim2.fromOffset(4, 3),
		Size = UDim2.new(1, -8, 0, 20),
		BackgroundColor3 = Color3.fromRGB(170, 196, 255),
		BackgroundTransparency = 0.86,
		BorderSizePixel = 0,
		Active = false,
	}, heavyButton)
	UIKit.corner(heavyGloss, UIKit.RADIUS_PILL)
	-- Its own label: the gradient of the button would darken the text.
	UIKit.makeLabel(Locale.get("combat.heavy"), heavyButton, {
		Size = UDim2.new(1, -8, 1, 0),
		Position = UDim2.fromOffset(4, 0),
		Font = UIKit.FONT_STRONG,
		TextColor3 = Color3.fromRGB(255, 246, 232),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = false,
		TextSize = 14,
	})
	heavyButton.Activated:Connect(heavyAction)

	button = make("TextButton", {
		Name = "AttackButton",
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = "",
		Visible = false,
	}, gui)
	UIKit.placeByJump(button, gui, 1, 0, 62)
	UIKit.corner(button, UIKit.RADIUS_PILL)
	UIKit.gradient(button, Color3.fromRGB(226, 92, 88), Color3.fromRGB(112, 28, 38), 90)
	UIKit.goldStroke(button, 2.4, 0.02)
	local attackGloss = make("Frame", {
		Position = UDim2.fromOffset(5, 4),
		Size = UDim2.new(1, -10, 0, 26),
		BackgroundColor3 = Color3.fromRGB(255, 214, 206),
		BackgroundTransparency = 0.8,
		BorderSizePixel = 0,
		Active = false,
	}, button)
	UIKit.corner(attackGloss, UIKit.RADIUS_PILL)
	-- Its own label: the gradient of the button would darken the text.
	UIKit.makeLabel(Locale.get("combat.attack"), button, {
		Size = UDim2.new(1, -8, 1, 0),
		Position = UDim2.fromOffset(4, 0),
		Font = UIKit.FONT_STRONG,
		TextColor3 = Color3.fromRGB(255, 246, 232),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextScaled = false,
		TextSize = 17,
	})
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
			releaseDrawNow()
		end
	end)

	-- Unscaled aim overlay: bow crosshair, hit marker and draw bar lined up with the pointer.
	local aimGui = make("ScreenGui", {
		Name = "RAXCombatAim",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5,
	}, nil)
	aimRoot = make("Frame", {
		Name = "Root",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
	}, aimGui)

	-- Bow crosshair: four short ivory ticks around a gold centre dot with a dark outline so it
	-- stays readable over bright terrain and at night. Follows the pointer (see updateAim).
	reticle = make("Frame", {
		Name = "BowReticle",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(30, 30),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
	}, aimRoot)
	local function aimTick(name: string, position: UDim2, size: UDim2)
		local line = make("Frame", {
			Name = name,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = position,
			Size = size,
			BackgroundColor3 = Color3.fromRGB(255, 246, 222),
			BorderSizePixel = 0,
		}, reticle)
		make("UICorner", { CornerRadius = UDim.new(1, 0) }, line)
		UIKit.stroke(line, Color3.fromRGB(12, 16, 20), 1, 0.1)
	end
	aimTick("Top", UDim2.new(0.5, 0, 0, 5), UDim2.fromOffset(2, 8))
	aimTick("Bottom", UDim2.new(0.5, 0, 1, -5), UDim2.fromOffset(2, 8))
	aimTick("Left", UDim2.new(0, 5, 0.5, 0), UDim2.fromOffset(8, 2))
	aimTick("Right", UDim2.new(1, -5, 0.5, 0), UDim2.fromOffset(8, 2))
	local reticleDot = make("Frame", {
		Name = "Dot",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(4, 4),
		BackgroundColor3 = UIKit.COLOR_GOLD_BRIGHT,
		BorderSizePixel = 0,
	}, reticle)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, reticleDot)
	UIKit.stroke(reticleDot, Color3.fromRGB(12, 16, 20), 1, 0.1)

	-- Hit marker: placed on the pointer (centre on touch) when a hit lands.
	hitMarker = make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(8, 8),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 6,
	}, aimRoot)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, hitMarker)

	-- Bow draw charge bar, placed just under the pointer (under screen centre on touch).
	chargeBar = make("Frame", {
		Name = "ChargeBar",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(96, 8),
		BackgroundColor3 = Color3.fromRGB(20, 22, 28),
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 5,
	}, aimRoot)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, chargeBar)
	UIKit.stroke(chargeBar, Color3.fromRGB(212, 175, 96), nil, 0.3)
	chargeFill = make("Frame", {
		Name = "Fill",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 2, 0.5, 0),
		Size = UDim2.new(0, 0, 1, -4),
		BackgroundColor3 = Color3.fromRGB(230, 190, 96),
		BorderSizePixel = 0,
		ZIndex = 6,
	}, chargeBar)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, chargeFill)

	messageLabel = makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.35),
		Size = UDim2.fromOffset(360, 28),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.4,
		Font = Enum.Font.BuilderSansBold,
		Visible = false,
	})
	gui.Parent = playerGui
	aimGui.Parent = playerGui
end

-- Local prediction of the cast so the exported function resolves to the module table.
function CombatHUD.Start()
	attackRemote = Remotes.get("AttackRequest")
	heavyRemote = Remotes.get("HeavyAttackRequest")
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
		if isDrawing == true and drawHeld then
			drawing = true
			drawStartedAt = os.clock()
		else
			drawing = false -- refused, or knocked out of our hands: updateDraw asks again while held
		end
	end)

	combatRemote.OnClientEvent:Connect(function(payload: Types.CombatFeedbackPayload)
		if payload.kind == "Blocked" then
			local reason = payload.reason or "SafeZone"
			show(Locale.get("combat.blocked." .. reason), true)
			if reason == "NoAmmo" then
				forgetDraw()
			end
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
			show(Locale.get(if payload.locked then "loot.locked" else "loot.full"), true)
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
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			releaseDrawNow()
		end
	end)
	PadInput.on("Attack", primaryAction, releaseDrawNow)
	PadInput.on("Heavy", heavyAction)
	PhaseController.SessionChanged:Connect(renderVisibility)
	BuildController.Changed:Connect(renderVisibility)
	Players.LocalPlayer.CharacterAdded:Connect(forgetDraw)
	RunService.Heartbeat:Connect(function()
		updateDraw()
		updateRotationLock()
		-- Keep facing the pointer for the whole draw, not only at the start and release.
		if drawing and (PadInput.isActive() or not noPointer()) then
			facePoint(arrowAim())
		end
		updateAim()
		updateCharge()
	end)
	renderVisibility()
end

return CombatHUD
