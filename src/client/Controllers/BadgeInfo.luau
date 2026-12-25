--!strict
-- BadgeInfo: how far the player is with every badge (remote BadgeProgress), and the small card that explains one badge:
-- what to do, a tip, the progress and the reward. The card opens on hover (mouse) or on a tap (touch). Not a controller.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local LIST = require(ReplicatedStorage.Shared.AchievementConfig)
local LeaderboardMath = require(ReplicatedStorage.Shared.LeaderboardMath)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local PanelKit = require(script.Parent.PanelKit)
local ProgressionController = require(script.Parent.ProgressionController)
local UIKit = require(script.Parent.UIKit)

local WIDTH = 330
local ASK_SECONDS = 4 -- the counters are asked for at most this often

local BadgeInfo = {}

-- Fires when newer counters arrived.
BadgeInfo.Changed = Signal.new()

local stats: { [string]: number } = {}
local askedAt = -math.huge
local gui: any = nil
local card: any = nil
local parts: any = nil
local shownId: string? = nil
local shownFor: Instance? = nil

-- The server says so when a dragon is on the boss roster; until then its badge can not be earned.
function BadgeInfo.comingSoon(def: any): boolean
	return def.Stat == "dragonsKilled" and workspace:GetAttribute("DragonsReady") ~= true
end

function BadgeInfo.request()
	if os.clock() - askedAt >= ASK_SECONDS then
		askedAt = os.clock()
		Remotes.get("RequestBadges"):FireServer()
	end
end

-- have (nil = not known yet), goal, and whether `have` is the best result of one match.
function BadgeInfo.progress(def: any): (number?, number, boolean)
	if BadgeInfo.comingSoon(def) then
		return nil, def.Goal, false
	elseif def.Stat then
		return stats[def.Stat], def.Goal, false
	elseif def.Id == "AllWays" then
		if not stats.ctfVictories then
			return nil, 2, false
		end
		return math.min(1, stats.ctfVictories) + math.min(1, stats.successfulEscapes or 0), 2, false
	end
	return stats["best:" .. def.Event], def.Goal, true
end

-- "14 / 100" or "Best match: 2 / 3"
function BadgeInfo.text(def: any, have: number, goal: number, oneMatch: boolean): string
	local numbers =
		`{LeaderboardMath.GroupDigits(math.min(have, goal))} / {LeaderboardMath.GroupDigits(goal)}`
	return if oneMatch and goal > 1 then Locale.format("badge.ui.best", numbers) else numbers
end

local function earned(id: string): boolean
	local payload: any = ProgressionController.Get()
	local data = if payload and payload.available then payload.progression else nil
	return data ~= nil and data.achievements[id] ~= nil
end

local function build()
	gui = UIKit.make("ScreenGui", {
		Name = "BadgeInfo",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 14, -- above every panel
	}, Players.LocalPlayer:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)
	card = UIKit.make("Frame", {
		Name = "Card",
		Size = UDim2.fromOffset(WIDTH, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BorderSizePixel = 0,
		Active = false,
		Visible = false,
	}, gui)
	UIKit.corner(card, 12)
	UIKit.stroke(card, UIKit.COLOR_GOLD, 1.5, 0.15)
	UIKit.make("UIPadding", {
		PaddingTop = UDim.new(0, 10),
		PaddingBottom = UDim.new(0, 12),
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
	}, card)
	UIKit.vList(card, 6)
	local head = UIKit.make("Frame", {
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 58),
		BackgroundTransparency = 1,
	}, card)
	local function line(order: number, props: { [string]: any }): any
		return PanelKit.text(
			card,
			"",
			UIKit.with({
				LayoutOrder = order,
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
			}, props)
		)
	end
	local bar, set = PanelKit.bar(card, { LayoutOrder = 4, Size = UDim2.new(1, 0, 0, 22) })
	parts = {
		icon = PanelKit.icon(head, "IconBadgeFirstNight", {
			Position = UDim2.fromOffset(-6, -6),
			Size = UDim2.fromOffset(70, 70),
		}),
		name = PanelKit.text(head, "", {
			Position = UDim2.fromOffset(68, 4),
			Size = UDim2.new(1, -68, 0, 26),
			Font = UIKit.FONT_DISPLAY,
			TextColor3 = UIKit.COLOR_GOLD_BRIGHT,
			TextSize = 21,
			TextWrapped = false,
		}),
		coins = PanelKit.chip(
			head,
			"",
			UIKit.COLOR_GOLD,
			true,
			{ Position = UDim2.fromOffset(68, 32), Size = UDim2.fromOffset(0, 24) }
		),
		how = line(2, { Font = UIKit.FONT_STRONG, TextSize = 16 }),
		tip = line(3, { TextColor3 = UIKit.COLOR_MUTED, TextSize = 14 }),
		bar = bar,
		set = set,
		state = line(5, { Font = UIKit.FONT_STRONG, TextSize = 14 }),
	}
