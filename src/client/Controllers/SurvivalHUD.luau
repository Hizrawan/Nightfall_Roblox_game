--!strict
-- SurvivalHUD: health (with the worn armor) and stamina above the hotbar, and three survival buttons left of it.
-- Eat [F] and Drink [G] are the hunger and thirst meters at the same time: the colour sinks as you get hungry
-- and the button blinks when it is time to use it. Bandage [J] heals and shows only while you have one; [K] bandages a teammate (Medic).
-- Display and request only: values come from the Humanoid and server-set Player attributes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local ArmorConfig = require(ReplicatedStorage.Shared.ArmorConfig)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local ClassController = require(script.Parent.ClassController)
local HudKit = require(script.Parent.HudKit)
local InventoryController = require(script.Parent.InventoryController)
local ItemIcon = require(script.Parent.ItemIcon)
local PhaseController = require(script.Parent.PhaseController)
local PadInput = require(script.Parent.PadInput)
local UIKit = require(script.Parent.UIKit)

local LOW = 0.3 -- share below which a meter blinks
local HEALTH = Color3.fromRGB(214, 62, 74)
local HUNGER = Color3.fromRGB(214, 132, 52)
local THIRST = Color3.fromRGB(52, 128, 220)
local STAMINA = Color3.fromRGB(240, 206, 96)

local player = Players.LocalPlayer

local root: any
local health: any
local stamina: any
local armorChip: any
local buttons: { [string]: any } = {}
local shown: { [string]: any } = {} -- last drawn values: the loop runs every frame

local SurvivalHUD = {}

local function changed(key: string, value: any): boolean
	if shown[key] == value then
		return false
	end
	shown[key] = value
	return true
end

local function meter(id: string, value: any, maximum: number)
	local share = if type(value) == "number" then math.clamp(value / maximum, 0, 1) else 1
	local button = buttons[id]
	if changed(id, share) then
		button.Fill.Size = UDim2.fromScale(1, share)
	end
	local alarm = share <= LOW and math.floor(os.clock() * 2.5) % 2 == 0
	if changed(id .. "alarm", alarm) then
		button.BackgroundColor3 = if alarm then UIKit.COLOR_DANGER else UIKit.COLOR_PANEL
	end
end

local function render()
	local hunger = player:GetAttribute("Hunger")
	local show = PhaseController.GetSessionState() == "InSession" and type(hunger) == "number"
	if changed("show", show) then
		root.Visible = show
	end
	if not show then
		return
	end
	meter("Food", hunger, GameConfig.Survival.MaxHunger)
	meter("Water", player:GetAttribute("Thirst"), GameConfig.Survival.MaxThirst)

	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local now = if humanoid then math.ceil(humanoid.Health) else 0
	local full = if humanoid then humanoid.MaxHealth else 100
	if changed("health", now) then
		health.fill.Size = UDim2.fromScale(math.clamp(now / full, 0, 1), 1)
		health.label.Text = `{now} / {full}`
	end
	local breath = player:GetAttribute("Stamina")
	local share = if type(breath) == "number"
		then math.clamp(breath / GameConfig.Movement.Stamina.Max, 0, 1)
		else 1
	if changed("stamina", share) then
		stamina.Size = UDim2.fromScale(share, 1)
		stamina.Parent.Visible = share < 1
	end
end

local function renderBag()
	local state = InventoryController.GetState()
	local counts: { [string]: number } = { Food = 0, Water = 0, Bandage = 0 }
	local flask = false
	for _, stack in state.slots do
		flask = flask or (stack and stack.id == "EndlessFlask") or false
		if stack and counts[stack.id] then
			counts[stack.id] += stack.qty
		end
	end
	for id, count in counts do
		local endless = id == "Water" and flask
		buttons[id].Count.Text = if endless and count == 0 then "∞" else tostring(count)
		buttons[id].Icon.ImageTransparency = if count > 0 or endless then 0 else 0.6
	end
	buttons.Bandage.Visible = counts.Bandage > 0
	buttons.BandageAlly.Visible = ClassController.Modifier("BandageAlly") >= 1

	local armor = state.armor
	local spec = if armor then ArmorConfig.Get(armor.id) else nil
	armorChip.Visible = spec ~= nil
	health.back.Size = UDim2.new(1, if spec then -78 else 0, 0, 20)
	if armor and spec then
		ItemIcon.set(armorChip.Icon, armor.id)
		armorChip.Value.Text = `{math.round(spec.Reduction * 100)}%`
	end
