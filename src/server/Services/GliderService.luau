--!strict
-- GliderService: the storm glider (item Glider). A falling player unfolds it; the client slows the fall (GliderController),
-- the server checks the item, shows the wings to everybody and allows the extra speed. It folds by itself on the ground.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local MoveSpeed = require(ServerScriptService.Systems.MoveSpeed)
local RateLimiter = require(ServerScriptService.Systems.RateLimiter)
local InventoryService = require(ServerScriptService.Services.InventoryService)

local CONFIG = GameConfig.Glider
local WINGS = "RAXGlider"
-- The model is tilted for its picture (dragon4.py: 55 degrees); on the back it lies flat.
local ON_BACK = CFrame.new(0, 0.7, 0.75) * CFrame.Angles(math.rad(-55), 0, 0)
local CORE = Vector3.new(0, 1.05, -0.1) -- the point of the untilted model that sits on the back

local GliderService = {}

local limiter = RateLimiter.new(6, 3)

local function fold(player: Player)
	if player:GetAttribute("Gliding") ~= true then
		return
	end
	player:SetAttribute("Gliding", nil)
	MoveSpeed.SetModifier(player, "Glider", nil)
	local character = player.Character
	local wings = if character then character:FindFirstChild(WINGS) else nil
	if wings then
		wings:Destroy()
	end
end

local function unfold(player: Player)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if
		not character
		or not root
		or not root:IsA("BasePart")
		or not humanoid
		or humanoid.Health <= 0
		or humanoid.FloorMaterial ~= Enum.Material.Air
		or player:GetAttribute("Gliding") == true
		or player:GetAttribute("Downed") == true
		or player:GetAttribute("Carrying") ~= nil
		or player:GetAttribute("CarryingFlag") == true
		or InventoryService.CountItem(player, "Glider") < 1
	then
		return
	end
	player:SetAttribute("Gliding", true)
	MoveSpeed.SetModifier(player, "Glider", CONFIG.SpeedMultiplier)
	local models = ServerStorage:FindFirstChild("ItemModels")
	local template = if models then models:FindFirstChild("Glider") else nil
	if template then
		local wings = Instance.new("Folder")
		wings.Name = WINGS
		local tilt = CFrame.Angles(math.rad(55), 0, 0)
		for _, source in template:GetDescendants() do
			if source:IsA("BasePart") then
				local part = source:Clone()
				part.Anchored = false
				part.CanCollide = false
				part.CanQuery = false
				part.CanTouch = false
				part.Massless = true
				part.CFrame = root.CFrame * ON_BACK * CFrame.new(-(tilt * CORE)) * source.CFrame
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = root
				weld.Part1 = part
				weld.Parent = part
				part.Parent = wings
			end
		end
		wings.Parent = character
	end
end

function GliderService.Start()
	Remotes.get("Glide").OnServerEvent:Connect(function(player: Player, open: unknown)
		if not limiter:check(player) then
			return
		end
		if open == true then
			unfold(player)
		else
			fold(player)
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:clear(player)
	end)
	while true do
		task.wait(0.25)
		for _, player in Players:GetPlayers() do
			if player:GetAttribute("Gliding") == true then
				local character = player.Character
				local humanoid = if character
					then character:FindFirstChildOfClass("Humanoid")
					else nil
				if
					not humanoid
					or humanoid.Health <= 0
					or humanoid.FloorMaterial ~= Enum.Material.Air
					or player:GetAttribute("Downed") == true
				then
					fold(player)
				end
			end
		end
	end
end

return GliderService
