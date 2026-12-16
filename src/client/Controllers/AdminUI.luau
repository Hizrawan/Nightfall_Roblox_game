--!strict
-- AdminUI (L10, GDD Phase 2 Bab 12): the admin panel. It does NOT exist until the server sends AdminState, and the server
-- only sends it to accounts in its admin list, so a normal player has no panel, no button and nothing to find. The server
-- checks every action again: this file only collects choices and shows answers.
-- Choices are codes from the lists the server sent (reason, duration), never typed text. Destructive buttons take two taps.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ModerationConfig = require(ReplicatedStorage.Shared.ModerationConfig)
local ModerationMath = require(ReplicatedStorage.Shared.ModerationMath)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local COLOR_OFF = Color3.fromRGB(90, 96, 110)
local COLOR_OK = Color3.fromRGB(70, 170, 110)
local COLOR_NOTICE = Color3.fromRGB(240, 190, 80)
local CONFIRM_SECONDS = 4

local MESSAGES: { [string]: string } = {
	Disabled = "Moderasi dimatikan di GameConfig.",
	BadTarget = "UserId tidak valid.",
	Self = "Tidak bisa menarget dirimu sendiri.",
	TargetIsAdmin = "Admin dilindungi.",
	BadReason = "Alasan tidak valid.",
	BadDuration = "Durasi tidak valid.",
	BadCurrency = "Mata uang tidak valid.",
	BadAmount = "Jumlah harus bilangan bulat 1 sampai batas.",
	BadKind = "Log tidak dikenal.",
	NotInServer = "Pemain tidak ada di server ini.",
	Busy = "Masih memproses aksi lain untuk akun ini.",
	Failed = "Gagal (lihat output server).",
	StoreDown = "DataStore tidak bisa dijangkau.",
	NotLoaded = "Daftar belum termuat, coba lagi.",
	StaticList = "Ada di daftar GameConfig: ubah lewat kode.",
	Unavailable = "Data pemain belum termuat.",
	NothingToRevoke = "Saldo Coins sudah 0.",
	Duplicate = "Sudah diproses.",
}

local AdminUI = {}

