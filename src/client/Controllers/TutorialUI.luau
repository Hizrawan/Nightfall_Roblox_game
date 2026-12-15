--!strict
-- TutorialUI (L9, GDD Phase 2 Bab 10): the beginner guide as a small tracker + a checklist panel + first-time hints.
--   * Tracker (top right): "Panduan 2/5 - Buat sesuatu", only while the guide is active.
--   * Panel: the five steps with progress, a Skip button (two taps: "Lewati" then "Yakin?") and, once finished or skipped,
--     a closing message. Opened by the "Panduan" button (only while active) or the lobby Tutorial Portal prompt (always).
--   * Hints: the first time the player opens the bag / craft / build / base menu (their key), a short tooltip. Only while the
--     guide is active and only once per visit. Display only; the keys are the same ones the menus use.
-- Display and requests only: steps, progress and the reward are server-side (TutorialService).

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local TutorialConfig = require(ReplicatedStorage.Shared.TutorialConfig)
local TutorialMath = require(ReplicatedStorage.Shared.TutorialMath)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local COLOR_DONE = Color3.fromRGB(70, 170, 110)
local COLOR_OFF = Color3.fromRGB(90, 96, 110)
local CARD_HEIGHT = 74
local CONFIRM_SECONDS = 4

local CLOSING: { [string]: string } = {
	Done = "Panduan selesai! Hadiah starter kit ada di Locker (nametag dan skin Pemula).",
	Skipped = "Panduan dilewati. Kamu tetap bisa belajar sambil bermain.",
	Disabled = "Panduan sedang tidak tersedia.",
	Unavailable = "Data belum siap, panduan muncul begitu data termuat.",
}

local TutorialUI = {}

