--!strict
-- Edit-mode tool: dresses the lobby (WorldConfig.Lobby) with the meshes from ServerStorage.LobbyKit and saves the
-- result in Workspace/World/Lobby/Map.
--   require(game.ServerStorage.Tools.LobbyDresser).build()   then Ctrl+S
-- Meshes have no collision; simple invisible blocks under Map/Colliders do that. What moves in the game (die, runes,
-- portal, isles, clouds) only gets the tag `LobbyMotion` with attributes here; LobbyAmbience animates it on the client.

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local LobbyBuilder = require(game:GetService("ServerScriptService").Systems.LobbyBuilder)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)

local LobbyDresser = {}

local config = WorldConfig.Lobby
local GATE = Vector3.new(0, 0, -75)
local FIRE = Color3.fromRGB(255, 160, 72)
-- Multiplied with the mesh colours: full neon burns out to flat cyan.
local NEON = Color3.fromRGB(176, 176, 186)
local SOLO_TINT = Color3.fromRGB(255, 150, 70) -- times the blue of the mesh = green
local LEAF = Color3.fromRGB(120, 255, 130)
local ARCANE = Color3.fromRGB(110, 190, 255)

-- Station id -> kit model, height of its name plaque, Locale key.
local STATIONS: { [string]: { Model: string, PlaqueY: number, Key: string, Text: string } } = {
	MissionBoard = { Model = "Mission", PlaqueY = 13.4, Key = "menu.mission", Text = "Misi" },
	Locker = { Model = "Locker", PlaqueY = 12, Key = "menu.locker", Text = "Locker" },
	ShopKiosk = { Model = "Shop", PlaqueY = 12, Key = "menu.shop", Text = "Shop" },
	TutorialPortal = { Model = "Tutorial", PlaqueY = 13.4, Key = "menu.tutorial", Text = "Panduan" },
	ClassStation = { Model = "Class", PlaqueY = 12, Key = "menu.class", Text = "Class" },
}

