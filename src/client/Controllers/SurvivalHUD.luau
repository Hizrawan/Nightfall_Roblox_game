--!strict
-- SurvivalHUD (M8): health, hunger and thirst bars plus Eat [F] / Drink [G]. Display and request
-- only: values come from the Humanoid and server-set Player attributes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local InventoryController = require(script.Parent.InventoryController)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)

local make = UIKit.make
local makeLabel = UIKit.makeLabel

local BAR_HEIGHT = 22
local MESSAGE_DURATION = 2

local player = Players.LocalPlayer

local root: any
local messageLabel: any
local consumeRemote: RemoteEvent
local messageUntil = 0
local bars: { [string]: { fill: any, label: any } } = {}
local buttons: { [string]: any } = {}

local SurvivalHUD = {}

local function makeBar(key: string, order: number, color: Color3)
	local back = make("Frame", {
		Position = UDim2.fromOffset(0, (order - 1) * (BAR_HEIGHT + 4)),
		Size = UDim2.new(1, 0, 0, BAR_HEIGHT),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BorderSizePixel = 0,
	}, root)
	make("UICorner", { CornerRadius = UDim.new(0, 6) }, back)
	local fill = make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
	}, back)
	make("UICorner", { CornerRadius = UDim.new(0, 6) }, fill)
	local label = makeLabel("", back, {
		Position = UDim2.fromOffset(8, 2),
		Size = UDim2.new(1, -16, 1, -4),
		Font = Enum.Font.GothamBold,
		TextStrokeTransparency = 0.4,
		ZIndex = 2,
	})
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
	if messageLabel.Visible and os.clock() >= messageUntil then
		messageLabel.Visible = false
	end
end

local function renderButtons()
	local inventory = InventoryController.GetState()
	local counts: { [string]: number } = { Food = 0, Water = 0 }
	for _, list in { inventory.slots, inventory.hotbar } do
		for _, stack in list do
			if type(stack) == "table" and counts[stack.id] ~= nil then
				counts[stack.id] += stack.qty
			end
		end
	end
	buttons.Food.Text = `{Locale.get("survival.eat")} [F] x{counts.Food}`
	buttons.Water.Text = `{Locale.get("survival.drink")} [G] x{counts.Water}`
end

local function consume(itemId: string)
	if root.Visible then
		consumeRemote:FireServer(itemId)
	end
end

local function makeButton(itemId: string, xScale: number)
	local button = make("TextButton", {
		Position = UDim2.new(xScale, if xScale > 0 then 3 else 0, 0, 3 * (BAR_HEIGHT + 4)),
		Size = UDim2.new(0.5, -3, 0, 44),
		BackgroundColor3 = UIKit.COLOR_CARD,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		TextColor3 = UIKit.COLOR_TEXT,
		TextScaled = true,
		Text = "",
	}, root)
	make("UICorner", { CornerRadius = UDim.new(0, 8) }, button)
	make("UITextSizeConstraint", { MaxTextSize = 15 }, button)
	button.Activated:Connect(function()
		consume(itemId)
	end)
	buttons[itemId] = button
end

local function build()
	local gui = make("ScreenGui", {
		Name = "NightfallSurvival",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 4,
	}, nil)
	root = make("Frame", {
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 12, 0.45, 0),
		Size = UDim2.fromOffset(200, 3 * (BAR_HEIGHT + 4) + 44 + 28),
		BackgroundTransparency = 1,
		Visible = false,
	}, gui)
	makeBar("health", 1, Color3.fromRGB(190, 60, 60))
	makeBar("hunger", 2, Color3.fromRGB(190, 130, 50))
	makeBar("thirst", 3, Color3.fromRGB(60, 120, 200))
	makeButton("Food", 0)
	makeButton("Water", 0.5)
	messageLabel = makeLabel("", root, {
		Position = UDim2.new(0, 0, 1, -24),
		Size = UDim2.new(1, 0, 0, 22),
		TextStrokeTransparency = 0.4,
		Visible = false,
	})
	gui.Parent = player:WaitForChild("PlayerGui")
end

function SurvivalHUD.Start()
	consumeRemote = Remotes.get("ConsumeItem")
	local resultRemote = Remotes.get("ConsumeResult")
	build()

	InventoryController.Changed:Connect(renderButtons)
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
		end
	end)
	RunService.Heartbeat:Connect(render)
	renderButtons()
end

return SurvivalHUD
