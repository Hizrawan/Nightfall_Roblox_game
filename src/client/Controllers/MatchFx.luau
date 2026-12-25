--!strict
-- MatchFx (docs/DISTRICTS.md): effects of the match, built from the Blender meshes in ReplicatedStorage.Assets.Fx
-- (Ring, Rays, Shard; scene RAX_Map): a player goes down, a player is revived, a boss appears. Looks only: everything
-- is read from replicated attributes and tags, nothing is sent to the server.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local SoundConfig = require(ReplicatedStorage.Shared.SoundConfig)
local WorldSound = require(script.Parent.WorldSound)

local RED = Color3.fromRGB(235, 60, 56)
local GOLD = Color3.fromRGB(255, 214, 110)
local VIOLET = Color3.fromRGB(150, 90, 240)
local FAR = 350 -- studs from the camera; further away nothing is drawn

local MatchFx = {}

local function mesh(name: string): MeshPart?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local fx = if assets then assets:FindFirstChild("Fx") else nil
	local source = if fx then fx:FindFirstChild(name) else nil
	if source and source:IsA("MeshPart") then
		local part = source:Clone()
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Material = Enum.Material.Neon
		return part
	end
	return nil
end

-- One mesh that changes size, place and transparency over `seconds`.
local function burst(
	name: string,
	color: Color3,
	from: CFrame,
	to: CFrame,
	small: Vector3,
	large: Vector3,
	seconds: number
)
	local part = mesh(name)
	if not part then
		return
	end
	part.Color = color
	part.CFrame = from
	local unit = part.Size
	part.Size = unit * small
	part.Transparency = 0.15
	part.Parent = workspace.CurrentCamera
	local info = TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(part, info, { CFrame = to, Size = unit * large }):Play()
	local fade = TweenService:Create(
		part,
		TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ Transparency = 1 }
	)
	fade.Completed:Once(function()
		part:Destroy()
	end)
	fade:Play()
end

local function near(at: Vector3): boolean
	local camera = workspace.CurrentCamera
	return camera ~= nil and (camera.CFrame.Position - at).Magnitude < FAR
end

local function shards(at: CFrame, color: Color3, count: number, reach: number, rise: number)
	for k = 1, count do
		local angle = k / count * math.pi * 2 + math.random() * 0.5
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle)) * reach
		local size = 1.2 + math.random()
		burst(
			"Shard",
			color,
			at * CFrame.new(out * 0.2),
			at
				* CFrame.new(out + Vector3.new(0, rise * (0.6 + math.random() * 0.8), 0))
				* CFrame.Angles(0, angle, 0),
			Vector3.one * size,
			Vector3.one * size * 0.3,
			0.7 + math.random() * 0.5
		)
	end
end

local function footOf(character: Model?): CFrame?
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") and near(root.Position) then
		return CFrame.new(root.Position - Vector3.new(0, 2.8, 0))
	end
	return nil
end

function MatchFx.Down(character: Model?)
	if character then
		WorldSound.PlaySpec(SoundConfig.Combat.Down, character:GetPivot().Position)
	end
	local at = footOf(character)
	if at then
		burst("Ring", RED, at, at, Vector3.one, Vector3.new(7, 2, 7), 0.8)
		shards(at, RED, 8, 5, 2)
	end
end

function MatchFx.Revive(character: Model?)
	local at = footOf(character)
	if at then
		burst("Ring", GOLD, at, at, Vector3.one * 5, Vector3.new(1.5, 1, 1.5), 0.6)
		burst(
			"Rays",
			GOLD,
			at,
			at * CFrame.new(0, 1, 0) * CFrame.Angles(0, 1.6, 0),
			Vector3.new(3, 0.4, 3),
			Vector3.new(2.6, 3.6, 2.6),
			1.1
		)
		shards(at, GOLD, 10, 3, 8)
	end
end

function MatchFx.Boss(at: CFrame, color: Color3?)
	local tint = color or VIOLET
	for wave = 0, 2 do
		task.delay(wave * 0.35, function()
			burst("Ring", tint, at, at, Vector3.one * 3, Vector3.new(26, 5, 26), 1.3)
		end)
	end
	burst(
		"Rays",
		tint,
		at,
		at * CFrame.Angles(0, 2.4, 0),
		Vector3.new(8, 1, 8),
		Vector3.new(11, 11, 11),
		1.8
	)
	shards(at, tint, 18, 18, 14)
end

function MatchFx.Start()
	local function watch(player: Player)
		local was = player:GetAttribute("Downed") == true
		player:GetAttributeChangedSignal("Downed"):Connect(function()
			local now = player:GetAttribute("Downed") == true
			if now == was then
				return
			end
			was = now
			if now then
				MatchFx.Down(player.Character)
			else
				MatchFx.Revive(player.Character)
			end
		end)
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end

	CollectionService:GetInstanceAddedSignal("Monster"):Connect(function(model: Instance)
		if not model:IsA("Model") then
			return
		end
		local id = model:GetAttribute("DefId")
		local def = if type(id) == "string" then MonsterConfig.Defs[id] else nil
		if def and def.Boss then
			local size = model:GetExtentsSize()
			local at = model:GetBoundingBox().Position - Vector3.new(0, size.Y / 2 - 0.4, 0)
			if near(at) then
				MatchFx.Boss(CFrame.new(at), if def.Element then def.AccentColor else nil)
			end
		end
	end)
end

return MatchFx
