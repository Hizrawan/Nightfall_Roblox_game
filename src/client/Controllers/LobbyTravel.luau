--!strict
-- LobbyTravel: opening a menu in the lobby also brings the player to its stall (WorldConfig.Lobby.MenuStalls). The server
-- moves the character; here the camera is turned to the stall. Not a controller.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local PhaseController = require(script.Parent.PhaseController)
local UIState = require(script.Parent.UIState)

local WAIT_SECONDS = 1.5
local MOVED_STUDS = 5

local LobbyTravel = {}

local function rootOf(): BasePart?
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	return if root and root:IsA("BasePart") then root else nil
end

function LobbyTravel.go(menu: string)
	local root = rootOf()
	if not PhaseController.IsLobby() or not WorldConfig.Lobby.MenuStalls[menu] or not root then
		return
	end
	local from = root.Position
	Remotes.get("LobbyTravel"):FireServer(menu)
	task.spawn(function()
		local deadline = os.clock() + WAIT_SECONDS
		while os.clock() < deadline do
			task.wait()
			local now = rootOf()
			local camera = workspace.CurrentCamera
			if now and camera and (now.Position - from).Magnitude > MOVED_STUDS then
				local look = now.CFrame.LookVector
				camera.CFrame = CFrame.lookAt(
					now.Position - look * 13 + Vector3.new(0, 6, 0),
					now.Position + look * 8 + Vector3.new(0, 2, 0)
				)
				return
			end
		end
	end)
end

-- Opens another panel from inside a panel, and goes to its stall. `panel` = its UIState name, `menu` = its menu button.
function LobbyTravel.open(panel: string, menu: string)
	UIState.set("panel", panel)
	LobbyTravel.go(menu)
end

return LobbyTravel
