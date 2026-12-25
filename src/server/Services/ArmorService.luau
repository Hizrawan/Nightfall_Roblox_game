--!strict
-- ArmorService: puts the worn armor (Player attribute "Armor", set by InventoryService) on the character.
-- Looks, and the walking speed of the Gale armor; what armor blocks is ArmorConfig + CombatService. The suits are ServerStorage/ArmorModels/<Id>,
-- built by src/tools/PropMeshBuilder; every part carries the attribute Limb and is authored for a 1 x 1 x 1
-- limb, so it is stretched to the size of the wearer's own body.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local ArmorConfig = require(ReplicatedStorage.Shared.ArmorConfig)
local MoveSpeed = require(ServerScriptService.Systems.MoveSpeed)

local FOLDER = "RAXArmor"

local ArmorService = {}

local function dress(player: Player)
	local character = player.Character
	if not character then
		return
	end
	local old = character:FindFirstChild(FOLDER)
	if old then
		old:Destroy()
	end
	local id = player:GetAttribute("Armor")
	local suits = ServerStorage:FindFirstChild("ArmorModels")
	local suit = if suits and type(id) == "string" then suits:FindFirstChild(id) else nil
	if not suit then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = FOLDER
	for _, template in suit:GetDescendants() do
		local limbName = template:GetAttribute("Limb")
		local limb = if type(limbName) == "string" then character:FindFirstChild(limbName) else nil
		if template:IsA("BasePart") and limb and limb:IsA("BasePart") then
			local offset = template:GetAttribute("LimbOffset") :: Vector3
			local part = template:Clone()
			part.Size = (template:GetAttribute("LimbSize") :: Vector3) * limb.Size
			part.Anchored = false
			part.Massless = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CFrame = limb.CFrame * CFrame.new(offset * limb.Size)
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = limb
			weld.Part1 = part
			weld.Parent = part
			part.Parent = folder
		end
	end
	folder.Parent = character
end

local function setSpeed(player: Player)
	local id = player:GetAttribute("Armor")
	local spec = if type(id) == "string" then ArmorConfig.Get(id) else nil
	MoveSpeed.SetModifier(player, "Armor", if spec then spec.Speed else nil)
end

local function track(player: Player)
	player:GetAttributeChangedSignal("Armor"):Connect(function()
		dress(player)
		setSpeed(player)
	end)
	setSpeed(player)
	-- The body has its final size only after the avatar is loaded.
	player.CharacterAppearanceLoaded:Connect(function()
		dress(player)
	end)
	dress(player)
end

function ArmorService.Start()
	Players.PlayerAdded:Connect(track)
	for _, player in Players:GetPlayers() do
		track(player)
	end
end

return ArmorService
