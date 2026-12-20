--!strict
-- SurvivalHUD (M8): health, hunger and thirst bars plus Eat [F] / Drink [G] in a compact fantasy
-- vitals panel on the left. Display and request only: values come from the Humanoid and
-- server-set Player attributes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local ClassController = require(script.Parent.ClassController)
local InventoryController = require(script.Parent.InventoryController)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)

local make = UIKit.make
local makeLabel = UIKit.makeLabel

local PANEL_W = 216
local BAR_HEIGHT = 18
local BUTTON_H = 38
local MESSAGE_DURATION = 2

local player = Players.LocalPlayer

local root: any
local messageLabel: any
local consumeRemote: RemoteEvent
local messageUntil = 0
local bars: { [string]: { fill: any, label: any } } = {}
local buttons: { [string]: any } = {}

local SurvivalHUD = {}

local BAR_COLORS: { [string]: Color3 } = {
	health = Color3.fromRGB(226, 86, 96),
	hunger = Color3.fromRGB(232, 156, 82),
	thirst = Color3.fromRGB(76, 150, 240),
	stamina = Color3.fromRGB(66, 214, 186),
}

local function makeBar(key: string, order: number)
	local base = BAR_COLORS[key] or UIKit.COLOR_ACCENT
	local back = make("Frame", {
		Position = UDim2.fromOffset(10, 9 + (order - 1) * (BAR_HEIGHT + 4)),
		Size = UDim2.new(1, -20, 0, BAR_HEIGHT),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
	}, root.Vitals)
	UIKit.corner(back, 7)
	UIKit.stroke(back, UIKit.COLOR_EDGE, 1, 0.45)
	local fill = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
	}, back)
	UIKit.corner(fill, 7)
	UIKit.gradient(
		fill,
		base:Lerp(Color3.new(1, 1, 1), 0.32),
		base:Lerp(Color3.new(0, 0, 0), 0.12),
		90
	)
	local label = makeLabel("", back, {
		Position = UDim2.fromOffset(8, 0),
		Size = UDim2.new(1, -16, 1, 0),
		Font = UIKit.FONT_STRONG,
		TextColor3 = Color3.fromRGB(255, 252, 244),
		TextStrokeColor3 = Color3.fromRGB(10, 12, 22),
		TextStrokeTransparency = 0.35,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 2,
	})
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 13, MinTextSize = 8 }, label)
	bars[key] = { fill = fill, label = label }
end

local lastBar: { [string]: string } = {}

local function setBar(key: string, value: number, maximum: number)
	-- Called every Heartbeat: only touch the GUI when the displayed numbers change.
	local signature = `{math.ceil(value)}/{maximum}`
	if lastBar[key] == signature then
		return
	end
	lastBar[key] = signature
	local bar = bars[key]
	bar.fill.Size = UDim2.fromScale(math.clamp(value / maximum, 0, 1), 1)
	bar.label.Text = `{Locale.get("survival." .. key)} {math.ceil(value)}`
end

local function render()
	local hunger = player:GetAttribute("Hunger")
	local thirst = player:GetAttribute("Thirst")
	local stamina = player:GetAttribute("Stamina")
	local show = PhaseController.GetSessionState() == "InSession"
		and type(hunger) == "number"
		and type(thirst) == "number"
	root.Visible = show
	if not show then
		return
	end
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	setBar(
		"health",
		if humanoid then humanoid.Health else 0,
		if humanoid then humanoid.MaxHealth else 100
	)
	setBar("hunger", hunger :: number, GameConfig.Survival.MaxHunger)
	setBar("thirst", thirst :: number, GameConfig.Survival.MaxThirst)
	setBar(
		"stamina",
		if type(stamina) == "number" then stamina else GameConfig.Movement.Stamina.Max,
		GameConfig.Movement.Stamina.Max
	)
	if messageLabel.Visible and os.clock() >= messageUntil then
		messageLabel.Visible = false
	end
end

local function renderButtons()
	local inventory = InventoryController.GetState()
	local counts: { [string]: number } = { Food = 0, Water = 0, Bandage = 0 }
	for _, list in { inventory.slots, inventory.hotbar } do
		for _, stack in list do
			if type(stack) == "table" and counts[stack.id] ~= nil then
				counts[stack.id] += stack.qty
			end
		end
	end
	buttons.Food.Text = string.upper(`{Locale.get("survival.eat")} [F] x{counts.Food}`)
	buttons.Water.Text = string.upper(`{Locale.get("survival.drink")} [G] x{counts.Water}`)
	buttons.Bandage.Text = string.upper(`{Locale.get("survival.bandage")} [J] x{counts.Bandage}`)
	buttons.BandageAlly.Text = string.upper(`{Locale.get("survival.bandageAlly")} [K]`)
	buttons.BandageAlly.Visible = ClassController.Modifier("BandageAlly") >= 1
end

local function consume(itemId: string)
	if root.Visible then
		consumeRemote:FireServer(itemId)
	end
end

