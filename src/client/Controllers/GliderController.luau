--!strict
-- GliderController: with a Glider in the bag, jump again (or keep jump pressed) while falling: the wings open and the fall is
-- slow. GliderService checks the item and shows the wings.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local InventoryController = require(script.Parent.InventoryController)

local CONFIG = GameConfig.Glider

local GliderController = {}

local function hasGlider(): boolean
	for _, stack in InventoryController.GetState().slots do
		if stack and stack.id == "Glider" then
			return true
		end
	end
	return false
end

function GliderController.Start()
	local player = Players.LocalPlayer
	local remote = Remotes.get("Glide")
	local askedAt = 0
	UserInputService.JumpRequest:Connect(function()
		local character = player.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		if
			root
			and root:IsA("BasePart")
			and humanoid
			and humanoid:GetState() == Enum.HumanoidStateType.Freefall
			and root.AssemblyLinearVelocity.Y < -CONFIG.OpenBelow
			and player:GetAttribute("Gliding") ~= true
			and os.clock() - askedAt > 0.4
			and hasGlider()
		then
			askedAt = os.clock()
			remote:FireServer(true)
		end
	end)
	RunService.Heartbeat:Connect(function()
		if player:GetAttribute("Gliding") ~= true then
			return
		end
		local character = player.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		if root and root:IsA("BasePart") then
			local velocity = root.AssemblyLinearVelocity
			if velocity.Y < -CONFIG.FallSpeed then
				root.AssemblyLinearVelocity = Vector3.new(velocity.X, -CONFIG.FallSpeed, velocity.Z)
			end
		end
	end)
end

return GliderController
