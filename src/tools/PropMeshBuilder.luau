--!strict
-- Studio-only: builds the held tools, weapons, arrow and loot chest from PropMeshes/<Id>.json and
-- installs them as templates (ReplicatedStorage.WeaponModels / ServerStorage.PropModels).
-- Source: art/blender/weapons/RAX_Weapons.blend -> RAX_Weapons.glb -> glb_to_meshes.py -> PropMeshes.
--
--   require(game.ServerStorage.Tools.PropMeshBuilder).install("StoneAxe") -- edit mode, then Ctrl+S
--
--   require(...).installResource("Tree") / .restyleDecor()
--
-- Each model becomes one vertex coloured MeshPart per kind: Main (matte), Metal, Glow (neon), Water.
-- The meshes are uploaded as Mesh assets of the signed-in creator, because an EditableMesh is not saved
-- with the place. A replaced template is kept under <Folder>_Backup.

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

-- P (flat rgb 0-255) and C (0-based palette index per triangle): baked face colours instead of COLORS[Mat].
-- S: V holds whole numbers of 1 / S stud.
type Piece = {
	Mat: string,
	V: { number },
	F: { number },
	P: { number }?,
	C: { number }?,
	S: number?,
}

local COLORS: { [string]: Color3 } = {
	wood = Color3.fromRGB(143, 98, 58),
	woodlight = Color3.fromRGB(196, 156, 104),
	wooddark = Color3.fromRGB(92, 62, 42),
	leather = Color3.fromRGB(112, 62, 42),
	rope = Color3.fromRGB(206, 186, 140),
	stone = Color3.fromRGB(128, 134, 142),
	stoneedge = Color3.fromRGB(188, 194, 202),
	iron = Color3.fromRGB(84, 90, 100),
	steel = Color3.fromRGB(208, 214, 222),
	gold = Color3.fromRGB(222, 176, 82),
	red = Color3.fromRGB(178, 48, 42),
	bone = Color3.fromRGB(230, 220, 192),
	hide = Color3.fromRGB(168, 116, 74),
	beast = Color3.fromRGB(70, 62, 112),
	beastdark = Color3.fromRGB(42, 37, 70),
	beastlight = Color3.fromRGB(112, 106, 160),
	-- Resource nodes (art/blender/resources/RAX_Resources.blend)
	bark = Color3.fromRGB(82, 58, 48),
	barkdark = Color3.fromRGB(54, 39, 38),
	barklight = Color3.fromRGB(116, 86, 64),
	heart = Color3.fromRGB(202, 152, 98),
	heartdark = Color3.fromRGB(158, 108, 66),
	moss = Color3.fromRGB(92, 122, 62),
	leaf = Color3.fromRGB(66, 106, 70),
	leafdark = Color3.fromRGB(40, 72, 62),
	leaflight = Color3.fromRGB(118, 150, 76),
	pine = Color3.fromRGB(40, 80, 72),
	pinedark = Color3.fromRGB(26, 54, 56),
	pinelight = Color3.fromRGB(70, 116, 92),
	rock = Color3.fromRGB(98, 94, 104),
	rockdark = Color3.fromRGB(66, 62, 76),
	rocklight = Color3.fromRGB(142, 136, 138),
	berry = Color3.fromRGB(206, 36, 58),
	fern = Color3.fromRGB(78, 124, 92),
	ferndark = Color3.fromRGB(48, 86, 76),
	fernlight = Color3.fromRGB(136, 172, 104),
	thorn = Color3.fromRGB(92, 52, 60),
	rust = Color3.fromRGB(146, 84, 58),
	cloth = Color3.fromRGB(226, 216, 196),
	water = Color3.fromRGB(86, 178, 226),
	glowblue = Color3.fromRGB(70, 176, 235),
	glowamber = Color3.fromRGB(240, 138, 36),
	glowgreen = Color3.fromRGB(64, 205, 165),
	glowviolet = Color3.fromRGB(150, 100, 240),
	glowred = Color3.fromRGB(235, 48, 58),
	glowwhite = Color3.fromRGB(255, 246, 214),
}

