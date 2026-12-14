--!strict
-- LockerUI (L7, GDD Phase 2 Bab 8.3): the Locker panel. One tab per category (skin, nametag, effect, emote); every
-- catalog item is listed, owned ones can be equipped / removed, locked ones show how to get them. Opened by the
-- "Locker" button or the lobby Locker station prompt (StationId "Locker"). Display and requests only: the server
-- decides ownership, slots and that loadout edits happen in the lobby (it answers on LoadoutResult), and the new
-- look appears on the character right away because the server applies it.

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local CosmeticController = require(script.Parent.CosmeticController)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local PANEL = "Locker"
local COLOR_OFF = Color3.fromRGB(60, 66, 80)
local COLOR_EQUIPPED = Color3.fromRGB(46, 110, 80)
local RARITY_COLORS: { [string]: Color3 } = {
	Common = Color3.fromRGB(200, 205, 215),
	Rare = Color3.fromRGB(110, 170, 240),
	Epic = Color3.fromRGB(200, 140, 240),
}
local RARITY_ORDER: { [string]: number } = { Common = 1, Rare = 2, Epic = 3 }
local TAB_NAMES: { [string]: string } = {
	Skin = "Skin",
	Nametag = "Gelar",
	Effect = "Efek",
	Emote = "Emote",
}
local SLOT_OF: { [string]: string } = {
	Skin = "Skin",
	Nametag = "Nametag",
	Effect = "Effect",
	Emote = "Emote",
}
local REASONS: { [string]: string } = {
	NotInLobby = "Loadout hanya bisa diubah di lobby.",
	NotOwned = "Item ini belum kamu miliki.",
	Full = `Slot emote penuh ({CosmeticConfig.MaxEmotes}), lepas satu dulu.`,
	Duplicate = "Emote itu sudah terpasang.",
	Unavailable = "Data kosmetik belum tersedia, coba lagi sebentar.",
}

local LockerUI = {}

