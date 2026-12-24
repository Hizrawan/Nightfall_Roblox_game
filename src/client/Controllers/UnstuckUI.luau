--!strict
-- UnstuckUI: the Unstuck button in the match menu and the messages about it. The server (UnstuckService) decides.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local HudKit = require(script.Parent.HudKit)
local UIKit = require(script.Parent.UIKit)

local UnstuckUI = {}

function UnstuckUI.Start()
	local request = Remotes.get("UnstuckRequest")
	UIKit.menuButton(
		Players.LocalPlayer:WaitForChild("PlayerGui"),
		Locale.get("menu.unstuck"),
		"Unstuck",
		function()
			request:FireServer()
		end
	)

	local current = 0 -- a new answer ends the running countdown
	Remotes.get("UnstuckStatus").OnClientEvent:Connect(function(code: string, seconds: number?)
		current += 1
		local mine = current
		if code == "Wait" then
			task.spawn(function()
				for left = seconds or 0, 1, -1 do
					if current ~= mine then
						return
					end
					HudKit.message(Locale.format("unstuck.Wait", left), false, 1.5)
					task.wait(1)
				end
			end)
		elseif code == "Cooldown" then
			HudKit.message(Locale.format("unstuck.Cooldown", seconds or 0), true, 3)
		else
			HudKit.message(Locale.get("unstuck." .. code), code ~= "Done", 3)
		end
	end)
end

return UnstuckUI