function LobbyDresser.build(): string
	local kit = ServerStorage:FindFirstChild("LobbyKit")
	assert(kit, "ServerStorage.LobbyKit is missing: run LobbyKitBuilder.install() first")
	-- The first lobby map is kept as a backup.
	local oldMap = workspace:FindFirstChild("Map_guild-plaza")
	if oldMap then
		oldMap.Name = "OldLobby"
		oldMap.Parent = ServerStorage
	end
	LobbyBuilder.ensure()
	local lobby = workspace.World:FindFirstChild("Lobby")
	assert(lobby, "no lobby folder")
	local previous = lobby:FindFirstChild("Map")
	if previous then
		previous:Destroy()
	end
	local map = Instance.new("Folder")
	map.Name = "Map"
	local colliders = Instance.new("Folder")
	colliders.Name = "Colliders"
	colliders.Parent = map
	local origin = CFrame.new(config.Center)

	local function place(id: string, at: CFrame, scale: number?): Model
		local template = kit:FindFirstChild(id)
		assert(template and template:IsA("Model"), `no model {id} in LobbyKit`)
		local model = template:Clone()
		if scale then
			model:ScaleTo(scale)
		end
		for _, part in model:GetDescendants() do
			if part:IsA("BasePart") and part.Material == Enum.Material.Neon then
				part.Color = NEON
			end
		end
		model:PivotTo(origin * at)
		model.Parent = map
		return model
	end
	local function block(size: Vector3, at: CFrame, round: boolean?)
		local part = Instance.new("Part")
		part.Name = "Block"
		if round then
			part.Shape = Enum.PartType.Cylinder
			part.Size = Vector3.new(size.Y, size.X, size.X)
			part.CFrame = origin
				* at
				* CFrame.new(0, size.Y / 2, 0)
				* CFrame.Angles(0, 0, math.pi / 2)
		else
			part.Size = size
			part.CFrame = origin * at * CFrame.new(0, size.Y / 2, 0)
		end
		part.Anchored = true
		part.Transparency = 1
		part.CastShadow = false
		part.Parent = colliders
	end
	local function polar(degrees: number, radius: number): CFrame -- front (+Z) turned to the centre
		local a = math.rad(degrees)
		return CFrame.new(radius * math.sin(a), 0, -radius * math.cos(a)) * CFrame.Angles(0, -a, 0)
	end
	local function motion(model: Model, attributes: { [string]: number })
		for name, value in attributes do
			model:SetAttribute(name, value)
		end
		CollectionService:AddTag(model, "LobbyMotion")
	end
	-- An invisible anchor for light and particles.
	local function anchor(at: CFrame, size: Vector3?): Part
		local part = Instance.new("Part")
		part.Name = "Fx"
		part.Size = size or Vector3.one
		part.CFrame = origin * at
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Transparency = 1
		part.Parent = map
		return part
	end
	local function light(parent: Instance, color: Color3, range: number, brightness: number)
		local point = Instance.new("PointLight")
		point.Color = color
		point.Range = range
		point.Brightness = brightness
		point.Shadows = false
		point.Parent = parent
	end
	local function emit(parent: Instance, texture: string, props: { [string]: any })
		local emitter = Instance.new("ParticleEmitter")
		emitter.Texture = `rbxasset://textures/particles/{texture}`
		for name, value in props do
			(emitter :: any)[name] = value
		end
		emitter.Parent = parent
	end
	local function fade(low: number, high: number): NumberSequence
		return NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.25, low),
			NumberSequenceKeypoint.new(0.7, high),
			NumberSequenceKeypoint.new(1, 1),
		})
	end
	local function flame(at: CFrame, size: number)
		local part = anchor(at)
		light(part, FIRE, 22, 1.6)
		emit(part, "fire_main.dds", {
			Rate = 16,
			Lifetime = NumberRange.new(0.5, 0.9),
			Speed = NumberRange.new(3 * size, 5 * size),
			SpreadAngle = Vector2.new(9, 9),
			Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1.7 * size),
				NumberSequenceKeypoint.new(0.4, 1.4 * size),
				NumberSequenceKeypoint.new(1, 0.1),
			}),
			Color = ColorSequence.new(Color3.fromRGB(255, 196, 96), Color3.fromRGB(255, 88, 30)),
			Transparency = fade(0.15, 0.4),
			LightEmission = 1,
			LightInfluence = 0,
			Rotation = NumberRange.new(0, 360),
		})
		emit(part, "sparkles_main.dds", {
			Rate = 3,
			Lifetime = NumberRange.new(1.5, 2.6),
			Speed = NumberRange.new(4, 7),
			SpreadAngle = Vector2.new(20, 20),
			Size = NumberSequence.new(0.22, 0),
			Color = ColorSequence.new(FIRE),
			LightEmission = 1,
			LightInfluence = 0,
		})
	end

	-- Ground
	place("Floor", CFrame.identity)
	place("Edge", CFrame.identity)

	-- The die on its dais
	place("Dais", CFrame.identity)
	block(Vector3.new(21, 1.2, 0), CFrame.identity, true)
	block(Vector3.new(13, 8, 0), CFrame.identity, true)
	local die = place("D20", CFrame.new(0, 18.5, 0) * CFrame.Angles(0.35, 0.4, 0))
	motion(die, { SpinY = 14, SpinX = 5, Bob = 0.7, BobSeconds = 5 })
	local dieFx = anchor(CFrame.new(0, 18.5, 0), Vector3.new(12, 12, 12))
	light(dieFx, ARCANE, 40, 1.4)
	emit(dieFx, "sparkles_main.dds", {
		Rate = 14,
		Lifetime = NumberRange.new(2, 3.5),
		Speed = NumberRange.new(0.4, 1.4),
		SpreadAngle = Vector2.new(180, 180),
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0),
			NumberSequenceKeypoint.new(0.4, 0.45),
			NumberSequenceKeypoint.new(1, 0),
		}),
		Color = ColorSequence.new(Color3.fromRGB(255, 226, 150), ARCANE),
		LightEmission = 1,
		LightInfluence = 0,
	})

	-- Dragon gate, portal and guardians
	local gate = CFrame.new(GATE)
	for _, id in
		{
			"Gate",
			"DragonBody",
			"DragonTail",
			"DragonArms",
			"DragonHead",
			"DragonHorn",
			"DragonTeeth",
			"DragonEye",
			"DragonTongue",
			"DragonWing",
		}
	do
		place(id, gate)
	end
	for _, side in { -1, 1 } do
		place("Tower", gate * CFrame.new(23.5 * side, 0, -1))
		block(Vector3.new(11.5, 40, 0), gate * CFrame.new(23.5 * side, 0, -1), true)
		block(Vector3.new(9.5, 30, 10.5), gate * CFrame.new(15.6 * side, 0, 0))
		local id = if side < 0 then "Knight" else "Wizard"
		local at = CFrame.new(23.5 * side, 0, -61) * CFrame.Angles(0, math.rad(-14 * side), 0)
		place(id .. "Stone", at)
		place(id .. "Trim", at)
		block(Vector3.new(7.6, 20, 6.8), at)
		place("Brazier", CFrame.new(20.5 * side, 0, -36))
		block(Vector3.new(3.4, 6, 0), CFrame.new(20.5 * side, 0, -36), true)
		flame(CFrame.new(20.5 * side, 6.3, -36), 1)
	end
	block(Vector3.new(24, 26, 2), gate * CFrame.new(0, 0, -1))
	local portal = place("Vortex", gate * CFrame.new(0, 13, -0.6))
	motion(portal, { SpinZ = -26 })
	for _, part in portal:GetDescendants() do
		if part:IsA("BasePart") then
			part.Transparency = 0.25
		end
	end
	local glow = anchor(gate * CFrame.new(0, 13, 1.5), Vector3.new(17, 17, 1))
	light(glow, Color3.fromRGB(140, 150, 255), 44, 2)
	emit(glow, "sparkles_main.dds", {
		Rate = 26,
		Lifetime = NumberRange.new(1.4, 2.6),
		Speed = NumberRange.new(2, 5),
		EmissionDirection = Enum.NormalId.Back,
		SpreadAngle = Vector2.new(30, 30),
		Size = NumberSequence.new(0.5, 0),
		Color = ColorSequence.new(Color3.fromRGB(196, 160, 255), ARCANE),
		LightEmission = 1,
		LightInfluence = 0,
	})
	emit(glow, "smoke_main.dds", {
		Rate = 7,
		Lifetime = NumberRange.new(2, 3),
		Speed = NumberRange.new(0.5, 1.5),
		EmissionDirection = Enum.NormalId.Back,
		Size = NumberSequence.new(5, 8),
		Color = ColorSequence.new(Color3.fromRGB(120, 110, 255), Color3.fromRGB(60, 150, 255)),
		Transparency = fade(0.82, 0.88),
		LightEmission = 0.9,
		LightInfluence = 0,
		RotSpeed = NumberRange.new(-20, 20),
	})

	-- Gathering Point: the rune circle on the ground
	local zone = CFrame.new(config.ZoneOffset)
	local rune = place("Rune", zone * CFrame.new(0, 0.35, 0))
	motion(rune, { SpinY = 6 })
	local runeFx = anchor(zone * CFrame.new(0, 0.6, 0), Vector3.new(26, 0.4, 26))
	light(runeFx, ARCANE, 26, 0.8)
	emit(runeFx, "sparkles_main.dds", {
		Rate = 16,
		Lifetime = NumberRange.new(2, 4),
		Speed = NumberRange.new(1.5, 3),
		Size = NumberSequence.new(0.32, 0),
		Color = ColorSequence.new(ARCANE, Color3.fromRGB(255, 226, 150)),
		LightEmission = 1,
		LightInfluence = 0,
	})

	-- Solo Mode: the same circle, smaller and in green light, with its own banners
	local soloAt = CFrame.new(config.SoloZoneOffset)
	local soloRune = place("Rune", soloAt * CFrame.new(0, 0.35, 0), 0.62)
	motion(soloRune, { SpinY = -9 })
	for _, part in soloRune:GetDescendants() do
		if part:IsA("BasePart") and part.Material == Enum.Material.Neon then
			part.Color = SOLO_TINT
		end
	end
	local soloFx = anchor(soloAt * CFrame.new(0, 0.6, 0), Vector3.new(16, 0.4, 16))
	light(soloFx, LEAF, 20, 1)
	emit(soloFx, "sparkles_main.dds", {
		Rate = 11,
		Lifetime = NumberRange.new(2, 4),
		Speed = NumberRange.new(1.5, 3),
		Size = NumberSequence.new(0.3, 0),
		Color = ColorSequence.new(Color3.fromRGB(230, 255, 170), LEAF),
		LightEmission = 1,
		LightInfluence = 0,
	})
	local soloBack = soloAt * CFrame.Angles(0, math.rad(34), 0) -- front (+Z) turned to the plaza
	for _, side in { -1, 1 } do
		local at = soloBack * CFrame.new(8.5 * side, 0, -8.5)
		place("Banner", at, 0.62)
		block(Vector3.new(1.2, 13, 0), at, true)
	end
	-- An arch at the entrance of each circle; the board under it says what the circle is for (readable from both sides)
	for _, sign in
		{
			{
				At = zone * CFrame.new(0, 0, 19.5),
				Scale = 1.3,
				Tint = nil :: Color3?,
				Title = { "lobby.circle.versus", "Lawan Tim" },
				Info = { "lobby.circle.versusInfo", "Solo atau tim, melawan tim lain" },
			},
			{
				At = soloBack * CFrame.new(0, 0, 11.5),
				Scale = 1,
				Tint = SOLO_TINT :: Color3?,
				Title = { "lobby.circle.solo", "Mode Solo" },
				Info = { "lobby.circle.soloInfo", "Hanya kamu dan monster" },
			},
		}
	do
		local scale = sign.Scale
		local arch = place("Arch", sign.At, scale)
		for _, part in arch:GetDescendants() do
			if sign.Tint and part:IsA("BasePart") and part.Material == Enum.Material.Neon then
				part.Color = sign.Tint
			end
		end
		for _, side in { -1, 1 } do
			block(Vector3.new(3, 15, 3) * scale, sign.At * CFrame.new(6.2 * side * scale, 0, 0))
		end
		local function plank(size: Vector3, material: Enum.Material, color: Color3): Part
			local part = anchor(sign.At * CFrame.new(0, 13.6 * scale, 0), size * scale)
			part.Name = "CircleSign"
			part.Transparency = 0
			part.Material = material
			part.Color = color
			return part
		end
		plank(Vector3.new(9.6, 4.2, 1.3), Enum.Material.Metal, Color3.fromRGB(196, 148, 62))
		local board =
			plank(Vector3.new(9.1, 3.7, 1.5), Enum.Material.Wood, Color3.fromRGB(58, 38, 28))
		for _, face in { Enum.NormalId.Back, Enum.NormalId.Front } do
			local gui = Instance.new("SurfaceGui")
			gui.Face = face
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.PixelsPerStud = 50
			gui.LightInfluence = 0.15
			gui.Parent = board
			for index, text in { sign.Title, sign.Info } do
				local label = Instance.new("TextLabel")
				label.AnchorPoint = Vector2.new(0.5, 0)
				label.Position = UDim2.fromScale(0.5, if index == 1 then 0.06 else 0.62)
				label.Size = UDim2.fromScale(0.92, if index == 1 then 0.54 else 0.3)
				label.BackgroundTransparency = 1
				label.Font = if index == 1
					then Enum.Font.BuilderSansBold
					else Enum.Font.BuilderSansMedium
				label.TextScaled = true
				label.TextColor3 = if index == 1
					then Color3.fromRGB(255, 232, 180)
					else Color3.fromRGB(236, 226, 210)
				label.Text = text[2]
				label:SetAttribute("Key", text[1])
				label.Parent = gui
				CollectionService:AddTag(label, "LobbySign")
			end
		end
	end

	-- Stations with their name plaque
	for _, spec in config.Stations do
		local station = STATIONS[spec.Id]
		if station then
			local at = CFrame.new(spec.Offset) * CFrame.Angles(0, math.rad(spec.Yaw), 0)
			place(station.Model, at)
			block(Vector3.new(14, 12, 9), at * CFrame.new(0, 0, -3))
			local plaque =
				anchor(at * CFrame.new(0, station.PlaqueY, 6.35), Vector3.new(10, 2.4, 0.1))
			plaque.Name = "Plaque"
			local gui = Instance.new("SurfaceGui")
			gui.Face = Enum.NormalId.Back
			gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
			gui.PixelsPerStud = 40
			gui.LightInfluence = 0.2
			gui.Parent = plaque
			local label = Instance.new("TextLabel")
			label.AnchorPoint = Vector2.new(0.5, 0.5)
			label.Position = UDim2.fromScale(0.5, 0.5)
			label.Size = UDim2.fromScale(0.9, 0.72)
			label.BackgroundTransparency = 1
			label.Font = Enum.Font.BuilderSansBold
			label.TextScaled = true
			label.TextColor3 = Color3.fromRGB(250, 228, 176)
			label.Text = station.Text
			label:SetAttribute("Key", station.Key)
			label.Parent = gui
			CollectionService:AddTag(label, "LobbySign")
			light(anchor(at * CFrame.new(0, 7, 7)), Color3.fromRGB(255, 200, 130), 20, 1)
		end
	end

	-- Leaderboard wall (same frame as LobbyBuilder's boards)
	local wall = config.LeaderboardMonument
	local toCentre = wall.LookAt - wall.Offset
	local wallAt = CFrame.new(wall.Offset)
		* CFrame.Angles(0, math.atan2(-toCentre.Z, toCentre.X), 0)
	place("Legend", wallAt, wall.Scale)
	block(Vector3.new(3.5, 14, 44), wallAt * CFrame.new(-1.8, 0, 0))

	-- South avenue
	for _, side in { -1, 1 } do
		for _, z in { 40, 58 } do
			place("Banner", CFrame.new(13 * side, 0, z), 0.8)
			block(Vector3.new(1.4, 17, 0), CFrame.new(13 * side, 0, z), true)
		end
	end
	-- Lamps and benches round the dais, trees on the lawns
	for _, degrees in { 24, 74, 118, 155, -24, -74, -118, -155 } do
		place("Lamp", polar(degrees, 31))
		block(Vector3.new(1.4, 11, 0), polar(degrees, 31), true)
	end
	for _, degrees in { 24, 74, 118, -24, -74, -118 } do
		light(
			anchor(polar(degrees, 30) * CFrame.new(0, 10, 0)),
			Color3.fromRGB(150, 205, 255),
			20,
			0.9
		)
	end
	for _, degrees in { 40, 140, -40, -140 } do
		place("Bench", polar(degrees, 21) * CFrame.Angles(0, 0, 0))
		block(Vector3.new(7, 2, 2.2), polar(degrees, 21))
	end
	for index, spot in
		{
			{ 75, 70, 1 },
			{ 118, 71, 0.9 },
			{ 160, 66, 1.05 },
			{ -97, 77, 0.7 },
			{ -75, 70, 0.95 },
			{ -118, 71, 1.05 },
			{ -160, 66, 0.95 },
		}
	do
		local at = polar(spot[1], spot[2])
		local blossom = index % 2 == 1
		place(
			if blossom then "TreeBlossom" else "TreeGold",
			at * CFrame.Angles(0, index * 1.7, 0),
			spot[3]
		)
		block(Vector3.new(2.6, 12, 0), at, true)
		emit(anchor(at * CFrame.new(0, 14, 0), Vector3.new(14, 2, 14)), "sparkles_main.dds", {
			Rate = 1.6,
			Lifetime = NumberRange.new(5, 7),
			Speed = NumberRange.new(0.6, 1.4),
			EmissionDirection = Enum.NormalId.Bottom,
			Acceleration = Vector3.new(0.5, -0.4, 0.2),
			Size = NumberSequence.new(0.35),
			Color = ColorSequence.new(
				if blossom then Color3.fromRGB(255, 190, 214) else Color3.fromRGB(255, 186, 84)
			),
			Transparency = fade(0.1, 0.3),
			Rotation = NumberRange.new(0, 360),
			RotSpeed = NumberRange.new(-60, 60),
		})
	end

	-- Fireflies over the whole square
	emit(anchor(CFrame.new(0, 7, 0), Vector3.new(130, 10, 130)), "sparkles_main.dds", {
		Rate = 14,
		Lifetime = NumberRange.new(5, 8),
		Speed = NumberRange.new(0.3, 1),
		SpreadAngle = Vector2.new(180, 180),
		Size = NumberSequence.new(0.26),
		Color = ColorSequence.new(Color3.fromRGB(255, 220, 130)),
		Transparency = fade(0.1, 0.35),
		LightEmission = 1,
		LightInfluence = 0,
	})

	-- The world beyond the edge
	local isles: { { any } } = {
		{ "IsleCastle", -205, 18, -250, 1.15 },
		{ "IsleGarden", 175, 30, -170, 1 },
		{ "IsleGarden", -190, -8, 60, 1.1 },
		{ "IsleCastle", 260, -30, 90, 0.8 },
		{ "IsleGarden", 90, 16, 215, 0.8 },
	}
	for index, isle in isles do
		local model = place(
			isle[1],
			CFrame.new(isle[2], isle[3], isle[4]) * CFrame.Angles(0, index * 1.3, 0),
			isle[5]
		)
		motion(model, { Bob = 2.5, BobSeconds = 13 + index * 2 })
	end
	local random = Random.new(12)
	for index = 1, 26 do
		local a = index / 26 * 2 * math.pi + random:NextNumber(-0.1, 0.1)
		local r = random:NextNumber(130, 330)
		local cloud = place(
			"Cloud",
			CFrame.new(math.sin(a) * r, random:NextNumber(-72, -38), math.cos(a) * r)
				* CFrame.Angles(0, random:NextNumber(0, 6), 0),
			random:NextNumber(1.1, 2.4)
		)
		motion(cloud, { Orbit = random:NextNumber(0.12, 0.3) })
		for _, part in cloud:GetDescendants() do
			if part:IsA("BasePart") then
				part.CastShadow = false
				part.Transparency = 0.12
			end
		end
	end

	map.Parent = lobby
	return `{#map:GetDescendants()} instances`
end

return LobbyDresser