end

local function render()
	local id = shownId
	if not id or not parts then
		return
	end
	for _, def in LIST do
		if def.Id ~= id then
			continue
		end
		local got = earned(id)
		PanelKit.show(parts.icon, "IconBadge" .. id)
		PanelKit.light(parts.icon, got)
		parts.name.Text = Locale.get(`badge.{id}.name`)
		parts.coins.Text = `+{def.Coins} Coins`
		parts.how.Text = Locale.format(`badge.{id}.text`, def.Goal)
		parts.tip.Text = Locale.get(`badge.{id}.tip`)
		local have, goal, oneMatch = BadgeInfo.progress(def)
		parts.bar.Visible = not got and have ~= nil
		if have then
			parts.set(
				have / goal,
				BadgeInfo.text(def, have, goal, oneMatch),
				UIKit.COLOR_ARCANE_DEEP
			)
		end
		parts.state.TextColor3 = if got then UIKit.COLOR_SUCCESS else UIKit.COLOR_ARCANE
		parts.state.Text = if got
			then Locale.get("badge.ui.done")
			elseif BadgeInfo.comingSoon(def) then Locale.get("badge.ui.soon")
			elseif have and have < goal then Locale.format(
				if oneMatch then "badge.ui.leftOne" else "badge.ui.left",
				LeaderboardMath.GroupDigits(goal - have)
			)
			else ""
		parts.state.Visible = parts.state.Text ~= ""
	end
end

-- Beside the picture it belongs to, inside the screen.
local function place()
	local target = shownFor
	if not target or not target:IsA("GuiObject") or not card.Visible then
		return
	end
	local scale = gui:FindFirstChildWhichIsA("UIScale")
	local factor = if scale then scale.Scale else 1
	local screen = gui.AbsoluteSize
	local inset = GuiService:GetGuiInset()
	local size = card.AbsoluteSize
	local at, own = target.AbsolutePosition, target.AbsoluteSize
	local x = at.X + own.X / 2 - size.X / 2
	local y = at.Y - size.Y - 8
	if y < 4 - inset.Y then
		y = at.Y + own.Y + 8
	end
	x = math.clamp(x, 6, math.max(6, screen.X - size.X - 6))
	y = math.clamp(y, 6 - inset.Y, math.max(6, screen.Y - size.Y - 6))
	card.Position = UDim2.fromOffset(x / factor, y / factor)
end

function BadgeInfo.hide(target: Instance?)
	if target == nil or target == shownFor then
		shownId, shownFor = nil, nil
		if card then
			card.Visible = false
		end
	end
end

function BadgeInfo.show(target: Instance, id: string)
	if not card then
		build()
	end
	shownId, shownFor = id, target
	render()
	card.Visible = true
	place()
	task.defer(place) -- the height is known one step later
	BadgeInfo.request()
end

-- Mouse: hover shows the card and a click runs `click`. Touch: a tap shows the card, a second tap hides it.
function BadgeInfo.attach(button: any, id: string, click: (() -> ())?)
	local touched = false
	button.MouseEnter:Connect(function()
		if UserInputService:GetLastInputType() ~= Enum.UserInputType.Touch then
			BadgeInfo.show(button, id)
		end
	end)
	button.MouseLeave:Connect(function()
		if not touched then
			BadgeInfo.hide(button)
		end
	end)
	button.Activated:Connect(function(input: InputObject)
		touched = input.UserInputType == Enum.UserInputType.Touch
		if touched then
			if shownFor == button then
				BadgeInfo.hide(button)
			else
				BadgeInfo.show(button, id)
			end
		elseif click then
			BadgeInfo.hide(button)
			click()
		end
	end)
	button.Destroying:Connect(function()
		BadgeInfo.hide(button)
	end)
	button:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
		if shownFor == button then
			BadgeInfo.hide(button) -- the list was scrolled
		end
	end)
end

Remotes.get("BadgeProgress").OnClientEvent:Connect(function(values: any)
	if type(values) == "table" then
		stats = values
		render()
		BadgeInfo.Changed:Fire()
	end
end)

return BadgeInfo
