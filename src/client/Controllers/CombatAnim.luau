--!strict
-- CombatAnim: procedural arm swing for every accepted attack (no uploaded animation asset needed).
-- The machete is shown in the attacker's hand while swinging. Visual only.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)

local DURATION = 0.4 -- seconds; keep below the fastest weapon cooldown

local CombatAnim = {}

local function addMachete(hand: BasePart, isR15: boolean): BasePart
	local blade = Instance.new("Part")
	blade.Name = "SwingMachete"
	blade.Size = Vector3.new(0.15, 0.6, 3)
	blade.Color = Color3.fromRGB(190, 195, 205)
	blade.Material = Enum.Material.Metal
	blade.CanCollide = false
	blade.CanQuery = false
	blade.CanTouch = false
	blade.Massless = true
	local offset = CFrame.new(0, if isR15 then -0.1 else -1, -1.5)
	blade.CFrame = hand.CFrame * offset
	local weld = Instance.new("Weld")
	weld.Part0 = hand
	weld.Part1 = blade
	weld.C0 = offset
	weld.Parent = blade
	blade.Parent = hand.Parent
	return blade
end

local function swing(attacker: Player, weaponId: string?)
	local character = attacker.Character
	if not character then
		return
	end
	local shoulder = character:FindFirstChild("RightShoulder", true)
		or character:FindFirstChild("Right Shoulder", true)
	local isR15 = character:FindFirstChild("RightHand") ~= nil
	local hand = character:FindFirstChild(if isR15 then "RightHand" else "Right Arm")
	if not shoulder or not shoulder:IsA("Motor6D") or not hand or not hand:IsA("BasePart") then
		return
	end
	local blade = if weaponId == "Machete" then addMachete(hand, isR15) else nil
	local started = os.clock()
	local connection: RBXScriptConnection
	-- PreSimulation runs after the Animator, so this overrides the arm for the swing only.
	connection = RunService.PreSimulation:Connect(function()
		local alpha = (os.clock() - started) / DURATION
		if alpha >= 1 or not shoulder.Parent then
			connection:Disconnect()
			if blade then
				blade:Destroy()
			end
			return
		end
		-- Quick wind-up overhead, then a slower chop down and back to rest.
		local angle = if alpha < 0.3
			then 2.8 * (alpha / 0.3)
			else 2.8 * (1 - (alpha - 0.3) / 0.7)
		shoulder.Transform = if isR15 then CFrame.Angles(angle, 0, 0) else CFrame.Angles(0, 0, angle)
	end)
end

function CombatAnim.Start()
	Remotes.get("SwingAnimation").OnClientEvent:Connect(swing)
end

return CombatAnim
