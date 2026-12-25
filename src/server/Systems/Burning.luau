--!strict
-- Burning: damage over time after a fire hit (Ember Blade, fire arrows). A new hit restarts the time, it never stacks.
-- The caller says what one tick does; this keeps the clock and the flames.

local BURN = require(game:GetService("ReplicatedStorage").Shared.CombatConfig).Burn

local Burning = {}

local tokens: { [any]: number } = {}

local function flames(body: Instance?): Fire?
	if not body or not body:IsA("BasePart") then
		return nil
	end
	local old = body:FindFirstChild("BurnFlames")
	if old and old:IsA("Fire") then
		return old
	end
	local fire = Instance.new("Fire")
	fire.Name = "BurnFlames"
	fire.Size = math.clamp(body.Size.Magnitude * 1.2, 3, 14)
	fire.Heat = 7
	fire.Color = Color3.fromRGB(255, 138, 40)
	fire.SecondaryColor = Color3.fromRGB(150, 34, 20)
	fire.Parent = body
	return fire
end

-- `tick` deals the damage of one second; false = the target is gone or safe, the fire goes out.
function Burning.Ignite(key: any, body: Instance?, tick: () -> boolean)
	local token = (tokens[key] or 0) + 1
	tokens[key] = token
	local fire = flames(body)
	task.spawn(function()
		for _ = 1, BURN.Ticks do
			task.wait(BURN.Seconds)
			if tokens[key] ~= token then
				return -- a newer hit took over
			end
			if not tick() then
				break
			end
		end
		tokens[key] = nil
		if fire then
			fire:Destroy()
		end
	end)
end

function Burning.Stop(key: any)
	if tokens[key] then
		tokens[key] += 1
	end
end

return Burning
