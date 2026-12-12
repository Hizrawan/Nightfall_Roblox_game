--!strict
-- CombatHUD (M9): Attack button / R key, combat notices and loot pickup notices. The server
-- decides every hit; this only asks and displays.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)

local make = UIKit.make
local makeLabel = UIKit.makeLabel

local MESSAGE_DURATION = 2

local button: any
local messageLabel: any
local attackRemote: RemoteEvent
local messageToken = 0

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

local function attack()
	if PhaseController.GetSessionState() == "InSession" then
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
	-- Above the mobile jump button.
	button = make("TextButton", {
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -24, 1, -150),
		Size = UDim2.fromOffset(72, 72),
		BackgroundColor3 = UIKit.COLOR_DANGER,
		BorderSizePixel = 0,
		Font = Enum.Font.GothamBold,
		TextColor3 = UIKit.COLOR_TEXT,
		TextScaled = true,
		Text = Locale.get("combat.attack") .. " [R]",
		Visible = false,
	}, gui)
	make("UICorner", { CornerRadius = UDim.new(1, 0) }, button)
	make("UITextSizeConstraint", { MaxTextSize = 15 }, button)
	button.Activated:Connect(attack)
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
		elseif payload.kind == "Hurt" then
			show(Locale.format("combat.hurt", payload.amount or 0, nameOf(payload)), true)
		else
			show(Locale.format("combat.hit", payload.amount or 0), false)
		end
	end)
	lootRemote.OnClientEvent:Connect(function(payload: Types.LootFeedbackPayload)
		if payload.ok then
			show(Locale.format("loot.taken", payload.taken, payload.remaining), false)
		else
			show(Locale.get("loot.full"), true)
		end
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == Enum.KeyCode.R then
			attack()
		end
	end)
	PhaseController.SessionChanged:Connect(renderVisibility)
	renderVisibility()
end

return CombatHUD
