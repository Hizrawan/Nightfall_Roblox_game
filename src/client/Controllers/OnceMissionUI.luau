--!strict
-- OnceMissionUI: the one-time missions, a section of the mission panel (MissionUI builds it). Not a controller.
-- Display and requests only: OnceMissionService checks and pays.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")

local CONFIG = require(ReplicatedStorage.Shared.OnceMissionConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local PanelKit = require(script.Parent.PanelKit)
local ProgressionController = require(script.Parent.ProgressionController)
local UIKit = require(script.Parent.UIKit)

local ROW_H = 104

local OnceMissionUI = {}

export type Section = { frame: any, ready: () -> boolean, request: () -> () }

-- `changed` runs when a mission can be claimed or was claimed (red dot), `say` shows a short message.
function OnceMissionUI.build(
	parent: Instance,
	gui: any,
	order: number,
	changed: () -> (),
	say: (string) -> ()
): Section
	local player = Players.LocalPlayer
	local state: any = { discord = false, invited = false }
	local liked = 0 -- os.clock() from which "Like" can be claimed, 0 = the explanation was not opened yet

	local frame = UIKit.make("Frame", {
		Name = "Once",
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
	}, parent)
	UIKit.vList(frame, 6)
	PanelKit.text(frame, Locale.get("once.title"), {
		LayoutOrder = 0,
		Size = UDim2.new(1, 0, 0, 30),
		Font = UIKit.FONT_DISPLAY,
		TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
		TextSize = 20,
	})

	local rows: { [string]: { frame: any, stroke: any, view: any, text: any, button: any, box: any } } =
		{}
	for index, def in CONFIG.List do
		local row = UIKit.make("Frame", {
			Name = def.Id,
			LayoutOrder = index,
			Size = UDim2.new(1, 0, 0, ROW_H),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BorderSizePixel = 0,
		}, frame)
		UIKit.corner(row, UIKit.RADIUS_MD)
		local stroke = UIKit.stroke(row, UIKit.COLOR_EDGE, 1.2, 0.35)
		local view = PanelKit.icon(row, "IconOnce" .. def.Id, {
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 4, 0.5, 0),
			Size = UDim2.fromOffset(92, 92),
		})
		PanelKit.text(row, Locale.get(`once.{def.Id}.name`), {
			Position = UDim2.fromOffset(102, 8),
			Size = UDim2.new(1, -244, 0, 24),
			Font = UIKit.FONT_TITLE,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			TextSize = 18,
			TextWrapped = false,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		local text = PanelKit.text(row, Locale.get(`once.{def.Id}.text`), {
			Position = UDim2.fromOffset(102, 32),
			Size = UDim2.new(1, -244, 0, 36),
			TextColor3 = UIKit.COLOR_MUTED,
			TextSize = 14,
			TextYAlignment = Enum.TextYAlignment.Top,
		})
		local box: any = nil
		if def.Id == "Discord" then
			box = UIKit.make("TextBox", {
				Position = UDim2.fromOffset(102, 70),
				Size = UDim2.new(1, -244, 0, 28),
				BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
				BorderSizePixel = 0,
				ClearTextOnFocus = false,
				Font = UIKit.FONT_STRONG,
				PlaceholderColor3 = UIKit.COLOR_MUTED,
				PlaceholderText = Locale.get("once.codeHere"),
				Text = "",
				TextColor3 = UIKit.COLOR_TEXT,
				TextSize = 15,
			}, row)
			UIKit.corner(box, UIKit.RADIUS_SM)
			UIKit.stroke(box, UIKit.COLOR_ARCANE, 1, 0.5)
		else
			PanelKit.chip(
				row,
				`+{def.Coins} Coins`,
				UIKit.COLOR_GOLD,
				true,
				{ Position = UDim2.fromOffset(102, 70) }
			)
		end
		local button = PanelKit.button(row, {
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.fromOffset(120, UIKit.touchHeight(40, gui)),
			TextSize = 16,
		})
		rows[def.Id] =
			{ frame = row, stroke = stroke, view = view, text = text, button = button, box = box }
	end

	local function claimedOf(id: string): boolean
		local payload: any = ProgressionController.Get()
		local data = if payload and payload.available then payload.progression else nil
		return data ~= nil and data.onceMissions[id] ~= nil
	end

	local function render()
		local payload: any = ProgressionController.Get()
		frame.Visible = payload ~= nil and payload.available == true
		for _, def in CONFIG.List do
			local row = rows[def.Id]
			local claimed = claimedOf(def.Id)
			row.frame.Visible = def.Id ~= "Discord" or state.discord or claimed
			row.frame.BackgroundColor3 = UIKit.COLOR_CARD
			local ready = not claimed
				and (
					(def.Id == "Invite" and state.invited)
					or (def.Id == "Like" and liked > 0 and os.clock() >= liked)
					or def.Id == "Discord"
				)
			row.stroke.Color = if ready and def.Id ~= "Discord"
				then UIKit.COLOR_GOLD
				else UIKit.COLOR_EDGE
			if row.box then
				row.box.Visible = not claimed
			end
			if def.Id == "Like" then
				row.text.Text = Locale.get(
					if liked > 0 and not claimed then "once.Like.how" else "once.Like.text"
				)
			elseif def.Id == "Invite" then
				row.text.Text = Locale.get(
					if state.invited and not claimed then "once.Invite.done" else "once.Invite.text"
				)
			end
			if claimed then
				row.button.Text = Locale.get("missions.claimed")
				PanelKit.style(row.button, "off")
			elseif ready then
				row.button.Text = if def.Id == "Discord"
					then `+{def.Coins} Coins`
					else Locale.get("missions.claim")
				PanelKit.style(row.button, "gold")
			elseif def.Id == "Like" and liked > 0 then
				row.button.Text = "..."
				PanelKit.style(row.button, "off")
			else
				row.button.Text = Locale.get(`once.{def.Id}.go`)
				PanelKit.style(row.button, "plain")
			end
		end
		changed()
	end

	local function invite()
		task.spawn(function()
			local ok, can = pcall(function()
				return SocialService:CanSendGameInviteAsync(player)
			end)
			if not ok or not can then
				say(Locale.get("once.Invite.off"))
				return
			end
			pcall(function()
				SocialService:PromptGameInvite(player)
			end)
		end)
	end

	for _, def in CONFIG.List do
		local row = rows[def.Id]
		row.button.Activated:Connect(function()
			if claimedOf(def.Id) then
				return
			elseif def.Id == "Like" and liked == 0 then
				liked = os.clock() + CONFIG.LikeSeconds
				render()
				task.delay(CONFIG.LikeSeconds + 0.1, render)
			elseif def.Id == "Like" and os.clock() < liked then
				return
			elseif def.Id == "Invite" and not state.invited then
				invite()
			else
				Remotes.get("OnceClaim")
					:FireServer(def.Id, if row.box then string.sub(row.box.Text, 1, 40) else nil)
			end
		end)
	end

	Remotes.get("OnceState").OnClientEvent:Connect(function(new: any)
		if type(new) ~= "table" then
			return
		end
		state = new
		if new.code == "Claimed" then
			say(`+{new.coins or 0} Coins ({Locale.get(`once.{new.id}.name`)})`)
		elseif new.code then
			say(Locale.reason("once.msg.", new.code))
		end
		render()
	end)
	ProgressionController.Changed:Connect(render)
	render()

	local function request()
		Remotes.get("OnceRequest"):FireServer()
	end
	request()
	return {
		frame = frame,
		ready = function(): boolean
			return state.invited == true and not claimedOf("Invite")
		end,
		request = request,
	}
end

return OnceMissionUI