-- Island models (art/blender/map/RAX_Map.blend): one family = base colour + a tone for faces that look down
-- ("dark") and one for faces that look up ("light"). Same rule as in Blender.
local FAMILIES: { [string]: { { number } } } = {
	mbark = { { 96, 68, 52 } },
	mpale = { { 196, 188, 178 } },
	mchar = { { 44, 38, 42 } },
	mdead = { { 92, 80, 92 } },
	mmaple = { { 214, 104, 38 }, { 156, 58, 34 }, { 244, 160, 58 } },
	mbamboo = { { 122, 164, 66 } },
	mbambooleaf = { { 150, 194, 74 } },
	mpalm = { { 74, 152, 74 } },
	mwillow = { { 96, 142, 84 }, { 63, 93, 55 }, { 140, 182, 104 } },
	msakura = { { 240, 158, 186 }, { 204, 112, 152 }, { 255, 200, 214 } },
	mcactus = { { 86, 142, 82 } },
	mcap = { { 188, 58, 74 }, { 128, 38, 74 }, { 226, 92, 96 } },
	mstem = { { 224, 208, 190 } },
	mcrystal = { { 150, 138, 220 }, { 104, 92, 178 }, { 200, 192, 250 } },
	mfir = { { 44, 92, 78 } },
	msnow = { { 226, 234, 244 }, { 168, 186, 212 }, { 250, 252, 255 } },
	mrock = { { 118, 112, 116 }, { 78, 74, 84 }, { 156, 150, 148 } },
	mstone = { { 134, 132, 138 }, { 92, 90, 100 }, { 172, 168, 166 } },
	msand = { { 214, 176, 116 } },
	mplank = { { 150, 102, 60 } },
	mred = { { 196, 54, 50 } },
	mwhite = { { 236, 228, 212 } },
	mroof = { { 92, 72, 120 } },
	mlava = { { 58, 50, 54 } },
	mgrass = { { 232, 232, 224 }, { 196, 198, 190 }, { 255, 255, 250 } },
	mgold = { { 222, 176, 82 } },
	mfall = { { 112, 190, 228 }, { 84, 164, 212 }, { 158, 216, 240 } },
	mfoam = { { 222, 240, 250 }, { 190, 220, 240 }, { 250, 254, 255 } },
	mmoss = { { 92, 122, 62 } },
	mhay = { { 206, 172, 84 } },
	mpumpkin = { { 224, 118, 34 } },
}
for name, tones in FAMILIES do
	local base = tones[1]
	local dark = tones[2] or { base[1] * 0.66, base[2] * 0.66, base[3] * 0.66 }
	local light = tones[3]
		or {
			math.min(255, base[1] * 1.22 + 14),
			math.min(255, base[2] * 1.22 + 14),
			math.min(255, base[3] * 1.22 + 14),
		}
	COLORS[name] = Color3.fromRGB(base[1], base[2], base[3])
	COLORS[name .. "dark"] = Color3.fromRGB(dark[1], dark[2], dark[3])
	COLORS[name .. "light"] = Color3.fromRGB(light[1], light[2], light[3])
end

type Kind = "Main" | "Metal" | "Glow" | "Water"
local KINDS: { Kind } = { "Main", "Metal", "Glow", "Water" }
local MATERIALS: { [string]: Enum.Material } = {
	Main = Enum.Material.SmoothPlastic,
	Metal = Enum.Material.Metal,
	Glow = Enum.Material.Neon,
	Water = Enum.Material.Glass,
}

local function kindOf(material: string): Kind
	if material == "iron" or material == "steel" or material == "gold" then
		return "Metal"
	elseif material == "water" then
		return "Water"
	elseif string.sub(material, 1, 4) == "glow" then
		return "Glow"
	end
	return "Main"
end

local PropMeshBuilder = {}

PropMeshBuilder.Weapons = {
	"WoodAxe",
	"StoneAxe",
	"IronAxe",
	"WoodPickaxe",
	"StonePickaxe",
	"IronPickaxe",
	"Machete",
	"AlphaBlade",
	"WoodenSpear",
	"IronSpear",
	"HuntingBow",
	"Arrow",
	-- dragon loot (art/blender/dragon_loot)
	"EmberBlade",
	"WaveTrident",
	"QuakeHammer",
	"StormBow",
	"FireArrow",
}