function AdminUI.Start()
	local stateRemote = Remotes.get("AdminState")
	local requestRemote = Remotes.get("RequestAdmin")
	local resultRemote = Remotes.get("AdminResult")
	local logDataRemote = Remotes.get("AdminLogData")
	local logRequestRemote = Remotes.get("AdminLogRequest")
	local kickRemote = Remotes.get("AdminKick")
	local banRemote = Remotes.get("AdminBan")
	local unbanRemote = Remotes.get("AdminUnban")
	local leaderboardRemote = Remotes.get("AdminLeaderboard")
	local grantRemote = Remotes.get("AdminGrant")
	local revokeRemote = Remotes.get("AdminRevoke")

	local built = false
	local setStatus: (string, Color3) -> ()
	local showLog: (ModerationMath.LogPayload) -> ()

	local function build(state: ModerationMath.AdminStatePayload)
		built = true
		local gui = UIKit.make(
			"ScreenGui",
			{ Name = "AdminUI", ResetOnSpawn = false },
			Players.LocalPlayer:WaitForChild("PlayerGui")
		)
		UIKit.applyScale(gui)

		local toggle = UIKit.make("TextButton", {
			Position = UDim2.fromOffset(892, 100),
			Size = UDim2.fromOffset(100, UIKit.touchHeight(44, gui)),
			BackgroundColor3 = COLOR_NOTICE,
			TextColor3 = Color3.fromRGB(30, 30, 30),
			TextSize = 16,
			Font = Enum.Font.GothamBold,
			Text = "Admin",
		}, gui)

		local panel = UIKit.make("ScrollingFrame", {
			Position = UDim2.fromOffset(12, 160),
			Size = UDim2.fromOffset(400, 520),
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

		local order = 0
		local function nextOrder(): number
			order += 1
			return order
		end
		local function label(text: string, height: number, bold: boolean?): any
			local l = UIKit.makeLabel(text, panel, {
				Size = UDim2.new(1, 0, 0, height),
				Font = if bold then Enum.Font.GothamBold else Enum.Font.Gotham,
				TextWrapped = true,
				LayoutOrder = nextOrder(),
			})
			return l
		end
		local function box(placeholder: string): any
			return UIKit.make("TextBox", {
				Size = UDim2.new(1, 0, 0, UIKit.touchHeight(34, gui)),
				BackgroundColor3 = UIKit.COLOR_CARD,
				TextColor3 = UIKit.COLOR_TEXT,
				PlaceholderText = placeholder,
				PlaceholderColor3 = UIKit.COLOR_MUTED,
				Text = "",
				ClearTextOnFocus = false,
				TextSize = 15,
				Font = Enum.Font.Gotham,
				LayoutOrder = nextOrder(),
			}, panel)
		end
		local function button(text: string, color: Color3, onClick: () -> ()): any
			local b = UIKit.make("TextButton", {
				Size = UDim2.new(1, 0, 0, UIKit.touchHeight(36, gui)),
				BackgroundColor3 = color,
				TextColor3 = UIKit.COLOR_TEXT,
				TextSize = 15,
				Font = Enum.Font.GothamMedium,
				Text = text,
				LayoutOrder = nextOrder(),
			}, panel)
			b.Activated:Connect(onClick)
			return b
		end
		-- Two taps: the first arms the button for a few seconds, the second one fires.
		local armToken = 0
		local function confirmButton(text: string, onConfirm: () -> ()): any
			local b: any
			b = button(text, UIKit.COLOR_DANGER, function()
				if b.Text == text then
					b.Text = "Yakin? Ketuk lagi"
					armToken += 1
					local token = armToken
					task.delay(CONFIRM_SECONDS, function()
						if token == armToken and b.Parent then
							b.Text = text
						end
					end)
				else
					b.Text = text
					armToken += 1
					onConfirm()
				end
			end)
			return b
		end

		label("Panel admin", 26, true)

		-- target
		local targetBox = box("UserId target (atau ketuk pemain di bawah)")
		local playersFrame = UIKit.make("Frame", {
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			LayoutOrder = nextOrder(),
		}, panel)
		UIKit.make("UIListLayout", { Padding = UDim.new(0, 4) }, playersFrame)
		local function refreshPlayers()
			for _, child in playersFrame:GetChildren() do
				if child:IsA("TextButton") then
					child:Destroy()
				end
			end
			for _, player in Players:GetPlayers() do
				local userId = player.UserId
				local b = UIKit.make("TextButton", {
					Size = UDim2.new(1, 0, 0, UIKit.touchHeight(28, gui)),
					BackgroundColor3 = UIKit.COLOR_CARD,
					TextColor3 = UIKit.COLOR_TEXT,
					TextSize = 14,
					Font = Enum.Font.Gotham,
					Text = `{player.Name} ({userId})`,
				}, playersFrame)
				b.Activated:Connect(function()
					targetBox.Text = tostring(userId)
				end)
			end
		end
		refreshPlayers()
		Players.PlayerAdded:Connect(refreshPlayers)
		Players.PlayerRemoving:Connect(function()
			task.defer(refreshPlayers)
		end)

		-- reason and duration (cycled, never typed)
		local reasonIndex, durationIndex = 1, 1
		local reasonButton: any
		local durationButton: any
		local function refreshChoices()
			reasonButton.Text = `Alasan: {state.reasons[reasonIndex].label}`
			durationButton.Text = `Durasi ban: {state.durations[durationIndex].label}`
		end
		reasonButton = button("", UIKit.COLOR_CARD, function()
			reasonIndex = reasonIndex % #state.reasons + 1
			refreshChoices()
		end)
		durationButton = button("", UIKit.COLOR_CARD, function()
			durationIndex = durationIndex % #state.durations + 1
			refreshChoices()
		end)
		refreshChoices()

		local function targetId(): number?
			local id = tonumber(targetBox.Text)
			if id == nil or not ModerationMath.IsUserId(id) then
				setStatus("Isi UserId target dulu.", UIKit.COLOR_DANGER)
				return nil
			end
			return id
		end

		confirmButton("Kick", function()
			local id = targetId()
			if id then
				kickRemote:FireServer(id, state.reasons[reasonIndex].id)
			end
		end)
		confirmButton("Ban", function()
			local id = targetId()
			if id then
				banRemote:FireServer(
					id,
					state.reasons[reasonIndex].id,
					state.durations[durationIndex].id
				)
			end
		end)
		confirmButton("Cabut ban (Unban)", function()
			local id = targetId()
			if id then
				unbanRemote:FireServer(id)
			end
		end)
		confirmButton("Keluarkan dari semua papan", function()
			local id = targetId()
			if id then
				leaderboardRemote:FireServer(id, true)
			end
		end)
		button("Kembalikan ke papan", UIKit.COLOR_CARD, function()
			local id = targetId()
			if id then
				leaderboardRemote:FireServer(id, false)
			end
		end)

		-- rewards
		local amountBox = box(`Jumlah (1 sampai {state.maxGrant})`)
		local function amount(): number?
			local value = tonumber(amountBox.Text)
			if value == nil or not ModerationMath.IsAmount(value, state.maxGrant) then
				setStatus("Jumlah harus bilangan bulat 1 sampai batas.", UIKit.COLOR_DANGER)
				return nil
			end
			return value
		end
		button("Beri Coins", UIKit.COLOR_CARD, function()
			local id, value = targetId(), amount()
			if id and value then
				grantRemote:FireServer(id, "Coins", value)
			end
		end)
		button("Beri XP", UIKit.COLOR_CARD, function()
			local id, value = targetId(), amount()
			if id and value then
				grantRemote:FireServer(id, "Xp", value)
			end
		end)
		confirmButton("Cabut Coins", function()
			local id, value = targetId(), amount()
			if id and value then
				revokeRemote:FireServer(id, value)
			end
		end)

		-- status
		local statusLabel = label("", 44)
		statusLabel.TextScaled = false
		statusLabel.TextSize = 15
		statusLabel.TextColor3 = UIKit.COLOR_MUTED
		function setStatus(text: string, color: Color3)
			statusLabel.Text = text
			statusLabel.TextColor3 = color
		end

		-- logs
		label("Log", 22, true)
		for _, kind in ModerationConfig.LogKinds do
			button(`Lihat: {kind}`, UIKit.COLOR_ACCENT, function()
				logRequestRemote:FireServer(kind)
				setStatus(`Memuat {kind}...`, UIKit.COLOR_MUTED)
			end)
		end
		local logLabel = label("", 24)
		logLabel.AutomaticSize = Enum.AutomaticSize.Y
		logLabel.TextScaled = false
		logLabel.TextSize = 13
		logLabel.TextYAlignment = Enum.TextYAlignment.Top
		logLabel.TextColor3 = UIKit.COLOR_TEXT
		function showLog(payload: ModerationMath.LogPayload)
			local lines = payload.rows
			local header = `[{payload.kind}]`
				.. (if payload.partial then " (hanya data yang tersedia di server ini)" else "")
			logLabel.Text = if #lines > 0
				then header .. "\n" .. table.concat(lines, "\n")
				else header .. "\n(kosong)"
			setStatus("Log dimuat.", COLOR_OK)
		end

		button("Tutup", COLOR_OFF, function()
			panel.Visible = false
		end)

		toggle.Activated:Connect(function()
			if panel.Visible then
				panel.Visible = false
			else
				panel.Visible = true
				UIState.set("panel", "Admin")
			end
		end)
		UIState.Changed:Connect(function(key: string, value: any)
			if key == "panel" and value ~= "Admin" then
				panel.Visible = false
			end
		end)
	end

	stateRemote.OnClientEvent:Connect(function(payload: any)
		if built or type(payload) ~= "table" or payload.isAdmin ~= true then
			return
		end
		if type(payload.reasons) ~= "table" or type(payload.durations) ~= "table" then
			return
		end
		if #payload.reasons == 0 or #payload.durations == 0 then
			return
		end
		build(payload :: ModerationMath.AdminStatePayload)
	end)

	resultRemote.OnClientEvent:Connect(function(payload: any)
		if not built or type(payload) ~= "table" then
			return
		end
		local result = payload :: ModerationMath.AdminResultPayload
		if result.action == "Notice" then
			setStatus(`! {result.detail or ""}`, COLOR_NOTICE)
		elseif result.ok then
			setStatus(`{result.action}: {result.detail or "berhasil"}`, COLOR_OK)
		else
			local text = MESSAGES[result.reason or ""] or result.reason or "ditolak"
			setStatus(`{result.action}: {text}`, UIKit.COLOR_DANGER)
		end
	end)

	logDataRemote.OnClientEvent:Connect(function(payload: any)
		if built and type(payload) == "table" and type(payload.rows) == "table" then
			showLog(payload :: ModerationMath.LogPayload)
		end
	end)

	requestRemote:FireServer() -- an admin gets AdminState; anybody else gets nothing
end

return AdminUI
