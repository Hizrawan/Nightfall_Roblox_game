--!strict
-- ClassUI (L12): the lobby class panel, opened by the "Class" button or the Class station. One card per class:
-- what each level gives, then select / unlock / upgrade. Buying with Coins needs a second tap.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ClassConfig = require(ReplicatedStorage.Shared.ClassConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local ClassController = require(script.Parent.ClassController)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)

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
	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "ClassUI", ResetOnSpawn = false },
		localPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)
	local height = UIKit.touchHeight(44, gui)

	local function button(text: string, props: { [string]: any }, parent: Instance): any
		local created = UIKit.make("TextButton", {
			BackgroundColor3 = UIKit.COLOR_ACCENT,
			TextColor3 = UIKit.COLOR_TEXT_DARK,
			TextSize = 15,
			Font = Enum.Font.GothamMedium,
			Text = text,
		}, parent)
		for key, value in props do
			created[key] = value
		end
		return created
	end

	local toggle = UIKit.menuButton(gui, Locale.get("menu.class"), "right", 0, 3)
	local panel = UIKit.make("Frame", {
		Position = UDim2.fromOffset(12, 160),
		Size = UDim2.fromOffset(460, 480),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		Visible = false,
	}, gui)
	UIKit.panelChrome(panel)
	local header = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(10, 6),
		Size = UDim2.new(1, -20 - height, 0, height),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
	})
	local close = button("X", {
		Position = UDim2.new(1, -height - 6, 0, 6),
		Size = UDim2.fromOffset(height, height),
		BackgroundColor3 = UIKit.COLOR_CARD,
		TextColor3 = UIKit.COLOR_TEXT,
	}, panel)
	UIKit.corner(close, UIKit.RADIUS_SM)
	UIKit.stroke(close, nil, UIKit.STROKE, 0.45)
	UIKit.hover(close)
	local list = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(6, height + 12),
		Size = UDim2.new(1, -12, 1, -(height + 46)),
		BackgroundTransparency = 1,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
	}, panel)
	UIKit.make(
		"UIListLayout",
		{ Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder },
		list
	)
	local footer = UIKit.makeLabel("", panel, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 10, 1, -6),
		Size = UDim2.new(1, -20, 0, 20),
		TextColor3 = UIKit.COLOR_MUTED,
	})

	local confirming = "" -- "<classId>:<level>" waiting for the second tap

	local function render()
		if not panel.Visible then
			return
		end
		local state = ClassController.Get()
		header.Text = `Rank {state.rank}  |  {state.coins} Coins`
		for _, child in list:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		local none = next(state.classes) == nil
		for order, classId in ClassConfig.Order do
			local def = ClassConfig.Classes[classId]
			local owned = state.classes[classId] or 0
			local card = UIKit.make("Frame", {
				LayoutOrder = order,
				Size = UDim2.new(1, -8, 0, 92 + height),
				BackgroundColor3 = UIKit.COLOR_CARD,
			}, list)
			local active = state.activeClass == classId
			UIKit.makeLabel(
				`{def.Name} ({def.Role})  Lv {owned}/{ClassConfig.MaxLevel}{if active
					then "  [aktif]"
					else ""}`,
				card,
				{ Position = UDim2.fromOffset(8, 4), Size = UDim2.new(1, -16, 0, 22) }
			)
			for index, step in def.Levels do
				UIKit.makeLabel(
					`{if index <= owned then "[x]" else "[ ]"} {index}. {step.Text}`,
					card,
					{
						Position = UDim2.fromOffset(8, 8 + index * 20),
						Size = UDim2.new(1, -16, 0, 18),
						TextColor3 = if index <= owned then UIKit.COLOR_TEXT else UIKit.COLOR_MUTED,
					}
				)
			end
			local x = 8
			local function action(text: string, width: number, run: () -> ())
				local made = button(text, {
					Position = UDim2.fromOffset(x, 86),
					Size = UDim2.fromOffset(width, height),
				}, card)
				x += width + 6
				UIKit.hover(
					made,
					UIKit.COLOR_ACCENT,
					UIKit.COLOR_GOLD_BRIGHT,
					UIKit.COLOR_ACCENT_DEEP
				)
				made.Activated:Connect(run)
			end
			if owned > 0 and not active then
				action("Pakai", 90, function()
					ClassController.Select(classId)
				end)
			end
			local target = owned + 1
			local step = def.Levels[target]
			if step then
				local key = `{classId}:{target}`
				local free = target == 1 and none
				if state.rank < step.RequiredRank then
					action(`Perlu rank {step.RequiredRank}`, 150, function() end)
				else
					local label = if confirming == key
						then "Yakin?"
						elseif free then "Ambil gratis"
						else `{if target == 1 then "Buka" else "Upgrade"}: {step.CoinCost} Coins`
					action(label, 170, function()
						if confirming == key then
							confirming = ""
							ClassController.Buy(classId, target, "Coins")
						else
							confirming = key
							render()
						end
					end)
					if not free and step.ProductId > 0 then
						action("Robux", 90, function()
							ClassController.Buy(classId, target, "Robux")
						end)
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
			ClassController.Refresh()
			render()
		end
	end

	toggle.Activated:Connect(function()
		setOpen(not panel.Visible)
	end)
	close.Activated:Connect(function()
		setOpen(false)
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
