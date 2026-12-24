--!strict
-- Projectiles: server-side flight of arrows. Each one is stepped along its real arc every frame, so it hits
-- whatever is in its way when it gets there (a target that moved away is missed, one that walks in is hit).
-- Bodies (players, monsters) are tested with a sphere, the world with a thin ray. Knows no combat rules:
-- the owner decides what a hit means.

local RunService = game:GetService("RunService")

export type Spec = {
	origin: Vector3,
	velocity: Vector3,
	gravity: number,
	radius: number, -- thickness against bodies
	maxDistance: number,
	maxSeconds: number,
	ignore: { Instance }, -- the shooter
	bodies: () -> { Instance }, -- characters and monsters, asked every step
	onHit: (instance: Instance, position: Vector3, onBody: boolean) -> (),
	onMiss: (position: Vector3) -> (),
}

type Flight = { spec: Spec, position: Vector3, velocity: Vector3, travelled: number, age: number }

local MAX_STEP = 1 / 30

local flights: { Flight } = {}
local connection: RBXScriptConnection? = nil

local Projectiles = {}

local function finish(flight: Flight, instance: Instance?, position: Vector3, onBody: boolean)
	local ok, err = pcall(function()
		if instance then
			flight.spec.onHit(instance, position, onBody)
		else
			flight.spec.onMiss(position)
		end
	end)
	if not ok then
		warn(`[Projectiles] hit handler failed: {err}`)
	end
end

-- True when the flight is over.
local function step(flight: Flight, dt: number): boolean
	local spec = flight.spec
	local delta = flight.velocity * dt - Vector3.new(0, 0.5 * spec.gravity * dt * dt, 0)
	local bodies = spec.bodies()

	local world = RaycastParams.new()
	world.FilterType = Enum.RaycastFilterType.Exclude
	local excluded = table.clone(bodies)
	table.move(spec.ignore, 1, #spec.ignore, #excluded + 1, excluded)
	world.FilterDescendantsInstances = excluded
	world.IgnoreWater = true
	local solid = workspace:Raycast(flight.position, delta, world)

	local body = RaycastParams.new()
	body.FilterType = Enum.RaycastFilterType.Include
	body.FilterDescendantsInstances = bodies
	local length = if solid then solid.Distance else delta.Magnitude
	-- The ray first: a sphere that already touches a body when it starts does not report it.
	local touched = workspace:Raycast(flight.position, delta.Unit * length, body)
		or workspace:Spherecast(flight.position, spec.radius, delta.Unit * length, body)
	if touched then
		finish(flight, touched.Instance, touched.Position, true)
		return true
	end
	if solid then
		finish(flight, solid.Instance, solid.Position, false)
		return true
	end

	flight.position += delta
	flight.velocity -= Vector3.new(0, spec.gravity * dt, 0)
	flight.travelled += delta.Magnitude
	flight.age += dt
	if flight.travelled >= spec.maxDistance or flight.age >= spec.maxSeconds then
		finish(flight, nil, flight.position, false)
		return true
	end
	return false
end

local function update(dt: number)
	for index = #flights, 1, -1 do
		local flight = flights[index]
		local left = math.min(dt, 0.25)
		while left > 0 do
			local slice = math.min(left, MAX_STEP)
			left -= slice
			if step(flight, slice) then
				table.remove(flights, index)
				break
			end
		end
	end
	if #flights == 0 and connection then
		connection:Disconnect()
		connection = nil
	end
end

function Projectiles.Launch(spec: Spec)
	table.insert(
		flights,
		{ spec = spec, position = spec.origin, velocity = spec.velocity, travelled = 0, age = 0 }
	)
	if not connection then
		connection = RunService.Heartbeat:Connect(update)
	end
end

function Projectiles.Clear()
	table.clear(flights)
end

return Projectiles
