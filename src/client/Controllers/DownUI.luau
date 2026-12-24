--!strict
-- DownUI (docs/DISTRICTS.md): being down instead of dead. Shows the downed player what is going on (who can help, the
-- countdown while nobody of the team stands, Revive Now), tells the team who is down, and gives a carrier the button to
-- put the body down. While down the player can watch a teammate (DownMenuService decides who) or return to a lobby. It also hides the Revive / Carry prompts that are not for this player. Display and requests only.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local GroupController = require(script.Parent.GroupController)
local HudKit = require(script.Parent.HudKit)
local ItemIcon = require(script.Parent.ItemIcon)
local PadInput = require(script.Parent.PadInput)
local ProgressionController = require(script.Parent.ProgressionController)
local UIKit = require(script.Parent.UIKit)

local CARRY_KEY = Enum.KeyCode.T
local SURE_SECONDS = 3 -- the second press on "Return to lobby"

local DownUI = {}

local me = Players.LocalPlayer

-- The engine must not kill a downed player: 0 HP is "down" here (DownService does the same on the server).
local function prepare(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if humanoid and humanoid:IsA("Humanoid") then
		humanoid.BreakJointsOnDeath = false
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	end
end

function DownUI.Start()
	local downRemote = Remotes.get("DownUpdated")
	local noticeRemote = Remotes.get("DownNotice")
	local state: Types.DownPayload? = nil

	local gui = UIKit.make("ScreenGui", {
		Name = "DownUI",
		ResetOnSpawn = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 11,
	}, me:WaitForChild("PlayerGui"))
	UIKit.applyScale(gui)
	local rowHeight = UIKit.touchHeight(42, gui)

	local panel = UIKit.make("Frame", {
		Name = "Down",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.42),
		Size = UDim2.fromOffset(420, 242 + rowHeight),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.06,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.gilded(panel, UIKit.RADIUS_LG)
	local function line(y: number, height: number, props: { [string]: any }): any
		return UIKit.makeLabel(
			"",
			panel,
			UIKit.with({
				Position = UDim2.fromOffset(18, y),
				Size = UDim2.new(1, -36, 0, height),
				TextXAlignment = Enum.TextXAlignment.Center,
				TextWrapped = true,
			}, props)
		)
	end
	line(12, 34, { Font = UIKit.FONT_TITLE, TextColor3 = UIKit.COLOR_DANGER }).Text =
		Locale.get("down.title")
	local cause = line(46, 22, { TextColor3 = UIKit.COLOR_MUTED })
	local help = line(74, 48, {})
	local reviveButton = UIKit.primaryButton(panel, "", function()
		Remotes.get("ReviveNow"):FireServer()
	end, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0, 194),
		Size = UDim2.fromOffset(250, UIKit.touchHeight(54, gui)),
	})
	-- Only the item and what it costs.
	local offer = UIKit.make("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	}, reviveButton)
	UIKit.make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		SortOrder = Enum.SortOrder.LayoutOrder,
		Padding = UDim.new(0, 8),
	}, offer)
	local kitIcon = ItemIcon.new(offer, { Size = UDim2.fromOffset(52, 48), LayoutOrder = 1 })
	local priceLabel = UIKit.makeLabel("", offer, {
		Size = UDim2.fromOffset(0, 40),
		AutomaticSize = Enum.AutomaticSize.X,
		LayoutOrder = 2,
		Font = UIKit.FONT_STRONG,
		TextSize = 20,
		RichText = true,
		TextColor3 = UIKit.COLOR_TEXT_DARK,
	})
	local small = line(204, 18, { TextColor3 = UIKit.COLOR_MUTED })

	-- ------------------------------------------------ watch the team, return to a lobby
	local render: () -> ()
	local sureUntil = 0
	local cameraAway = false

	local function watched(): Player?
		local userId = me:GetAttribute("Spectating")
		return if me:GetAttribute("Downed") == true and type(userId) == "number"
			then Players:GetPlayerByUserId(userId)
			else nil
	end

	local function mates(): { Player }
		local list: { Player } = {}
		local group = GroupController.GetState().mine
		for _, member in if group then group.members else {} do
			local mate = Players:GetPlayerByUserId(member.userId)
			if mate and mate ~= me then
				table.insert(list, mate)
			end
		end
		return list
	end

	-- `step` 0 = the first one, else the next / previous teammate.
	local function watch(step: number)
		local list = mates()
		if #list == 0 then
			return
		end
		local current = watched()
		local index = if current then table.find(list, current) or 1 else 1
		index = (index - 1 + step) % #list + 1
		Remotes.get("SpectateTeam"):FireServer(list[index].UserId)
	end

	local function stopWatching()
		Remotes.get("SpectateTeam"):FireServer(nil)
	end

	local function leaveMatch()
		if os.clock() < sureUntil then
			sureUntil = 0
			Remotes.get("DownLeave"):FireServer()
		else
			sureUntil = os.clock() + SURE_SECONDS
		end
		render()
	end

	-- Follows the watched teammate as soon as that character is loaded here, and goes back to the own one after.
	local function aimCamera()
		local target = watched()
		if not target and not cameraAway then
			return
		end
		local character = (target or me).Character
		local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		local camera = workspace.CurrentCamera
		if humanoid and camera then
			camera.CameraSubject = humanoid
			cameraAway = target ~= nil
		end
	end

	local watchButton = UIKit.button(panel, "", function()
		watch(0)
	end, { Position = UDim2.fromOffset(18, 228), Size = UDim2.new(0.5, -23, 0, rowHeight) })
	local leaveButton = UIKit.dangerButton(panel, "", leaveMatch, {})

	local watchBar = UIKit.make("Frame", {
		Name = "Watching",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -(HudKit.MESSAGE_Y + 40)),
		Size = UDim2.fromOffset(400, 66 + rowHeight),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.corner(watchBar, UIKit.RADIUS_MD)
	UIKit.goldStroke(watchBar, 1, 0.3)
	local watchName = UIKit.makeLabel("", watchBar, {
		Position = UDim2.fromOffset(12, 6),
		Size = UDim2.new(1, -24, 0, 24),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = UIKit.FONT_STRONG,
	})
	local watchHelp = UIKit.makeLabel("", watchBar, {
		Position = UDim2.fromOffset(12, 32),
		Size = UDim2.new(1, -24, 0, 18),
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	local previousButton = UIKit.button(watchBar, "<", function()
		watch(-1)
	end, { Position = UDim2.fromOffset(12, 56), Size = UDim2.fromOffset(64, rowHeight) })
	local backButton = UIKit.button(watchBar, "", stopWatching, {
		Position = UDim2.fromOffset(84, 56),
		Size = UDim2.new(1, -168, 0, rowHeight),
	})
	local nextButton = UIKit.button(watchBar, ">", function()
		watch(1)
	end, { Position = UDim2.new(1, -76, 0, 56), Size = UDim2.fromOffset(64, rowHeight) })

	local function withPad(text: string, action: string): string
		return if PadInput.isActive() then `{text} ({PadInput.name(action)})` else text
	end

	local function renderChoices(target: Player?)
		local count = #mates()
		watchButton.Visible = count > 0
		watchButton.Text = withPad(Locale.get("down.spectate"), "Spectate")
		leaveButton.Position = if count > 0
			then UDim2.new(0.5, 5, 0, 228)
			else UDim2.fromOffset(18, 228)
		leaveButton.Size = if count > 0
			then UDim2.new(0.5, -23, 0, rowHeight)
			else UDim2.new(1, -36, 0, rowHeight)
		leaveButton.Text = withPad(
			Locale.get(if os.clock() < sureUntil then "down.leaveSure" else "down.leave"),
			"LeaveMatch"
		)
		if target then
			watchName.Text = Locale.format("down.watching", target.DisplayName)
			backButton.Text = withPad(Locale.get("down.watchBack"), "Spectate")
			previousButton.Visible = count > 1
			nextButton.Visible = count > 1
		end
	end

	-- Teammates who are down: one short line each, under the clock.
	local teamLabel = UIKit.makeLabel("", gui, {
		Name = "TeamDown",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 142),
		Size = UDim2.fromOffset(420, 44),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = UIKit.COLOR_DANGER,
		TextStrokeColor3 = Color3.fromRGB(8, 10, 20),
		TextStrokeTransparency = 0.1,
		Font = UIKit.FONT_STRONG,
		TextWrapped = true,
		Visible = false,
	})

	local dropButton = UIKit.dangerButton(gui, "", function()
		Remotes.get("CarryDrop"):FireServer()
	end, {
		Name = "DropBody",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -(HudKit.MESSAGE_Y + 40)),
		Size = UDim2.fromOffset(280, UIKit.touchHeight(42, gui)),
		Visible = false,
	})

	function render()
		local payload = state
		local mine = if payload then payload.me else nil
		local target = if mine then watched() else nil
		panel.Visible = mine ~= nil and target == nil
		watchBar.Visible = target ~= nil
		if payload and mine then
			renderChoices(target)
			cause.Text = if mine.cause == "Player"
				then Locale.format("death.cause.Player", mine.killerName or "?")
				else Locale.get("death.cause." .. mine.cause)
			local carrier: string? = nil
			for _, member in payload.members do
				if member.userId == me.UserId then
					carrier = member.carriedBy
				end
			end
			if payload.losesAt then
				help.Text = Locale.format(
					if payload.solo then "down.losingSolo" else "down.losing",
					UIKit.formatClock(math.max(0, payload.losesAt - workspace:GetServerTimeNow()))
				)
				help.TextColor3 = UIKit.COLOR_ERROR
			else
				help.Text = if carrier
					then Locale.format("down.carried", carrier)
					elseif payload.solo then ""
					else Locale.get("down.wait")
				help.TextColor3 = UIKit.COLOR_TEXT
			end
			watchHelp.Text = help.Text
			watchHelp.TextColor3 = help.TextColor3
			local soon = payload.reviveNow == "Soon"
			ItemIcon.set(kitIcon, "MedicalSupply")
			local progression = ProgressionController.Get()
			local data = if progression then progression.progression else nil
			local kits = if data then data.reviveTokens else 1
			local price, before = GameConfig.Down.RevivePrice, GameConfig.Down.RevivePriceBefore
			priceLabel.Text = (
				if payload.reviveNow == "Buy" and before > price
					then `<font size="15" transparency="0.3"><s>R$ {before}</s></font>  `
					else ""
			)
				.. Locale.format(
					"down.now." .. payload.reviveNow,
					if payload.reviveNow == "Token" then math.max(1, kits) else price
				)
				.. (
					if PadInput.isActive() and not soon
						then `  ({PadInput.name("ReviveNow")})`
						else ""
				)
			priceLabel.TextTransparency = if soon then 0.4 else 0
			reviveButton.Active = not soon
			reviveButton.BackgroundTransparency = if soon then 0.6 else 0
			small.Text = Locale.get("down.bag")
		end
		local lines: { string } = {}
		if payload and not mine then
			for _, member in payload.members do
				local key = if member.carriedBy
					then "down.team.carried"
					elseif member.offline then "down.team.offline"
					else "down.team.down"
				table.insert(lines, Locale.format(key, member.name, member.carriedBy or ""))
			end
		end
		teamLabel.Visible = #lines > 0
		teamLabel.Text = table.concat(lines, "\n")
	end

	-- Only a teammate or ally with something to do sees Revive; everybody but the victim may carry.
	local function filterPrompts()
		local mineDown = me:GetAttribute("Downed") == true
		local busy = mineDown or me:GetAttribute("Carrying") ~= nil
		local group = GroupController.GetState().mine
		for _, prompt in CollectionService:GetTagged("DownPrompt") do
			if prompt:IsA("ProximityPrompt") then
				local userId = prompt:GetAttribute("DownUserId")
				local show = not busy and userId ~= me.UserId
				if show and prompt.Name == "Revive" then
					local target = if typeof(userId) == "number"
						then Players:GetPlayerByUserId(userId)
						else nil
					local friend = group ~= nil and group.id == prompt:GetAttribute("DownGroupId")
					local allied = me:GetAttribute("Allied") == true
						and target ~= nil
						and target:GetAttribute("Allied") == true
					show = target ~= nil and (friend or allied)
				end
				prompt.Enabled = show
			end
		end
	end

	local function onCarrying()
		local name = me:GetAttribute("Carrying")
		dropButton.Visible = name ~= nil
		if typeof(name) == "string" then
			dropButton.Text = if PadInput.isActive()
				then Locale.format("down.drop.pad", PadInput.name("Bag"), name)
				else Locale.format(
					if UIKit.isTouch() then "down.dropTouch" else "down.drop",
					name
				)
		end
		filterPrompts()
	end
	me:GetAttributeChangedSignal("Carrying"):Connect(onCarrying)
	PadInput.watch(function()
		onCarrying()
		render()
	end)
	PadInput.on("Bag", function()
		if me:GetAttribute("Carrying") ~= nil then
			Remotes.get("CarryDrop"):FireServer()
		end
	end)
	PadInput.on("ReviveNow", function()
		if reviveButton.Active and panel.Visible then
			Remotes.get("ReviveNow"):FireServer()
		end
	end)
	PadInput.on("Spectate", function()
		if watchBar.Visible then
			stopWatching()
		elseif panel.Visible then
			watch(0)
		end
	end)
	PadInput.on("PreviousMate", function()
		if watchBar.Visible then
			watch(-1)
		end
	end)
	PadInput.on("NextMate", function()
		if watchBar.Visible then
			watch(1)
		end
	end)
	PadInput.on("LeaveMatch", function()
		if panel.Visible then
			leaveMatch()
		end
	end)
	me:GetAttributeChangedSignal("Spectating"):Connect(function()
		aimCamera()
		render()
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == CARRY_KEY and me:GetAttribute("Carrying") ~= nil then
			Remotes.get("CarryDrop"):FireServer()
		end
	end)

	me:GetAttributeChangedSignal("Downed"):Connect(function()
		local character = me.Character
		local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		if humanoid then
			humanoid:SetStateEnabled(
				Enum.HumanoidStateType.Jumping,
				me:GetAttribute("Downed") ~= true
			)
		end
		sureUntil = 0
		aimCamera()
	end)
	me.CharacterAdded:Connect(prepare)
	if me.Character then
		task.spawn(prepare, me.Character)
	end
	-- Resetting would only put the player down on the spot.
	task.spawn(function()
		for _ = 1, 20 do
			if pcall(StarterGui.SetCore, StarterGui, "ResetButtonCallback", false) then
				return
			end
			task.wait(1)
		end
	end)

	downRemote.OnClientEvent:Connect(function(payload: Types.DownPayload)
		state = payload
		render()
	end)
	noticeRemote.OnClientEvent:Connect(function(reason: string)
		HudKit.message(Locale.get("down.notice." .. reason), true)
	end)

	while true do
		task.wait(0.25)
		filterPrompts()
		aimCamera()
		if panel.Visible or watchBar.Visible then
			render()
		end
	end
end

return DownUI
