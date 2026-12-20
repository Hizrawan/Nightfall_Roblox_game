--!strict
-- ReportUI (L10, GDD Phase 2 Bab 12): the "Lapor" button and a small panel to report a player in this server.
-- Pick a player, pick a category (cheating, griefing, inappropriate name), press Send. Display and requests only:
-- the server checks everything (target in the server, limits, duplicates) and a report never punishes anybody by itself.
-- No free text: nothing to type, nothing to filter.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ModerationConfig = require(ReplicatedStorage.Shared.ModerationConfig)
local ModerationMath = require(ReplicatedStorage.Shared.ModerationMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Locale = require(ReplicatedStorage.Shared.Locale)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local COLOR_OFF = UIKit.COLOR_OFF
local COLOR_OK = UIKit.COLOR_SUCCESS

local MESSAGES: { [string]: string } = {
	RateLimited = "Terlalu cepat, coba lagi sebentar.",
	Disabled = "Fitur lapor sedang dimatikan.",
	BadTarget = "Pemain tidak valid.",
	Self = "Kamu tidak bisa melaporkan dirimu sendiri.",
	BadCategory = "Kategori tidak valid.",
	NotInServer = "Pemain itu sudah tidak ada di server ini.",
	Cooldown = "Tunggu sebentar sebelum melapor lagi.",
	LimitReached = "Batas laporan untuk sesi ini sudah tercapai.",
	Duplicate = "Kamu sudah melaporkan pemain ini untuk alasan yang sama.",
}

local ReportUI = {}

function ReportUI.Start()
	local reportRemote = Remotes.get("ReportPlayer")
	local resultRemote = Remotes.get("ReportResult")
	local localPlayer = Players.LocalPlayer

	local gui = UIKit.make("ScreenGui", {
		Name = "ReportUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9,
	}, localPlayer:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)

	local toggle = UIKit.menuButton(gui, Locale.get("menu.report"), "right", 0, 1)
	toggle.ZIndex = 10

	local closePanel: () -> () = function() end
	local panel = UIKit.stationPanel(gui, {
		Name = "Panel",
		Width = 0.48,
		Height = 0.84,
		MaxW = 600,
		MaxH = 700,
		MinW = 300,
		MinH = 320,
		OnClose = function()
			closePanel()
		end,
	})
	closePanel = function()
		panel.Visible = false
	end
	UIKit.flourishTitle(panel, "LAPOR", {
		Position = UDim2.fromOffset(36, 2),
		Size = UDim2.new(1, -72, 0, 32),
	})
	local list = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(4, 40),
		Size = UDim2.new(1, -8, 1, -46),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 6,
	}, panel)
	UIKit.make(
		"UIListLayout",
		{ Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder },
		list
	)

	local selectedId: number? = nil
	local selectedCategory: string? = nil
	local status = ""
	local statusColor = UIKit.COLOR_MUTED
	local sending = false

	local function button(text: string, color: Color3, order: number, onClick: () -> ()): any
		local b = UIKit.make("TextButton", {
			Size = UDim2.new(1, 0, 0, UIKit.touchHeight(38, gui)),
			BackgroundColor3 = color,
			TextColor3 = if color == UIKit.COLOR_ACCENT
				then UIKit.COLOR_TEXT_DARK
				elseif color == COLOR_OFF then UIKit.COLOR_MUTED
				else UIKit.COLOR_TEXT,
			BorderSizePixel = 0,
			TextSize = 15,
			Font = UIKit.FONT_STRONG,
			Text = text,
			LayoutOrder = order,
			AutoButtonColor = false,
		}, list)
		UIKit.corner(b, UIKit.RADIUS_PILL)
		UIKit.stroke(b, UIKit.COLOR_TRIM, 1, 0.5)
		b.Activated:Connect(onClick)
		return b
	end

	local render: () -> ()
	function render()
		for _, child in list:GetChildren() do
			if
				not child:IsA("UIListLayout")
				and not child:IsA("UIPadding")
				and not child:IsA("UICorner")
				and not child:IsA("UIStroke")
			then
				child:Destroy()
			end
		end
		local order = 0
		local function nextOrder(): number
			order += 1
			return order
		end
		local note = UIKit.makeLabel(
			"Laporan dicatat untuk ditinjau admin. Laporan palsu bisa membuatmu dibatasi.",
			panel,
			{
				Size = UDim2.new(1, 0, 0, 40),
				TextWrapped = true,
				TextColor3 = UIKit.COLOR_MUTED,
				LayoutOrder = nextOrder(),
			}
		)
		note.TextScaled = false
		note.TextSize = 14

		UIKit.makeLabel("1. Pilih pemain", list, {
			Size = UDim2.new(1, 0, 0, 22),
			Font = UIKit.FONT_TITLE,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			LayoutOrder = nextOrder(),
		})
		local others = 0
		local stillHere = false
		for _, player in Players:GetPlayers() do
			if player ~= localPlayer then
				others += 1
				if player.UserId == selectedId then
					stillHere = true
				end
				local userId = player.UserId
				button(
					player.DisplayName,
					if userId == selectedId then UIKit.COLOR_ACCENT else UIKit.COLOR_CARD,
					nextOrder(),
					function()
						selectedId = userId
						status = ""
						render()
					end
				)
			end
		end
		if not stillHere then
			selectedId = nil
		end
		if others == 0 then
			UIKit.makeLabel("Tidak ada pemain lain di server ini.", list, {
				Size = UDim2.new(1, 0, 0, 22),
				TextColor3 = UIKit.COLOR_MUTED,
				LayoutOrder = nextOrder(),
			})
		end

		UIKit.makeLabel("2. Pilih kategori", list, {
			Size = UDim2.new(1, 0, 0, 22),
			Font = UIKit.FONT_TITLE,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			LayoutOrder = nextOrder(),
		})
		for _, category in ModerationConfig.ReportCategories do
			local id = category.Id
			button(
				category.Label,
				if id == selectedCategory then UIKit.COLOR_ACCENT else UIKit.COLOR_CARD,
				nextOrder(),
				function()
					selectedCategory = id
					status = ""
					render()
				end
			)
		end

		local ready = selectedId ~= nil and selectedCategory ~= nil and not sending
		local send = button(
			if sending then "Mengirim..." else "Kirim laporan",
			if ready then UIKit.COLOR_DANGER else COLOR_OFF,
			nextOrder(),
			function()
				local target, category = selectedId, selectedCategory
				if target == nil or category == nil or sending then
					return
				end
				sending = true
				status = "Mengirim..."
				statusColor = UIKit.COLOR_MUTED
				reportRemote:FireServer(target, category)
				render()
			end
		)
		send.Active = ready

		local label = UIKit.makeLabel(status, list, {
			Size = UDim2.new(1, 0, 0, 40),
			TextWrapped = true,
			TextColor3 = statusColor,
			LayoutOrder = nextOrder(),
		})
		label.TextScaled = false
		label.TextSize = 15

		button("Tutup", COLOR_OFF, nextOrder(), function()
			panel.Visible = false
		end)
	end

	toggle.Activated:Connect(function()
		if panel.Visible then
			panel.Visible = false
		else
			status = ""
			render()
			panel.Visible = true
			UIState.set("panel", "Report")
		end
	end)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" and value ~= "Report" then
			panel.Visible = false
		end
	end)
	local function refreshIfOpen()
		if panel.Visible then
			render()
		end
	end
	Players.PlayerAdded:Connect(refreshIfOpen)
	Players.PlayerRemoving:Connect(function()
		task.defer(refreshIfOpen)
	end)

	resultRemote.OnClientEvent:Connect(function(payload: any)
		if type(payload) ~= "table" then
			return
		end
		local result = payload :: ModerationMath.ReportResultPayload
		sending = false
		if result.ok then
			status = "Laporan terkirim. Terima kasih."
			statusColor = COLOR_OK
			selectedCategory = nil
		else
			status = MESSAGES[result.reason or ""] or "Laporan tidak dapat dikirim."
			statusColor = UIKit.COLOR_DANGER
		end
		refreshIfOpen()
	end)
end

return ReportUI