-- Weapon skins sold in the shop (CosmeticConfig, Category "Weapon"). Source: art/blender/weapon_skins.
PropMeshBuilder.WeaponSkins = {
	"AxeEmberDrake",
	"AxeFrostShard",
	"PickaxeRaven",
	"PickaxeGolem",
	"MacheteKeris",
	"MacheteShark",
	"SpearTrident",
	"SpearMoon",
	"BowDawnwing",
	"BowSakura",
}

local function backup(folder: Instance, name: string)
	local old = folder:FindFirstChild(name)
	if not old then
		return
	end
	local store = ServerStorage:FindFirstChild(folder.Name .. "_Backup")
	if not store then
		local created = Instance.new("Folder")
		created.Name = folder.Name .. "_Backup"
		created.Parent = ServerStorage
		store = created
	end
	old.Parent = store
end

-- One MeshPart from every piece that is of `kind`, positioned so the authored origin is (0, 0, 0).
local function buildPart(
	id: string,
	pieces: { Piece },
	kind: Kind,
	fidelity: Enum.CollisionFidelity?
): MeshPart?
	local mesh = AssetService:CreateEditableMesh()
	local low = Vector3.one * math.huge
	local high = -low
	local any = false
	for _, piece in pieces do
		if kindOf(piece.Mat) == kind then
			local unit = 1 / (piece.S or 1)
			for i = 1, #piece.V, 3 do
				local point = Vector3.new(piece.V[i], piece.V[i + 1], piece.V[i + 2]) * unit
				low, high = low:Min(point), high:Max(point)
			end
		end
	end
	-- Uploaded vertices are drawn relative to the part centre, so they must be centred on zero.
	local centre = (low + high) / 2
	for _, piece in pieces do
		if kindOf(piece.Mat) == kind then
			any = true
			local unit = 1 / (piece.S or 1)
			local color = mesh:AddColor(COLORS[piece.Mat], 1)
			local palette: { number } = {}
			local baked = piece.P or {}
			for i = 1, #baked, 3 do
				table.insert(
					palette,
					mesh:AddColor(Color3.fromRGB(baked[i], baked[i + 1], baked[i + 2]), 1)
				)
			end
			local vertices: { number } = {}
			local points: { Vector3 } = {}
			for i = 1, #piece.V, 3 do
				local point = Vector3.new(piece.V[i], piece.V[i + 1], piece.V[i + 2]) * unit
					- centre
				table.insert(points, point)
				table.insert(vertices, mesh:AddVertex(point))
			end
			for i = 1, #piece.F, 3 do
				local a, b, c = piece.F[i] + 1, piece.F[i + 1] + 1, piece.F[i + 2] + 1
				local cross = (points[b] - points[a]):Cross(points[c] - points[a])
				if cross.Magnitude > 1e-6 then
					local face = mesh:AddTriangle(vertices[a], vertices[b], vertices[c])
					local normal = mesh:AddNormal(cross.Unit)
					mesh:SetFaceNormals(face, { normal, normal, normal })
					local tone = if piece.C then palette[piece.C[(i + 2) / 3] + 1] else color
					mesh:SetFaceColors(face, { tone, tone, tone })
				end
			end
		end
	end
	if not any then
		return nil
	end
	local params = {
		Name = `{id}_{kind}`,
		Description = "RAX prop mesh",
		CreatorId = game.CreatorId,
		CreatorType = if game.CreatorType == Enum.CreatorType.Group
			then Enum.AssetCreatorType.Group
			else Enum.AssetCreatorType.User,
	}
	local result, assetId
	for attempt = 1, 4 do
		local ok, err = pcall(function()
			result, assetId = (AssetService :: any):CreateAssetAsync(
				mesh,
				Enum.AssetType.Mesh,
				params
			)
		end)
		if ok and result == Enum.CreateAssetResult.Success then
			break
		end
		assert(attempt < 4, `{params.Name}: upload failed ({result}, {err})`)
		task.wait(3)
	end
	local part = AssetService:CreateMeshPartAsync(
		Content.fromAssetId(assetId),
		{ CollisionFidelity = fidelity or Enum.CollisionFidelity.Box }
	)
	part.Name = kind
	part.Material = MATERIALS[kind]
	part.Color = Color3.new(1, 1, 1)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CFrame = CFrame.new(centre)
	part:SetAttribute("AssetId", assetId)
	return part
