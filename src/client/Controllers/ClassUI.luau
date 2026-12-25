--!strict
-- ClassUI (L12): the lobby class panel, opened by the "Class" button or the Class station. On top the five classes as
-- pictures; below the chosen one: your character in its hat, what the class is for in one line, and its three levels as
-- steps with their price. Buying with Coins needs a second tap. Display and requests only.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ClassConfig = require(ReplicatedStorage.Shared.ClassConfig)
local LeaderboardMath = require(ReplicatedStorage.Shared.LeaderboardMath)
local Locale = require(ReplicatedStorage.Shared.Locale)
local ClassController = require(script.Parent.ClassController)
local PanelKit = require(script.Parent.PanelKit)
local PhaseController = require(script.Parent.PhaseController)
local ShopPreview = require(script.Parent.ShopPreview)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local COLORS: { [string]: Color3 } = {
	Forager = Color3.fromRGB(122, 200, 92),
	Builder = Color3.fromRGB(255, 190, 70),
	Hunter = Color3.fromRGB(240, 120, 72),
	Medic = Color3.fromRGB(70, 224, 160),
	Scout = Color3.fromRGB(92, 184, 255),
}
-- A picture for each level (ItemIcon ids).
local PERKS: { [string]: { string } } = {
	Forager = { "Wood", "LootBag", "Stone" },
	Builder = { "PlankStack", "Wall", "Watchtower" },
	Hunter = { "Food", "BerryCluster", "TorchPost" },
	Medic = { "Bandage", "MedicalSupply", "WaterFlask" },
	Scout = { "IronOre", "SignalFlare", "LootBag" },
}
local CONFIRM_SECONDS = 4
local TAB_H = 104
local STEP_H = 64

local ClassUI = {}

