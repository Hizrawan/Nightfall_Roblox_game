--!strict
-- ObjectiveUI (M17, GDD 16 "Objective UI"): the three ways to win a session - Flee, Capture the
-- Flag and Surrender - with a short how-to, live status taken from what the other UI modules
-- already received (UIState) and a [x] / [ ] mark of the victories I achieved. Toggle with the
-- button or the O key. Display only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Types = require(ReplicatedStorage.Shared.Types)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local CARD_HEIGHT = 124
local REFRESH_SECONDS = 0.5

local ObjectiveUI = {}

type Card = { status: TextLabel, done: TextLabel }

local function countOf(list: { string }?, kind: string): number
	local total = 0
	if list then
		for _, value in list do
			if value == kind then
				total += 1
			end
		end
	end
	return total
end

function ObjectiveUI.Start()
	local me = Players.LocalPlayer
	local gui = UIKit.make("ScreenGui", {
		Name = "ObjectiveUI",
		ResetOnSpawn = false,
		DisplayOrder = 7,
	}, me:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)

	local toggle = UIKit.make("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -12, 0, 12),
		Size = UDim2.fromOffset(120, UIKit.touchHeight(44, gui)),
		BackgroundColor3 = UIKit.COLOR_ACCENT,
		BorderSizePixel = 0,
		AutoButtonColor = false,
		Text = Locale.get("obj.button") .. " [O]",
		TextColor3 = UIKit.COLOR_TEXT_DARK,
		Font = UIKit.FONT_TITLE,
		TextScaled = true,
		Visible = false,
	}, gui)
	UIKit.corner(toggle, UIKit.RADIUS_MD)
	UIKit.stroke(toggle, nil, UIKit.STROKE, 0.45)
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 16 }, toggle)
	UIKit.stroke(toggle, UIKit.COLOR_GOLD_BRIGHT, 1, 0.25)
	UIKit.hover(toggle, UIKit.COLOR_ACCENT, UIKit.COLOR_GOLD_BRIGHT, UIKit.COLOR_ACCENT_DEEP)

	local panel = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -144, 0, 12),
		Size = UDim2.fromOffset(380, 56 + 3 * (CARD_HEIGHT + 6)),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.panelChrome(panel)
	UIKit.makeLabel(string.upper(Locale.get("obj.title")), panel, {
		Position = UDim2.fromOffset(14, 8),
		Size = UDim2.new(1, -28, 0, 30),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
	})

	local cards: { [string]: Card } = {}
	for index, kind in { "flee", "ctf", "surrender" } do
		local card = UIKit.make("Frame", {
			Position = UDim2.fromOffset(10, 46 + (index - 1) * (CARD_HEIGHT + 6)),
			Size = UDim2.new(1, -20, 0, CARD_HEIGHT),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
		}, panel)
		UIKit.make("UICorner", { CornerRadius = UDim.new(0, 6) }, card)
		UIKit.makeLabel(Locale.get("obj." .. kind .. ".name"), card, {
			Position = UDim2.fromOffset(10, 4),
			Size = UDim2.new(1, -20, 0, 22),
			Font = UIKit.FONT_TITLE,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		})
		UIKit.makeLabel(Locale.get("obj." .. kind .. ".how"), card, {
			Position = UDim2.fromOffset(10, 28),
			Size = UDim2.new(1, -20, 0, 40),
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextColor3 = UIKit.COLOR_MUTED,
		})
		local status = UIKit.makeLabel("", card, {
			Position = UDim2.fromOffset(10, 70),
			Size = UDim2.new(1, -20, 0, 32),
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		local done = UIKit.makeLabel("", card, {
			Position = UDim2.fromOffset(10, 102),
			Size = UDim2.new(1, -20, 0, 18),
			Font = Enum.Font.GothamMedium,
		})
		cards[kind] = { status = status, done = done }
	end

	local function refresh()
		local victories = UIState.get("myVictories") :: { string }?
		local flags = UIState.get("flags") :: Types.FlagUpdatePayload?
		local extraction = UIState.get("extraction") :: any
		local now = workspace:GetServerTimeNow()

		-- Flee
		local flee = cards.flee
		if extraction and extraction.endsAt and extraction.endsAt > now then
			flee.status.Text =
				Locale.format("obj.flee.active", UIKit.formatClock(extraction.endsAt - now))
		elseif extraction and extraction.state == "Missing" and extraction.cost then
			local parts: { string } = {}
			for itemId, qty in extraction.cost do
				table.insert(parts, `{Locale.get("item." .. itemId)} {qty}`)
			end
			flee.status.Text = Locale.format("obj.flee.missing", table.concat(parts, ", "))
		else
			flee.status.Text = Locale.get("obj.flee.idle")
		end

		-- Capture the Flag
		local ctf = cards.ctf
		local lines: { string } = {}
		if flags then
			local away, others = 0, 0
			for _, info in flags.flags do
				if info.id == flags.carrying then
					table.insert(
						lines,
						Locale.format(
							"obj.ctf.carrying",
							info.ownerName,
							math.floor((flags.captureProgress or 0) * 100)
						)
					)
				end
				if info.mine then
					table.insert(
						lines,
						Locale.format("obj.ctf.mine", Locale.get("obj.state." .. info.state))
					)
				else
					others += 1
					if info.state ~= "Home" then
						away += 1
					end
				end
			end
			if others > 0 then
				table.insert(lines, Locale.format("obj.ctf.enemy", away, others))
			end
		end
		if #lines == 0 then
			table.insert(lines, Locale.get("obj.ctf.noFlags"))
		end
		ctf.status.Text = table.concat(lines, "\n")

		-- Surrender
		local surrender = cards.surrender
		surrender.status.Text =
			Locale.format("obj.surrender.status", countOf(victories, "Surrender"))

		-- Victories achieved this session ([x] / [ ] so it is not only colour)
		local victoryTypes: { { kind: string, victory: string } } = {
			{ kind = "flee", victory = "Flee" },
			{ kind = "ctf", victory = "CTF" },
			{ kind = "surrender", victory = "Surrender" },
		}
		for _, item in victoryTypes do
			local kind, card = item.kind, item.victory
			local count = countOf(victories, card)
			local target = cards[kind]
			target.done.Text = if count > 0
				then Locale.format("obj.done", count)
				else Locale.get("obj.notDone")
			target.done.TextColor3 = if count > 0 then UIKit.COLOR_DAY else UIKit.COLOR_MUTED
		end
	end

	local function setPanel(visible: boolean)
		panel.Visible = visible and toggle.Visible
		if panel.Visible then
			refresh()
		end
	end
	toggle.Activated:Connect(function()
		setPanel(not panel.Visible)
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == Enum.KeyCode.O then
			setPanel(not panel.Visible)
		end
	end)

	while true do
		task.wait(REFRESH_SECONDS)
		local inSession = PhaseController.GetSessionState() == "InSession"
		toggle.Visible = inSession
		if not inSession then
			panel.Visible = false
		elseif panel.Visible then
			refresh()
		end
	end
end

return ObjectiveUI