function LockerUI.Start()
	local localPlayer = Players.LocalPlayer
	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "LockerUI", ResetOnSpawn = false },
		localPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)

	local toggle = UIKit.make("TextButton", {
		Position = UDim2.fromOffset(396, 100),
		Size = UDim2.fromOffset(120, UIKit.touchHeight(44, gui)),
		BackgroundColor3 = UIKit.COLOR_ACCENT,
		TextColor3 = UIKit.COLOR_TEXT,
		TextSize = 16,
		Font = Enum.Font.GothamMedium,
		Text = "Locker",
	}, gui)

	local panel = UIKit.make("Frame", {
		Position = UDim2.fromOffset(12, 160),
		Size = UDim2.fromOffset(400, 460),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		Visible = false,
	}, gui)

	local tabHeight = UIKit.touchHeight(40, gui)
	local tabs = UIKit.make("Frame", {
		Position = UDim2.fromOffset(6, 6),
		Size = UDim2.new(1, -12, 0, tabHeight),
		BackgroundTransparency = 1,
	}, panel)
	UIKit.make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, tabs)

	local hint = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(10, tabHeight + 12),
		Size = UDim2.new(1, -20, 0, 18),
		TextColor3 = UIKit.COLOR_MUTED,
	})
	local list = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(6, tabHeight + 36),
		Size = UDim2.new(1, -12, 1, -(tabHeight + 36 + 34)),
		BackgroundTransparency = 1,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
	}, panel)
	UIKit.make(
		"UIListLayout",
		{ Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder },
		list
	)
	local footer = UIKit.makeLabel("", panel, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 10, 1, -8),
		Size = UDim2.new(1, -20, 0, 20),
		TextColor3 = UIKit.COLOR_MUTED,
	})

	local selected: string = "Skin"
	local tabButtons: { [string]: any } = {}
	local message = "" -- last answer from the server, cleared when the tab changes

	local function equippedIn(loadout: any, category: string, itemId: string): number?
		if category == "Emote" then
			return table.find(loadout.emotes, itemId)
		end
		local field = if category == "Skin"
			then loadout.skin
			elseif category == "Nametag" then loadout.nametag
			else loadout.effect
		return if field == itemId then 1 else nil
	end

	local function render()
		for id, button in tabButtons do
			button.BackgroundColor3 = if id == selected then UIKit.COLOR_ACCENT else COLOR_OFF
		end
		for _, child in list:GetChildren() do
			if child:IsA("Frame") then
				child:Destroy()
			end
		end
		local payload = CosmeticController.Get()
		local cosmetics = if payload and payload.available then payload.cosmetics else nil
		if not cosmetics then
			hint.Text = ""
			footer.Text = if payload == nil
				then "Memuat..."
				else "Kosmetik belum tersedia kali ini."
			return
		end
		if selected == "Emote" then
			hint.Text =
				`Emote terpasang: {#cosmetics.loadout.emotes}/{CosmeticConfig.MaxEmotes} (tombol Z, X, Y)`
		else
			hint.Text = "Satu item per kategori. Hanya tampilan, tidak mengubah kekuatan."
		end
		local items: { CosmeticConfig.Item } = {}
		for _, item in CosmeticConfig.Items do
			if item.Category == selected then
				table.insert(items, item)
			end
		end
		table.sort(items, function(a, b)
			local ownedA = CosmeticController.Owns(a.Id)
			local ownedB = CosmeticController.Owns(b.Id)
			if ownedA ~= ownedB then
				return ownedA
			end
			if a.Rarity ~= b.Rarity then
				return RARITY_ORDER[a.Rarity] < RARITY_ORDER[b.Rarity]
			end
			return a.Name < b.Name
		end)
		local rowHeight = UIKit.touchHeight(48, gui)
		for order, item in items do
			local owned = CosmeticController.Owns(item.Id)
			local equippedAt = equippedIn(cosmetics.loadout, item.Category, item.Id)
			local row = UIKit.make("Frame", {
				Size = UDim2.new(1, -8, 0, rowHeight),
				BackgroundColor3 = if equippedAt then COLOR_EQUIPPED else COLOR_OFF,
				BackgroundTransparency = if owned then 0.2 else 0.65,
				LayoutOrder = order,
			}, list)
			UIKit.makeLabel(item.Name, row, {
				Position = UDim2.fromOffset(8, 4),
				Size = UDim2.new(1, -112, 0, 22),
				Font = Enum.Font.GothamBold,
				TextColor3 = RARITY_COLORS[item.Rarity],
			})
			UIKit.makeLabel(
				if equippedAt then "Dipakai" elseif owned then "Dimiliki" else item.Hint,
				row,
				{
					Position = UDim2.fromOffset(8, 26),
					Size = UDim2.new(1, -112, 0, 18),
					TextColor3 = if owned then UIKit.COLOR_TEXT else UIKit.COLOR_MUTED,
				}
			)
			if owned then
				local button = UIKit.make("TextButton", {
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, -6, 0.5, 0),
					Size = UDim2.fromOffset(92, rowHeight - 10),
					BackgroundColor3 = if equippedAt
						then UIKit.COLOR_DANGER
						else UIKit.COLOR_ACCENT,
					TextColor3 = UIKit.COLOR_TEXT,
					TextSize = 14,
					Font = Enum.Font.GothamMedium,
					Text = if equippedAt then "Lepas" else "Pakai",
				}, row)
				button.Activated:Connect(function()
					local slot = SLOT_OF[item.Category]
					if equippedAt then
						if item.Category == "Emote" then
							CosmeticController.SetLoadout(slot, nil, equippedAt)
						else
							CosmeticController.SetLoadout(slot, nil, nil)
						end
					else
						CosmeticController.SetLoadout(slot, item.Id, nil)
					end
				end)
			end
		end
		if message ~= "" then
			footer.Text = message
		elseif PhaseController.GetSessionState() ~= "Lobby" then
			footer.Text = "Sesi berjalan: loadout hanya bisa diubah di lobby."
		else
			footer.Text = ""
		end
	end

	for index, category in CosmeticConfig.Categories do
		local button = UIKit.make("TextButton", {
			Size = UDim2.new(0.25, -3, 1, 0),
			BackgroundColor3 = COLOR_OFF,
			TextColor3 = UIKit.COLOR_TEXT,
			TextSize = 14,
			Font = Enum.Font.GothamMedium,
			Text = TAB_NAMES[category],
			LayoutOrder = index,
		}, tabs)
		tabButtons[category] = button
		button.Activated:Connect(function()
			selected = category
			message = ""
			render()
		end)
	end

	local function open()
		panel.Visible = true
		UIState.set("panel", PANEL)
		message = ""
		render()
	end
	toggle.Activated:Connect(function()
		if panel.Visible then
			panel.Visible = false
		else
			open()
		end
	end)
	ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
		local station = prompt.Parent
		if player == localPlayer and station and station:GetAttribute("StationId") == "Locker" then
			open()
		end
	end)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= PANEL then
			panel.Visible = false
		end
	end)
	CosmeticController.Changed:Connect(function()
		if panel.Visible then
			render()
		end
	end)
	CosmeticController.Result:Connect(function(result: any)
		message = if result.ok == true
			then ""
			else (REASONS[tostring(result.reason)] or "Tidak bisa mengubah loadout.")
		if panel.Visible then
			render()
		end
	end)
end

return LockerUI