end

local function buildModel(id: string, source: string): Model
	local pieces = (require :: any)((script.Parent :: any).PropMeshes[source]) :: { Piece }
	local model = Instance.new("Model")
	model.Name = id
	for _, kind in KINDS do
		local part = buildPart(source, pieces, kind)
		if part then
			part.Parent = model
		end
	end
	model.WorldPivot = CFrame.identity
	return model
end

function PropMeshBuilder.install(id: string): Model
	local model = buildModel(id, id)
	local folder: Instance = (ReplicatedStorage :: any).WeaponModels
	backup(folder, id)
	model.Parent = folder
	return model
end

-- Chest: a "Base" and a "Lid" sub-model; ChestService swings the lid around LidHinge.
function PropMeshBuilder.installChest(): Model
	local model = Instance.new("Model")
	model.Name = "LootChest"
	buildModel("Base", "LootChest").Parent = model
	buildModel("Lid", "LootChest_Lid").Parent = model
	model.WorldPivot = CFrame.identity
	local folder: Instance = (ServerStorage :: any).PropModels
	backup(folder, "LootChest")
	model.Parent = folder
	return model
end

-- An item lying in the world / drawn as an icon.
function PropMeshBuilder.installItem(id: string): Model
	local model = buildModel(id, id)
	local folder: Instance = (ServerStorage :: any).ItemModels
	backup(folder, id)
	model.Parent = folder
	return model
end

-- A building piece with its own mesh (BuildingService clones ServerStorage.BuildingModels.<Id>; origin = bottom middle).
function PropMeshBuilder.installBuilding(id: string): Model
	local model = buildModel(id, id)
	for _, part in model:GetChildren() do
		(part :: BasePart).CanCollide = part.Name == "Main";
		(part :: BasePart).CanQuery = true
	end
	local folder: Instance = (ServerStorage :: any).BuildingModels
	backup(folder, id)
	model.Parent = folder
	return model
end

-- Pictures of the menus: class icons and hats, rank crests, badge medals (art/blender/menu). IconService copies them to
-- the client; Icon... models face +Z, Hat... models stand around the middle of a head 1.2 studs wide, front = -Z.
PropMeshBuilder.MenuArt = {
	"IconTierCastaway",
	"IconTierScavenger",
	"IconTierForager",
	"IconTierRaider",
	"IconTierWarden",
	"IconTierApex",
	"IconBadgeFirstNight",
	"IconBadgeSurvive3",
	"IconBadgeEscapist",
	"IconBadgeAllWays",
	"IconBadgeBuilder",
	"IconBadgeExplorer",
	"IconBadgeSocial",
	"IconBadgeVeteran",
	"IconClassForager",
	"IconClassBuilder",
	"IconClassHunter",
	"IconClassMedic",
	"IconClassScout",
	"HatForager",
	"HatBuilder",
	"HatHunter",
	"HatMedic",
	"HatScout",
	"IconStreak",
	"IconBadgeDragonSlayer",
	"IconBadgeHunter1",
	"IconBadgeHunter2",
	"IconBadgeHunter3",
	"IconBadgeDays100",
	"IconBadgeFlags50",
	"IconBadgeGatherer",
	"IconBadgeFriends",
	"IconOnceLike",
	"IconOnceDiscord",
	"IconOnceInvite",
}

function PropMeshBuilder.installMenu(id: string): Model
	local model = buildModel(id, id)
	local folder: Instance = (ServerStorage :: any).MenuIcons
	backup(folder, id)
	model.Parent = folder
	return model
