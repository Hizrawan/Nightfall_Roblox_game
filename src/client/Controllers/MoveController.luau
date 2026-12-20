--!strict
-- MoveController (GDD Phase 3 Bab P3.6): hold Shift to sprint on keyboard/gamepad, a button on
-- touch. It only sends intent (SprintRequest); the server owns stamina, WalkSpeed and the
-- `Stamina` / `Sprinting` player attributes this reads back for the HUD.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local UIKit = require(script.Parent.UIKit)

local player = Players.LocalPlayer

local sprintRemote: RemoteEvent
local sent: boolean? = nil -- what we last told the server, so a hold never spams the remote
local button: any = nil
local root: any = nil

local MoveController = {}

local function send(active: boolean)
	if sent == active then
		return
	end
	sent = active
	sprintRemote:FireServer(active)
end

local function sprinting(): boolean
	return player:GetAttribute("Sprinting") == true
end

local function refreshButton()
	if not button then
		return
	end
	local on = sprinting()
	button.BackgroundColor3 = if on then UIKit.COLOR_ACCENT else UIKit.COLOR_CARD
	button.TextColor3 = if on then UIKit.COLOR_TEXT_DARK else UIKit.COLOR_TEXT
	button.Text = if on then Locale.get("move.sprintOn") else Locale.get("move.sprint")
end

-- True while a text box (or any GUI) has focus: never steal typing for a movement key.
local function typing(): boolean
	local gui = UserInputService:GetFocusedTextBox()
	return gui ~= nil
end

function MoveController.Init()
	sprintRemote = Remotes.get("SprintRequest")
end

function MoveController.Start()
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
			if gameProcessed or typing() then
				return
			end
			send(true)
		end
	end)

	UserInputService.InputEnded:Connect(function(input: InputObject, _gameProcessed: boolean)
		if input.KeyCode == Enum.KeyCode.LeftShift or input.KeyCode == Enum.KeyCode.RightShift then
			send(false)
		end
	end)

	-- Losing the character (death, respawn, session end) always releases the key.
	player.CharacterRemoving:Connect(function()
		send(false)
	end)

	-- Touch devices get a hold-to-run button, same accent state as the keyboard key.
	if UserInputService.TouchEnabled then
		root = UIKit.make("ScreenGui", {
			Name = "RAXSprint",
			ResetOnSpawn = false,
			IgnoreGuiInset = true,
			ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
			DisplayOrder = 4,
		}, player:WaitForChild("PlayerGui"))

		local size = UIKit.touchHeight(56, root)
		button = UIKit.make("TextButton", {
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -24, 1, -238), -- above Heavy (CombatHUD), no overlap
			Size = UDim2.fromOffset(size, size),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
			Text = Locale.get("move.sprint"),
			TextColor3 = UIKit.COLOR_TEXT,
			Font = UIKit.FONT_TITLE,
			TextScaled = true,
			AutoButtonColor = false,
		}, root)
		UIKit.make("UICorner", { CornerRadius = UDim.new(1, 0) }, button)
		UIKit.make("UIStroke", {
			Color = UIKit.COLOR_EDGE,
			Thickness = 2,
			Transparency = 0.35,
		}, button)

		local function hold(active: boolean)
			button.BackgroundColor3 = if active then UIKit.COLOR_ACCENT else UIKit.COLOR_CARD
			button.TextColor3 = if active then UIKit.COLOR_TEXT_DARK else UIKit.COLOR_TEXT
			send(active)
		end
		button.MouseButton1Down:Connect(function()
			hold(true)
		end)
		button.MouseButton1Up:Connect(function()
			hold(false)
		end)
		button.MouseLeave:Connect(function()
			hold(false)
		end)
	end

	-- Attributes are set by the server; keep the button in step with them.
	player:GetAttributeChangedSignal("Sprinting"):Connect(refreshButton)
	refreshButton()
end

return MoveController
