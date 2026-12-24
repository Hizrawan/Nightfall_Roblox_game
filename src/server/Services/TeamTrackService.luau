--!strict
-- TeamTrackService: once per second every player in a session hears where the OTHER members of their own team are, for
-- the faces on the compass. Teammates can be too far away to be loaded on the client (StreamingEnabled), and a teammate
-- who left the game still has a body to rescue. Nobody ever receives a position of another team.

local Players = game:GetService("Players")
local ServerScriptService = game:GetService("ServerScriptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local Services = ServerScriptService.Services
local DownService = require(Services.DownService)
local GroupService = require(Services.GroupService)
local SessionService = require(Services.SessionService)

local INTERVAL = 1 -- seconds

local names: { [number]: string } = {} -- also of players who left

local TeamTrackService = {}

local function locate(userId: number): Types.TeamMatePosition?
	local player = Players:GetPlayerByUserId(userId)
	if player then
		names[userId] = player.DisplayName
	end
	local lying = DownService.Locate(userId)
	local character = if player then player.Character else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local position = lying or if root and root:IsA("BasePart") then root.Position else nil
	if not position then
		return nil
	end
	return {
		userId = userId,
		name = names[userId] or "?",
		position = position,
		down = lying ~= nil,
	}
end

local function push()
	local remote = Remotes.get("TeamPositions")
	for _, group in GroupService.GetGroups() do
		if #group.members < 2 then
			continue
		end
		local all: { Types.TeamMatePosition } = {}
		for _, userId in group.members do
			local mate = locate(userId)
			if mate then
				table.insert(all, mate)
			end
		end
		for _, player in GroupService.GetMemberPlayers(group) do
			local others: { Types.TeamMatePosition } = {}
			for _, mate in all do
				if mate.userId ~= player.UserId then
					table.insert(others, mate)
				end
			end
			remote:FireClient(player, others)
		end
	end
end

function TeamTrackService.Start()
	SessionService.StateChanged:Connect(function(state: string)
		if state ~= "InSession" then
			Remotes.get("TeamPositions"):FireAllClients({})
		end
	end)
	task.spawn(function()
		while true do
			task.wait(INTERVAL)
			if SessionService.IsInSession() then
				local ok, err = pcall(push)
				if not ok then
					warn(`[TeamTrackService] {tostring(err)}`)
				end
			end
		end
	end)
end

return TeamTrackService