end

-- Armor suit (art/blender/armor/make_armor.py; AlphaArmor: RAX_AlphaArmor.glb): one mesh per kind of limb, made for a 1 x 1 x 1 limb. The parts
-- stand around an ordinary body here (that is what the icon shows); ArmorService uses the Limb attributes.
type LimbSpot = { Mesh: string, Limb: string, Size: Vector3, At: Vector3 }
local LIMBS: { LimbSpot } = {
	{
		Mesh = "UpperTorso",
		Limb = "UpperTorso",
		Size = Vector3.new(2, 1.6, 1),
		At = Vector3.zero,
	},
	{
		Mesh = "LowerTorso",
		Limb = "LowerTorso",
		Size = Vector3.new(2, 0.4, 1),
		At = Vector3.new(0, -1, 0),
	},
}
for _, side in { "Left", "Right" } do
	local x = if side == "Left" then -1 else 1
	for name, spot in
		{
			UpperArm = { Vector3.new(1, 1.17, 1), Vector3.new(1.55, 0.2, 0) },
			LowerArm = { Vector3.new(1, 1.05, 1), Vector3.new(1.55, -0.75, 0) },
			LowerLeg = { Vector3.new(1, 1.2, 1), Vector3.new(0.55, -2.6, 0) },
		}
	do
		table.insert(LIMBS, {
			Mesh = name,
			Limb = side .. name,
			Size = spot[1],
			At = spot[2] * Vector3.new(x, 1, 1),
		})
	end
end

function PropMeshBuilder.installArmor(id: string): Model
	local model = Instance.new("Model")
	model.Name = id
	local built: { [string]: Model } = {}
	for _, spot in LIMBS do
		local source = built[spot.Mesh]
		if not source then
			source = buildModel(spot.Mesh, `{id}_{spot.Mesh}`)
			built[spot.Mesh] = source
		end
		for _, part in source:GetChildren() do
			local piece = part:Clone() :: BasePart
			piece.Name = spot.Limb .. piece.Name
			piece:SetAttribute("Limb", spot.Limb)
			piece:SetAttribute("LimbSize", piece.Size)
			piece:SetAttribute("LimbOffset", piece.Position)
			local offset = piece.Position
			piece.Size *= spot.Size
			piece.CFrame = CFrame.new(spot.At + offset * spot.Size)
			piece.Parent = model
		end
	end
	model.WorldPivot = CFrame.identity
	local folder = ServerStorage:FindFirstChild("ArmorModels")
	if not folder then
		local created = Instance.new("Folder")
		created.Name = "ArmorModels"
		created.Parent = ServerStorage
		folder = created
	end
	backup(folder :: Instance, id)
	model.Parent = folder
	return model
end

-- Resource nodes. `Parts` = role -> mesh; the server hides every part of a harvested node except the ones
-- marked Remains (stump, rubble). Collider = invisible box, also what the cursor and arrows hit.
type ResourceSpec = { Parts: { [string]: string }, Collider: Vector3, Solid: boolean, Glow: string? }

