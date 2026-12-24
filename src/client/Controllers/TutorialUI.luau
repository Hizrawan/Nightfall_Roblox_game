--!strict
-- TutorialUI (L9): learning by doing. One small card says the next thing to do in a few words; GuidePointer shows it (a
-- beam and sparkles in the world, a bouncing arrow at a button). The advice follows what the player really has: no axe
-- in hand -> the axe slot, wood on the ground -> pick it up, stone missing -> the nearest rock. Every finished step is
-- celebrated. Later a few tips appear once, at the moment they matter (hungry, hurt, first night, teammate down).
-- A new player first chooses: start the guide or skip it. Later Skip stays on the card (two taps). When the guide is over,
-- finished or skipped, the mission card says in three lines what the match is about. "Guide" in the menu and the lobby portal open "How to play" on one page.
-- Display and requests only: progress, skip and the reward belong to TutorialService.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local BuildingConfig = require(ReplicatedStorage.Shared.BuildingConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local RecipeConfig = require(ReplicatedStorage.Shared.RecipeConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TutorialMath = require(ReplicatedStorage.Shared.TutorialMath)
local Types = require(ReplicatedStorage.Shared.Types)
local BaseController = require(script.Parent.BaseController)
local BuildController = require(script.Parent.BuildController)
local ClassController = require(script.Parent.ClassController)
local CraftingController = require(script.Parent.CraftingController)
local CraftingUI = require(script.Parent.CraftingUI)
local GuidePointer = require(script.Parent.GuidePointer)
local HudKit = require(script.Parent.HudKit)
local InventoryController = require(script.Parent.InventoryController)
local ItemIcon = require(script.Parent.ItemIcon)
local PhaseController = require(script.Parent.PhaseController)
local PadInput = require(script.Parent.PadInput)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local PANEL = "Tutorial"
local TICK = 0.2 -- seconds between two looks at the situation
local CONFIRM_SECONDS = 4
local DONE_SECONDS = 1.8 -- how long "Well done" stays before the next step
local TIP_SECONDS = 10
local FIRST_TOOL = "StoneAxe" -- the first thing worth crafting: it needs wood, stone and fiber
local OFFER_SECONDS = 20 -- no choice after this long: the guide starts by itself
local MISSION_SECONDS = 14
local MISSION = { "Wall", "ClaimFlag", "NavigationDevice" } -- pictures of the mission card
local MISSION_SOLO = { "Wall", "IronSpear", "NavigationDevice" }
local PAGE = { "WoodAxe", "Wall", "ClaimFlag", "NavigationDevice" } -- pictures of "How to play"

type Advice = {
	text: string,
	world: GuidePointer.Target?,
	button: GuiObject?,
	buttonText: string?,
}

local TutorialUI = {}

local touch = UIKit.isTouch()

-- "guide.x" on a computer, "guide.x.touch" on a phone where the words differ.
local function say(key: string, ...: any): string
	local full = "guide." .. key
	if PadInput.isActive() then
		-- The texts for a controller name its buttons themselves, so they take no key.
		local words = PadInput.text(full)
		if words then
			words = string.gsub(words, "{(%w+)}", PadInput.name)
			return if select("#", ...) > 0 then string.format(words, ...) else words
		end
	elseif touch then
		local other = Locale.get(full .. ".touch")
		if other ~= full .. ".touch" then
			full ..= ".touch"
		end
	end
	return if select("#", ...) > 0 then Locale.format(full, ...) else Locale.get(full)
end

-- "Press V", or the controller button that does the same.
local function sayPress(padAction: string, key: string): string
	return if PadInput.isActive()
		then Locale.format("guide.press", PadInput.name(padAction))
		else say("press", key)
end

-- ---------------------------------------------------------------- what the player has and what is near

local function countItem(id: string): number
	local state = InventoryController.GetState()
	local total = 0
	for _, list in { state.slots, state.hotbar } do
		for _, stack in list do
			if stack and stack.id == id then
				total += stack.qty
			end
		end
	end
	return total
end

local function rootPart(): BasePart?
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	return if root and root:IsA("BasePart") then root else nil
end

local function nearest(
	tag: string,
	from: Vector3,
	reach: number,
	accept: (Instance) -> boolean
): (Vector3?, Instance?)
	local best, found = nil, nil
	for _, item in CollectionService:GetTagged(tag) do
		if item:IsA("PVInstance") and item:IsDescendantOf(workspace) and accept(item) then
			local at = item:GetPivot().Position
			local away = (at - from).Magnitude
			if away < reach then
				reach, best, found = away, at, item
			end
		end
	end
	return best, found
end

-- The nearest thing that gives `itemId`: one that already lies on the ground, else a node.
local function sourceOf(itemId: string, from: Vector3): (string, Vector3?, Instance?)
	local at, drop = nearest("ResourceDrop", from, 60, function(item: Instance): boolean
		return item:GetAttribute("ItemId") == itemId
	end)
	if at then
		return "Drop", at, drop
	end
	local wanted = if itemId == "Wood" then "Tree" elseif itemId == "Stone" then "Rock" else "Bush"
	local place, node = nearest("ResourceNode", from, 600, function(item: Instance): boolean
		return item:GetAttribute("NodeType") == wanted and item:GetAttribute("Depleted") ~= true
	end)
	return wanted, place, node
end

-- Slot of a tool of this class, and whether it is in the hand.
local function toolSlot(class: string): (number?, boolean)
	local state = InventoryController.GetState()
	for index, stack in state.hotbar do
		local def = if stack then ItemConfig.Get(stack.id) else nil
		if def and def.ToolClass == class then
			return index, state.selected == index
		end
	end
	return nil, false
end

local function flagInstance(): Instance?
	local base = BaseController.GetBase()
	if base then
		for _, item in CollectionService:GetTagged("BaseFlag") do
			if item:GetAttribute("BaseId") == base.id then
				return item
			end
		end
	end
	return nil
end

local function flagTarget(): GuidePointer.Target?
	local base = BaseController.GetBase()
	return if base and base.state == "Active"
		then { position = base.position, instance = flagInstance(), label = say("label.flag") }
		else nil
end

-- ---------------------------------------------------------------- advice per step

local function collect(itemId: string, need: number?, from: Vector3): Advice
	local kind, at, instance = sourceOf(itemId, from)
	local name = Locale.get("item." .. itemId)
	local world: GuidePointer.Target? = if at
		then {
			position = at,
			instance = instance,
			label = if kind == "Drop" then name else say("label." .. kind),
		}
		else nil
	local count = if need then `  ({countItem(itemId)}/{need})` else ""
	if kind == "Drop" then
		return { text = say("pick", name) .. count, world = world }
	elseif kind == "Bush" then
		return { text = say("Bush") .. count, world = world }
	end
	local slot, held = toolSlot(if kind == "Tree" then "Axe" else "Pickaxe")
	if slot and not held then
		return {
			text = say("hold." .. kind, slot) .. count,
			world = world,
			button = HudKit.Buttons["Slot" .. slot],
			buttonText = sayPress("NextTool", tostring(slot)),
		}
	end
	return { text = say(kind) .. count, world = world }
end

local function firstMissing(cost: { [string]: number }): (string?, number)
	for _, id in { "Wood", "Stone", "Fiber" } do
		if cost[id] and countItem(id) < cost[id] then
			return id, cost[id]
		end
	end
	return nil, 0
end

local function craftAdvice(from: Vector3): Advice
	local function toTable(): Advice
		local at, bench = nearest("CraftingStation", from, 600, function(item: Instance): boolean
			return item:GetAttribute("StationType") == "Workbench"
		end)
		return {
			text = say("craftOpen"),
			world = if at
				then { position = at, instance = bench, label = Locale.get("item.Workbench") }
				else nil,
		}
	end
	if CraftingController.GetActive() then
		return { text = say("crafting") }
	end
	if CraftingUI.AnyReady() then
		local nextButton = CraftingUI.NextButton()
		if nextButton then
			return { text = say("craftPick"), button = nextButton }
		end
		return toTable()
	end
	local recipe = RecipeConfig.Get(FIRST_TOOL)
	local id, need = firstMissing(if recipe then recipe.Ingredients else {})
	return if id then collect(id, need, from) else toTable()
end

local function buildAdvice(from: Vector3): Advice
	local def = BuildingConfig.Get("Foundation")
	local cost = ClassController.Cost(if def then def.Cost else {}, "BuildCostReduction")
	local id, need = firstMissing(cost)
	if id then
		return collect(id, need, from)
	end
	local base, flag = BaseController.GetBase(), flagTarget()
	if base and flag and (base.position - from).Magnitude > base.radius * 0.7 then
		return { text = say("home"), world = flag }
	end
	if not BuildController.IsActive() then
		return {
			text = say("buildOpen"),
			button = HudKit.Buttons.BuildButton,
			buttonText = sayPress("Build", "V"),
		}
	end
	return { text = say(if BuildController.IsPreviewValid() then "buildPlace" else "buildAim") }
end

local function nightAdvice(from: Vector3): Advice
	local phase = PhaseController.GetPhase()
	if not phase or phase.name == "Day" then
		return { text = say("day") }
	end
	local base, flag = BaseController.GetBase(), flagTarget()
	local away = base ~= nil and (base.position - from).Magnitude > base.radius
	return { text = say("night"), world = if away then flag else nil }
end

local STEPS: { [string]: (from: Vector3) -> Advice } = {
	Gather = function(from: Vector3): Advice
		return collect("Wood", nil, from)
	end,
	Craft = craftAdvice,
	Build = buildAdvice,
	Night = nightAdvice,
}

-- ---------------------------------------------------------------- tips: once per visit, when they matter

type Tip = { id: string, when: () -> boolean, button: string?, key: string? }

local function low(attribute: string, maximum: number): boolean
	local value = Players.LocalPlayer:GetAttribute(attribute)
	return type(value) == "number" and value < maximum * 0.45
end

local TIPS: { Tip } = {
	{
		id = "mate",
		when = function(): boolean
			for _, player in Players:GetPlayers() do
				if player ~= Players.LocalPlayer and player:GetAttribute("Downed") == true then
					local mine = UIState.get("mates") :: { [number]: boolean }?
					if mine and mine[player.UserId] then
						return true
					end
				end
			end
			return false
		end,
	},
	{
		id = "hurt",
		when = function(): boolean
			local character = Players.LocalPlayer.Character
			local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
			return humanoid ~= nil
				and humanoid.Health < humanoid.MaxHealth * 0.5
				and countItem("Bandage") > 0
		end,
		button = "Bandage",
		key = "J",
	},
	{
		id = "hungry",
		when = function(): boolean
			return low("Hunger", GameConfig.Survival.MaxHunger) and countItem("Food") > 0
		end,
		button = "Food",
		key = "F",
	},
	{
		id = "thirsty",
		when = function(): boolean
			return low("Thirst", GameConfig.Survival.MaxThirst) and countItem("Water") > 0
		end,
		button = "Water",
		key = "G",
	},
	{
		id = "raid",
		when = function(): boolean
			local phase = PhaseController.GetPhase()
			return phase ~= nil and phase.name == "RaidActive"
		end,
	},
}

-- ---------------------------------------------------------------- screen

function TutorialUI.Start()
	local me = Players.LocalPlayer
	local playerGui = me:WaitForChild("PlayerGui")
	local requestRemote = Remotes.get("RequestTutorial")
	local skipRemote = Remotes.get("TutorialSkip")
	local replayRemote = Remotes.get("TutorialReplay")
	GuidePointer.Build()

	local payload: TutorialMath.Payload? = nil
	local learning = false -- the guide was running during this visit: tips are welcome
	local confirmUntil = 0
	local doneUntil = 0
	local tip: Tip? = nil
	local tipUntil = 0
	local seen: { [string]: boolean } = {}

	-- ------------------------------------------------------------ card
	local gui = UIKit.make("ScreenGui", {
		Name = "TutorialUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 6,
	}, playerGui)
	UIKit.applyScale(gui)
	local corner = UIKit.make("Frame", {
		Name = "Corner",
		Position = UDim2.fromOffset(10, 8),
		Size = UDim2.fromOffset(290, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Visible = false,
	}, gui)
	UIKit.vList(corner, 4, { HorizontalAlignment = Enum.HorizontalAlignment.Left })
	local card = UIKit.make("Frame", {
		Name = "Card",
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
	}, corner)
	UIKit.corner(card, 14)
	local rim = UIKit.goldStroke(card, 1.2, 0.3)
	UIKit.pad(card, 10)
	local grow = UIKit.make("UIScale", {}, card)
	local title = UIKit.make("TextLabel", {
		Text = "",
		Size = UDim2.new(1, -72, 0, 18),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_STRONG,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, card)
	local line = UIKit.make("TextLabel", {
		Text = "",
		Position = UDim2.fromOffset(0, 21),
		Size = UDim2.new(1, -4, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Font = UIKit.FONT_MEDIUM,
		TextColor3 = UIKit.COLOR_TEXT,
		TextSize = 14,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, card)
	-- One small lamp per step.
	local lamps: { any } = {}
	for index = 1, 4 do
		local lamp = UIKit.make("Frame", {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -(4 - index) * 13, 0, 4),
			Size = UDim2.fromOffset(9, 9),
			BackgroundColor3 = UIKit.COLOR_EDGE,
			BorderSizePixel = 0,
		}, card)
		UIKit.corner(lamp, UIKit.RADIUS_PILL)
		lamps[index] = lamp
	end
	local skip = UIKit.make("TextButton", {
		Name = "Skip",
		Text = "",
		LayoutOrder = 2,
		Size = UDim2.fromOffset(120, if touch then UIKit.touchHeight(30, gui) else 26),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		Font = UIKit.FONT_MEDIUM,
		TextColor3 = UIKit.COLOR_TEXT,
		TextSize = 13,
	}, corner)
	UIKit.corner(skip, UIKit.RADIUS_MD)

	local function active(): boolean
		return payload ~= nil and payload.state == "Active"
	end
	local function askSkip()
		if not active() then
			return
		elseif os.clock() < confirmUntil then
			confirmUntil = 0
			skipRemote:FireServer()
		else
			confirmUntil = os.clock() + CONFIRM_SECONDS
		end
	end
	skip.Activated:Connect(askSkip)

	-- ------------------------------------------------------------ start or skip, and the mission
	local cardsGui = UIKit.make("ScreenGui", {
		Name = "TutorialCards",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 13, -- above HudKit messages (12)
	}, playerGui)
	UIKit.applyScale(cardsGui)
	local function bigCard(name: string, width: number, heading: string): any
		local frame = UIKit.make("Frame", {
			Name = name,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, 92),
			Size = UDim2.new(0.94, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = UIKit.COLOR_PANEL,
			BackgroundTransparency = 0.06,
			BorderSizePixel = 0,
			Active = true, -- a click on the card must not swing the axe
			Visible = false,
		}, cardsGui)
		UIKit.make("UISizeConstraint", { MaxSize = Vector2.new(width, math.huge) }, frame)
		UIKit.corner(frame, 14)
		UIKit.goldStroke(frame, 1.5, 0.15)
		UIKit.pad(frame, 14)
		UIKit.vList(frame, 8, { HorizontalAlignment = Enum.HorizontalAlignment.Center })
		UIKit.make("TextLabel", {
			Name = "Heading",
			Text = heading,
			LayoutOrder = 1,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Font = UIKit.FONT_STRONG,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			TextSize = 22,
			TextWrapped = true,
		}, frame)
		return frame
	end

	local offerUntil: number? = nil -- nil = not asked yet, 0 = answered
	local offer = bigCard("Offer", 420, Locale.get("guide.offer"))
	UIKit.make("TextLabel", {
		Text = Locale.format("guide.offer.text", GameConfig.Tutorial.RewardCoins),
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Font = UIKit.FONT_MEDIUM,
		TextColor3 = UIKit.COLOR_TEXT,
		TextSize = 16,
		TextWrapped = true,
	}, offer)
	local choices = UIKit.make("Frame", {
		LayoutOrder = 3,
		Size = UDim2.new(1, 0, 0, UIKit.touchHeight(42, cardsGui)),
		BackgroundTransparency = 1,
	}, offer)
	local function answer(skipped: boolean)
		offerUntil = 0
		offer.Visible = false
		if skipped then
			skipRemote:FireServer()
		end
	end
	local begin = UIKit.primaryButton(choices, Locale.get("guide.offer.start"), function()
		answer(false)
	end, { Size = UDim2.new(0.6, -5, 1, 0) })
	local refuse = UIKit.make("TextButton", {
		Name = "SkipGuide",
		Text = Locale.get("tutorial.skip"),
		Position = UDim2.new(0.6, 5, 0, 0),
		Size = UDim2.new(0.4, -5, 1, 0),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		Font = UIKit.FONT_STRONG,
		TextColor3 = UIKit.COLOR_TEXT,
		TextSize = 17,
	}, choices)
	UIKit.corner(refuse, UIKit.RADIUS_MD)
	UIKit.stroke(refuse, UIKit.COLOR_EDGE, 1, 0.2)
	refuse.Activated:Connect(function()
		answer(true)
	end)
	PadInput.addPanel({
		frame = offer,
		close = function()
			answer(false)
		end,
		first = function(): GuiObject?
			return begin
		end,
	})

	local missionDue = false
	local tellSkipped = false -- after the mission card: where to find the guide again
	local missionUntil = 0
	local mission = bigCard("Mission", 540, "")
	local missionRows: { any } = {}
	for index = 1, 3 do
		local row = UIKit.make("Frame", {
			LayoutOrder = index + 1,
			Size = UDim2.new(1, 0, 0, if touch then 42 else 56),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BackgroundTransparency = 0.3,
			BorderSizePixel = 0,
		}, mission)
		UIKit.corner(row, 10)
		missionRows[index] = {
			view = ItemIcon.new(row, {
				Position = UDim2.new(0, 6, 0.5, -(if touch then 19 else 22)),
				Size = if touch then UDim2.fromOffset(38, 38) else UDim2.fromOffset(44, 44),
			}),
			label = UIKit.make("TextLabel", {
				Text = "",
				Position = UDim2.fromOffset(60, 0),
				Size = UDim2.new(1, -68, 1, 0),
				BackgroundTransparency = 1,
				Font = UIKit.FONT_STRONG,
				TextColor3 = if index == 3 then UIKit.COLOR_GOLD_BRIGHT else UIKit.COLOR_TEXT,
				TextSize = if touch then 16 else 17,
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Left,
			}, row),
		}
	end
	local function closeMission()
		missionUntil = 0
		mission.Visible = false
		if tellSkipped then
			tellSkipped = false
			HudKit.message(Locale.get("tutorial.state.Skipped"), false, 4)
		end
	end
	UIKit.primaryButton(
		mission,
		Locale.get("guide.mission.go"),
		closeMission,
		{ LayoutOrder = 5, Size = UDim2.new(0.5, 0, 0, UIKit.touchHeight(36, cardsGui)) }
	)
	PadInput.addPanel({ frame = mission, close = closeMission, passive = true })
	local function openMission()
		local solo = workspace:GetAttribute("SoloMode") == true
		local key = if solo then "guide.mission.solo." else "guide.mission."
		mission.Heading.Text = Locale.get(key .. "title")
		for index, row in missionRows do
			row.label.Text = Locale.format(key .. index, GameConfig.SoloMode.BoatAfterNights)
			ItemIcon.set(row.view, (if solo then MISSION_SOLO else MISSION)[index])
		end
		offer.Visible = false
		missionDue = false
		missionUntil = os.clock() + MISSION_SECONDS
		mission.Visible = true
	end

	-- The praise, big and short, in the middle of the screen.
	local cheerAt = -math.huge
	local cheer = UIKit.make("TextLabel", {
		Name = "Cheer",
		Text = "",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.3),
		Size = UDim2.fromOffset(600, 70),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_STRONG,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextSize = 44,
		TextTransparency = 1,
		TextStrokeColor3 = UIKit.COLOR_BACKDROP,
		TextStrokeTransparency = 1,
	}, gui)
	local cheerScale = UIKit.make("UIScale", {}, cheer)
	RunService.RenderStepped:Connect(function()
		local age = os.clock() - cheerAt
		if age < 2 then
			-- jumps in, stays, fades
			cheerScale.Scale = 1 + 0.5 * math.max(0, 1 - age * 5) ^ 2
			local clear = math.clamp((age - 1.3) / 0.6, 0, 1)
			cheer.TextTransparency = clear
			cheer.TextStrokeTransparency = 0.3 + 0.7 * clear
		end
	end)

	-- ------------------------------------------------------------ how to play, on one page
	local panelGui = UIKit.make("ScreenGui", {
		Name = "TutorialPanel",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9,
	}, playerGui)
	UIKit.applyScale(panelGui)
	local panel = UIKit.stationPanel(panelGui, {
		Name = "HowToPlay",
		Width = 0.94,
		Height = 0.7,
		MinW = 320,
		MinH = 400,
		MaxW = 560,
		MaxH = 460,
		OnClose = function()
			UIState.set("panel", nil)
		end,
	})
	UIKit.flourishTitle(panel, Locale.get("guide.page"), {
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -72, 0, 32),
	})
	for index, icon in PAGE do
		local row = UIKit.make("Frame", {
			Position = UDim2.new(0, 8, 0, 44 + (index - 1) * 80),
			Size = UDim2.new(1, -16, 0, 74),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BackgroundTransparency = 0.2,
			BorderSizePixel = 0,
		}, panel)
		UIKit.corner(row, 12)
		local view = ItemIcon.new(row, {
			Position = UDim2.fromOffset(8, 7),
			Size = UDim2.fromOffset(60, 60),
		})
		task.spawn(function()
			while not ItemIcon.set(view, icon) do
				task.wait(1)
			end
		end)
		UIKit.make("TextLabel", {
			Text = `{index}. {Locale.get("guide.page." .. index)}`,
			Position = UDim2.fromOffset(78, 8),
			Size = UDim2.new(1, -88, 0, 20),
			BackgroundTransparency = 1,
			Font = UIKit.FONT_STRONG,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			TextSize = 16,
			TextXAlignment = Enum.TextXAlignment.Left,
		}, row)
		UIKit.make("TextLabel", {
			Text = Locale.get("guide.page." .. index .. ".text"),
			Position = UDim2.fromOffset(78, 30),
			Size = UDim2.new(1, -88, 1, -34),
			BackgroundTransparency = 1,
			Font = UIKit.FONT_MEDIUM,
			TextColor3 = UIKit.COLOR_TEXT,
			TextSize = 13,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
		}, row)
	end
	local panelSkip = UIKit.make("TextButton", {
		Text = "",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -4),
		Size = UDim2.fromOffset(200, UIKit.touchHeight(34, panelGui)),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
		Font = UIKit.FONT_MEDIUM,
		TextColor3 = UIKit.COLOR_TEXT,
		TextSize = 16,
	}, panel)
	UIKit.corner(panelSkip, UIKit.RADIUS_MD)
	panelSkip.Activated:Connect(function()
		if active() then
			askSkip()
		else
			replayRemote:FireServer()
			UIState.set("panel", nil)
		end
	end)

	local function openPage()
		UIState.set("panel", if panel.Visible then nil else PANEL)
	end
	UIKit.menuButton(gui, Locale.get("menu.tutorial"), "Tutorial", openPage)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" then
			panel.Visible = value == PANEL
		end
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		local station = prompt.Parent
		if
			player == me
			and station
			and station:GetAttribute("StationId") == "TutorialPortal"
			and not panel.Visible
		then
			openPage()
		end
	end)

	-- ------------------------------------------------------------ loop
	local popUntil = 0
	local function pop()
		popUntil = os.clock() + 0.25
	end

	local function show(advice: Advice?, heading: string?)
		corner.Visible = advice ~= nil
		if not advice then
			GuidePointer.World(nil)
			GuidePointer.Button(nil)
			return
		end
		title.Text = heading or ""
		line.Text = advice.text
		GuidePointer.World(advice.world)
		GuidePointer.Button(advice.button, advice.buttonText)
	end

	local function lobbyAdvice(): GuidePointer.Target?
		local root = rootPart()
		local zone = CollectionService:GetTagged("LobbyZone")[1]
		if
			not root
			or not zone
			or not zone:IsA("BasePart")
			or Players.LocalPlayer:GetAttribute("InSoloZone") == true
		then
			return nil
		end
		local offset = zone.CFrame:PointToObjectSpace(root.Position)
		if math.abs(offset.X) < zone.Size.X / 2 and math.abs(offset.Z) < zone.Size.Z / 2 then
			return nil
		end
		return {
			position = zone.Position - Vector3.new(0, zone.Size.Y / 2, 0),
			label = say("label.start"),
		}
	end

	local function update()
		local now = os.clock()
		local steps = if payload then payload.steps else {}
		local running = active()
		local confirm = now < confirmUntil
		local skipText = Locale.get(if confirm then "tutorial.skipConfirm" else "tutorial.skip")
		skip.Text = skipText
		panelSkip.Text = if running then skipText else Locale.get("guide.replay")
		skip.TextColor3 = if confirm then UIKit.COLOR_ERROR else UIKit.COLOR_MUTED
		panelSkip.TextColor3 = skip.TextColor3
		skip.Visible = running and tip == nil
		panelSkip.Visible = running
			or (payload ~= nil and (payload.state == "Done" or payload.state == "Skipped"))
		grow.Scale = if now < popUntil then 1.06 else 1
		rim.Transparency = if now < doneUntil then 0 else 0.3
		for index, lamp in lamps do
			local step = steps[index]
			lamp.Visible = step ~= nil
			if step then
				lamp.BackgroundColor3 = if step.done
					then UIKit.COLOR_SUCCESS
					elseif payload and payload.current == index then UIKit.COLOR_GOLD_BRIGHT
					else UIKit.COLOR_EDGE
			end
		end

		-- The cards make way for the bag and every other panel: the question waits, the mission card is done.
		local covered = UIState.get("panel") ~= nil
		if missionUntil > 0 and (covered or now > missionUntil) then
			closeMission()
		end
		if PhaseController.IsLobby() then
			offer.Visible = false
			show(nil)
			if running then
				GuidePointer.World(lobbyAdvice())
			end
			return
		end
		local root = rootPart()
		if
			PhaseController.GetSessionState() ~= "InSession"
			or not root
			or me:GetAttribute("Downed") == true
		then
			offer.Visible = false
			show(nil)
			return
		end
		if now < doneUntil then
			return -- the praise stays on the card
		end
		if missionDue and not covered then
			openMission()
		end
		if mission.Visible then
			show(nil)
			return
		end

		-- The first moment on the island: guide or no guide?
		if running and offerUntil == nil then
			local fresh = payload ~= nil and not payload.practice and payload.doneCount == 0
			offerUntil = if fresh then now + OFFER_SECONDS else 0
		end
		local asking = running and now < (offerUntil or 0)
		if asking and covered then
			offerUntil = now + OFFER_SECONDS
		end
		offer.Visible = asking and not covered
		if asking then
			show(nil)
			return
		end

		-- A tip takes the card for a moment.
		if tip and (now > tipUntil or (tip.button and not tip.when())) then
			tip = nil
		end
		if learning and not tip then
			for _, candidate in TIPS do
				if not seen[candidate.id] and candidate.when() then
					seen[candidate.id] = true
					tip, tipUntil = candidate, now + TIP_SECONDS
					pop()
					break
				end
			end
		end
		if tip then
			show({
				text = say("tip." .. tip.id),
				button = if tip.button then HudKit.Buttons[tip.button] else nil,
				buttonText = if tip.key and tip.button then sayPress(tip.button, tip.key) else nil,
			}, say("tip"))
			return
		end

		local step = if payload and payload.current then payload.steps[payload.current] else nil
		local advise = if step then STEPS[step.id] else nil
		if not running or not step or not advise then
			show(nil)
			return
		end
		local advice = advise(root.Position)
		-- An arrow at a button that another window covers would only confuse.
		local open = UIState.get("panel")
		if open == PANEL or open == "Bag" then
			advice.button = nil
		end
		show(advice, Locale.get("tutorial.step." .. step.id .. ".title"))
	end

	Remotes.get("TutorialUpdated").OnClientEvent:Connect(function(incoming: any)
		if type(incoming) ~= "table" or type(incoming.steps) ~= "table" then
			return
		end
		local before = payload
		local new = incoming :: TutorialMath.Payload
		payload = new
		if new.state == "Active" then
			learning = true
		elseif new.state == "Skipped" then
			learning = false
			tip = nil
			if before and before.state == "Active" then
				missionDue = true
				tellSkipped = true
				doneUntil = 0
				if UIState.get("panel") == PANEL then
					UIState.set("panel", nil) -- skipped from the "How to play" page
				end
			end
		end
		local finished = before ~= nil and before.state == "Active" and new.state == "Done"
		if
			finished or (before and before.state == "Active" and new.doneCount > before.doneCount)
		then
			local all = new.doneCount >= #new.steps
			local which = "Night"
			for index, step in new.steps do
				local old = if before then before.steps[index] else nil
				if step.done and old and not old.done then
					which = step.id
				end
			end
			local praise = say(if all then "praise.all" else "praise." .. which)
			cheer.Text = praise
			cheerAt = os.clock()
			show({
				text = if not all
					then say("next")
					elseif new.practice then say("practiceDone")
					else say("allDone", GameConfig.Tutorial.RewardCoins),
			}, praise)
			doneUntil = os.clock() + (if all then 5 else DONE_SECONDS)
			missionDue = missionDue or all
			tip = nil
			pop()
			GuidePointer.Celebrate(all)
		end
		update()
	end)
	-- Who is in my team: the "teammate down" tip must not react to strangers.
	Remotes.get("TeamPositions").OnClientEvent:Connect(function(list: { Types.TeamMatePosition })
		local ids: { [number]: boolean } = {}
		for _, mate in list do
			ids[mate.userId] = true
		end
		UIState.set("mates", ids)
	end)

	requestRemote:FireServer()
	while true do
		task.wait(TICK)
		update()
	end
end

return TutorialUI
