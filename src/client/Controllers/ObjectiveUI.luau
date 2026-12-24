--!strict
-- ObjectiveUI: the rules of the match in three cards - stay alive, take flags, escape by boat - with live status taken
-- from what the other UI modules already received (UIState). Toggle from the menu or with the O key. Display only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Types = require(ReplicatedStorage.Shared.Types)
local ExtractionUI = require(script.Parent.ExtractionUI)
local PhaseController = require(script.Parent.PhaseController)
local PadInput = require(script.Parent.PadInput)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local CARD_HEIGHT = 124
local REFRESH_SECONDS = 0.5

local ObjectiveUI = {}

type Card = { frame: Frame, how: TextLabel, status: TextLabel, done: TextLabel }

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

	local toggle = UIKit.menuButton(gui, Locale.get("obj.button"), "Goals")

	local panel = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -UIKit.MENU_EDGE, 0, 80),
		Size = UDim2.fromOffset(380, 56 + 3 * (CARD_HEIGHT + 6)),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.panelChrome(panel)
	UIKit.makeLabel(Locale.get("obj.title"), panel, {
		Position = UDim2.fromOffset(14, 8),
		Size = UDim2.new(1, -28, 0, 30),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
	})

	local cards: { [string]: Card } = {}
	for index, kind in { "ctf", "stay", "flee" } do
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
		local how = UIKit.makeLabel(Locale.get("obj." .. kind .. ".how"), card, {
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
			Font = Enum.Font.BuilderSansMedium,
		})
		cards[kind] = { frame = card, how = how, status = status, done = done }
	end

	local function refresh()
		local victories = UIState.get("myVictories") :: { string }?
		local flags = UIState.get("flags") :: Types.FlagUpdatePayload?
		local boat = UIState.get("boat") :: Types.BoatPayload?
		local match = UIState.get("match") :: Types.MatchPayload?
		local teams = if match then match.teams else 0
		local now = workspace:GetServerTimeNow()
		local solo = workspace:GetAttribute("SoloMode") == true
		local phase = PhaseController.GetPhase()
		local day = if phase then phase.day else 1
		cards.ctf.frame.Visible = not solo -- no flags without other teams
		for index, kind in if solo then { "stay", "flee" } else { "ctf", "stay", "flee" } do
			cards[kind].frame.Position = UDim2.fromOffset(10, 46 + (index - 1) * (CARD_HEIGHT + 6))
		end
		panel.Size = UDim2.fromOffset(380, 56 + (if solo then 2 else 3) * (CARD_HEIGHT + 6))

		-- Boat
		local step = if boat then boat.state else "Reset"
		if boat and step == "Building" then
			cards.flee.status.Text =
				Locale.format("obj.flee.active", UIKit.formatClock((boat.endsAt or now) - now))
		elseif step == "Built" or step == "Sailing" then
			cards.flee.status.Text = Locale.get("obj.flee.built")
		elseif solo and day <= GameConfig.SoloMode.BoatAfterNights then
			cards.flee.status.Text =
				Locale.format("obj.solo.wait", GameConfig.SoloMode.BoatAfterNights + 1 - day)
		elseif teams == 1 then
			cards.flee.status.Text =
				Locale.format("obj.flee.ready", ExtractionUI.CostText(GameConfig.Extraction.Cost))
		else
			cards.flee.status.Text = Locale.get("obj.flee.idle")
		end
		cards.flee.how.Text = if solo
			then Locale.format("obj.solo.how", GameConfig.SoloMode.BoatAfterNights)
			else Locale.get("obj.flee.how")
		cards.stay.status.Text = if solo
			then Locale.get("obj.solo.stay")
			else Locale.format("obj.stay.status", teams, if match then match.total else 0)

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

		-- Victories achieved this session ([x] / [ ] so it is not only colour)
		local victoryTypes: { { kind: string, victory: string } } = {
			{ kind = "flee", victory = "Flee" },
			{ kind = "ctf", victory = "CTF" },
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
		panel.Visible = visible and PhaseController.GetSessionState() == "InSession"
		if panel.Visible then
			refresh()
		end
	end
	toggle.Activated:Connect(function()
		setPanel(not panel.Visible)
	end)
	PadInput.addPanel({
		frame = panel,
		passive = true,
		close = function()
			setPanel(false)
		end,
	})
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == Enum.KeyCode.O then
			setPanel(not panel.Visible)
		end
	end)

	while true do
		task.wait(REFRESH_SECONDS)
		local inSession = PhaseController.GetSessionState() == "InSession"
		if not inSession then
			panel.Visible = false
		elseif panel.Visible then
			refresh()
		end
	end
end

return ObjectiveUI
