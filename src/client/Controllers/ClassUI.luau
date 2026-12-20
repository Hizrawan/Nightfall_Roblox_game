--!strict
-- ClassUI (L12): the lobby class panel as a centered panel, opened by the "Class" button or the
-- Class station. One card per class: what each level gives, then select / unlock / upgrade.
-- Buying with Coins needs a second tap.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ClassConfig = require(ReplicatedStorage.Shared.ClassConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local ClassController = require(script.Parent.ClassController)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local COLOR_ROBUX = Color3.fromRGB(176, 42, 58)
local COLOR_ROBUX_HOVER = Color3.fromRGB(198, 62, 78)

local REASONS: { [string]: string } = {
	NotInLobby = "Class hanya bisa diubah di lobby.",
	NotEnoughCoins = "Coins belum cukup.",
	RankTooLow = "Level rank belum cukup.",
	Unavailable = "Data belum tersedia, coba lagi.",
	Locked = "Class belum dibuka.",
	NotForSale = "Belum dijual dengan Robux.",
	Busy = "Sedang diproses.",
}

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
	local height = UIKit.touchHeight(36, gui)

	local function button(text: string, props: { [string]: any }, parent: Instance): any
		local created = UIKit.make("TextButton", {
			BackgroundColor3 = Color3.new(1, 1, 1),
			TextColor3 = UIKit.COLOR_TEXT_DARK,
			TextSize = 14,
			Font = UIKit.FONT_STRONG,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			Text = text,
		}, parent)
		UIKit.corner(created, UIKit.RADIUS_PILL)
		for key, value in props do
			created[key] = value
		end
		return created
	end

	local toggle = UIKit.menuButton(gui, Locale.get("menu.class"), "right", 0, 3)
	toggle.ZIndex = 10
	local closePanel: () -> () = function() end
	local panel = UIKit.stationPanel(gui, {
		Name = "Panel",
		Width = 0.64,
		Height = 0.88,
		MaxW = 840,
		MaxH = 720,
		MinW = 340,
		MinH = 360,
		OnClose = function()
			closePanel()
		end,
	})

	UIKit.flourishTitle(panel, Locale.get("menu.class"), {
		Position = UDim2.fromOffset(36, 2),
		Size = UDim2.new(1, -72, 0, 32),
	})
	local header = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(8, 38),
		Size = UDim2.new(1, -16, 0, 22),
		TextSize = 13,
		TextColor3 = UIKit.COLOR_MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local list = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(4, 66),
		Size = UDim2.new(1, -8, 1, -98),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 6,
	}, panel)
	UIKit.make(
		"UIListLayout",
		{ Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder },
		list
	)
	UIKit.make("UIPadding", { PaddingTop = UDim.new(0, 4) }, list)
	local footer = UIKit.makeLabel("", panel, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -6),
		Size = UDim2.new(1, -24, 0, 20),
		TextSize = 12,
		TextColor3 = UIKit.COLOR_MUTED,
		TextXAlignment = Enum.TextXAlignment.Center,
	})

	local confirming = "" -- "<classId>:<level>" waiting for the second tap

	local function render()
		if not panel.Visible then
			return
		end
		local state = ClassController.Get()
		header.Text = `Rank {state.rank}  |  {state.coins} Coins`
		for _, child in list:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		local none = next(state.classes) == nil
		for order, classId in ClassConfig.Order do
			local def = ClassConfig.Classes[classId]
			local owned = state.classes[classId] or 0
			local active = state.activeClass == classId
			local card = UIKit.make("Frame", {
				LayoutOrder = order,
				Size = UDim2.new(1, -8, 0, 100 + height),
				BackgroundColor3 = UIKit.COLOR_CARD,
				BorderSizePixel = 0,
			}, list)
			UIKit.corner(card, UIKit.RADIUS_MD)
			UIKit.glassBody(card)
			UIKit.corner(card, UIKit.RADIUS_MD)
			UIKit.stroke(
				card,
				if active then UIKit.COLOR_GOLD else UIKit.COLOR_EDGE,
				if active then 1.5 else 1,
				if active then 0.1 else 0.4
			)
			UIKit.makeLabel(`{def.Name}  ·  {def.Role}`, card, {
				Position = UDim2.fromOffset(12, 6),
				Size = UDim2.new(1, -150, 0, 24),
				Font = UIKit.FONT_TITLE,
				TextSize = 18,
				TextColor3 = if active then UIKit.COLOR_GOLD_BRIGHT else UIKit.COLOR_TEXT,
			})
			UIKit.makeLabel(`Lv {owned}/{ClassConfig.MaxLevel}`, card, {
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -(if active then 86 else 12), 0, 8),
				Size = UDim2.fromOffset(96, 20),
				Font = UIKit.FONT_STRONG,
				TextSize = 12,
				TextColor3 = UIKit.COLOR_GOLD,
				TextXAlignment = Enum.TextXAlignment.Right,
			})
			if active then
				local badge = UIKit.makeLabel("AKTIF", card, {
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.new(1, -10, 0, 7),
					Size = UDim2.fromOffset(68, 22),
					BackgroundColor3 = Color3.new(1, 1, 1),
					BorderSizePixel = 0,
					Font = UIKit.FONT_STRONG,
					TextSize = 11,
					TextColor3 = UIKit.COLOR_TEXT_DARK,
					TextXAlignment = Enum.TextXAlignment.Center,
				})
				UIKit.corner(badge, UIKit.RADIUS_PILL)
				UIKit.goldGradient(badge, 90)
			end
			for index, step in def.Levels do
				UIKit.makeLabel(
					`{if index <= owned then "[x]" else "[ ]"} {index}. {step.Text}`,
					card,
					{
						Position = UDim2.fromOffset(12, 30 + (index - 1) * 18),
						Size = UDim2.new(1, -24, 0, 18),
						TextSize = 13,
						TextColor3 = if index <= owned then UIKit.COLOR_TEXT else UIKit.COLOR_MUTED,
					}
				)
			end
			local x = 12
			local function action(text: string, width: number, run: () -> (), style: string?)
				local made = button(text, {
					Position = UDim2.fromOffset(x, 88),
					Size = UDim2.fromOffset(width, height),
				}, card)
				x += width + 6
				if style == "off" then
					made.BackgroundColor3 = UIKit.COLOR_OFF
					made.TextColor3 = UIKit.COLOR_MUTED
					UIKit.stroke(made, UIKit.COLOR_EDGE, 1, 0.6)
				elseif style == "robux" then
					made.BackgroundColor3 = COLOR_ROBUX
					made.TextColor3 = Color3.new(1, 1, 1)
					UIKit.stroke(made, Color3.new(1, 1, 1), 1, 0.55)
					UIKit.hover(made, COLOR_ROBUX, COLOR_ROBUX_HOVER, COLOR_ROBUX)
				else
					UIKit.goldGradient(made, 90)
					UIKit.stroke(made, UIKit.COLOR_GOLD_BRIGHT, 1.2, 0.15)
					UIKit.hover(
						made,
						UIKit.COLOR_GOLD,
						UIKit.COLOR_GOLD_BRIGHT,
						UIKit.COLOR_GOLD_DEEP
					)
				end
				made.Activated:Connect(run)
			end
			if owned > 0 and not active then
				action("Pakai", 96, function()
					ClassController.Select(classId)
				end)
			end
			local target = owned + 1
			local step = def.Levels[target]
			if step then
				local key = `{classId}:{target}`
				local free = target == 1 and none
				if state.rank < step.RequiredRank then
					action(`Perlu rank {step.RequiredRank}`, 160, function() end, "off")
				else
					local label = if confirming == key
						then "Yakin?"
						elseif free then "Ambil gratis"
						else `{if target == 1 then "Buka" else "Upgrade"}: {step.CoinCost} Coins`
					action(label, 190, function()
						if confirming == key then
							confirming = ""
							ClassController.Buy(classId, target, "Coins")
						else
							confirming = key
							render()
						end
					end)
					if not free and step.ProductId > 0 then
						action("Robux", 96, function()
							ClassController.Buy(classId, target, "Robux")
						end, "robux")
					end
				end
			end
		end
	end

	local function setOpen(open: boolean)
		if open and not PhaseController.IsLobby() then
			return
		end
		panel.Visible = open
		confirming = ""
		footer.Text = if next(ClassController.Get().classes) == nil
			then "Class pertama gratis."
			else "Class terkunci saat sesi dimulai."
		if open then
			UIState.set("panel", "Class")
			ClassController.Refresh()
			render()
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
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= "Class" and panel.Visible then
			setOpen(false)
		end
	end)
	local function updateLobby()
		local inLobby = PhaseController.IsLobby()
		toggle.Visible = inLobby
		if not inLobby and panel.Visible then
			setOpen(false)
		end
	end
	PhaseController.SessionChanged:Connect(updateLobby)
	updateLobby()
	ClassController.Changed:Connect(render)
	ClassController.Result:Connect(function(result: any)
		footer.Text = if result.ok
			then (if result.reason == "Prompted"
				then "Selesaikan pembelian di Roblox."
				else "Berhasil.")
			else REASONS[result.reason] or "Tidak bisa."
	end)
end

return ClassUI