end

local function consume(itemId: string)
	if root.Visible then
		Remotes.get("ConsumeItem"):FireServer(itemId)
	end
end

-- L12: bandage the nearest injured teammate. The server checks team and distance again.
local function bandageAlly()
	if not root.Visible or ClassController.Modifier("BandageAlly") < 1 then
		return
	end
	local character = player.Character
	local own = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not own or not own:IsA("BasePart") then
		return
	end
	local best: Player? = nil
	local bestDistance = GameConfig.Survival.BandageRange
	for _, other in Players:GetPlayers() do
		local body = other.Character
		local part = if body then body:FindFirstChild("HumanoidRootPart") else nil
		local humanoid = if body then body:FindFirstChildOfClass("Humanoid") else nil
		if
			other ~= player
			and part
			and part:IsA("BasePart")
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

local function build()
	local gui = UIKit.make("ScreenGui", {
		Name = "RAXSurvival",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 4,
	}, nil)
	UIKit.applyScale(gui)
	root = UIKit.make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Visible = false,
	}, gui)

	local vitals = UIKit.make("Frame", {
		Name = "Vitals",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -HudKit.VITALS_Y),
		Size = UDim2.fromOffset(HudKit.BAR_W, 32),
		BackgroundTransparency = 1,
	}, root)
	health = UIKit.bar(vitals, HEALTH, { Size = UDim2.new(1, 0, 0, 20) })
	health.back.BackgroundTransparency = 0.15
	health.label.Font = UIKit.FONT_STRONG
	health.label.TextXAlignment = Enum.TextXAlignment.Center
	local staminaBack = UIKit.make("Frame", {
		Position = UDim2.fromOffset(0, 25),
		Size = UDim2.new(1, 0, 0, 5),
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
	}, vitals)
	UIKit.corner(staminaBack, 3)
	stamina = UIKit.make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = STAMINA,
		BorderSizePixel = 0,
	}, staminaBack)
	UIKit.corner(stamina, 3)

	armorChip = UIKit.make("Frame", {
		Name = "Armor",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, -4),
		Size = UDim2.fromOffset(72, 26),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Visible = false,
	}, vitals)
	UIKit.corner(armorChip, UIKit.RADIUS_PILL)
	UIKit.goldStroke(armorChip, 1, 0.3)
	ItemIcon.new(armorChip, {
		Position = UDim2.fromOffset(3, 1),
		Size = UDim2.fromOffset(26, 24),
	})
	UIKit.make("TextLabel", {
		Name = "Value",
		Text = "",
		Position = UDim2.fromOffset(28, 0),
		Size = UDim2.new(1, -34, 1, 0),
		BackgroundTransparency = 1,
		Font = UIKit.FONT_STRONG,
		TextSize = 14,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
	}, armorChip)

	for index, spec in
		{
			{ Id = "Food", Key = "F", Color = HUNGER },
			{ Id = "Water", Key = "G", Color = THIRST },
			{ Id = "Bandage", Key = "J" },
		} :: { { Id: string, Key: string, Color: Color3? } }
	do
		local button = HudKit.button(root, spec.Id, spec.Id, spec.Key, function()
			consume(spec.Id)
		end)
		HudKit.place(button, "left", index - 1)
		if spec.Color then
			button.Fill.BackgroundColor3 = spec.Color
			button.Fill.Size = UDim2.fromScale(1, 1)
		end
		buttons[spec.Id] = button
	end
	local ally = HudKit.button(root, "BandageAlly", "MedicalSupply", "K", bandageAlly)
	HudKit.place(ally, "left", 3)
	ally.Visible = false
	buttons.BandageAlly = ally

	gui.Parent = player:WaitForChild("PlayerGui")
end

function SurvivalHUD.Start()
	build()
	InventoryController.Changed:Connect(renderBag)
	ClassController.Changed:Connect(renderBag)
	Remotes.get("ConsumeResult").OnClientEvent:Connect(function(payload: Types.ConsumeResultPayload)
		local key = if payload.ok
			then "survival.ok." .. payload.itemId
			else "survival.err." .. (payload.reason or "NotAlive")
		HudKit.message(Locale.get(key), not payload.ok)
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
	for _, id in { "Food", "Water", "Bandage" } do
		PadInput.on(id, function()
			consume(id)
		end)
	end
	PadInput.on("BandageAlly", bandageAlly)
	RunService.Heartbeat:Connect(render)
	renderBag()
end

return SurvivalHUD
