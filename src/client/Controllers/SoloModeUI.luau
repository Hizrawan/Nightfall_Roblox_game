--!strict
-- SoloModeUI: the panel of the Solo Mode circle in the lobby (part tagged `SoloZone`, LobbyBuilder): what is different
-- from playing against teams, and one start button. It opens when the player walks into the circle and closes when they
-- walk out. The server checks everything again (SessionService.StartSolo). It also says the goal when the match begins.
-- Sets the local player attribute `InSoloZone` so LobbyUI and TutorialUI keep their "go to the circle" hints quiet.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local GroupController = require(script.Parent.GroupController)
local HudKit = require(script.Parent.HudKit)
local PhaseController = require(script.Parent.PhaseController)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

local CONFIG = GameConfig.SoloMode
local PANEL = "SoloMode"
local ROW_HEIGHT = 34

local SoloModeUI = {}

local me = Players.LocalPlayer

local function inside(): boolean
	local zone = CollectionService:GetTagged("SoloZone")[1]
	local character = me.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not zone or not zone:IsA("BasePart") or not root or not root:IsA("BasePart") then
		return false
	end
	local offset = zone.CFrame:PointToObjectSpace(root.Position)
	local half = zone.Size / 2
	return math.abs(offset.X) <= half.X
		and math.abs(offset.Y) <= half.Y
		and math.abs(offset.Z) <= half.Z
end

function SoloModeUI.Start()
	local gui = UIKit.make("ScreenGui", {
		Name = "SoloModeUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 10,
	}, me:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)

	local dismissed = false -- closed with the X: stays closed until the player leaves the circle
	local panel = UIKit.stationPanel(gui, {
		Name = "Solo",
		Width = 0.94,
		Height = 0.92,
		MaxW = 600,
		MaxH = 440,
		Padding = 18,
		OnClose = function()
			dismissed = true
			UIState.set("panel", nil)
		end,
	})
	local buttonHeight = UIKit.touchHeight(48, gui)
	UIKit.flourishTitle(panel, Locale.get("solo.title"))
	UIKit.makeLabel(Locale.format("solo.intro", CONFIG.BoatAfterNights), panel, {
		Position = UDim2.fromOffset(6, 36),
		Size = UDim2.new(1, -64, 0, 40), -- clear of the X, which is larger on phones
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = UIKit.COLOR_MUTED,
	})

	-- Solo Mode next to a match against teams.
	local rows: { { string } } = {
		{ "", Locale.get("solo.col.solo"), Locale.get("solo.col.versus") },
		{
			Locale.get("solo.row.enemy"),
			Locale.get("solo.enemy.solo"),
			Locale.get("solo.enemy.versus"),
		},
		{
			Locale.get("solo.row.boat"),
			Locale.format("solo.boat.solo", CONFIG.BoatAfterNights),
			Locale.get("solo.boat.versus"),
		},
		{
			Locale.get("solo.row.monster"),
			Locale.get("solo.monster.solo"),
			Locale.get("solo.monster.versus"),
		},
		{
			Locale.get("solo.row.reward"),
			`{math.floor(CONFIG.RewardMultiplier * 100 + 0.5)}%`,
			Locale.get("solo.reward.versus"),
		},
		{
			Locale.get("solo.row.board"),
			Locale.get("solo.board.solo"),
			Locale.get("solo.board.versus"),
		},
	}
	local list = UIKit.make("ScrollingFrame", {
		Position = UDim2.fromOffset(0, 82),
		Size = UDim2.new(1, 0, 1, -(82 + 30 + buttonHeight)),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 4,
		CanvasSize = UDim2.fromOffset(0, #rows * ROW_HEIGHT),
	}, panel)
	for index, texts in rows do
		local row = UIKit.make("Frame", {
			Position = UDim2.fromOffset(0, (index - 1) * ROW_HEIGHT),
			Size = UDim2.new(1, -6, 0, ROW_HEIGHT - 3),
			BackgroundColor3 = UIKit.COLOR_CARD,
			BackgroundTransparency = if index == 1 then 1 else 0.35,
			BorderSizePixel = 0,
		}, list)
		UIKit.corner(row, UIKit.RADIUS_MD)
		for column, text in texts do
			UIKit.makeLabel(text, row, {
				Position = UDim2.new(({ 0, 0.24, 0.6 })[column], 10, 0, 0),
				Size = UDim2.new(({ 0.24, 0.36, 0.4 })[column], -12, 1, 0),
				Font = if index == 1 or column == 2 then UIKit.FONT_STRONG else UIKit.FONT_BODY,
				TextScaled = false,
				TextSize = 15,
				TextTruncate = Enum.TextTruncate.AtEnd,
				TextColor3 = if column == 2
					then UIKit.COLOR_GOLD_BRIGHT
					elseif column == 1 or index == 1 then UIKit.COLOR_MUTED
					else UIKit.COLOR_TEXT,
			})
		end
	end

	local status = UIKit.makeLabel("", panel, {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 0, 1, -(buttonHeight + 4)),
		Size = UDim2.new(1, 0, 0, 22),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = UIKit.COLOR_ERROR,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local function inTeam(): boolean
		local mine = GroupController.GetState().mine
		return mine ~= nil and mine.kind == "Team"
	end
	local start = UIKit.primaryButton(panel, "", function()
		status.Text = ""
		if inTeam() then
			GroupController.Leave()
		else
			Remotes.get("SoloStart"):FireServer()
		end
	end, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.new(1, 0, 0, buttonHeight),
	})
	local function render()
		status.Text = ""
		start.Text = Locale.get(if inTeam() then "solo.leaveTeam" else "solo.start")
	end
	GroupController.Updated:Connect(render)
	render()

	GroupController.Result:Connect(function(result: Types.GroupResultPayload)
		if panel.Visible and not result.ok then
			local key = "err." .. (result.reason or "Unknown")
			local text = Locale.get(key)
			status.Text = if text == key then Locale.get("err.Unknown") else text
		end
	end)
	UIState.Changed:Connect(function(key: string, value: any)
		if key == "panel" then
			panel.Visible = value == PANEL
			status.Text = ""
		end
	end)
	PhaseController.SessionChanged:Connect(function(state: Types.SessionStatePayload)
		if state.state == "InSession" and workspace:GetAttribute("SoloMode") == true then
			HudKit.message(Locale.format("solo.goal", CONFIG.BoatAfterNights), false, 9)
		end
	end)

	local was = false
	while true do
		task.wait(0.15)
		local now = PhaseController.IsLobby()
			and workspace:GetAttribute("MatchServer") ~= true
			and me:GetAttribute("MovingToMatch") ~= true
			and inside()
		if now ~= was then
			was = now
			dismissed = false
			me:SetAttribute("InSoloZone", now)
			if now then
				UIState.set("panel", PANEL)
			elseif UIState.get("panel") == PANEL then
				UIState.set("panel", nil)
			end
		elseif now and not dismissed and UIState.get("panel") == nil then
			UIState.set("panel", PANEL) -- the panel that was in front is closed
		end
	end
end

return SoloModeUI