local TRUNK = Vector3.new(2.6, 9, 2.6)
local BOULDER = Vector3.new(5.6, 4.6, 4.8)
local RESOURCES: { [string]: ResourceSpec } = {
	Tree = {
		Parts = {
			Trunk = "Oak_Trunk",
			Leaves = "Oak_Leaves",
			Fungus = "Oak_Glow",
			Stump = "Oak_Stump",
		},
		Collider = TRUNK,
		Solid = true,
		Glow = "glowgreen",
	},
	Tree2 = {
		Parts = {
			Trunk = "Fir_Trunk",
			Leaves = "Fir_Leaves",
			Fungus = "Fir_Glow",
			Stump = "Fir_Stump",
		},
		Collider = TRUNK,
		Solid = true,
		Glow = "glowgreen",
	},
	Rock = {
		Parts = { Boulder = "OreBlue_Main", Ore = "OreBlue_Glow", Rubble = "OreBlue_Rubble" },
		Collider = BOULDER,
		Solid = true,
		Glow = "glowblue",
	},
	Rock2 = {
		Parts = { Boulder = "OreAmber_Main", Ore = "OreAmber_Glow", Rubble = "OreAmber_Rubble" },
		Collider = BOULDER,
		Solid = true,
		Glow = "glowamber",
	},
	Bush = {
		Parts = { Fern = "Fern_Main", Flowers = "Fern_Flowers" },
		Collider = Vector3.new(4, 3, 4),
		Solid = false,
		Glow = "glowviolet",
	},
	BerryBush = {
		Parts = { Bramble = "Bramble_Main", Berries = "Bramble_Berries" },
		Collider = Vector3.new(4.4, 3, 4.4),
		Solid = false,
	},
	ScrapPile = {
		Parts = { Scrap = "Scrap_Main" },
		Collider = Vector3.new(4.4, 2.4, 3.8),
		Solid = true,
	},
	FuelDrum = {
		Parts = { Cask = "Cask_Main", Oil = "Cask_Glow" },
		Collider = Vector3.new(2.8, 3.5, 2.8),
		Solid = true,
		Glow = "glowamber",
	},
	RadioCrate = {
		Parts = { Relay = "Relay_Main", Crystals = "Relay_Glow" },
		Collider = Vector3.new(3.2, 2.4, 2.6),
		Solid = true,
		Glow = "glowblue",
	},
	MedCrate = {
		Parts = { Chest = "Apothecary_Main", Potions = "Apothecary_Glow" },
		Collider = Vector3.new(3.2, 2, 3),
		Solid = true,
		Glow = "glowgreen",
	},
	WaterSpring = {
		Parts = { Basin = "Spring_Main", Pool = "Spring_Water", Runes = "Spring_Glow" },
		Collider = Vector3.new(6, 1.4, 6),
		Solid = false,
		Glow = "glowblue",
	},
	DropWood = {
		Parts = { Logs = "DropWood_Main" },
		Collider = Vector3.new(2.2, 2, 3.2),
		Solid = false,
	},
	DropStone = {
		Parts = { Stones = "DropStone_Main", Ore = "DropStone_Glow" },
		Collider = Vector3.new(2.4, 1.4, 2),
		Solid = false,
	},
}
local THEMES = {
	"Autumn",
	"Desert",
	"Bamboo",
	"Ancient",
	"Tropic",
	"Lake",
	"Haunted",
	"Mushroom",
	"Blossom",
	"Crystal",
	"Snow",
	"Ember",
	"Pine",
}
for _, theme in THEMES do
	RESOURCES["Tree_" .. theme] = {
		Parts = {
			Trunk = `Map_{theme}_Trunk`,
			Leaves = `Map_{theme}_Leaves`,
			Stump = `Map_{theme}_Stump`,
		},
		Collider = TRUNK,
		Solid = true,
	}
end
PropMeshBuilder.Resources = RESOURCES
PropMeshBuilder.Themes = THEMES

function PropMeshBuilder.installResource(id: string): Model
	local spec = RESOURCES[id]
	local model = Instance.new("Model")
	model.Name = id
	local collider = Instance.new("Part")
	collider.Name = "Collider"
	collider.Size = spec.Collider
	collider.CFrame = CFrame.new(0, spec.Collider.Y / 2, 0)
	collider.Transparency = 1
	collider.CastShadow = false
	collider.Anchored = true
	collider.CanCollide = spec.Solid
	collider.CanQuery = spec.Solid
	collider.CanTouch = false
	collider:SetAttribute("Solid", spec.Solid)
	collider.Parent = model
	model.PrimaryPart = collider
	for role, source in spec.Parts do
		for _, part in buildModel(role, source):GetChildren() do
			part.Name = role .. (if part.Name == "Main" then "" else part.Name)
			part:SetAttribute("Solid", false)
			if role == "Stump" or role == "Rubble" then
				part:SetAttribute("Remains", true)
			end
			part.Parent = model
		end
	end
	if spec.Glow then
		local light = Instance.new("PointLight")
		light.Color = COLORS[spec.Glow]
		light.Range = 9
		light.Brightness = 0.7
		light.Shadows = false
		light.Parent = collider
	end
	model.WorldPivot = CFrame.identity
	collider.PivotOffset = CFrame.new(0, -spec.Collider.Y / 2, 0)
	local folder: Instance = (ServerStorage :: any).ResourceModels
	backup(folder, id)
	model.Parent = folder
	return model
