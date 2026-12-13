--!strict
-- RecruitmentUI (M15): the Join / Reject & Rebuild choice shown after a PvP defeat (GDD 8.2),
-- the result toast, and the Surrender Victory banner. Display only: the server validates the
-- choice, the capacity and the timeout; the countdown here is just a mirror of the server's.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local UIKit = require(script.Parent.UIKit)

local TOAST_SECONDS = 6
local REFRESH_SECONDS = 0.25

local RecruitmentUI = {}

function RecruitmentUI.Start()
	local offerRemote = Remotes.get("RecruitmentOffer")
	local chooseRemote = Remotes.get("RecruitmentChoose")
	local expiresAt = 0
	local toastToken = 0

	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "RecruitmentUI", ResetOnSpawn = false },
		Players.LocalPlayer:WaitForChild("PlayerGui")
	)

	local panel = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromOffset(460, 250),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		Visible = false,
	}, gui)
	UIKit.make("UICorner", { CornerRadius = UDim.new(0, 8) }, panel)
	local title = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(16, 12),
		Size = UDim2.new(1, -32, 0, 30),
		Font = Enum.Font.GothamBold,
		TextColor3 = UIKit.COLOR_DANGER,
	})
	local body = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(16, 50),
		Size = UDim2.new(1, -32, 0, 26),
	})
	local hint = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(16, 82),
		Size = UDim2.new(1, -32, 0, 22),
		TextColor3 = UIKit.COLOR_MUTED,
	})
	local errorLabel = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(16, 108),
		Size = UDim2.new(1, -32, 0, 22),
		TextColor3 = UIKit.COLOR_DAY,
	})
	local joinButton = UIKit.make("TextButton", {
		Position = UDim2.fromOffset(16, 140),
		Size = UDim2.new(0.5, -22, 0, 48),
		BackgroundColor3 = UIKit.COLOR_ACCENT,
		BorderSizePixel = 0,
		Text = Locale.get("recruit.join"),
		TextColor3 = UIKit.COLOR_TEXT,
		Font = Enum.Font.GothamBold,
		TextScaled = true,
		AutoButtonColor = true,
	}, panel)
	UIKit.make("UICorner", { CornerRadius = UDim.new(0, 6) }, joinButton)
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 20 }, joinButton)
	local rejectButton = UIKit.make("TextButton", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 140),
		Size = UDim2.new(0.5, -22, 0, 48),
		BackgroundColor3 = UIKit.COLOR_DANGER,
		BorderSizePixel = 0,
		Text = Locale.get("recruit.reject"),
		TextColor3 = UIKit.COLOR_TEXT,
		Font = Enum.Font.GothamBold,
		TextScaled = true,
		AutoButtonColor = true,
	}, panel)
	UIKit.make("UICorner", { CornerRadius = UDim.new(0, 6) }, rejectButton)
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 20 }, rejectButton)
	local countdown = UIKit.makeLabel("", panel, {
		Position = UDim2.fromOffset(16, 204),
		Size = UDim2.new(1, -32, 0, 24),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = UIKit.COLOR_MUTED,
	})

	local toast = UIKit.makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0.27),
		Size = UDim2.new(0.8, 0, 0, 40),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.15,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})

	local function showToast(text: string)
		toastToken += 1
		local mine = toastToken
		toast.Text = text
		toast.Visible = true
		task.delay(TOAST_SECONDS, function()
			if mine == toastToken then
				toast.Visible = false
			end
		end)
	end

	local function choose(choice: string)
		if panel.Visible then
			chooseRemote:FireServer(choice)
		end
	end
	joinButton.Activated:Connect(function()
		choose("Join")
	end)
	rejectButton.Activated:Connect(function()
		choose("Reject")
	end)

	offerRemote.OnClientEvent:Connect(function(payload: Types.RecruitmentPayload)
		if payload.kind == "Offer" then
			local canJoin = payload.canJoin == true
			title.Text = Locale.format("recruit.title", payload.killerName or "?")
			body.Text = Locale.format(
				"recruit.body",
				payload.groupName or "?",
				payload.groupSize or 0,
				payload.capacity or 0
			)
			hint.Text = Locale.get(
				if payload.leavesGroup then "recruit.rejectLeaves" else "recruit.rejectStays"
			)
			errorLabel.Text = ""
			joinButton.Text = Locale.get(if canJoin then "recruit.join" else "recruit.joinFull")
			joinButton.Active = canJoin
			joinButton.AutoButtonColor = canJoin
			joinButton.BackgroundColor3 = if canJoin then UIKit.COLOR_ACCENT else UIKit.COLOR_CARD
			expiresAt = payload.expiresAt or workspace:GetServerTimeNow()
			panel.Visible = true
		elseif payload.kind == "Error" then
			if panel.Visible then
				errorLabel.Text = Locale.get("recruit.err." .. (payload.reason or "NoOffer"))
			end
		elseif payload.kind == "Closed" then
			panel.Visible = false
			local text = Locale.format(
				"recruit.result." .. (payload.result or "Reject"),
				payload.groupName or ""
			)
			showToast(text)
		elseif payload.kind == "Surrender" then
			showToast(
				Locale.format(
					"recruit.surrender",
					payload.groupName or "?",
					payload.targetName or "?"
				)
			)
		end
	end)

	while true do
		task.wait(REFRESH_SECONDS)
		if panel.Visible then
			local left = math.max(0, math.ceil(expiresAt - workspace:GetServerTimeNow()))
			countdown.Text = Locale.format("recruit.countdown", left)
		end
	end
end

return RecruitmentUI
