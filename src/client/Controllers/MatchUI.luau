--!strict
-- MatchUI (docs/DISTRICTS.md): how many teams are left, a line when a team is out, the notice that you are the last team,
-- and the screen a defeated team sees. Display only; the numbers come from MatchService.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local HudKit = require(script.Parent.HudKit)
local PhaseController = require(script.Parent.PhaseController)
local PadInput = require(script.Parent.PadInput)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local MatchUI = {}

function MatchUI.Start()
	local remote = Remotes.get("MatchUpdated")
	local me = Players.LocalPlayer
	local gui = UIKit.make("ScreenGui", {
		Name = "MatchUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 9,
	}, me:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)

	local panel = UIKit.stationPanel(gui, {
		Name = "Defeat",
		Width = 0.6,
		Height = 0.5,
		MaxW = 460,
		MaxH = 250,
		MinH = 220,
	})
	UIKit.makeLabel(Locale.get("match.lost"), panel, {
		Position = UDim2.fromOffset(10, 14),
		Size = UDim2.new(1, -20, 0, 40),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local reason = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(20, 62),
		Size = UDim2.new(1, -40, 0, 88),
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local closeButton = UIKit.primaryButton(panel, Locale.get("summary.close"), function()
		panel.Visible = false
	end, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -14),
		Size = UDim2.fromOffset(180, UIKit.touchHeight(44, gui)),
	})

	PadInput.addPanel({
		frame = panel,
		passive = true,
		close = function()
			panel.Visible = false
		end,
	})
	PadInput.watch(function(pad: boolean)
		closeButton.Text = Locale.get("summary.close")
			.. (if pad then `  ({PadInput.name("Close")})` else "")
	end)
	remote.OnClientEvent:Connect(function(payload: Types.MatchPayload)
		UIState.set("match", payload)
		local defeat = payload.defeat
		if not defeat then
			return
		end
		local text = if workspace:GetAttribute("SoloMode") == true
			then Locale.get("match.out.Solo")
			elseif defeat.reason == "Flag" then Locale.format(
				"match.out.Flag",
				defeat.team,
				defeat.by or "?"
			)
			else Locale.format("match.out.Wiped", defeat.team)
		if table.find(defeat.userIds, me.UserId) then
			reason.Text = text .. "\n" .. Locale.get("match.lostNext")
			panel.Visible = true
		elseif payload.teams == 1 and payload.total > 1 and not PhaseController.IsLobby() then
			HudKit.message(text .. " " .. Locale.get("match.last"), false, 9)
		else
			HudKit.message(text, false, 5)
		end
	end)
	PhaseController.SessionChanged:Connect(function(state: Types.SessionStatePayload)
		if state.state == "Starting" then
			panel.Visible = false
		end
	end)
end

return MatchUI
