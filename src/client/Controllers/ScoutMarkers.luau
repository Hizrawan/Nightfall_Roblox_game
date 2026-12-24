--!strict
-- ScoutMarkers (L12): the Scout class. Level 1 marks resource nodes nearby, level 2 warns of the nearest monster
-- and its direction, level 3 marks loot bags and rare-item nodes. Radii come from the locked class modifiers, so
-- nothing shows outside a session or for other classes. Display only.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local ItemConfig = require(ReplicatedStorage.Shared.ItemConfig)
local ResourceConfig = require(ReplicatedStorage.Shared.ResourceConfig)
local ClassController = require(script.Parent.ClassController)
local UIKit = require(script.Parent.UIKit)

local REFRESH_SECONDS = 0.5

local ScoutMarkers = {}

local function isRare(nodeType: any): boolean
	local spec = if type(nodeType) == "string" then ResourceConfig.GetNode(nodeType) else nil
	local item = if spec then ItemConfig.Get(spec.ItemId) else nil
	return item ~= nil and item.Rarity == "Rare"
end

-- "ahead / right / behind / left" relative to where the camera looks.
local function directionTo(offset: Vector3): string
	local camera = workspace.CurrentCamera
	if not camera then
		return "?"
	end
	local look = camera.CFrame.LookVector * Vector3.new(1, 0, 1)
	local right = camera.CFrame.RightVector * Vector3.new(1, 0, 1)
	local forward = offset:Dot(look.Unit)
	local side = offset:Dot(right.Unit)
	if math.abs(forward) >= math.abs(side) then
		return if forward >= 0 then Locale.get("scout.front") else Locale.get("scout.back")
	end
	return if side >= 0 then Locale.get("scout.right") else Locale.get("scout.left")
end

function ScoutMarkers.Start()
	local localPlayer = Players.LocalPlayer
	local gui = UIKit.make(
		"ScreenGui",
		{ Name = "ScoutMarkers", ResetOnSpawn = false },
		localPlayer:WaitForChild("PlayerGui")
	)
	local warning = UIKit.makeLabel("", gui, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 170),
		Size = UDim2.fromOffset(320, 24),
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = UIKit.COLOR_DANGER,
		Visible = false,
	})
	local markers: { [Instance]: BillboardGui } = {}

	local function mark(
		target: Instance,
		text: string,
		color: Color3,
		seen: { [Instance]: boolean }
	)
		seen[target] = true
		if markers[target] then
			return
		end
		local billboard = UIKit.make("BillboardGui", {
			Adornee = target,
			AlwaysOnTop = true,
			Size = UDim2.fromOffset(90, 18),
			StudsOffsetWorldSpace = Vector3.new(0, 4, 0),
		}, gui)
		UIKit.makeLabel(text, billboard, {
			Size = UDim2.fromScale(1, 1),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = color,
		})
		markers[target] = billboard
	end

	local function refresh()
		local seen: { [Instance]: boolean } = {}
		local character = localPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local nodeRadius = ClassController.Modifier("ScoutNodeRadius")
		local monsterRadius = ClassController.Modifier("ScoutMonsterRadius")
		local lootRadius = ClassController.Modifier("ScoutLootRadius")
		local nearest: Vector3? = nil

		if root and root:IsA("BasePart") then
			local origin = root.Position
			if nodeRadius > 0 or lootRadius > 0 then
				for _, node in CollectionService:GetTagged("ResourceNode") do
					if node:IsA("Model") and node:GetAttribute("Depleted") ~= true then
						local distance = (node:GetPivot().Position - origin).Magnitude
						local nodeType = node:GetAttribute("NodeType")
						local nodeName = Locale.get(`node.{nodeType}`)
						if lootRadius > 0 and distance <= lootRadius and isRare(nodeType) then
							mark(node, Locale.format("scout.rare", nodeName), UIKit.COLOR_DAY, seen)
						elseif distance <= nodeRadius then
							mark(node, nodeName, UIKit.COLOR_TEXT, seen)
						end
					end
				end
			end
			if lootRadius > 0 then
				for _, bag in CollectionService:GetTagged("LootBag") do
					-- Graybox bags are Parts; template bags are Models (pivot at the sack base).
					local bagPos = if bag:IsA("BasePart")
						then bag.Position
						elseif bag:IsA("Model") then bag:GetPivot().Position
						else nil
					if bagPos and (bagPos - origin).Magnitude <= lootRadius then
						mark(bag, Locale.get("loot.bag"), UIKit.COLOR_DAY, seen)
					end
				end
			end
			if monsterRadius > 0 then
				local runtime = workspace:FindFirstChild("Runtime")
				local folder = runtime and runtime:FindFirstChild("Monsters")
				local best = monsterRadius
				for _, model in if folder then folder:GetChildren() else {} do
					if model:IsA("Model") and model:GetAttribute("MonsterId") then
						local offset = model:GetPivot().Position - origin
						if offset.Magnitude <= best then
							best = offset.Magnitude
							nearest = offset
						end
					end
				end
			end
		end

		for target, billboard in markers do
			if not seen[target] then
				billboard:Destroy()
				markers[target] = nil
			end
		end
		warning.Visible = nearest ~= nil
		if nearest then
			warning.Text =
				Locale.format("scout.warning", directionTo(nearest), math.floor(nearest.Magnitude))
		end
	end

	task.spawn(function()
		while true do
			task.wait(REFRESH_SECONDS)
			local ok, err = pcall(refresh :: any)
			if not ok then
				warn("[ScoutMarkers] " .. tostring(err))
			end
		end
	end)
end

return ScoutMarkers
