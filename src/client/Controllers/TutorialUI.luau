--!strict
-- TutorialUI (L9, GDD Phase 2 Bab 10): the beginner guide rebuilt around ONE active objective.
--   * Active objective card (below the compass; on wide screens centred between the menu
--     columns, on narrow/portrait screens left of the right menu column and below Profil):
--     current step title, short objective, progress bar, a contextual hint (wide cards, also
--     inside the panel) and a "Rincian" button.
--   * World pointer: a gold beam from the character to the current target (nearest gatherable node,
--     crafting station, own base / base flag, or the Gathering Point fallback; night points at the
--     base / gathering area) with a billboard marker and distance.
--   * Panduan menu button (right column row 0): always available; pulses with a gold outline while
--     the guide is active in a session.
--   * Details panel (Panduan button or the lobby Tutorial Portal prompt): first-time / returning
--     intro derived from the payload, the checklist of all five steps, the contextual hint, a
--     two-tap Skip (pays nothing) and Close. UIState panel "Tutorial" closes it when another opens.
--   * One-time stuck hint after 25 s without progress on the same step (once per visit).
-- Display and requests only: steps, progress, skip and the reward are server-side (TutorialService).
-- Every string comes from Locale; every touch target uses UIKit.touchHeight(44, ...).

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local RecipeConfig = require(ReplicatedStorage.Shared.RecipeConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TutorialMath = require(ReplicatedStorage.Shared.TutorialMath)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local BaseController = require(script.Parent.BaseController)
local CraftingController = require(script.Parent.CraftingController)
local InventoryController = require(script.Parent.InventoryController)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local PANEL = "Tutorial"
local CONFIRM_SECONDS = 4
local STUCK_SECONDS = 25
local STUCK_VISIBLE_SECONDS = 8
local TARGET_REFRESH_SECONDS = 0.5
local CARD_WIDTH = 356

local POINTER_KEYS: { [string]: string } = {
	Gather = "Resource",
	Craft = "Crafting",
	Claim = "Base",
	Build = "Build",
	Night = "Night",
}

local TutorialUI = {}

-- Localized string with a fallback when the key is missing.
local function loc(key: string, fallback: string?): string
	local text = Locale.get(key)
	if text == key then
		return fallback or ""
	end
	return text
end

local function hintText(key: string, arg: string?): string
	local template = Locale.get(key)
	if template == key then
		return ""
	end
	if arg ~= nil then
		return string.format(template, arg)
	end
	return template
end

local function itemLabel(itemId: string): string
	local key = "item." .. itemId
	local text = Locale.get(key)
	if text ~= key then
		return text
	end
	return itemId
end

-- Position of any tagged instance (Model pivot / PrimaryPart or BasePart).
local function instancePosition(instance: Instance): Vector3?
	if instance:IsA("Model") then
		local primary = instance.PrimaryPart or instance:FindFirstChildWhichIsA("BasePart", true)
		if primary then
			return primary.Position
		end
		return instance:GetPivot().Position
	elseif instance:IsA("BasePart") then
		return instance.Position
	end
	return nil
end

local function nearestTagged(
	tag: string,
	origin: Vector3,
	filter: ((Instance) -> boolean)?
): Vector3?
	local best: Vector3? = nil
	local bestDistance = math.huge
	for _, instance in CollectionService:GetTagged(tag) do
		if instance.Parent ~= nil and (filter == nil or filter(instance)) then
			local position = instancePosition(instance)
			if position then
				local distance = (position - origin).Magnitude
				if distance < bestDistance then
					bestDistance = distance
					best = position
				end
			end
		end
	end
	return best
end

local function groundPoint(x: number, z: number, fallbackY: number): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local character = Players.LocalPlayer.Character
	params.FilterDescendantsInstances = if character then { character } else {}
	local hit = workspace:Raycast(Vector3.new(x, 500, z), Vector3.new(0, -1000, 0), params)
	if hit then
		return hit.Position
	end
	return Vector3.new(x, fallbackY, z)
end

local function gatheringPosition(origin: Vector3): Vector3
	local zone = WorldConfig.GetZone("GatheringPoint")
	if not zone then
		return origin
	end
	return groundPoint(zone.Center.X, zone.Center.Y, origin.Y)
end

local function activeBasePosition(): Vector3?
	local base = BaseController.GetBase()
	if base and base.state == "Active" then
		return base.position
	end
	return nil
end

local function characterRoot(): BasePart?
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

function TutorialUI.Start()
	local localPlayer = Players.LocalPlayer
	local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
	local updatedRemote = Remotes.get("TutorialUpdated")
	local requestRemote = Remotes.get("RequestTutorial")
	local skipRemote = Remotes.get("TutorialSkip")

	local payload: TutorialMath.Payload? = nil
	local panelOpen = false
	local isOpen = false
	local skipArmed = false
	local skipPending = false
	local confirmToken = 0

	-- ------------------------------------------------------------ active objective card
	local gui = UIKit.make("ScreenGui", {
		Name = "TutorialUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 6,
	}, playerGui)
	UIKit.applyScale(gui)

	local toggle = UIKit.menuButton(gui, Locale.get("menu.tutorial"), "right", 0, 0)
	local toggleStroke: any = toggle:FindFirstChildOfClass("UIStroke")
	local pulseState = "off"

	local detailsHeight = UIKit.touchHeight(44, gui)
	local card = UIKit.make("Frame", {
		Name = "ActiveObjective",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 124),
		Size = UDim2.new(0, CARD_WIDTH, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.corner(card, UIKit.RADIUS_LG)
	UIKit.goldStroke(card)
	UIKit.pad(card, 8)
	UIKit.vList(card, 3, { HorizontalAlignment = Enum.HorizontalAlignment.Left })

	local header = UIKit.make("Frame", {
		Size = UDim2.new(1, 0, 0, detailsHeight),
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	}, card)

	local cardTitle = UIKit.makeLabel("", header, {
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, -96, 1, 0),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Center,
	})
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 20, MinTextSize = 12 }, cardTitle)

	local detailsButton = UIKit.make("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(86, detailsHeight),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = UIKit.FONT_TITLE,
		TextSize = 14,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		Text = Locale.get("tutorial.details"),
	}, header)
	UIKit.corner(detailsButton, UIKit.RADIUS_MD)
	UIKit.stroke(detailsButton, UIKit.COLOR_TRIM, 1, 0.35)
	UIKit.hover(detailsButton)
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 15, MinTextSize = 10 }, detailsButton)

	local objectiveLabel = UIKit.makeLabel("", card, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextScaled = false,
		TextSize = 15,
		Font = UIKit.FONT_MEDIUM,
		TextColor3 = UIKit.COLOR_TEXT,
		LayoutOrder = 2,
	})

	local progressBar = UIKit.bar(card, UIKit.COLOR_GOLD, {
		Size = UDim2.new(1, 0, 0, 18),
		LayoutOrder = 3,
	})
	progressBar.label.TextXAlignment = Enum.TextXAlignment.Center
	progressBar.label.TextSize = 12

	local hintLabel = UIKit.makeLabel("", card, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextScaled = false,
		TextSize = 13,
		Font = UIKit.FONT_BODY,
		TextColor3 = UIKit.COLOR_MUTED,
		LayoutOrder = 4,
		Visible = false,
	})

	-- Stuck hint (once per visit): a temporary toast in the free band between the survival
	-- panel and the touch action buttons, so it never grows the objective card.
	local stuckToast = UIKit.make("Frame", {
		Name = "StuckHint",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0.66, 0),
		Size = UDim2.new(1, -24, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.corner(stuckToast, UIKit.RADIUS_MD)
	UIKit.goldStroke(stuckToast, 1.2, 0.25)
	UIKit.pad(stuckToast, 8)
	UIKit.make(
		"UISizeConstraint",
		{ MaxSize = Vector2.new(360, 200), MinSize = Vector2.new(180, 0) },
		stuckToast
	)
	local stuckLabel = UIKit.makeLabel("", stuckToast, {
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextWrapped = true,
		TextScaled = false,
		TextSize = 13,
		Font = UIKit.FONT_MEDIUM,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextXAlignment = Enum.TextXAlignment.Center,
	})

	-- ------------------------------------------------------------ world pointer / beam
	local runtime = workspace:FindFirstChild("Runtime")
	local pointerParent: Instance = if runtime then runtime else workspace
	local previousPointer = pointerParent:FindFirstChild("TutorialPointer")
	if previousPointer then
		previousPointer:Destroy()
	end
	local pointerFolder = UIKit.make("Folder", { Name = "TutorialPointer" }, pointerParent)

	local originPart = UIKit.make("Part", {
		Name = "Origin",
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Transparency = 1,
		Size = Vector3.new(0.2, 0.2, 0.2),
	}, pointerFolder)
	local targetPart = UIKit.make("Part", {
		Name = "Target",
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		Transparency = 1,
		Size = Vector3.new(0.2, 0.2, 0.2),
	}, pointerFolder)
	local originAttach = UIKit.make("Attachment", { Name = "OriginAttachment" }, originPart)
	local targetAttach = UIKit.make("Attachment", { Name = "TargetAttachment" }, targetPart)

	local beam = UIKit.make("Beam", {
		Name = "GuideBeam",
		Attachment0 = originAttach,
		Attachment1 = targetAttach,
		Color = ColorSequence.new(UIKit.COLOR_GOLD_BRIGHT, UIKit.COLOR_GOLD),
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(1, 0.75),
		}),
		Width0 = 1.1,
		Width1 = 0.35,
		FaceCamera = true,
		LightEmission = 0.8,
		LightInfluence = 0,
		Segments = 12,
		CurveSize0 = 0,
		CurveSize1 = 0,
		Enabled = false,
	}, originPart)

	local marker = UIKit.make("BillboardGui", {
		Name = "GuideMarker",
		Adornee = targetPart,
		AlwaysOnTop = true,
		Size = UDim2.fromOffset(220, 48),
		StudsOffsetWorldSpace = Vector3.new(0, 2.5, 0),
		MaxDistance = 800,
		Enabled = false,
	}, targetPart)

	local pointerLabel = UIKit.makeLabel("", marker, {
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(1, 0, 0.58, 0),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextStrokeTransparency = 0.35,
		TextStrokeColor3 = UIKit.COLOR_BACKDROP,
	})
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 18, MinTextSize = 10 }, pointerLabel)

	local distanceLabel = UIKit.makeLabel("", marker, {
		Position = UDim2.new(0, 0, 0.58, 0),
		Size = UDim2.new(1, 0, 0.42, 0),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		Font = Enum.Font.GothamBold,
		TextColor3 = UIKit.COLOR_TEXT,
		TextStrokeTransparency = 0.35,
		TextStrokeColor3 = UIKit.COLOR_BACKDROP,
	})
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 14, MinTextSize = 9 }, distanceLabel)

	-- ------------------------------------------------------------ details panel (separate ScreenGui, above HUD)
	local panelGui = UIKit.make("ScreenGui", {
		Name = "TutorialPanel",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9, -- above the HUD/menu buttons, below the lobby modal (10)
	}, playerGui)
	UIKit.applyScale(panelGui)

	local panelButtonHeight = UIKit.touchHeight(44, panelGui)
	local panel = UIKit.make("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.52, 0.86),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.02,
		BorderSizePixel = 0,
		Visible = false,
	}, panelGui)
	UIKit.make(
		"UISizeConstraint",
		{ MaxSize = Vector2.new(640, 720), MinSize = Vector2.new(320, 380) },
		panel
	)
	UIKit.panelChrome(panel, 12)

	UIKit.flourishTitle(panel, Locale.get("tutorial.title"), {
		Position = UDim2.fromOffset(12, 4),
		Size = UDim2.new(1, -64, 0, 32),
	})

	local closePanelButton = UIKit.make("TextButton", {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -4, 0, 0),
		Size = UDim2.fromOffset(panelButtonHeight, panelButtonHeight),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold,
		TextSize = 22,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		Text = "X",
	}, panel)
	UIKit.corner(closePanelButton, UIKit.RADIUS_SM)
	UIKit.stroke(closePanelButton, UIKit.COLOR_TRIM, 1, 0.35)
	UIKit.hover(closePanelButton)

	local list = UIKit.make("ScrollingFrame", {
		Name = "List",
		Position = UDim2.fromOffset(4, 44),
		Size = UDim2.new(1, -8, 1, -50),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 6,
	}, panel)
	UIKit.vList(list, 8, { HorizontalAlignment = Enum.HorizontalAlignment.Left })

	-- ------------------------------------------------------------ state helpers
	local function currentStep(): TutorialMath.StepView?
		local current = payload
		if not current or current.state ~= "Active" then
			return nil
		end
		local index = current.current
		if index == nil then
			return nil
		end
		return current.steps[index]
	end

	local function isRunning(): boolean
		return payload ~= nil
			and payload.state == "Active"
			and PhaseController.GetSessionState() == "InSession"
			and currentStep() ~= nil
	end

	local function itemCount(itemId: string): number
		local state = InventoryController.GetState()
		local total = 0
		for _, listRef in { state.slots, state.hotbar } do
			for _, stack in listRef do
				if type(stack) == "table" and stack.id == itemId then
					total += stack.qty
				end
			end
		end
		return total
	end

	local function bagFull(): boolean
		local state = InventoryController.GetState()
		if state.capacity <= 0 then
			return false
		end
		local used = 0
		for _, stack in state.slots do
			if type(stack) == "table" then
				used += 1
			end
		end
		return used >= state.capacity
	end

	local function nearWorkbench(rootPos: Vector3): boolean
		local range = GameConfig.Crafting.StationRange
		for _, instance in CollectionService:GetTagged("CraftingStation") do
			if instance:GetAttribute("StationType") == "Workbench" then
				local position = instancePosition(instance)
				if position and (position - rootPos).Magnitude <= range then
					return true
				end
			end
		end
		return false
	end

	local function computeHint(step: TutorialMath.StepView): string
		if step.id == "Gather" then
			local phase = PhaseController.GetPhase()
			if phase and phase.name ~= "Day" then
				return hintText("tutorial.hint.Gather.night")
			end
			if bagFull() then
				return hintText("tutorial.hint.Gather.full")
			end
			return hintText("tutorial.hint.Gather.normal")
		elseif step.id == "Craft" then
			local active = CraftingController.GetActive()
			if active then
				local recipe = RecipeConfig.Get(active.recipeId)
				local itemId = if recipe then recipe.ResultItem else active.recipeId
				return hintText("tutorial.hint.Craft.busy", itemLabel(itemId))
			end
			local root = characterRoot()
			if root and itemCount("Workbench") > 0 and not nearWorkbench(root.Position) then
				return hintText("tutorial.hint.Craft.workbench")
			end
			return hintText("tutorial.hint.Craft.normal")
		elseif step.id == "Claim" then
			if activeBasePosition() ~= nil then
				return hintText("tutorial.hint.Claim.hasBase")
			end
			if itemCount("ClaimFlag") > 0 then
				return hintText("tutorial.hint.Claim.hasFlag")
			end
			return hintText("tutorial.hint.Claim.noFlag")
		elseif step.id == "Build" then
			if activeBasePosition() ~= nil then
				return hintText("tutorial.hint.Build.ready")
			end
			return hintText("tutorial.hint.Build.noBase")
		elseif step.id == "Night" then
			local phase = PhaseController.GetPhase()
			if not phase then
				return ""
			end
			if phase.name == "Day" then
				local countdowns = PhaseController.GetCountdowns()
				local seconds = if countdowns and countdowns.untilNight
					then countdowns.untilNight
					else 0
				return hintText("tutorial.hint.Night.day", UIKit.formatClock(seconds))
			elseif phase.name == "NightPreparation" then
				return hintText("tutorial.hint.Night.prep")
			elseif phase.name == "RaidActive" then
				return hintText("tutorial.hint.Night.raid")
			end
			return hintText("tutorial.hint.Night.ending")
		end
		return ""
	end

	local function currentHintText(step: TutorialMath.StepView?): string
		if not step then
			return ""
		end
		if PhaseController.GetSessionState() ~= "InSession" then
			return hintText("tutorial.lobbyWait")
		end
		return computeHint(step)
	end

	local function pointerTextFor(step: TutorialMath.StepView): string
		local pointerKey = POINTER_KEYS[step.id]
		if pointerKey then
			return loc(
				"tutorial.pointer." .. pointerKey,
				loc("tutorial.step." .. step.id .. ".pointer", step.pointer)
			)
		end
		return loc("tutorial.step." .. step.id .. ".pointer", step.pointer)
	end

	local function resolveTarget(step: TutorialMath.StepView, rootPos: Vector3): Vector3
		if step.id == "Gather" then
			local node = nearestTagged("ResourceNode", rootPos, function(instance: Instance)
				return instance:GetAttribute("Depleted") ~= true
			end)
			if node then
				return node
			end
			return gatheringPosition(rootPos)
		elseif step.id == "Craft" then
			local station = nearestTagged("CraftingStation", rootPos, nil)
			if station then
				return station
			end
			local base = activeBasePosition()
			if base then
				return base
			end
			return gatheringPosition(rootPos)
		elseif step.id == "Claim" or step.id == "Build" then
			local base = activeBasePosition()
			if base then
				return base
			end
			local flag = nearestTagged("BaseFlag", rootPos, nil)
			if flag then
				return flag
			end
			return gatheringPosition(rootPos)
		elseif step.id == "Night" then
			local base = activeBasePosition()
			if base then
				return base
			end
			return gatheringPosition(rootPos)
		end
		return gatheringPosition(rootPos)
	end

	local targetCachePos: Vector3? = nil
	local targetCacheStep = ""
	local targetCacheAt = -math.huge
	local function cachedTarget(step: TutorialMath.StepView, rootPos: Vector3): Vector3
		local now = os.clock()
		if
			targetCachePos ~= nil
			and targetCacheStep == step.id
			and now - targetCacheAt < TARGET_REFRESH_SECONDS
		then
			return targetCachePos
		end
		local position = resolveTarget(step, rootPos)
		targetCachePos = position
		targetCacheStep = step.id
		targetCacheAt = now
		return position
	end

	-- ------------------------------------------------------------ card layout / refresh
	-- Wide screens: centred card below the compass, between the left and right menu columns.
	-- Narrow / portrait screens (phones, tablets): card aligned below the left menu with width
	-- stopped before the right menu column; the contextual hint moves into the details panel.
	local compactCard = false
	local function layoutCard()
		local camera = workspace.CurrentCamera
		local scale = 1
		local found = gui:FindFirstChildOfClass("UIScale")
		if found then
			scale = found.Scale
		end
		local width = if camera then camera.ViewportSize.X / math.max(scale, 0.1) else 1280
		if width >= 1060 then
			compactCard = false
			card.AnchorPoint = Vector2.new(0.5, 0)
			card.Position = UDim2.new(0.5, 0, 0.09, 52)
			card.Size = UDim2.new(0, CARD_WIDTH, 0, 0)
			objectiveLabel.TextSize = 15
		else
			compactCard = true
			card.AnchorPoint = Vector2.new(0, 0)
			card.Position = UDim2.new(0, 10, 0.09, 52)
			card.Size = UDim2.fromOffset(math.clamp(math.floor(width - 126), 180, CARD_WIDTH), 0)
			objectiveLabel.TextSize = 13
		end
	end
	local refreshHintForward: () -> () = function() end
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			layoutCard()
			refreshHintForward()
		end)
	end

	layoutCard()
	local lastCardStep = ""
	local function renderCard()
		local current = payload
		local step = currentStep()
		if not current or current.state ~= "Active" or not step then
			card.Visible = false
			lastCardStep = ""
			return
		end
		card.Visible = true
		cardTitle.Text = loc("tutorial.step." .. step.id .. ".title", step.title)
		objectiveLabel.Text = loc("tutorial.step." .. step.id .. ".objective", step.objective)
		local ratio = if step.target > 0 then math.clamp(step.progress / step.target, 0, 1) else 0
		progressBar.fill.Size = UDim2.fromScale(ratio, 1)
		progressBar.label.Text =
			string.format(Locale.get("tutorial.progress"), math.floor(step.progress), step.target)
		if lastCardStep ~= step.id then
			lastCardStep = step.id
		end
	end

	local lastHint = ""
	local function refreshHint()
		local hint = currentHintText(currentStep())
		if hint ~= lastHint then
			lastHint = hint
			hintLabel.Text = hint
		end
		hintLabel.Visible = hint ~= "" and not compactCard
	end
	refreshHintForward = refreshHint

	-- ------------------------------------------------------------ panel rendering / actions
	local renderPanel: () -> () = function() end
	local openPanel: () -> () = function() end
	local closePanel: () -> () = function() end

	local function nextOrderFactory()
		local order = 0
		return function(): number
			order += 1
			return order
		end
	end

	renderPanel = function()
		if not panelOpen then
			return
		end
		for _, child in list:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		local order = nextOrderFactory()
		local function addLabel(text: string, props: { [string]: any }): any
			local merged: { [string]: any } = {
				Size = UDim2.new(1, -8, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				TextWrapped = true,
				TextScaled = false,
				TextSize = 14,
				TextColor3 = UIKit.COLOR_TEXT,
				LayoutOrder = order(),
			}
			for key, value in props do
				merged[key] = value
			end
			return UIKit.makeLabel(text, list, merged)
		end

		local current = payload
		local activeState = current ~= nil and current.state == "Active"
		local inSession = PhaseController.GetSessionState() == "InSession"

		local intro: string
		if not current then
			intro = Locale.get("tutorial.state.Unavailable")
		elseif current.state == "Active" then
			intro =
				Locale.get(if current.firstTime then "tutorial.firstTime" else "tutorial.returning")
		else
			intro = Locale.get("tutorial.state." .. current.state)
		end
		addLabel(intro, {
			Font = UIKit.FONT_MEDIUM,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		})
		if activeState and not inSession then
			addLabel(Locale.get("tutorial.lobbyWait"), {
				TextColor3 = UIKit.COLOR_MUTED,
			})
		end

		if activeState and inSession then
			local hint = currentHintText(currentStep())
			if hint ~= "" then
				addLabel(string.upper(Locale.get("tutorial.current")), {
					Font = UIKit.FONT_TITLE,
					TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
					TextSize = 15,
				})
				local hintCard = UIKit.make("Frame", {
					Size = UDim2.new(1, -8, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
					BackgroundTransparency = 0.15,
					BorderSizePixel = 0,
					LayoutOrder = order(),
				}, list)
				UIKit.corner(hintCard, UIKit.RADIUS_MD)
				UIKit.stroke(hintCard, UIKit.COLOR_TRIM, 1, 0.55)
				UIKit.pad(hintCard, 8)
				UIKit.makeLabel(hint, hintCard, {
					Size = UDim2.new(1, 0, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					TextWrapped = true,
					TextScaled = false,
					TextSize = 13,
					TextColor3 = UIKit.COLOR_TEXT,
				})
			end
		end

		addLabel(string.upper(Locale.get("tutorial.checklistTitle")), {
			Font = UIKit.FONT_DISPLAY,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			TextSize = 16,
		})

		if current then
			for index, view in current.steps do
				local isCurrent = current.state == "Active" and current.current == index
				local stepCard = UIKit.make("Frame", {
					Size = UDim2.new(1, -8, 0, 0),
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundColor3 = if isCurrent
						then UIKit.COLOR_ACCENT_SOFT
						else UIKit.COLOR_CARD,
					BorderSizePixel = 0,
					LayoutOrder = order(),
				}, list)
				UIKit.corner(stepCard, UIKit.RADIUS_MD)
				UIKit.stroke(
					stepCard,
					if isCurrent
						then UIKit.COLOR_GOLD_BRIGHT
						elseif view.done then UIKit.COLOR_SUCCESS
						else UIKit.COLOR_EDGE,
					if isCurrent then 1.5 else 1,
					if isCurrent then 0.1 else 0.5
				)
				UIKit.pad(stepCard, 8)
				UIKit.vList(stepCard, 2, { HorizontalAlignment = Enum.HorizontalAlignment.Left })

				local mark = if view.done then "[x]" else "[ ]"
				local title = UIKit.makeLabel(
					`{mark} {loc("tutorial.step." .. view.id .. ".title", view.title)}`,
					stepCard,
					{
						Size = UDim2.new(1, 0, 0, 0),
						AutomaticSize = Enum.AutomaticSize.Y,
						TextWrapped = true,
						TextScaled = false,
						TextSize = 16,
						Font = UIKit.FONT_TITLE,
						TextColor3 = if view.done
							then UIKit.COLOR_SUCCESS
							elseif isCurrent then UIKit.COLOR_GOLD_BRIGHT
							else UIKit.COLOR_MUTED,
						LayoutOrder = 1,
					}
				)
				title.TextXAlignment = Enum.TextXAlignment.Left
				local body = UIKit.makeLabel(
					loc("tutorial.step." .. view.id .. ".text", view.text),
					stepCard,
					{
						Size = UDim2.new(1, 0, 0, 0),
						AutomaticSize = Enum.AutomaticSize.Y,
						TextWrapped = true,
						TextScaled = false,
						TextSize = 13,
						TextColor3 = if isCurrent then UIKit.COLOR_TEXT else UIKit.COLOR_MUTED,
						LayoutOrder = 2,
					}
				)
				body.TextXAlignment = Enum.TextXAlignment.Left
				UIKit.makeLabel(
					string.format(
						Locale.get("tutorial.progress"),
						math.floor(view.progress),
						view.target
					),
					stepCard,
					{
						Size = UDim2.new(1, 0, 0, 18),
						TextScaled = false,
						TextSize = 12,
						Font = UIKit.FONT_MEDIUM,
						TextColor3 = UIKit.COLOR_MUTED,
						LayoutOrder = 3,
					}
				)
			end
		end

		if activeState then
			local armed = skipArmed
			local skipButton = UIKit.make("TextButton", {
				Size = UDim2.new(1, -8, 0, panelButtonHeight),
				BackgroundColor3 = if armed then UIKit.COLOR_DANGER_SOFT else UIKit.COLOR_OFF,
				BorderSizePixel = 0,
				AutoButtonColor = false,
				Font = UIKit.FONT_TITLE,
				TextSize = 15,
				TextScaled = true,
				TextColor3 = if armed then Color3.fromRGB(255, 190, 182) else UIKit.COLOR_TEXT,
				Text = if skipPending
					then Locale.get("tutorial.skip")
					elseif armed then Locale.get("tutorial.skipConfirm")
					else Locale.get("tutorial.skip"),
				LayoutOrder = order(),
			}, list)
			UIKit.corner(skipButton, UIKit.RADIUS_MD)
			UIKit.stroke(skipButton, if armed then UIKit.COLOR_DANGER else nil, UIKit.STROKE, 0.45)
			UIKit.hover(
				skipButton,
				if armed then UIKit.COLOR_DANGER_SOFT else UIKit.COLOR_OFF,
				if armed then Color3.fromRGB(104, 46, 46) else UIKit.COLOR_CARD_HOVER,
				if armed then Color3.fromRGB(70, 30, 32) else UIKit.COLOR_ACCENT_SOFT
			)
			UIKit.make("UITextSizeConstraint", { MaxTextSize = 16, MinTextSize = 10 }, skipButton)
			skipButton.Activated:Connect(function()
				if skipPending then
					return
				end
				if not skipArmed then
					skipArmed = true
					confirmToken += 1
					local token = confirmToken
					renderPanel()
					task.delay(CONFIRM_SECONDS, function()
						if token == confirmToken and skipArmed then
							skipArmed = false
							if panelOpen then
								renderPanel()
							end
						end
					end)
				else
					skipArmed = false
					confirmToken += 1
					skipPending = true
					skipRemote:FireServer()
					renderPanel()
					task.delay(3, function()
						if skipPending then
							skipPending = false
							if panelOpen then
								renderPanel()
							end
						end
					end)
				end
			end)
		end

		local closeBottom = UIKit.make("TextButton", {
			Size = UDim2.new(1, -8, 0, panelButtonHeight),
			BackgroundColor3 = UIKit.COLOR_ACCENT,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Font = UIKit.FONT_TITLE,
			TextSize = 15,
			TextScaled = true,
			TextColor3 = UIKit.COLOR_TEXT_DARK,
			Text = Locale.get("tutorial.close"),
			LayoutOrder = order(),
		}, list)
		UIKit.corner(closeBottom, UIKit.RADIUS_MD)
		UIKit.stroke(closeBottom, UIKit.COLOR_GOLD_BRIGHT, 1, 0.3)
		UIKit.hover(
			closeBottom,
			UIKit.COLOR_ACCENT,
			UIKit.COLOR_GOLD_BRIGHT,
			UIKit.COLOR_ACCENT_DEEP
		)
		UIKit.make("UITextSizeConstraint", { MaxTextSize = 16, MinTextSize = 10 }, closeBottom)
		closeBottom.Activated:Connect(function()
			closePanel()
		end)
	end

	openPanel = function()
		if panelOpen then
			return
		end
		panelOpen = true
		isOpen = true
		skipArmed = false
		confirmToken += 1
		panel.Visible = true
		if payload == nil then
			requestRemote:FireServer()
		end
		UIState.set("panel", PANEL)
		renderPanel()
	end

	closePanel = function()
		if not panelOpen then
			return
		end
		panelOpen = false
		isOpen = false
		panel.Visible = false
		skipArmed = false
		confirmToken += 1
	end

	closePanelButton.Activated:Connect(function()
		closePanel()
	end)
	detailsButton.Activated:Connect(function()
		openPanel()
	end)

	toggle.Activated:Connect(function()
		if panelOpen then
			closePanel()
		else
			openPanel()
		end
	end)

	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= PANEL and isOpen then
			closePanel()
		end
	end)

	-- The lobby Tutorial Portal (part tagged LobbyStation, StationId "TutorialPortal") opens the panel.
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		local station = prompt.Parent
		if
			player == localPlayer
			and station
			and station:GetAttribute("StationId") == "TutorialPortal"
		then
			requestRemote:FireServer()
			openPanel()
		end
	end)

	local stuckAnchor = os.clock()
	local stuckShown = false
	local stuckUntil = 0
	local lastStuckStep = ""
	local lastStuckProgress = -1
	local wasRunning = false

	updatedRemote.OnClientEvent:Connect(function(incoming: any)
		if type(incoming) ~= "table" or type(incoming.steps) ~= "table" then
			return
		end
		payload = incoming :: TutorialMath.Payload
		skipPending = false
		if payload.state ~= "Active" then
			skipArmed = false
			confirmToken += 1
		end
		targetCachePos = nil
		targetCacheStep = ""
		renderCard()
		lastHint = "\0" -- force a hint refresh
		refreshHint()
		if panelOpen then
			renderPanel()
		end
	end)

	PhaseController.SessionChanged:Connect(function(_state: Types.SessionStatePayload)
		if PhaseController.GetSessionState() == "InSession" then
			stuckAnchor = os.clock()
			stuckShown = false
			stuckToast.Visible = false
			lastStuckStep = ""
			lastStuckProgress = -1
			wasRunning = false
		end
		renderCard()
		lastHint = "\0"
		refreshHint()
		if panelOpen then
			renderPanel()
		end
	end)

	-- ------------------------------------------------------------ tick: pointer, pulse, hints, stuck
	local lastPointerText = ""
	local lastDistanceText = ""
	local function updatePointer(step: TutorialMath.StepView?)
		local root = if step then characterRoot() else nil
		if not step or not root then
			beam.Enabled = false
			marker.Enabled = false
			targetCachePos = nil
			targetCacheStep = ""
			return
		end
		local origin = root.Position + Vector3.new(0, 2.5, 0)
		originPart.CFrame = CFrame.new(origin)
		local targetPos = cachedTarget(step, root.Position)
		targetPart.CFrame = CFrame.new(targetPos + Vector3.new(0, 1.5, 0))
		local distance = (targetPos - root.Position).Magnitude
		beam.Enabled = distance > 3
		marker.Enabled = true
		local pointerText = pointerTextFor(step)
		if pointerText ~= lastPointerText then
			lastPointerText = pointerText
			pointerLabel.Text = pointerText
		end
		local distanceText = Locale.format("tutorial.pointer.distance", math.floor(distance + 0.5))
		if distanceText ~= lastDistanceText then
			lastDistanceText = distanceText
			distanceLabel.Text = distanceText
		end
	end

	local function updatePulse(running: boolean)
		if not toggleStroke then
			return
		end
		local want = running and not panelOpen
		if want then
			local wave = 0.5 + 0.5 * math.sin(os.clock() * 4)
			toggleStroke.Transparency = 0.7 - 0.6 * wave
			toggleStroke.Color = UIKit.COLOR_TRIM:Lerp(UIKit.COLOR_GOLD_BRIGHT, wave)
			toggleStroke.Thickness = 1 + 1.4 * wave
			pulseState = "on"
		elseif pulseState ~= "off" then
			toggleStroke.Transparency = 0.4
			toggleStroke.Color = UIKit.COLOR_TRIM
			toggleStroke.Thickness = 1
			pulseState = "off"
		end
	end

	local function updateStuck(step: TutorialMath.StepView)
		local progress = math.floor(step.progress)
		if step.id ~= lastStuckStep or progress ~= lastStuckProgress then
			lastStuckStep = step.id
			lastStuckProgress = progress
			stuckAnchor = os.clock()
			stuckToast.Visible = false
			stuckUntil = 0
		end
		if not stuckShown and os.clock() - stuckAnchor >= STUCK_SECONDS then
			stuckShown = true
			stuckUntil = os.clock() + STUCK_VISIBLE_SECONDS
			stuckLabel.Text = Locale.get("tutorial.stuck")
			stuckToast.Visible = true
		end
		if stuckToast.Visible and os.clock() >= stuckUntil then
			stuckToast.Visible = false
		end
	end

	local fastAccum = 0
	local slowAccum = 0
	RunService.Heartbeat:Connect(function(dt: number)
		fastAccum += dt
		slowAccum += dt
		if fastAccum >= 0.1 then
			fastAccum = 0
			local running = isRunning()
			updatePointer(if running then currentStep() else nil)
			updatePulse(running)
		end
		if slowAccum >= 0.5 then
			slowAccum = 0
			local running = isRunning()
			local step = currentStep()
			if running and step then
				if not wasRunning then
					wasRunning = true
					stuckAnchor = os.clock()
					lastStuckStep = ""
					lastStuckProgress = -1
				end
				if lastHint ~= currentHintText(step) then
					lastHint = currentHintText(step)
					hintLabel.Text = lastHint
					hintLabel.Visible = lastHint ~= ""
					if panelOpen then
						renderPanel()
					end
				end
				updateStuck(step)
			else
				wasRunning = false
				if stuckToast.Visible then
					stuckToast.Visible = false
				end
				refreshHint()
			end
		end
	end)

	-- initial snapshot request (covers a missed push on join)
	requestRemote:FireServer()
end

return TutorialUI