function ClassUI.Start()
	local localPlayer = Players.LocalPlayer
	local gui = UIKit.make("ScreenGui", {
		Name = "ClassUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9, -- above the HUD/menu buttons, below the lobby modal (10)
	}, localPlayer:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)
	local buttonH = UIKit.touchHeight(46, gui)

	local toggle = UIKit.menuButton(gui, Locale.get("menu.class"), "Class")
	local closePanel: () -> () = function() end
	local panel = UIKit.stationPanel(gui, {
		Name = "Panel",
		Width = 0.7,
		Height = 0.92,
		MaxW = 920,
		MaxH = 600,
		MinW = 340,
		MinH = 420,
		OnClose = function()
			closePanel()
		end,
	})
	UIKit.flourishTitle(panel, Locale.get("class.ui.title"), {
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -300, 0, 32),
	})
	local purse = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -56, 0, 6),
		Size = UDim2.fromOffset(240, 26),
		BackgroundTransparency = 1,
	}, panel)
	UIKit.hList(purse, 6, { HorizontalAlignment = Enum.HorizontalAlignment.Right })
	local rankChip = PanelKit.chip(purse, "", UIKit.COLOR_ARCANE, false, { LayoutOrder = 1 })
	local coinChip = PanelKit.chip(purse, "", UIKit.COLOR_GOLD, true, { LayoutOrder = 2 })

	-- ------------------------------------------------------------ the five classes
	local tabs = UIKit.make("Frame", {
		Position = UDim2.fromOffset(2, 42),
		Size = UDim2.new(1, -4, 0, TAB_H),
		BackgroundTransparency = 1,
	}, panel)
	type Tab = { button: any, stroke: any, state: any, view: any }
	local tabOf: { [string]: Tab } = {}
	local selected = ClassConfig.Order[1]
	local picked = false -- the player chose a tab; else the panel follows the active class
	local confirming = ""
	local render: () -> () = function() end

	for index, classId in ClassConfig.Order do
		local color = COLORS[classId]
		local button = UIKit.make("TextButton", {
			Name = classId,
			Text = "",
			Position = UDim2.new((index - 1) / #ClassConfig.Order, 3, 0, 0),
			Size = UDim2.new(1 / #ClassConfig.Order, -6, 1, 0),
			BackgroundColor3 = color:Lerp(UIKit.COLOR_PANEL_DEEP, 0.82),
			BorderSizePixel = 0,
			AutoButtonColor = false,
		}, tabs)
		UIKit.corner(button, 12)
		local stroke = UIKit.stroke(button, color, 1.5, 0.6)
		local view = PanelKit.icon(button, "IconClass" .. classId, {
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new(0.5, 0, 0, -9),
			Size = UDim2.fromOffset(84, 84),
			ZIndex = 2,
		})
		PanelKit.text(button, ClassConfig.Classes[classId].Name, {
			Position = UDim2.fromOffset(0, 62),
			Size = UDim2.new(1, 0, 0, 20),
			Font = UIKit.FONT_TITLE,
			TextSize = 17,
			TextWrapped = false,
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		local state = PanelKit.text(button, "", {
			Position = UDim2.fromOffset(0, 81),
			Size = UDim2.new(1, 0, 0, 16),
			Font = UIKit.FONT_STRONG,
			TextSize = 13,
			TextWrapped = false,
			TextXAlignment = Enum.TextXAlignment.Center,
		})
		button.Activated:Connect(function()
			selected = classId
			picked = true
			confirming = ""
			render()
		end)
		tabOf[classId] = { button = button, stroke = stroke, state = state, view = view }
	end

	-- ------------------------------------------------------------ the chosen class
	local bodyTop = 42 + TAB_H + 10
	local stage = UIKit.make("Frame", {
		Name = "Stage",
		Position = UDim2.fromOffset(4, bodyTop),
		Size = UDim2.new(0.32, -8, 1, -bodyTop - 4),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, panel)
	UIKit.corner(stage, 12)
	local stageStroke = UIKit.stroke(stage, UIKit.COLOR_EDGE, 1.5, 0.4)
	local stageTint = UIKit.make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BorderSizePixel = 0,
		ZIndex = 0,
	}, stage)
	UIKit.corner(stageTint, 12)
	UIKit.make("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new(1, 0.55),
	}, stageTint)
	local preview = ShopPreview.new(stage)
	preview.Frame.Size = UDim2.fromScale(1, 1)
	preview.Frame.BackgroundTransparency = 1

	local info = UIKit.make("Frame", {
		Name = "Info",
		Position = UDim2.new(0.32, 6, 0, bodyTop),
		Size = UDim2.new(0.68, -10, 1, -bodyTop - 4),
		BackgroundTransparency = 1,
	}, panel)
	local nameLabel = PanelKit.text(info, "", {
		Size = UDim2.new(1, 0, 0, 28),
		Font = UIKit.FONT_DISPLAY,
		TextSize = 26,
		TextWrapped = false,
	})
	local tagLabel = PanelKit.text(info, "", {
		Position = UDim2.fromOffset(0, 28),
		Size = UDim2.new(1, 0, 0, 38),
		TextSize = 16,
		TextYAlignment = Enum.TextYAlignment.Top,
	})

	type Step = { card: any, stroke: any, view: any, title: any, text: any, state: any }
	local steps: { Step } = {}
	for index = 1, ClassConfig.MaxLevel do
		local card = UIKit.make("Frame", {
			Position = UDim2.fromOffset(0, 70 + (index - 1) * (STEP_H + 6)),
			Size = UDim2.new(1, 0, 0, STEP_H),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
		}, info)
		UIKit.corner(card, 12)
		local stroke = UIKit.stroke(card, UIKit.COLOR_EDGE, 1.5, 0.4)
		local view = PanelKit.icon(card, "Wood", {
			Position = UDim2.fromOffset(6, 6),
			Size = UDim2.fromOffset(STEP_H - 12, STEP_H - 12),
		})
		local title = PanelKit.text(card, Locale.format("class.ui.level", index), {
			Position = UDim2.fromOffset(STEP_H + 2, 6),
			Size = UDim2.new(1, -STEP_H - 140, 0, 16),
			Font = UIKit.FONT_STRONG,
			TextSize = 13,
		})
		local text = PanelKit.text(card, "", {
			Position = UDim2.fromOffset(STEP_H + 2, 22),
			Size = UDim2.new(1, -STEP_H - 140, 1, -26),
			Font = UIKit.FONT_STRONG,
			TextSize = 16,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		local state = PanelKit.text(card, "", {
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -12, 0, 0),
			Size = UDim2.new(0, 120, 1, 0),
			Font = UIKit.FONT_STRONG,
			TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Right,
		})
		steps[index] =
			{ card = card, stroke = stroke, view = view, title = title, text = text, state = state }
	end

	local note = PanelKit.text(info, "", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -buttonH - 6),
		Size = UDim2.new(1, 0, 0, 20),
		TextColor3 = UIKit.COLOR_MUTED,
		TextSize = 14,
		TextWrapped = false,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local buttons = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, buttonH),
		BackgroundTransparency = 1,
	}, info)
	local useButton = PanelKit.button(buttons)
	local buyButton = PanelKit.button(buttons)
	local robuxButton = PanelKit.button(buttons, { Text = "Robux" })

	local buyRun: (() -> ())? = nil
	useButton.Activated:Connect(function()
		local state = ClassController.Get()
		if state.activeClass ~= selected and (state.classes[selected] or 0) > 0 then
			ClassController.Select(selected)
		end
	end)
	buyButton.Activated:Connect(function()
		if buyRun then
			buyRun()
		end
	end)
	robuxButton.Activated:Connect(function()
		ClassController.Buy(selected, (ClassController.Get().classes[selected] or 0) + 1, "Robux")
	end)

	local noteText = ""
	local noteUntil = 0
	local shownClass = ""

	render = function()
		if not panel.Visible then
			return
		end
		local state = ClassController.Get()
		if not picked and state.activeClass and ClassConfig.Classes[state.activeClass] then
			selected = state.activeClass
		end
		local none = next(state.classes) == nil
		rankChip.Text = Locale.format("class.ui.rank", state.rank)
		coinChip.Text = LeaderboardMath.GroupDigits(state.coins)

		for classId, tab in tabOf do
			local owned = state.classes[classId] or 0
			local active = state.activeClass == classId
			local color = COLORS[classId]
			tab.stroke.Transparency = if classId == selected then 0 else 0.7
			tab.stroke.Thickness = if classId == selected then 2.5 else 1.5
			tab.button.BackgroundColor3 =
				color:Lerp(UIKit.COLOR_PANEL_DEEP, if classId == selected then 0.6 else 0.86)
			PanelKit.light(tab.view, owned > 0 or none or classId == selected)
			tab.state.Text = if active
				then Locale.get("class.ui.active")
				elseif owned > 0 then Locale.format("class.ui.level", owned)
				elseif none then Locale.get("class.ui.freeTag")
				else Locale.get("class.ui.closed")
			tab.state.TextColor3 = if active
				then UIKit.COLOR_GOLD_BRIGHT
				elseif owned > 0 or none then color
				else UIKit.COLOR_MUTED
		end

		local def = ClassConfig.Classes[selected]
		local owned = state.classes[selected] or 0
		local active = state.activeClass == selected
		local color = COLORS[selected]
		nameLabel.Text = def.Name
		nameLabel.TextColor3 = color
		tagLabel.Text = Locale.get(`class.{selected}.tag`)
		stageTint.BackgroundColor3 = color
		stageStroke.Color = color
		if shownClass ~= selected and stage.Visible then
			shownClass = selected
			preview:ShowClass(selected)
		end

		for index, step in steps do
			local level = def.Levels[index]
			local has = index <= owned
			local isNext = index == owned + 1
			PanelKit.show(step.view, PERKS[selected][index])
			PanelKit.light(step.view, has or isNext)
			step.text.Text = Locale.get(`class.{selected}.{index}`)
			step.text.TextColor3 = if has or isNext then UIKit.COLOR_TEXT else UIKit.COLOR_MUTED
			step.title.TextColor3 = if has then UIKit.COLOR_SUCCESS else color
			step.card.BackgroundColor3 = if has
				then UIKit.COLOR_SUCCESS:Lerp(UIKit.COLOR_PANEL_DEEP, 0.84)
				else UIKit.COLOR_CARD
			step.card.BackgroundTransparency = if has or isNext then 0 else 0.45
			step.stroke.Color = if has
				then UIKit.COLOR_SUCCESS
				elseif isNext then color
				else UIKit.COLOR_EDGE
			step.stroke.Transparency = if has or isNext then 0.35 else 0.7
			if has then
				step.state.Text = Locale.get("class.ui.have")
				step.state.TextColor3 = UIKit.COLOR_SUCCESS
			elseif state.rank < level.RequiredRank then
				step.state.Text = Locale.format("class.ui.needRank", level.RequiredRank)
				step.state.TextColor3 = UIKit.COLOR_ERROR
			elseif index == 1 and none then
				step.state.Text = Locale.get("class.ui.freeTag")
				step.state.TextColor3 = UIKit.COLOR_GOLD_BRIGHT
			else
				step.state.Text = `{LeaderboardMath.GroupDigits(level.CoinCost)} Coins`
				step.state.TextColor3 = if isNext then UIKit.COLOR_GOLD else UIKit.COLOR_MUTED
			end
		end

		-- Buttons: use what you own, and buy the next level.
		useButton.Visible = owned > 0
		useButton.Text = Locale.get(if active then "class.ui.using" else "class.ui.use")
		PanelKit.style(useButton, if active then "off" else "gold")
		local target = owned + 1
		local nextLevel = def.Levels[target]
		buyButton.Visible = nextLevel ~= nil
		robuxButton.Visible = nextLevel ~= nil
			and nextLevel.ProductId > 0
			and state.rank >= nextLevel.RequiredRank
			and not (target == 1 and none)
		buyRun = nil
		if nextLevel then
			local free = target == 1 and none
			local short = nextLevel.CoinCost - state.coins
			local key = `{selected}:{target}`
			if state.rank < nextLevel.RequiredRank then
				buyButton.Text = Locale.format("class.ui.needRank", nextLevel.RequiredRank)
				PanelKit.style(buyButton, "off")
			elseif not free and short > 0 then
				buyButton.Text = Locale.format("class.ui.short", LeaderboardMath.GroupDigits(short))
				PanelKit.style(buyButton, "off")
			else
				buyButton.Text = if confirming == key
					then Locale.get("class.ui.sure")
					elseif free then Locale.get("class.ui.free")
					else Locale.format(
						if target == 1 then "class.ui.unlock" else "class.ui.upgrade",
						nextLevel.CoinCost
					)
				PanelKit.style(buyButton, if owned > 0 and not active then "plain" else "gold")
				buyRun = function()
					if confirming == key then
						confirming = ""
						ClassController.Buy(selected, target, "Coins")
					else
						confirming = key
						render()
						task.delay(CONFIRM_SECONDS, function()
							if confirming == key then
								confirming = ""
								render()
							end
						end)
					end
				end
			end
		end
		PanelKit.style(robuxButton, "robux")
		local row: { any } = {}
		for _, button in { useButton, buyButton, robuxButton } do
			if button.Visible then
				table.insert(row, button)
			end
		end
		for index, button in row do
			button.Position = UDim2.new((index - 1) / #row, if index > 1 then 4 else 0, 0, 0)
			button.Size = UDim2.new(1 / #row, if #row > 1 then -4 else 0, 1, 0)
		end

		note.Text = if os.clock() < noteUntil
			then noteText
			elseif none then Locale.get("class.ui.firstFree")
			else Locale.get("class.ui.lockNote")
	end

	local function layout()
		local narrow = gui.AbsoluteSize.X < gui.AbsoluteSize.Y * 1.05
		panel.Size = if narrow then UDim2.fromScale(0.95, 0.9) else UDim2.fromScale(0.7, 0.92)
		stage.Visible = not narrow
		info.Position = if narrow
			then UDim2.fromOffset(4, bodyTop)
			else UDim2.new(0.32, 6, 0, bodyTop)
		info.Size = if narrow
			then UDim2.new(1, -8, 1, -bodyTop - 4)
			else UDim2.new(0.68, -10, 1, -bodyTop - 4)
	end
	layout()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)

	local function setOpen(open: boolean)
		if open and not PhaseController.IsLobby() then
			return
		end
		panel.Visible = open
		confirming = ""
		shownClass = ""
		if open then
			picked = false
			UIState.set("panel", "Class")
			ClassController.Refresh()
			render()
		else
			preview:Hide()
		end
	end
	closePanel = function()
		setOpen(false)
	end

	toggle.Activated:Connect(function()
		setOpen(not panel.Visible)
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt)
		local station = prompt.Parent
		if
			PhaseController.IsLobby()
			and station
			and station:GetAttribute("StationId") == "ClassStation"
		then
			setOpen(true)
		end
	end)
	UIState.track("Class", panel)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= "Class" and panel.Visible then
			setOpen(false)
		elseif key == "panel" and value == "Class" and not panel.Visible then
			setOpen(true) -- from the Profile
		end
	end)
	PhaseController.SessionChanged:Connect(function()
		if not PhaseController.IsLobby() and panel.Visible then
			setOpen(false)
		end
	end)
	ClassController.Changed:Connect(render)
	ClassController.Result:Connect(function(result: any)
		noteText = if result.ok
			then (if result.reason == "Prompted"
				then Locale.get("class.ui.prompted")
				else Locale.get("class.ui.ok"))
			else Locale.reason("class.msg.", result.reason)
		noteUntil = os.clock() + 4
		render()
		task.delay(4.1, render)
	end)
end

return ClassUI
