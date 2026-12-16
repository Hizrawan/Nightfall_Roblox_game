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
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local COLOR_OFF = Color3.fromRGB(90, 96, 110)
local COLOR_OK = Color3.fromRGB(70, 170, 110)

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

	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "ReportUI", ResetOnSpawn = false },
		localPlayer:WaitForChild("PlayerGui")
	)
	UIKit.applyScale(gui)

	local toggle = UIKit.make("TextButton", {
		Position = UDim2.fromOffset(780, 100),
		Size = UDim2.fromOffset(100, UIKit.touchHeight(44, gui)),
		BackgroundColor3 = UIKit.COLOR_DANGER,
		TextColor3 = UIKit.COLOR_TEXT,
		TextSize = 16,
		Font = Enum.Font.GothamMedium,
		Text = "Lapor",
	}, gui)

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

	local selectedId: number? = nil
	local selectedCategory: string? = nil
	local status = ""
	local statusColor = UIKit.COLOR_MUTED
	local sending = false

	local function button(text: string, color: Color3, order: number, onClick: () -> ()): any
		local b = UIKit.make("TextButton", {
			Size = UDim2.new(1, 0, 0, UIKit.touchHeight(38, gui)),
			BackgroundColor3 = color,
			TextColor3 = UIKit.COLOR_TEXT,
			TextSize = 15,
			Font = Enum.Font.GothamMedium,
			Text = text,
			LayoutOrder = order,
		}, panel)
		b.Activated:Connect(onClick)
		return b
	end

	local render: () -> ()
	function render()
		for _, child in panel:GetChildren() do
			if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
				child:Destroy()
			end
		end
		local order = 0
		local function nextOrder(): number
			order += 1
			return order
		end
		UIKit.makeLabel("Laporkan pemain", panel, {
			Size = UDim2.new(1, 0, 0, 26),
			Font = Enum.Font.GothamBold,
			LayoutOrder = nextOrder(),
		})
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

		UIKit.makeLabel("1. Pilih pemain", panel, {
			Size = UDim2.new(1, 0, 0, 22),
			Font = Enum.Font.GothamBold,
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
			UIKit.makeLabel("Tidak ada pemain lain di server ini.", panel, {
				Size = UDim2.new(1, 0, 0, 22),
				TextColor3 = UIKit.COLOR_MUTED,
				LayoutOrder = nextOrder(),
			})
		end

		UIKit.makeLabel("2. Pilih kategori", panel, {
			Size = UDim2.new(1, 0, 0, 22),
			Font = Enum.Font.GothamBold,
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

		local label = UIKit.makeLabel(status, panel, {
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
