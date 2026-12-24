--!strict
-- ServerMoveUI: what the player sees around the move between a lobby server and a match server: "moving...", "waiting
-- for the others" and the question to return to a match that still runs. State comes from attributes the server
-- sets (player: MovingToMatch, LeavingMatch, RejoinMatch; workspace: MatchExpected, MatchArrived).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local PadInput = require(script.Parent.PadInput)
local UIKit = require(script.Parent.UIKit)

local ServerMoveUI = {}

function ServerMoveUI.Start()
	local me = Players.LocalPlayer
	local gui = UIKit.make("ScreenGui", {
		Name = "RAXServerMove",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 20,
	}, nil)
	UIKit.applyScale(gui)
	local panel = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 70),
		Size = UDim2.fromOffset(560, 52),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.corner(panel, UIKit.RADIUS_MD)
	UIKit.goldStroke(panel, 1, 0.3)
	local label = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(14, 0),
		Size = UDim2.new(1, -28, 0, 52),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = UIKit.FONT_STRONG,
		TextWrapped = true,
	})
	local buttonHeight = UIKit.touchHeight(42, gui)
	local function answer(accept: boolean)
		me:SetAttribute("RejoinMatch", nil)
		Remotes.get("MatchRejoin"):FireServer(accept)
	end
	local yes = UIKit.primaryButton(panel, Locale.get("server.rejoin.yes"), function()
		answer(true)
	end, {
		Position = UDim2.fromOffset(14, 54),
		Size = UDim2.new(0.5, -20, 0, buttonHeight),
	})
	local no = UIKit.dangerButton(panel, Locale.get("server.rejoin.no"), function()
		answer(false)
	end, {
		Position = UDim2.new(0.5, 6, 0, 54),
		Size = UDim2.new(0.5, -20, 0, buttonHeight),
	})

	local function render()
		local expected = workspace:GetAttribute("MatchExpected")
		local ask = false
		local text: string? = nil
		if me:GetAttribute("MovingToMatch") == true then
			text = Locale.get("server.moving")
		elseif me:GetAttribute("LeavingMatch") == true then
			text = Locale.get("server.leaving")
		elseif type(expected) == "number" then
			local arrived = workspace:GetAttribute("MatchArrived")
			text = Locale.format("server.waiting", arrived or 0, expected)
		elseif me:GetAttribute("RejoinMatch") == true then
			text = Locale.get("server.rejoin")
			ask = true
		end
		panel.Visible = text ~= nil
		label.Text = text or ""
		yes.Visible = ask
		no.Visible = ask
		if ask then
			PadInput.addPanel({ frame = panel })
		else
			PadInput.removePanel(panel)
		end
		panel.Size = UDim2.fromOffset(560, if ask then 68 + buttonHeight else 52)
	end
	for _, name in { "MovingToMatch", "LeavingMatch", "RejoinMatch" } do
		me:GetAttributeChangedSignal(name):Connect(render)
	end
	for _, name in { "MatchExpected", "MatchArrived" } do
		workspace:GetAttributeChangedSignal(name):Connect(render)
	end
	render()
	gui.Parent = me:WaitForChild("PlayerGui")
end

return ServerMoveUI