end

-- Everything IslandBuilder places, as templates in ServerStorage.MapKit_Island: one Model per name with its parts at
-- the authored offset. "Tree_<Theme>" = stump + trunk + leaves in one mesh (scenery). Skips what is there already,
-- so it can be run again after a failed upload. Returns what is still missing.
local PRECISE: { [string]: boolean } = {
	Bridge = true,
	Stairs = true,
	RuinArch = true,
	CastleGate = true,
	StallRed = true,
	StallViolet = true,
	Tent = true,
	Cart = true,
	Pier = true,
	Boat = true,
}
local KIT = {
	"Cliff1",
	"Cliff2",
	"Cliff3",
	"SeaRock",
	"Boulder",
	"Pebbles",
	"Grass",
	"GrassWide",
	"Flowers",
	"Reeds",
	"PillarTall",
	"PillarBroken",
	"RuinWall",
	"RuinArch",
	"Bridge",
	"StallRed",
	"StallViolet",
	"Tent",
	"Crates",
	"Cart",
	"LampPost",
	"CurbStone",
	"CastleTower",
	"CastleSpire",
	"CastleWall",
	"CastleGate",
	"Stairs",
	"Pier",
	"Boat",
	"Waterfall",
	"Fx_Ring",
	"Fx_Rays",
	"Fx_Shard",
}

function PropMeshBuilder.installKit(): { string }
	local kit = ServerStorage:FindFirstChild("MapKit_Island")
	if not kit then
		local created = Instance.new("Folder")
		created.Name = "MapKit_Island"
		created.Parent = ServerStorage
		kit = created
	end
	local jobs: { { name: string, sources: { string } } } = {}
	for _, name in KIT do
		table.insert(jobs, { name = name, sources = { "Map_" .. name } })
	end
	for _, theme in THEMES do
		table.insert(jobs, {
			name = "Tree_" .. theme,
			sources = { `Map_{theme}_Stump`, `Map_{theme}_Trunk`, `Map_{theme}_Leaves` },
		})
		if theme ~= "Pine" then
			table.insert(jobs, { name = "Mark_" .. theme, sources = { "Map_Mark_" .. theme } })
		end
	end
	local missing: { string } = {}
	local running = 0
	for _, job in jobs do
		if (kit :: Instance):FindFirstChild(job.name) then
			continue
		end
		while running >= 4 do
			task.wait(0.1)
		end
		running += 1
		task.spawn(function()
			local ok, err = pcall(function()
				local pieces: { Piece } = {}
				for _, source in job.sources do
					for _, piece in (require :: any)((script.Parent :: any).PropMeshes[source]) do
						table.insert(pieces, piece)
					end
				end
				local fidelity = if PRECISE[job.name] or string.find(job.name, "^Mark_")
					then Enum.CollisionFidelity.PreciseConvexDecomposition
					elseif
						string.find(job.name, "Cliff") or string.find(job.name, "Rock")
					then Enum.CollisionFidelity.Hull
					else Enum.CollisionFidelity.Box
				local model = Instance.new("Model")
				model.Name = job.name
				for _, kind in KINDS do
					local part = buildPart(job.name, pieces, kind, fidelity)
					if part then
						part.Parent = model
					end
				end
				model.WorldPivot = CFrame.identity
				model.Parent = kit
			end)
			if not ok then
				table.insert(missing, `{job.name}: {err}`)
			end
			running -= 1
		end)
	end
	while running > 0 do
		task.wait(0.1)
	end
	return missing
end