-- L12: bandage the nearest injured teammate. The server checks team and distance again.
local function bandageAlly()
	if not root.Visible or ClassController.Modifier("BandageAlly") < 1 then
		return
	end
	local own = player.Character
		and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not own then
		return
	end
	local best: Player? = nil
	local bestDistance = GameConfig.Survival.BandageRange
	for _, other in Players:GetPlayers() do
		local character = other.Character
		local part = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if
			other ~= player
			and part
			and humanoid
			and humanoid.Health > 0
			and humanoid.Health < humanoid.MaxHealth
		then
			local distance = (part.Position - own.Position).Magnitude
			if distance <= bestDistance then
				best, bestDistance = other, distance
			end
		end
	end
	if best then
		Remotes.get("BandageAlly"):FireServer(best.UserId)
	end
end

local function makeButton(itemId: string, col: number, row: number)
	local button = make("TextButton", {
		Position = UDim2.fromOffset(col * (PANEL_W / 2 + 2), 108 + row * (BUTTON_H + 4)),
		Size = UDim2.new(0.5, -2, 0, BUTTON_H),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_TEXT,
		TextScaled = true,
		AutoButtonColor = false,
		Text = "",
	}, root)
	UIKit.corner(button, 10)
	UIKit.stroke(button, UIKit.COLOR_EDGE, 1, 0.25)
	local gloss = make("Frame", {
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 0, math.floor(BUTTON_H * 0.42)),
		BackgroundColor3 = Color3.fromRGB(255, 255, 255),
		BackgroundTransparency = 0.94,
		BorderSizePixel = 0,
		Active = false,
	}, button)
	UIKit.corner(gloss, 8)
	UIKit.hover(button, UIKit.COLOR_CARD, UIKit.COLOR_CARD_HOVER, UIKit.COLOR_ACCENT_SOFT)
	make("UITextSizeConstraint", { MaxTextSize = 14, MinTextSize = 8 }, button)
	button.Activated:Connect(function()
		if itemId == "BandageAlly" then
			bandageAlly()
		else
			consume(itemId)
		end
	end)
	buttons[itemId] = button
end

local function build()
	local gui = make("ScreenGui", {
		Name = "RAXSurvival",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 4,
	}, nil)
	UIKit.applyScale(gui)
	root = make("Frame", {
		Name = "VitalsRoot",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 10, 0.45, 0),
		Size = UDim2.fromOffset(PANEL_W, 210),
		BackgroundTransparency = 1,
		Visible = false,
	}, gui)

	-- Vitals card: dark glass plaque with a gold hairline and four gradient bars.
	local vitals = make("Frame", {
		Name = "Vitals",
		Size = UDim2.fromOffset(PANEL_W, 100),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
	}, root)
	UIKit.corner(vitals, 12)
	UIKit.goldStroke(vitals, 1.2, 0.35)
	local sheen = make("Frame", {
		Position = UDim2.fromOffset(2, 2),
		Size = UDim2.new(1, -4, 0, 20),
		BackgroundColor3 = Color3.fromRGB(160, 190, 255),
		BackgroundTransparency = 0.94,
		BorderSizePixel = 0,
		Active = false,
	}, vitals)
	UIKit.corner(sheen, 9)
	makeBar("health", 1)
	makeBar("hunger", 2)
	makeBar("thirst", 3)
	makeBar("stamina", 4)

	makeButton("Food", 0, 0)
	makeButton("Water", 1, 0)
	makeButton("Bandage", 0, 1)
	makeButton("BandageAlly", 1, 1)

	messageLabel = makeLabel("", root, {
		Position = UDim2.fromOffset(0, 192),
		Size = UDim2.fromOffset(PANEL_W, 24),
		Font = UIKit.FONT_BODY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextSize = 12,
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.15,
		Visible = false,
	})
	UIKit.corner(messageLabel, 12)
	UIKit.stroke(messageLabel, UIKit.COLOR_TRIM, 1, 0.5)
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 13, MinTextSize = 8 }, messageLabel)

	gui.Parent = player:WaitForChild("PlayerGui")
end

function SurvivalHUD.Start()
	consumeRemote = Remotes.get("ConsumeItem")
	local resultRemote = Remotes.get("ConsumeResult")
	build()

	InventoryController.Changed:Connect(renderButtons)
	ClassController.Changed:Connect(renderButtons)
	resultRemote.OnClientEvent:Connect(function(payload: Types.ConsumeResultPayload)
		local key = if payload.ok
			then "survival.ok." .. payload.itemId
			else "survival.err." .. (payload.reason or "NotAlive")
		messageLabel.Text = Locale.get(key)
		messageLabel.Visible = true
		messageUntil = os.clock() + MESSAGE_DURATION
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.F then
			consume("Food")
		elseif input.KeyCode == Enum.KeyCode.G then
			consume("Water")
		elseif input.KeyCode == Enum.KeyCode.J then
			consume("Bandage")
		elseif input.KeyCode == Enum.KeyCode.K then
			bandageAlly()
		end
	end)
	RunService.Heartbeat:Connect(render)
	renderButtons()
end

return SurvivalHUD