function TutorialUI.Start()
	local updatedRemote = Remotes.get("TutorialUpdated")
	local requestRemote = Remotes.get("RequestTutorial")
	local skipRemote = Remotes.get("TutorialSkip")

	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "TutorialUI", ResetOnSpawn = false },
		Players.LocalPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)

	local payload: TutorialMath.Payload? = nil

	local toggle = UIKit.make("TextButton", {
		Position = UDim2.fromOffset(652, 100),
		Size = UDim2.fromOffset(120, UIKit.touchHeight(44, gui)),
		BackgroundColor3 = UIKit.COLOR_ACCENT,
		TextColor3 = UIKit.COLOR_TEXT,
		TextSize = 16,
		Font = Enum.Font.GothamMedium,
		Text = "Panduan",
		Visible = false,
	}, gui)

	local tracker = UIKit.makeLabel("", gui, {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 64),
		Size = UDim2.fromOffset(280, 34),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.2,
		TextXAlignment = Enum.TextXAlignment.Left,
		Visible = false,
	})
	UIKit.make(
		"UIPadding",
		{ PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) },
		tracker
	)

	local panel = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(12, 160),
		Size = UDim2.fromOffset(340, 420),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
		Visible = false,
	}, gui)
	UIKit.make(
		"UIListLayout",
		{ Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder },
		panel
	)
	UIKit.make("UIPadding", {
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 6),
		PaddingLeft = UDim.new(0, 6),
		PaddingRight = UDim.new(0, 6),
	}, panel)

	local hintLabel = UIKit.makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -200),
		Size = UDim2.fromOffset(380, 48),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.1,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
	local hintToken = 0
	local function showHint(text: string)
		hintToken += 1
		local token = hintToken
		hintLabel.Text = text
		hintLabel.Visible = true
		task.delay(6, function()
			if token == hintToken then
				hintLabel.Visible = false
			end
		end)
	end

	local confirmToken = 0
	local nextOrder = 0
	local function order(): number
		nextOrder += 1
		return nextOrder
	end

	local function active(): boolean
		return payload ~= nil and payload.state == "Active"
	end

	local function render()
		for _, child in panel:GetChildren() do
			if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
				child:Destroy()
			end
		end
		nextOrder = 0
		local current = payload
		if not current then
			return
		end
		UIKit.makeLabel(
			`Panduan Pemula  ({current.doneCount}/{#current.steps})`,
			panel,
			{ Size = UDim2.new(1, 0, 0, 26), Font = Enum.Font.GothamBold, LayoutOrder = order() }
		)
		local closing = CLOSING[current.state]
		if closing then
			local note = UIKit.makeLabel(closing, panel, {
				Size = UDim2.new(1, 0, 0, 44),
				TextWrapped = true,
				TextColor3 = UIKit.COLOR_MUTED,
				LayoutOrder = order(),
			})
			note.TextScaled = false
			note.TextSize = 15
		end
		for index, step in current.steps do
			local card = UIKit.make("Frame", {
				Size = UDim2.new(1, 0, 0, CARD_HEIGHT),
				BackgroundColor3 = UIKit.COLOR_CARD,
				LayoutOrder = order(),
			}, panel)
			local mark = if step.done then "[x]" else "[ ]"
			UIKit.makeLabel(`{mark} {step.title}`, card, {
				Position = UDim2.fromOffset(8, 4),
				Size = UDim2.new(1, -16, 0, 20),
				Font = Enum.Font.GothamBold,
				TextColor3 = if step.done then COLOR_DONE else UIKit.COLOR_TEXT,
			})
			local text = UIKit.makeLabel(step.text, card, {
				Position = UDim2.fromOffset(8, 24),
				Size = UDim2.new(1, -16, 0, 32),
				TextWrapped = true,
				TextYAlignment = Enum.TextYAlignment.Top,
				TextColor3 = if current.current == index
					then UIKit.COLOR_TEXT
					else UIKit.COLOR_MUTED,
			})
			text.TextScaled = false
			text.TextSize = 14
			UIKit.makeLabel(`{step.progress}/{step.target}`, card, {
				Position = UDim2.fromOffset(8, 56),
				Size = UDim2.new(1, -16, 0, 14),
				TextColor3 = UIKit.COLOR_MUTED,
			})
		end

		local skip: any = nil
		if current.state == "Active" then
			skip = UIKit.make("TextButton", {
				Size = UDim2.new(1, 0, 0, UIKit.touchHeight(40, gui)),
				BackgroundColor3 = COLOR_OFF,
				TextColor3 = UIKit.COLOR_TEXT,
				TextSize = 15,
				Font = Enum.Font.GothamMedium,
				Text = "Lewati panduan",
				LayoutOrder = order(),
			}, panel)
		end
		local close = UIKit.make("TextButton", {
			Size = UDim2.new(1, 0, 0, UIKit.touchHeight(40, gui)),
			BackgroundColor3 = UIKit.COLOR_ACCENT,
			TextColor3 = UIKit.COLOR_TEXT,
			TextSize = 15,
			Font = Enum.Font.GothamMedium,
			Text = "Tutup",
			LayoutOrder = order(),
		}, panel)
		close.Activated:Connect(function()
			panel.Visible = false
		end)
		if skip then
			-- two taps: the first one arms the button for a few seconds (skipping pays no reward and cannot be undone)
			skip.Activated:Connect(function()
				if skip.Text == "Lewati panduan" then
					skip.Text = "Yakin? Tidak ada hadiah"
					skip.BackgroundColor3 = UIKit.COLOR_DANGER
					confirmToken += 1
					local token = confirmToken
					task.delay(CONFIRM_SECONDS, function()
						if token == confirmToken and skip.Parent then
							skip.Text = "Lewati panduan"
							skip.BackgroundColor3 = COLOR_OFF
						end
					end)
				else
					skip.Active = false
					skipRemote:FireServer()
				end
			end)
		end
	end

	local function refresh()
		local current = payload
		local isActive = active()
		toggle.Visible = isActive
		tracker.Visible = isActive
		if current and isActive then
			local index = current.current
			local step = if index then current.steps[index] else nil
			tracker.Text = if step
				then `Panduan {current.doneCount}/{#current.steps}: {step.title}`
				else `Panduan {current.doneCount}/{#current.steps}`
		end
		render()
	end

	local function open()
		panel.Visible = true
		UIState.set("panel", "Tutorial")
	end

	toggle.Activated:Connect(function()
		if panel.Visible then
			panel.Visible = false
		else
			open()
		end
	end)
	-- The lobby Tutorial Portal (a part tagged LobbyStation, StationId "TutorialPortal", see LobbyBuilder) opens the panel.
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		local station = prompt.Parent
		if
			player == Players.LocalPlayer
			and station
			and station:GetAttribute("StationId") == "TutorialPortal"
		then
			requestRemote:FireServer() -- refresh in case the first snapshot was lost
			open()
		end
	end)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= "Tutorial" then
			panel.Visible = false
		end
	end)

	updatedRemote.OnClientEvent:Connect(function(incoming: any)
		if type(incoming) ~= "table" or type(incoming.steps) ~= "table" then
			return
		end
		payload = incoming :: TutorialMath.Payload
		refresh()
	end)

	-- First-time hints (once per visit, only while the guide is active).
	local shown: { [string]: boolean } = {}
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or not active() then
			return
		end
		for _, hint in TutorialConfig.Hints do
			if not shown[hint.Id] and input.KeyCode.Name == hint.Key then
				shown[hint.Id] = true
				showHint(hint.Text)
				return
			end
		end
	end)

	requestRemote:FireServer()
end

return TutorialUI