-- The effect meshes of client MatchFx (Ring, Rays, Shard) and RewardUI (Halo, Star, Shock) go to
-- ReplicatedStorage.Assets.Fx.
function PropMeshBuilder.installFx(): string
	local assets = (ReplicatedStorage :: any).Assets :: Instance
	local folder = assets:FindFirstChild("Fx") or Instance.new("Folder")
	folder.Name = "Fx"
	folder.Parent = assets
	local sizes: { string } = {}
	for _, name in { "Ring", "Rays", "Shard", "Halo", "Star", "Shock" } do
		local pieces: { Piece } = (require :: any)(
			(script.Parent :: any).PropMeshes["Map_Fx_" .. name]
		)
		for _, kind in KINDS do
			local part = buildPart("Fx_" .. name, pieces, kind, Enum.CollisionFidelity.Box)
			if part then
				local old = folder:FindFirstChild(name)
				if old then
					old:Destroy()
				end
				part.Name = name
				part.CastShadow = false
				part.Parent = folder
				table.insert(sizes, `{name} {part.Size}`)
			end
		end
	end
	return table.concat(sizes, "; ")
end

-- Scenery: the same trees and rocks in one mesh each and WITHOUT anything that glows, so what glows is
-- what can be harvested. Swaps the meshes in World/Island01/DecorArt in place; the old ones are kept in
-- ServerStorage.DecorArt_Backup. Trees are put on their invisible trunk collider.
local DECOR: { [string]: { string } } = {
	OakDecor = { "Oak_Stump", "Oak_Trunk", "Oak_Leaves" },
	FirDecor = { "Fir_Stump", "Fir_Trunk", "Fir_Leaves" },
	BoulderA = { "OreBlue_Main" },
	BoulderB = { "OreAmber_Main" },
}

function PropMeshBuilder.restyleDecor(): number
	local kit: { [string]: MeshPart } = {}
	for id, sources in DECOR do
		local pieces: { Piece } = {}
		for _, source in sources do
			for _, piece in (require :: any)((script.Parent :: any).PropMeshes[source]) do
				table.insert(pieces, piece)
			end
		end
		kit[id] = buildPart(id, pieces, "Main") :: MeshPart
	end
	local island = (workspace :: any).World.Island01
	local art: Folder = island.DecorArt
	local store = ServerStorage:FindFirstChild("DecorArt_Backup") or Instance.new("Folder")
	store.Name = "DecorArt_Backup"
	-- Run again: start from the original art, not from the last result.
	local originals = store:GetChildren()
	for _, old in originals do
		local last = art:FindFirstChild(old.Name)
		if last then
			last:Destroy()
		end
	end
	for _, old in originals do
		old.Parent = art
	end
	local trunks: { BasePart } = {}
	for _, part in island.Decor:GetChildren() do
		if string.match(part.Name, "^%a+%d+Trunk$") then
			table.insert(trunks, part)
		end
	end
	local count = 0
	for _, old in art:GetChildren() do
		local family = string.match(old.Name, "^(%a+)%d*$")
		if
			not old:IsA("MeshPart") or not (family == "Oak" or family == "Pine" or family == "Rock")
		then
			continue
		end
		count += 1
		local bottom = old.CFrame * Vector3.new(0, -old.Size.Y / 2, 0)
		local id: string
		if family == "Rock" then
			id = if count % 2 == 0 then "BoulderA" else "BoulderB"
		else
			id = if family == "Oak" then "OakDecor" else "FirDecor"
			local best = 6
			for _, trunk in trunks do
				local offset = (trunk.Position - bottom) * Vector3.new(1, 0, 1)
				if offset.Magnitude < best then
					best = offset.Magnitude
					bottom = Vector3.new(trunk.Position.X, bottom.Y, trunk.Position.Z)
				end
			end
		end
		local source = kit[id]
		local scale = if family == "Rock"
			then old.Size.X / source.Size.X
			else old.Size.Y / source.Size.Y * 1.12
		local new = source:Clone()
		new.Name = old.Name
		new.Size = source.Size * scale
		new.CFrame = CFrame.new(bottom) * old.CFrame.Rotation * CFrame.new(source.Position * scale)
		new.CastShadow = old.CastShadow
		old.Parent = store
		new.Parent = art
	end
	store.Parent = ServerStorage
	return count
end

return PropMeshBuilder
