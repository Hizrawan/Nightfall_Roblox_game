--!strict
-- DeathScreenUI (M17, GDD 16 "Death screen"): cause of death and the respawn countdown. The
-- Join / Reject choice after a PvP defeat is RecruitmentUI's panel; this one sits above it.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local UIKit = require(script.Parent.UIKit)

local DeathScreenUI = {}

function DeathScreenUI.Start()
	local remote = Remotes.get("DeathInfo")
	local me = Players.LocalPlayer
	local respawnAt = 0

	local gui = UIKit.make("ScreenGui", {
		Name = "DeathScreenUI",
		ResetOnSpawn = false,
		DisplayOrder = 20,
		IgnoreGuiInset = true,
	}, me:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)

	-- Dim, non-interactive vignette plus a text panel: death is never shown by colour alone.
	local dim = UIKit.make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = UIKit.COLOR_BACKDROP,
		BackgroundTransparency = 0.65,
		BorderSizePixel = 0,
		Active = false,
		Visible = false,
	}, gui)
	local panel = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 96),
		Size = UDim2.fromOffset(380, 96),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.corner(panel, UIKit.RADIUS_LG)
	UIKit.stroke(panel)
	local title = UIKit.makeLabel(Locale.get("death.title"), panel, {
		Position = UDim2.fromOffset(16, 8),
		Size = UDim2.new(1, -32, 0, 30),
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_DANGER,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local cause = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(16, 40),
		Size = UDim2.new(1, -32, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local countdown = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(16, 64),
		Size = UDim2.new(1, -32, 0, 22),
		Font = UIKit.FONT_TITLE,
		TextColor3 = UIKit.COLOR_TEXT,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	title.Text = Locale.get("death.title")

	local function hide()
		dim.Visible = false
		panel.Visible = false
	end

	remote.OnClientEvent:Connect(function(payload: Types.DeathInfoPayload)
		respawnAt = payload.respawnAt
		local key = "death.cause." .. payload.cause
		if payload.cause == "Player" then
			cause.Text = Locale.format(key, payload.killerName or "?")
		else
			cause.Text = Locale.get(key)
		end
		dim.Visible = true
		panel.Visible = true
	end)

	-- A new character means the player is back: close the screen.
	me.CharacterAdded:Connect(hide)

	while true do
		task.wait(0.2)
		if panel.Visible then
			local left = math.ceil(respawnAt - workspace:GetServerTimeNow())
			countdown.Text = if left > 0
				then Locale.format("death.respawn", left)
				else Locale.get("death.respawning")
		end
	end
end

return DeathScreenUI
