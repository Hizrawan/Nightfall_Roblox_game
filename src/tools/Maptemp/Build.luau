-- Guild Plaza: the Nightfall lobby dressed as a fairy-tale guild market city. Method by fwjelaa (FWJ STUDIOS).
-- Phases: base, route, landmarks, scatter, lighting, all.   K.run("guild-plaza", "<phase>")
--
-- The map dresses the EXISTING LobbyBuilder platform (180x180 since the 30-player lobby enlargement, top y=300,
-- world centre x=3000, z=0) and never touches its contracts (WorldConfig.Lobby):
--   * LobbyZone box: local x+/-17, z-75..-41 (34x34, floor top y+0.2) in the north court before the keep gate;
--   * LobbySpawn: 16x16 at local z+74, south edge, facing north;
--   * six LobbyStation parts in a ring (radius ~38) around the market square centre local (0, +20):
--       MissionBoard (-24,-10) yaw 38.66, LeaderboardWall (24,-10) yaw -38.66,
--       Locker (-38,20) yaw 90, ShopKiosk (38,20) yaw -90,
--       TutorialPortal (-24,50) yaw 141.34, ClassStation (24,50) yaw -141.34;
--   * glass walls at the platform edge (local +/-90), World/Lobby/Decor stashed to ServerStorage.MapStash.
-- Every coordinate below is a LOCAL offset: p(x, y, z) = world (3000+x, 300+y, z).
return function(K, spec)
	local Build, Geo, Props, Root, Materials = K.Build, K.Geo, K.Props, K.Root, K.Materials
	local MaterialService = game:GetService("MaterialService")
	local Lighting = game:GetService("Lighting")
	local ServerStorage = game:GetService("ServerStorage")
	local id = spec.id
	local hex = Color3.fromHex
	local rng = Random.new(spec.seed or 41)
	local phases = {}

	local HALF = 90 -- platform half-size (WorldConfig.Lobby.PlatformSize 180)
	local MARKET_X, MARKET_Z = 0, 20 -- market square centre
	local SPAWN_Z = 74
	local ZONE_X, ZONE_Z, ZONE_W = 0, -58, 34

	local STATIONS = {
		{ key = "MissionBoard", x = -24, z = -10, yaw = 38.66 },
		{ key = "LeaderboardWall", x = 24, z = -10, yaw = -38.66 },
		{ key = "Locker", x = -38, z = 20, yaw = 90 },
		{ key = "ShopKiosk", x = 38, z = 20, yaw = -90 },
		{ key = "TutorialPortal", x = -24, z = 50, yaw = 141.34 },
		{ key = "ClassStation", x = 24, z = 50, yaw = -141.34 },
	}

	local function p(x, y, z)
		return Vector3.new(3000 + x, 300 + y, z)
	end

	-- palette (style.md): cream plaster, dark timber, slate roofs, warm cobble, lawn, mossy rock
	local PAL = {
		cobble = "#FFFFFF",
		path = "#C8B48E",
		court = "#D2BE98",
		stone = "#D8D2C8",
		stoneDark = "#A9A296",
		plaster = "#EFE6D6",
		timber = "#8A6A48",
		siding = "#B99B77",
		roof = "#8892A6",
		grass = "#9DB47A",
		rock = "#BFC4B4",
		iron = "#3A3A3E",
		wood = "#694028",
		cream = "#F2E8D8",
		warm = "#FFC98A",
		ember = "#FF7A2E",
		water = "#4FA8C8",
		gold = "#D8B45A",
		teal = "#5FD7FF",
		violet = "#A78BFF",
		paper = "#F4E8CE",
		fabric = { "#C8483F", "#3F8F8C", "#D89B3F", "#4A6FB5", "#5E9E4E", "#8C5B9F" },
	}
	local MATS = {
		"farm_stone",
		"farm_plaster",
		"farm_boards",
		"farm_roof",
		"farm_siding",
		"lake_grass",
		"lake_mossy_rock",
	}

	-- part helpers -----------------------------------------------------------------
	-- box{x,y,z centre (local), sx,sy,sz, mat+tint (variant) OR color, yaw/pitch (deg), ...}
	local function box(t)
		local part = Build.part({
			Name = t.name,
			Size = Vector3.new(t.sx, t.sy, t.sz),
			CFrame = CFrame.new(p(t.x or 0, t.y or 0, t.z or 0))
				* CFrame.Angles(0, math.rad(t.yaw or 0), 0)
				* CFrame.Angles(math.rad(t.pitch or 0), 0, 0)
				* CFrame.Angles(0, 0, math.rad(t.roll or 0)),
			Color = t.color,
			Transparency = t.transparency,
			Material = t.base,
			Shape = t.shape,
			CastShadow = t.castShadow,
			Parent = t.parent,
		})
		if t.mat then
			Materials.apply(part, t.mat, t.tint)
		end
		return part
	end

	-- vertical cylinder in platform-local coordinates (Roblox cylinders run along local X)
	local function vcyl(t)
		return box({
			name = t.name,
			x = t.x,
			y = t.y,
			z = t.z,
			sx = t.h,
			sy = t.d,
			sz = t.d,
			shape = Enum.PartType.Cylinder,
			roll = 90,
			color = t.color,
			transparency = t.transparency,
			base = t.base,
			mat = t.mat,
			tint = t.tint,
			parent = t.parent,
		})
	end

	-- part placed in an arbitrary (rotated) frame: t.cyl = vertical cylinder (h, d), t.shape optional
	local function partIn(cf, t)
		local sx, sy, sz = t.sx, t.sy, t.sz
		local shape = t.shape
		local roll = t.roll or 0
		if t.cyl then
			shape = Enum.PartType.Cylinder
			sx, sy, sz = t.h, t.d, t.d
			roll = roll + 90
		end
		local localCF = CFrame.new(t.x or 0, t.y or 0, t.z or 0)
			* CFrame.Angles(0, math.rad(t.yaw or 0), 0)
			* CFrame.Angles(math.rad(t.pitch or 0), 0, 0)
			* CFrame.Angles(0, 0, math.rad(roll))
		local part = Build.part({
			Name = t.name or "Part",
			Size = Vector3.new(sx, sy, sz),
			CFrame = cf * localCF,
			Color = t.color,
			Transparency = t.transparency,
			Material = t.base,
			Shape = shape,
			CastShadow = t.castShadow,
			Parent = t.parent,
		})
		if t.mat then
			Materials.apply(part, t.mat, t.tint)
		end
		return part
	end

	-- props for Geo.wall / Geo.tri (they take a plain props table)
	local function mprops(name, tint)
		local v = MaterialService:FindFirstChild(name)
		assert(v, ("map material %q is not installed"):format(name))
		return { Material = v.BaseMaterial, MaterialVariant = name, Color = hex(tint) }
	end

	local function light(host, range, brightness, color)
		local l = Instance.new("PointLight")
		l.Range = range
		l.Brightness = brightness
		l.Color = hex(color or PAL.warm)
		l.Shadows = false
		l.Parent = host
		return l
	end

	-- gable triangle inside frame cf (world points computed from local corners)
	local function tri(cf, a, b, c, thickness, mat, tint, inside, items)
		local w1, w2 = Geo.tri(cf * a, cf * b, cf * c, thickness, mprops(mat, tint), nil, cf * inside)
		if w1 then
			table.insert(items, w1)
		end
		if w2 then
			table.insert(items, w2)
		end
	end

	-- gable roof with the ridge along local Z (gables face local +Z / -Z)
	local function gableRoofZ(cf, items, t)
		local x0 = t.x0 or 0
		local rise = t.ridgeY - t.eaveY
		local len = t.z1 - t.z0
		local angle = math.atan2(rise, t.halfW)
		local slope = math.sqrt(t.halfW * t.halfW + rise * rise)
		local zc = (t.z0 + t.z1) / 2
		local th = t.thickness or 0.7
		for _, s in { 1, -1 } do
			table.insert(
				items,
				partIn(cf, {
					name = t.name or "Roof",
					x = x0 + s * t.halfW / 2,
					y = t.eaveY + rise / 2,
					z = zc,
					sx = slope,
					sy = th,
					sz = len,
					roll = -s * math.deg(angle),
					mat = "farm_roof",
					tint = t.tint or PAL.roof,
				})
			)
		end
		table.insert(
			items,
			partIn(cf, {
				name = t.name or "Roof",
				x = x0,
				y = t.ridgeY + 0.25,
				z = zc,
				sx = 1.6,
				sy = 0.9,
				sz = len + 0.4,
				mat = "farm_roof",
				tint = t.tint or PAL.roof,
			})
		)
	end

	-- gable roof with the ridge along local X (gables face local +/-X)
	local function gableRoofX(cf, items, t)
		local rise = t.ridgeY - t.eaveY
		local len = t.x1 - t.x0
		local angle = math.atan2(rise, t.halfD)
		local slope = math.sqrt(t.halfD * t.halfD + rise * rise)
		local xc = (t.x0 + t.x1) / 2
		local th = t.thickness or 0.7
		for _, s in { 1, -1 } do
			table.insert(
				items,
				partIn(cf, {
					name = t.name or "Roof",
					x = xc,
					y = t.eaveY + rise / 2,
					z = t.z0 + s * t.halfD / 2,
					sx = len,
					sy = th,
					sz = slope,
					pitch = s * math.deg(angle),
					mat = "farm_roof",
					tint = t.tint or PAL.roof,
				})
			)
		end
		table.insert(
			items,
			partIn(cf, {
				name = t.name or "Roof",
				x = xc,
				y = t.ridgeY + 0.25,
				z = t.z0,
				sx = len + 0.4,
				sy = 0.9,
				sz = 1.8,
				mat = "farm_roof",
				tint = t.tint or PAL.roof,
			})
		)
	end

	-- stepped square spire with a gold finial, standing on (t.x, t.baseY, t.z)
	local function spire(t)
		local m = Build.model(t.name or "Spire", nil)
		local tiers = t.tiers or 4
		for i = 1, tiers do
			local f = (i - 1) / tiers
			local w = t.r * 1.41421356 * (1 - f)
			local h = t.h / tiers
			partIn(CFrame.new(p(t.x, t.baseY + (i - 0.5) * h, t.z)), {
				yaw = 45,
				sx = w,
				sy = h,
				sz = w,
				mat = t.mat,
				tint = t.tint,
				parent = m,
			})
		end
		return m
	end

	-- ================================================================= base ======
	function phases.base()
		Materials.install(MATS)
		-- stash the graybox decor; LobbyBuilder.ensureDecor skips while this map exists
		local world = workspace:FindFirstChild("World")
		local lobby = world and world:FindFirstChild("Lobby")
		local decor = lobby and lobby:FindFirstChild("Decor")
		local stashed = false
		if decor then
			local stash = ServerStorage:FindFirstChild("MapStash")
			if not stash then
				stash = Instance.new("Folder")
				stash.Name = "MapStash"
				stash.Parent = ServerStorage
			end
			decor.Parent = stash
			stashed = true
		end
		Root.removeTemplate()
		local ground = Root.clear(id, "Ground")
		local items = {}

		-- sky-island underside: a stepped rock cone (part CENTRES stay >= world y250 = local -50)
		local under = {
			{ sx = 178, sy = 8, sz = 178, y = -5.5, jitter = 1.6 },
			{ sx = 162, sy = 9, sz = 162, y = -13.5, jitter = 2.2 },
			{ sx = 140, sy = 10, sz = 140, y = -22.5, jitter = 2.8 },
			{ sx = 112, sy = 11, sz = 112, y = -32, jitter = 3.2 },
			{ sx = 80, sy = 11, sz = 80, y = -41, jitter = 3.6 },
			{ sx = 46, sy = 8, sz = 46, y = -46, jitter = 4 },
			{ sx = 22, sy = 4, sz = 22, y = -49, jitter = 5 },
		}
		for _, u in under do
			table.insert(
				items,
				box({
					x = rng:NextNumber(-1.5, 1.5),
					y = u.y,
					z = rng:NextNumber(-1.5, 1.5),
					sx = u.sx,
					sy = u.sy,
					sz = u.sz,
					yaw = rng:NextNumber(-u.jitter, u.jitter),
					mat = "lake_mossy_rock",
					tint = PAL.rock,
					name = "IslandRock",
				})
			)
		end
		-- boulders wedged into the steps of the cone
		local rings = {
			{ r = 78, y = -9.8, n = 10 },
			{ r = 66, y = -18.2, n = 8 },
			{ r = 50, y = -27.5, n = 6 },
			{ r = 18, y = -47.2, n = 4 },
		}
		for _, ring in rings do
			for i = 1, ring.n do
				local a = (i - 1) / ring.n * 2 * math.pi + rng:NextNumber(-0.3, 0.3)
				local rr = ring.r + rng:NextNumber(-2, 2)
				table.insert(
					items,
					Props.boulder(
						CFrame.new(p(math.cos(a) * rr, ring.y, math.sin(a) * rr))
							* CFrame.Angles(0, rng:NextNumber(0, 6.28), 0),
						{
							rng = rng,
							radius = rng:NextNumber(2.4, 3.8),
							squash = 0.75,
							color = PAL.rock,
							dark = "#9AA08F",
						}
					)
				)
			end
		end

		-- plaza floor: cobble everywhere; warm stone on the Market disc, the north Gathering Court
		-- and the 20-wide axis paths. Tops: cobble 0.10, beds 0.16, paths/court/disc 0.17 so the
		-- game's blue zone floor (top 0.20) stays visible in the court.
		table.insert(
			items,
			box({
				y = 0.05,
				sx = 176,
				sy = 0.1,
				sz = 176,
				mat = "farm_stone",
				tint = PAL.cobble,
				name = "PlazaCobble",
			})
		)
		-- north court slab (x -44..44, z -86..-40)
		table.insert(
			items,
			box({
				y = 0.085,
				z = -63,
				sx = 88,
				sy = 0.17,
				sz = 46,
				mat = "farm_stone",
				tint = PAL.court,
				name = "CourtPaving",
			})
		)
		-- market disc (radius 27 around local 0, +20)
		table.insert(
			items,
			vcyl({
				x = MARKET_X,
				y = 0.085,
				z = MARKET_Z,
				d = 54,
				h = 0.17,
				mat = "farm_stone",
				tint = PAL.court,
				name = "MarketDisc",
			})
		)
		-- south approach (spawn pad sits at z66..82, so the slab stops at z66) and north avenue
		table.insert(
			items,
			box({
				y = 0.085,
				z = 56.5,
				sx = 20,
				sy = 0.17,
				sz = 19,
				mat = "farm_stone",
				tint = PAL.path,
				name = "PathSouth",
			})
		)
		table.insert(
			items,
			box({
				y = 0.085,
				z = -23.5,
				sx = 20,
				sy = 0.17,
				sz = 33,
				mat = "farm_stone",
				tint = PAL.path,
				name = "PathNorth",
			})
		)
		-- radial connectors from the disc edge (r27) to each station plinth (r33)
		for _, s in STATIONS do
			local dx, dz = s.x - MARKET_X, s.z - MARKET_Z
			local len = math.sqrt(dx * dx + dz * dz)
			local ux, uz = dx / len, dz / len
			table.insert(
				items,
				box({
					x = MARKET_X + ux * 30,
					y = 0.085,
					z = MARKET_Z + uz * 30,
					sx = 11,
					sy = 0.17,
					sz = 6,
					yaw = math.deg(math.atan2(ux, uz)),
					mat = "farm_stone",
					tint = PAL.path,
					name = "PathRadial",
				})
			)
		end
		-- spawn apron carried over the LobbySpawn pad top (pad top y+1)
		table.insert(
			items,
			box({
				y = 1.03,
				z = SPAWN_Z,
				sx = 16,
				sy = 0.06,
				sz = 16,
				mat = "farm_stone",
				tint = PAL.path,
				name = "SpawnApron",
			})
		)

		-- lawn beds: side gardens (x 56..84) and south corner gardens
		local beds = {
			{ x = -70, z = 8, sx = 28, sz = 84 },
			{ x = 70, z = 8, sx = 28, sz = 84 },
			{ x = -71, z = 71, sx = 24, sz = 24 },
			{ x = 71, z = 71, sx = 24, sz = 24 },
		}
		for _, b in beds do
			table.insert(
				items,
				box({
					x = b.x,
					y = 0.08,
					z = b.z,
					sx = b.sx,
					sy = 0.16,
					sz = b.sz,
					mat = "lake_grass",
					tint = PAL.grass,
					name = "LawnBed",
				})
			)
		end

		-- parapet ring inside the glass (north side is the keep wall, built in route)
		for _, side in { -1, 1 } do
			table.insert(
				items,
				box({
					x = side * 88.4,
					y = 1.5,
					z = 0,
					sx = 1.6,
					sy = 3,
					sz = 176,
					mat = "farm_stone",
					tint = PAL.stone,
					name = "Parapet",
				})
			)
			table.insert(
				items,
				box({
					x = side * 88.4,
					y = 3.25,
					z = 0,
					sx = 2.2,
					sy = 0.5,
					sz = 176.5,
					mat = "farm_stone",
					tint = PAL.stoneDark,
					name = "ParapetCap",
				})
			)
			for z = -82, 82, 6 do
				table.insert(
					items,
					box({
						x = side * 88.4,
						y = 4.2,
						z = z,
						sx = 1.6,
						sy = 1.4,
						sz = 1.6,
						mat = "farm_stone",
						tint = PAL.stone,
						name = "Merlon",
					})
				)
			end
		end
		table.insert(
			items,
			box({
				y = 1.5,
				z = 88.4,
				sx = 176.8,
				sy = 3,
				sz = 1.6,
				mat = "farm_stone",
				tint = PAL.stone,
				name = "Parapet",
			})
		)
		table.insert(
			items,
			box({
				y = 3.25,
				z = 88.4,
				sx = 177.3,
				sy = 0.5,
				sz = 2.2,
				mat = "farm_stone",
				tint = PAL.stoneDark,
				name = "ParapetCap",
			})
		)
		for x = -82, 82, 6 do
			table.insert(
				items,
				box({
					x = x,
					y = 4.2,
					z = 88.4,
					sx = 1.6,
					sy = 1.4,
					sz = 1.6,
					mat = "farm_stone",
					tint = PAL.stone,
					name = "Merlon",
				})
			)
		end
		for _, sx in { -1, 1 } do
			for _, sz in { -1, 1 } do
				table.insert(
					items,
					box({
						x = sx * 87.4,
						y = 2.3,
						z = sz * 87.4,
						sx = 3.2,
						sy = 4.6,
						sz = 3.2,
						mat = "farm_stone",
						tint = PAL.stone,
						name = "CornerPost",
					})
				)
				table.insert(
					items,
					box({
						x = sx * 87.4,
						y = 4.9,
						z = sz * 87.4,
						sx = 3.8,
						sy = 0.6,
						sz = 3.8,
						mat = "farm_stone",
						tint = PAL.stoneDark,
						name = "CornerCap",
					})
				)
			end
		end

		Build.flush(items, ground)
		return ("%s underside, plaza, paths, beds, parapet: %d parts"):format(
			stashed and "graybox stashed," or "no graybox,",
			#items
		)
	end

	-- stone bench facing local +Z, yawed into place
	local function bench(x, z, yaw, items)
		local cf = CFrame.new(p(x, 0, z)) * CFrame.Angles(0, math.rad(yaw), 0)
		local function add(t)
			table.insert(items, partIn(cf, t))
		end
		for _, s in { -1, 1 } do
			add({
				name = "Bench",
				x = s * 1.9,
				y = 0.9,
				sx = 0.7,
				sy = 1.5,
				sz = 1.6,
				color = hex(PAL.stoneDark),
			})
			add({
				name = "Bench",
				x = s * 2.3,
				y = 2.65,
				z = -0.75,
				sx = 0.4,
				sy = 1.6,
				sz = 0.4,
				color = hex(PAL.iron),
				base = Enum.Material.Metal,
			})
		end
		add({
			name = "Bench",
			y = 1.85,
			sx = 5,
			sy = 0.4,
			sz = 1.8,
			mat = "farm_boards",
			tint = PAL.timber,
		})
		add({
			name = "Bench",
			y = 2.8,
			z = -0.75,
			sx = 5,
			sy = 1.5,
			sz = 0.4,
			mat = "farm_boards",
			tint = PAL.timber,
		})
	end

	-- lamp post with a lit lantern head
	local function lamp(x, z, items)
		table.insert(
			items,
			vcyl({
				name = "Lamp",
				x = x,
				y = 0.45,
				z = z,
				d = 1.7,
				h = 0.9,
				mat = "farm_stone",
				tint = PAL.stoneDark,
			})
		)
		table.insert(
			items,
			box({
				name = "Lamp",
				x = x,
				y = 3.65,
				z = z,
				sx = 0.55,
				sy = 5.6,
				sz = 0.55,
				color = hex(PAL.iron),
				base = Enum.Material.Metal,
			})
		)
		table.insert(
			items,
			vcyl({
				name = "Lamp",
				x = x,
				y = 6.6,
				z = z,
				d = 1.1,
				h = 0.3,
				color = hex(PAL.iron),
				base = Enum.Material.Metal,
			})
		)
		table.insert(
			items,
			box({
				name = "LampGlass",
				x = x,
				y = 7.5,
				z = z,
				sx = 1.35,
				sy = 1.7,
				sz = 1.35,
				color = hex("#FFE8B0"),
				transparency = 0.35,
				base = Enum.Material.Glass,
			})
		)
		local bulb = box({
			name = "Lamp",
			x = x,
			y = 7.5,
			z = z,
			sx = 0.6,
			sy = 0.7,
			sz = 0.6,
			color = hex("#FFD9A0"),
			base = Enum.Material.Neon,
		})
		light(bulb, 18, 2.3, PAL.warm)
		table.insert(items, bulb)
		table.insert(
			items,
			box({
				name = "Lamp",
				x = x,
				y = 8.55,
				z = z,
				sx = 1.7,
				sy = 0.35,
				sz = 1.7,
				color = hex(PAL.iron),
				base = Enum.Material.Metal,
			})
		)
		table.insert(
			items,
			box({
				name = "Lamp",
				x = x,
				y = 9,
				z = z,
				sx = 0.5,
				sy = 0.5,
				sz = 0.5,
				shape = Enum.PartType.Ball,
				color = hex(PAL.iron),
				base = Enum.Material.Metal,
			})
		)
	end

	-- ================================================================= route =====
	function phases.route()
		Materials.install(MATS)
		local layer = Root.clear(id, "Route")
		local items = {}

		-- keep wall along the north edge, flush against the glass: 13 tall, gate opening 22 wide x 12 tall
		Geo.wall(
			p(-87, 0, -87),
			p(87, 0, -87),
			13,
			2.2,
			{ { at = 87, width = 22, top = 12 } },
			mprops("farm_stone", PAL.stone),
			layer
		)
		-- gate pillars, lintel, banner and gold crest
		for _, side in { -1, 1 } do
			table.insert(
				items,
				box({
					name = "GatePillar",
					x = side * 13.5,
					y = 7.4,
					z = -86.3,
					sx = 4,
					sy = 14.8,
					sz = 5.4,
					mat = "farm_stone",
					tint = PAL.stone,
				})
			)
		end
		table.insert(
			items,
			box({
				name = "GateLintel",
				y = 14.3,
				z = -86.3,
				sx = 31,
				sy = 4.6,
				sz = 5.4,
				mat = "farm_stone",
				tint = PAL.stone,
			})
		)
		table.insert(
			items,
			box({
				name = "GateBanner",
				y = 14.2,
				z = -83.55,
				sx = 9,
				sy = 3.6,
				sz = 0.25,
				color = hex(PAL.fabric[1]),
			})
		)
		table.insert(
			items,
			box({
				name = "GateCrest",
				y = 14.2,
				z = -83.3,
				sx = 1.6,
				sy = 1.6,
				sz = 0.3,
				roll = 45,
				color = hex(PAL.gold),
				base = Enum.Material.Metal,
			})
		)

		-- portcullis in the opening, ember glow at its foot
		for x = -10, 10, 1.4 do
			table.insert(
				items,
				box({
					name = "Portcullis",
					x = x,
					y = 6,
					z = -87,
					sx = 0.35,
					sy = 12,
					sz = 0.35,
					color = hex(PAL.iron),
					base = Enum.Material.Metal,
				})
			)
		end
		for _, y in { 3, 6.5, 10 } do
			table.insert(
				items,
				box({
					name = "Portcullis",
					y = y,
					z = -86.85,
					sx = 21,
					sy = 0.35,
					sz = 0.35,
					color = hex(PAL.iron),
					base = Enum.Material.Metal,
				})
			)
		end
		local ember = box({
			name = "GateEmber",
			y = 0.35,
			z = -88.1,
			sx = 8,
			sy = 0.7,
			sz = 1,
			color = hex(PAL.ember),
			base = Enum.Material.Neon,
		})
		table.insert(items, ember)
		light(ember, 12, 1.7, "#FF9A5A")

		-- braziers flanking the gate approach (outside the 34-wide zone box)
		for _, side in { -1, 1 } do
			local x = side * 19.5
			table.insert(
				items,
				box({
					name = "Brazier",
					x = x,
					y = 1.5,
					z = -81,
					sx = 2.4,
					sy = 3,
					sz = 2.4,
					mat = "farm_stone",
					tint = PAL.stoneDark,
				})
			)
			table.insert(
				items,
				vcyl({
					name = "BrazierBowl",
					x = x,
					y = 3.7,
					z = -81,
					d = 2.8,
					h = 1.4,
					color = hex(PAL.iron),
					base = Enum.Material.Metal,
				})
			)
			local fire = vcyl({
				name = "BrazierFire",
				x = x,
				y = 4.4,
				z = -81,
				d = 1.9,
				h = 0.5,
				color = hex(PAL.ember),
				base = Enum.Material.Neon,
			})
			table.insert(items, fire)
			light(fire, 14, 2.4, "#FF9A4A")
		end

		-- keep towers with slate spires
		for _, side in { -1, 1 } do
			local x = side * 36
			table.insert(
				items,
				box({
					name = "Tower",
					x = x,
					y = 10,
					z = -82,
					sx = 12,
					sy = 20,
					sz = 12,
					mat = "farm_stone",
					tint = PAL.stone,
				})
			)
			table.insert(
				items,
				box({
					name = "TowerBand",
					x = x,
					y = 20,
					z = -82,
					sx = 13,
					sy = 1.4,
					sz = 13,
					mat = "farm_stone",
					tint = PAL.stoneDark,
				})
			)
			table.insert(
				items,
				spire({
					name = "TowerSpire",
					x = x,
					z = -82,
					baseY = 20.7,
					r = 6.8,
					h = 10,
					mat = "farm_roof",
					tint = PAL.roof,
				})
			)
			table.insert(
				items,
				box({
					name = "TowerFinial",
					x = x,
					y = 31.4,
					z = -82,
					sx = 1.5,
					sy = 1.5,
					sz = 1.5,
					shape = Enum.PartType.Ball,
					color = hex(PAL.gold),
					base = Enum.Material.Metal,
				})
			)
			for _, y in { 7, 13 } do
				table.insert(
					items,
					box({
						name = "ArrowSlit",
						x = x,
						y = y,
						z = -75.8,
						sx = 0.9,
						sy = 3.2,
						sz = 0.3,
						color = hex("#22201E"),
					})
				)
			end
		end

		-- crenellations along the keep wall (clear of the gate, towers and hall/forge roofs)
		for x = -80, 80, 5 do
			if math.abs(x) >= 20 and (math.abs(x) < 28 or math.abs(x) > 44) then
				table.insert(
					items,
					box({
						name = "KeepMerlon",
						x = x,
						y = 13.8,
						z = -87,
						sx = 2,
						sy = 1.6,
						sz = 5,
						mat = "farm_stone",
						tint = PAL.stone,
					})
				)
			end
		end
		-- hanging banners between the gate pillars and the towers
		for i, x in { -23, 23 } do
			local col = (i == 1) and PAL.fabric[4] or PAL.fabric[1]
			table.insert(
				items,
				box({
					name = "BannerPole",
					x = x,
					y = 14.4,
					z = -85.3,
					sx = 0.35,
					sy = 5,
					sz = 0.35,
					color = hex(PAL.iron),
					base = Enum.Material.Metal,
				})
			)
			table.insert(
				items,
				box({
					name = "BannerArm",
					x = x,
					y = 16.7,
					z = -85.2,
					sx = 3.8,
					sy = 0.3,
					sz = 0.3,
					color = hex(PAL.iron),
					base = Enum.Material.Metal,
				})
			)
			table.insert(
				items,
				box({
					name = "Banner",
					x = x,
					y = 15.1,
					z = -85.1,
					sx = 3.2,
					sy = 4.2,
					sz = 0.15,
					color = hex(col),
				})
			)
			table.insert(
				items,
				box({
					name = "BannerCrest",
					x = x,
					y = 16.0,
					z = -84.95,
					sx = 1.0,
					sy = 1.0,
					sz = 0.15,
					roll = 45,
					color = hex(PAL.gold),
					base = Enum.Material.Metal,
				})
			)
		end

		-- central fountain (octagonal basin, three tiers, gold orb)
		local fx, fz = MARKET_X, MARKET_Z
		for k = 0, 7 do
			local a = (k + 0.5) / 8 * 2 * math.pi
			table.insert(
				items,
				box({
					name = "FountainRim",
					x = fx + math.cos(a) * 12.2,
					y = 1.35,
					z = fz + math.sin(a) * 12.2,
					sx = 9.8,
					sy = 2.4,
					sz = 2.2,
					yaw = math.deg(-a) - 90,
					mat = "farm_stone",
					tint = PAL.stone,
				})
			)
		end
		table.insert(
			items,
			vcyl({
				name = "FountainFloor",
				x = fx,
				y = 0.2,
				z = fz,
				d = 24.6,
				h = 0.4,
				mat = "farm_stone",
				tint = PAL.path,
			})
		)
		table.insert(
			items,
			vcyl({
				name = "FountainWater",
				x = fx,
				y = 1.35,
				z = fz,
				d = 23.0,
				h = 0.5,
				color = hex(PAL.water),
				transparency = 0.3,
				base = Enum.Material.Glass,
			})
		)
		table.insert(
			items,
			vcyl({
				name = "FountainColumn",
				x = fx,
				y = 1.7,
				z = fz,
				d = 3.2,
				h = 3.4,
				mat = "farm_stone",
				tint = PAL.stone,
			})
		)
		table.insert(
			items,
			vcyl({
				name = "FountainBowl",
				x = fx,
				y = 4.15,
				z = fz,
				d = 6.2,
				h = 1.1,
				mat = "farm_stone",
				tint = PAL.stone,
			})
		)
		table.insert(
			items,
			vcyl({
				name = "FountainColumn2",
				x = fx,
				y = 5.0,
				z = fz,
				d = 1.7,
				h = 1.8,
				mat = "farm_stone",
				tint = PAL.stoneDark,
			})
		)
		table.insert(
			items,
			vcyl({
				name = "FountainBowl2",
				x = fx,
				y = 6.5,
				z = fz,
				d = 3.8,
				h = 0.9,
				mat = "farm_stone",
				tint = PAL.stone,
			})
		)
		table.insert(
			items,
			vcyl({
				name = "FountainWater2",
				x = fx,
				y = 6.9,
				z = fz,
				d = 3.1,
				h = 0.2,
				color = hex(PAL.water),
				transparency = 0.3,
				base = Enum.Material.Glass,
			})
		)
		-- four thin water falls from the upper bowl
		for k = 0, 3 do
			local a = k * math.pi / 2 + math.pi / 4
			table.insert(
				items,
				box({
					name = "FountainFall",
					x = fx + math.cos(a) * 1.55,
					y = 5.6,
					z = fz + math.sin(a) * 1.55,
					sx = 0.28,
					sy = 1.5,
					sz = 0.28,
					color = hex("#BFE8F8"),
					transparency = 0.35,
					base = Enum.Material.Glass,
				})
			)
		end
		local orb = box({
			name = "FountainOrb",
			x = fx,
			y = 8.15,
			z = fz,
			sx = 1.6,
			sy = 1.6,
			sz = 1.6,
			shape = Enum.PartType.Ball,
			color = hex(PAL.gold),
			base = Enum.Material.Metal,
		})
		light(orb, 18, 1.4, "#FFE0A8")
		table.insert(items, orb)
		for _, sx in { -1, 1 } do
			for _, sz in { -1, 1 } do
				table.insert(
					items,
					box({
						name = "FountainFin",
						x = fx + sx * 2.1,
						y = 7.0,
						z = fz + sz * 2.1,
						sx = 0.7,
						sy = 1.2,
						sz = 0.7,
						shape = Enum.PartType.Ball,
						color = hex(PAL.gold),
						base = Enum.Material.Metal,
					})
				)
			end
		end

		-- lamps: plaza diagonals, south approach, north avenue, Gathering Court flanks
		for _, pos in
			{
				{ 17, 37 },
				{ -17, 37 },
				{ 17, 3 },
				{ -17, 3 },
				{ 13, 64 },
				{ -13, 64 },
				{ 13, -26 },
				{ -13, -26 },
				{ 24, -46 },
				{ -24, -46 },
				{ 24, -72 },
				{ -24, -72 },
			}
		do
			lamp(pos[1], pos[2], items)
		end

		-- benches on the plaza diagonals, facing the fountain
		for _, sx in { -1, 1 } do
			for _, sz in { -1, 1 } do
				local bx, bz = MARKET_X + sx * 11.7, MARKET_Z + sz * 11.7
				local yaw = math.deg(math.atan2(-sx, -sz))
				bench(bx, bz, yaw, items)
			end
		end

		Build.flush(items, layer)
		return ("keep gate, 2 towers, fountain, 12 lamps, 4 benches: %d parts"):format(#items)
	end

	-- station frame: origin at the station part on the ground, local +Z faces the market centre
	local function stationFrame(key)
		for _, s in STATIONS do
			if s.key == key then
				return CFrame.new(p(s.x, 0, s.z)) * CFrame.Angles(0, math.rad(s.yaw), 0)
			end
		end
		error("unknown station " .. tostring(key))
	end

	local function wallLantern(cf, x, y, z, color)
		local l = partIn(cf, {
			x = x,
			y = y,
			z = z,
			sx = 0.55,
			sy = 0.85,
			sz = 0.55,
			color = hex(color or "#FFD9A0"),
			base = Enum.Material.Neon,
		})
		light(l, 14, 1.8, color or PAL.warm)
		return l
	end

	-- ============================================================ landmarks ====
	function phases.landmarks()
		Materials.install(MATS)
		local layer = Root.clear(id, "Landmarks")
		local items = {}
		local function add(cf, t)
			local part = partIn(cf, t)
			table.insert(items, part)
			return part
		end

		-- 1. ShopKiosk: "Gilded Bazaar" merchant hall (east side of the market square, front faces west)
		do
			local cf = stationFrame("ShopKiosk")
			add(cf, { y = 0.35, z = -6.2, sx = 23, sy = 0.5, sz = 13.5, mat = "farm_stone", tint = PAL.stone })
			add(cf, { y = 4.3, z = -6.6, sx = 20, sy = 7.4, sz = 10.4, mat = "farm_plaster", tint = PAL.plaster })
			-- timber frame: corner posts, front posts and beams
			for _, x in { -10.1, 10.1 } do
				for _, z in { -11.8, -1.5 } do
					add(
						cf,
						{ x = x, y = 4.4, z = z, sx = 0.8, sy = 7.6, sz = 0.8, mat = "farm_boards", tint = PAL.timber }
					)
				end
			end
			for _, x in { -4.4, 4.4 } do
				add(
					cf,
					{ x = x, y = 4.4, z = -1.3, sx = 0.7, sy = 7.4, sz = 0.35, mat = "farm_boards", tint = PAL.timber }
				)
			end
			add(cf, { y = 8.0, z = -1.3, sx = 20.8, sy = 0.7, sz = 0.4, mat = "farm_boards", tint = PAL.timber })
			add(cf, { y = 0.95, z = -1.3, sx = 20.8, sy = 0.6, sz = 0.4, mat = "farm_boards", tint = PAL.timber })
			-- gold diamond crest above the counter (sensor part top y=6)
			add(
				cf,
				{
					y = 7.1,
					z = -1.1,
					sx = 1.6,
					sy = 1.6,
					sz = 0.3,
					roll = 45,
					color = hex(PAL.gold),
					base = Enum.Material.Metal,
				}
			)
			-- striped awning over the counter and forecourt
			for i = 1, 8 do
				local x = -11 + (i - 0.5) * 2.75
				add(cf, {
					x = x,
					y = 7.05,
					z = 1.7,
					sx = 2.7,
					sy = 0.22,
					sz = 6.2,
					pitch = 8.3,
					color = hex(i % 2 == 0 and PAL.fabric[1] or PAL.cream),
				})
			end
			add(cf, { y = 6.5, z = 4.78, sx = 22, sy = 0.5, sz = 0.2, color = hex(PAL.fabric[1]) })
			for _, x in { -9.9, 9.9 } do
				add(
					cf,
					{ x = x, y = 3.3, z = 4.3, sx = 0.6, sy = 6.4, sz = 0.6, mat = "farm_boards", tint = PAL.timber }
				)
			end
			add(cf, { y = 0.35, z = 1.1, sx = 14, sy = 0.5, sz = 1.2, mat = "farm_stone", tint = PAL.court })
			add(cf, { y = 0.25, z = 2.1, sx = 15, sy = 0.3, sz = 1.0, mat = "farm_stone", tint = PAL.court })
			-- hanging side banners
			for i, x in { -8.6, 8.6 } do
				add(
					cf,
					{
						x = x,
						y = 4.5,
						z = -1.25,
						sx = 1.5,
						sy = 3.2,
						sz = 0.18,
						color = hex(PAL.fabric[i == 1 and 3 or 2]),
					}
				)
				add(
					cf,
					{
						x = x,
						y = 6.25,
						z = -1.2,
						sx = 1.9,
						sy = 0.25,
						sz = 0.25,
						color = hex(PAL.gold),
						base = Enum.Material.Metal,
					}
				)
			end
			-- barrels and crates flanking the shopfront (clear of the 11-wide radial path)
			for i, sx in { -1, 1 } do
				add(cf, {
					x = sx * 6.9,
					y = 1.65,
					z = 1.2,
					sx = 2.0,
					sy = 2.1,
					sz = 2.0,
					shape = Enum.PartType.Cylinder,
					roll = 90,
					mat = "farm_boards",
					tint = PAL.timber,
				})
				add(cf, {
					x = sx * 6.9,
					y = 2.72,
					z = 1.2,
					sx = 0.25,
					sy = 2.12,
					sz = 2.12,
					shape = Enum.PartType.Cylinder,
					roll = 90,
					color = hex(PAL.iron),
					base = Enum.Material.Metal,
				})
				add(cf, {
					x = sx * 8.3,
					y = 1.1,
					z = 0.6,
					sx = 1.7,
					sy = 1.5,
					sz = 1.7,
					yaw = sx * 14,
					mat = "farm_boards",
					tint = "#C89460",
				})
			end
			-- roof, gables, chimney
			gableRoofZ(cf, items, {
				name = "BazaarRoof",
				x0 = 0,
				halfW = 11.3,
				eaveY = 8.0,
				ridgeY = 12.9,
				z0 = -12.7,
				z1 = -1.1,
				tint = "#7F8A9C",
				thickness = 0.8,
			})
			tri(
				cf,
				Vector3.new(-10.2, 8.0, -1.3),
				Vector3.new(10.2, 8.0, -1.3),
				Vector3.new(0, 12.8, -1.3),
				0.45,
				"farm_plaster",
				PAL.plaster,
				Vector3.new(0, 9.5, -6),
				items
			)
			tri(
				cf,
				Vector3.new(-10.2, 8.0, -12.55),
				Vector3.new(10.2, 8.0, -12.55),
				Vector3.new(0, 12.8, -12.55),
				0.45,
				"farm_plaster",
				PAL.plaster,
				Vector3.new(0, 9.5, -7),
				items
			)
			add(
				cf,
				{ x = -7.2, y = 12.4, z = -9.2, sx = 2.1, sy = 6.2, sz = 2.1, mat = "farm_stone", tint = PAL.stone }
			)
			add(
				cf,
				{ x = -7.2, y = 15.6, z = -9.2, sx = 2.7, sy = 0.5, sz = 2.7, mat = "farm_stone", tint = PAL.stoneDark }
			)
		end

		-- 2. Locker: "Wardrobe & Armory" (west side of the market square, front faces east)
		do
			local cf = stationFrame("Locker")
			add(cf, { y = 0.35, z = -6.2, sx = 19, sy = 0.5, sz = 12.5, mat = "farm_stone", tint = PAL.stone })
			add(cf, { y = 4.6, z = -6.8, sx = 16, sy = 8.0, sz = 10.5, mat = "farm_plaster", tint = PAL.plaster })
			for _, x in { -7.9, 7.9 } do
				for _, z in { -11.9, -1.6 } do
					add(
						cf,
						{ x = x, y = 4.6, z = z, sx = 0.8, sy = 8.0, sz = 0.8, mat = "farm_boards", tint = PAL.timber }
					)
				end
			end
			for _, x in { -4.4, 4.4 } do
				add(
					cf,
					{ x = x, y = 4.6, z = -1.4, sx = 0.65, sy = 8.0, sz = 0.35, mat = "farm_boards", tint = PAL.timber }
				)
			end
			add(cf, { y = 8.65, z = -1.4, sx = 16.6, sy = 0.65, sz = 0.4, mat = "farm_boards", tint = PAL.timber })
			-- gable crest: gold ring + star
			add(
				cf,
				{
					y = 10.4,
					z = -1.5,
					sx = 2.6,
					sy = 2.6,
					sz = 0.3,
					yaw = 90,
					shape = Enum.PartType.Cylinder,
					color = hex(PAL.gold),
					base = Enum.Material.Metal,
				}
			)
			add(
				cf,
				{
					y = 10.4,
					z = -1.32,
					sx = 1.6,
					sy = 1.6,
					sz = 0.3,
					yaw = 90,
					shape = Enum.PartType.Cylinder,
					color = hex(PAL.plaster),
					base = Enum.Material.SmoothPlastic,
				}
			)
			-- tiled porch roof on two posts, with sconces
			add(
				cf,
				{ y = 7.0, z = 0.7, sx = 16.4, sy = 0.35, sz = 5.6, pitch = 10, mat = "farm_roof", tint = "#6E7887" }
			)
			for _, x in { -7.2, 7.2 } do
				add(
					cf,
					{ x = x, y = 3.1, z = 3.0, sx = 0.5, sy = 6.0, sz = 0.5, mat = "farm_boards", tint = PAL.timber }
				)
				local l = wallLantern(
					cf * CFrame.new(x, 5.9, -0.9) * CFrame.Angles(0, math.rad(x > 0 and 180 or 0), 0),
					0,
					0,
					0
				)
				table.insert(items, l)
			end
			-- hanging banners
			for i, x in { -6.1, 6.1 } do
				add(
					cf,
					{
						x = x,
						y = 4.7,
						z = -1.42,
						sx = 1.4,
						sy = 3.4,
						sz = 0.18,
						color = hex(PAL.fabric[i == 1 and 2 or 6]),
					}
				)
				add(
					cf,
					{
						x = x,
						y = 6.55,
						z = -1.38,
						sx = 1.8,
						sy = 0.25,
						sz = 0.25,
						color = hex(PAL.gold),
						base = Enum.Material.Metal,
					}
				)
			end
			-- two armour stands by the entrance (on the plinth, outside the sensor board)
			for _, x in { -6.4, 6.4 } do
				add(
					cf,
					{ x = x, y = 0.75, z = -0.3, sx = 1.3, sy = 0.3, sz = 1.3, mat = "farm_stone", tint = PAL.stoneDark }
				)
				add(
					cf,
					{
						x = x,
						y = 2.25,
						z = -0.3,
						sx = 0.5,
						sy = 2.8,
						sz = 0.5,
						color = hex(PAL.iron),
						base = Enum.Material.Metal,
					}
				)
				add(
					cf,
					{
						x = x,
						y = 3.45,
						z = -0.3,
						sx = 1.7,
						sy = 2.3,
						sz = 1.0,
						color = hex("#9BA3AE"),
						base = Enum.Material.Metal,
					}
				)
				add(
					cf,
					{
						x = x,
						y = 4.2,
						z = -0.3,
						sx = 2.3,
						sy = 0.5,
						sz = 1.1,
						color = hex("#7B838F"),
						base = Enum.Material.Metal,
					}
				)
				add(
					cf,
					{
						x = x,
						y = 5.0,
						z = -0.3,
						sx = 1.05,
						sy = 1.15,
						sz = 1.05,
						shape = Enum.PartType.Ball,
						color = hex("#AEB5BF"),
						base = Enum.Material.Metal,
					}
				)
			end
			add(cf, { y = 0.35, z = 1.2, sx = 12, sy = 0.5, sz = 1.2, mat = "farm_stone", tint = PAL.court })
			add(cf, { y = 0.25, z = 2.2, sx = 13, sy = 0.3, sz = 1.0, mat = "farm_stone", tint = PAL.court })
			gableRoofZ(cf, items, {
				name = "LockerRoof",
				x0 = 0,
				halfW = 9.2,
				eaveY = 8.6,
				ridgeY = 13.5,
				z0 = -12.8,
				z1 = -1.3,
				tint = "#6D7787",
				thickness = 0.75,
			})
			tri(
				cf,
				Vector3.new(-8.0, 8.6, -1.5),
				Vector3.new(8.0, 8.6, -1.5),
				Vector3.new(0, 13.4, -1.5),
				0.45,
				"farm_plaster",
				PAL.plaster,
				Vector3.new(0, 10, -6),
				items
			)
			tri(
				cf,
				Vector3.new(-8.0, 8.6, -12.6),
				Vector3.new(8.0, 8.6, -12.6),
				Vector3.new(0, 13.4, -12.6),
				0.45,
				"farm_plaster",
				PAL.plaster,
				Vector3.new(0, 10, -7),
				items
			)
		end

		-- 3. MissionBoard: "Adventurers' Board" open timber pavilion (north-west of the market)
		do
			local cf = stationFrame("MissionBoard")
			add(cf, { y = 0.27, z = -3.8, sx = 16, sy = 0.3, sz = 11, mat = "farm_stone", tint = PAL.court })
			for _, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 5.8,
						y = 3.5,
						z = -8.0,
						sx = 0.6,
						sy = 6.4,
						sz = 0.6,
						mat = "farm_boards",
						tint = PAL.timber,
					}
				)
				add(
					cf,
					{
						x = sx * 5.8,
						y = 3.5,
						z = 0.4,
						sx = 0.6,
						sy = 6.4,
						sz = 0.6,
						mat = "farm_boards",
						tint = PAL.timber,
					}
				)
				add(
					cf,
					{
						x = sx * 5.8,
						y = 1.1,
						z = -3.8,
						sx = 0.45,
						sy = 0.45,
						sz = 8.2,
						mat = "farm_boards",
						tint = PAL.timber,
					}
				)
			end
			-- back notice wall behind the sensor board, with pinned parchment sheets at the edges
			add(cf, { y = 3.2, z = -2.6, sx = 11.0, sy = 5.0, sz = 0.35, mat = "farm_boards", tint = "#7A5A3E" })
			for _, x in { -4.5, -3.2, 3.3, 4.6 } do
				add(cf, { x = x, y = 3.9, z = -2.38, sx = 0.85, sy = 1.15, sz = 0.08, color = hex(PAL.paper) })
			end
			for i, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 5.8,
						y = 4.6,
						z = 0.76,
						sx = 1.1,
						sy = 2.2,
						sz = 0.12,
						color = hex(PAL.fabric[i == 1 and 4 or 2]),
					}
				)
			end
			add(cf, { y = 6.45, z = -3.8, sx = 12.4, sy = 0.5, sz = 0.5, mat = "farm_boards", tint = PAL.timber })
			gableRoofZ(cf, items, {
				name = "BoardRoof",
				x0 = 0,
				halfW = 7.5,
				eaveY = 6.7,
				ridgeY = 9.9,
				z0 = -9.1,
				z1 = 1.6,
				tint = "#8A7458",
				thickness = 0.65,
			})
			tri(
				cf,
				Vector3.new(-6.3, 6.7, 1.45),
				Vector3.new(6.3, 6.7, 1.45),
				Vector3.new(0, 9.8, 1.45),
				0.4,
				"farm_plaster",
				PAL.plaster,
				Vector3.new(0, 7.8, -2),
				items
			)
			tri(
				cf,
				Vector3.new(-6.3, 6.7, -8.95),
				Vector3.new(6.3, 6.7, -8.95),
				Vector3.new(0, 9.8, -8.95),
				0.4,
				"farm_plaster",
				PAL.plaster,
				Vector3.new(0, 7.8, -4),
				items
			)
			-- hanging lantern under the roof
			local lantern = add(
				cf,
				{ y = 5.9, z = -3.8, sx = 0.7, sy = 0.9, sz = 0.7, color = hex("#FFD9A0"), base = Enum.Material.Neon }
			)
			light(lantern, 16, 2.0, PAL.warm)
		end

		-- 4. LeaderboardWall: "Hall of Champions" stone monument (north-east of the market)
		do
			local cf = stationFrame("LeaderboardWall")
			add(cf, { y = 0.3, z = -2.6, sx = 17, sy = 0.4, sz = 9, mat = "farm_stone", tint = PAL.stone })
			add(cf, { y = 0.65, z = -2.6, sx = 15, sy = 0.35, sz = 7, mat = "farm_stone", tint = PAL.court })
			add(cf, { y = 5.0, z = -2.25, sx = 13, sy = 8.4, sz = 1.2, mat = "farm_stone", tint = PAL.stone })
			-- twin columns with bases and capitals
			for _, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 7.2,
						y = 5.2,
						z = -1.2,
						sx = 8.8,
						sy = 2.0,
						sz = 2.0,
						shape = Enum.PartType.Cylinder,
						roll = 90,
						mat = "farm_stone",
						tint = PAL.stone,
					}
				)
				add(
					cf,
					{
						x = sx * 7.2,
						y = 1.05,
						z = -1.2,
						sx = 0.6,
						sy = 2.8,
						sz = 2.8,
						mat = "farm_stone",
						tint = PAL.stoneDark,
					}
				)
				add(
					cf,
					{
						x = sx * 7.2,
						y = 9.55,
						z = -1.2,
						sx = 0.6,
						sy = 2.8,
						sz = 2.8,
						mat = "farm_stone",
						tint = PAL.stoneDark,
					}
				)
			end
			-- entablature + gold trim + pediment
			add(cf, { y = 10.2, z = -1.5, sx = 17.8, sy = 1.2, sz = 3.2, mat = "farm_stone", tint = PAL.stone })
			add(
				cf,
				{ y = 9.55, z = 0.08, sx = 17.8, sy = 0.35, sz = 0.4, color = hex(PAL.gold), base = Enum.Material.Metal }
			)
			tri(
				cf,
				Vector3.new(-8.4, 10.8, -1.5),
				Vector3.new(8.4, 10.8, -1.5),
				Vector3.new(0, 13.6, -1.5),
				0.7,
				"farm_stone",
				PAL.stone,
				Vector3.new(0, 11.4, -2.4),
				items
			)
			add(
				cf,
				{
					y = 11.55,
					z = -1.05,
					sx = 1.8,
					sy = 1.8,
					sz = 0.35,
					roll = 45,
					color = hex(PAL.gold),
					base = Enum.Material.Metal,
				}
			)
			-- side plaques and banners either side of the sensor board
			for _, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 5.25,
						y = 4.5,
						z = -1.55,
						sx = 1.0,
						sy = 1.3,
						sz = 0.18,
						color = hex(PAL.gold),
						base = Enum.Material.Metal,
					}
				)
				add(
					cf,
					{
						x = sx * 5.2,
						y = 7.6,
						z = -1.4,
						sx = 1.4,
						sy = 2.5,
						sz = 0.16,
						color = hex(PAL.fabric[sx < 0 and 4 or 1]),
					}
				)
				add(
					cf,
					{
						x = sx * 5.2,
						y = 8.85,
						z = -1.35,
						sx = 1.8,
						sy = 0.22,
						sz = 0.22,
						color = hex(PAL.gold),
						base = Enum.Material.Metal,
					}
				)
			end
			-- braziers on the plinth corners
			for _, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 8.0,
						y = 1.05,
						z = 0.9,
						sx = 0.5,
						sy = 1.4,
						sz = 0.5,
						color = hex(PAL.iron),
						base = Enum.Material.Metal,
					}
				)
				add(
					cf,
					{
						x = sx * 8.0,
						y = 1.75,
						z = 0.9,
						sx = 0.35,
						sy = 1.5,
						sz = 1.5,
						shape = Enum.PartType.Cylinder,
						roll = 90,
						color = hex(PAL.iron),
						base = Enum.Material.Metal,
					}
				)
				local fire = add(
					cf,
					{
						x = sx * 8.0,
						y = 2.35,
						z = 0.9,
						sx = 0.4,
						sy = 1.1,
						sz = 1.1,
						shape = Enum.PartType.Cylinder,
						roll = 90,
						color = hex(PAL.ember),
						base = Enum.Material.Neon,
					}
				)
				light(fire, 12, 1.8, "#FF9A4A")
			end
		end

		-- 5. TutorialPortal: "Wayfarer's Portal" glowing stone arch (south-west of the market)
		do
			local cf = stationFrame("TutorialPortal")
			add(cf, { y = 0.36, z = -2.1, sx = 14.5, sy = 0.55, sz = 9.4, mat = "farm_stone", tint = PAL.stone })
			add(cf, { y = 0.27, z = 2.8, sx = 15.5, sy = 0.5, sz = 1.6, mat = "farm_stone", tint = PAL.court })
			add(cf, { y = 0.27, z = 4.1, sx = 16.5, sy = 0.35, sz = 1.4, mat = "farm_stone", tint = PAL.court })
			-- portal glow plane behind the sensor
			local glow = add(
				cf,
				{
					y = 5.2,
					z = -2.4,
					sx = 9.6,
					sy = 8.4,
					sz = 0.35,
					color = hex(PAL.teal),
					transparency = 0.35,
					base = Enum.Material.Neon,
				}
			)
			light(glow, 20, 1.9, "#7FE8FF")
			add(
				cf,
				{
					y = 5.2,
					z = -2.75,
					sx = 10.8,
					sy = 9.4,
					sz = 0.5,
					color = hex(PAL.violet),
					transparency = 0.35,
					base = Enum.Material.Glass,
				}
			)
			-- stone pillars, caps, arch blocks
			for _, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 6.5,
						y = 5.6,
						z = -1.2,
						sx = 9.6,
						sy = 2.6,
						sz = 3.0,
						mat = "farm_stone",
						tint = PAL.stone,
					}
				)
				add(
					cf,
					{
						x = sx * 6.5,
						y = 1.05,
						z = -1.2,
						sx = 0.7,
						sy = 3.8,
						sz = 4.2,
						mat = "farm_stone",
						tint = PAL.stoneDark,
					}
				)
				add(
					cf,
					{
						x = sx * 6.5,
						y = 10.65,
						z = -1.2,
						sx = 0.7,
						sy = 3.8,
						sz = 4.2,
						mat = "farm_stone",
						tint = PAL.stoneDark,
					}
				)
				-- glowing rune strip on the pillar front
				add(
					cf,
					{
						x = sx * 6.5,
						y = 5.4,
						z = 0.36,
						sx = 0.5,
						sy = 5.4,
						sz = 0.14,
						color = hex(PAL.teal),
						base = Enum.Material.Neon,
					}
				)
				-- angled shoulder block
				add(
					cf,
					{
						x = sx * 4.5,
						y = 9.9,
						z = -1.2,
						sx = 2.6,
						sy = 2.6,
						sz = 3.0,
						roll = 45,
						mat = "farm_stone",
						tint = PAL.stone,
					}
				)
			end
			add(cf, { y = 11.1, z = -1.2, sx = 4.8, sy = 1.9, sz = 3.2, mat = "farm_stone", tint = PAL.stone })
			add(
				cf,
				{
					y = 12.25,
					z = -1.1,
					sx = 1.2,
					sy = 1.2,
					sz = 0.3,
					roll = 45,
					color = hex(PAL.gold),
					base = Enum.Material.Metal,
				}
			)
			local crystal = add(
				cf,
				{
					y = 13.3,
					z = -1.2,
					sx = 1.3,
					sy = 1.3,
					sz = 1.3,
					roll = 45,
					color = hex(PAL.teal),
					base = Enum.Material.Neon,
				}
			)
			light(crystal, 14, 1.6, "#8FEFFF")
			-- two small floating runes in front of the pillars
			for _, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 4.9,
						y = 7.6,
						z = 1.3,
						sx = 0.7,
						sy = 0.7,
						sz = 0.16,
						roll = 45,
						color = hex(PAL.teal),
						base = Enum.Material.Neon,
					}
				)
			end
		end

		-- 6. ClassStation: "Guild Training Hall" longhouse with crossed swords (south-east of the market)
		do
			local cf = stationFrame("ClassStation")
			add(cf, { y = 0.35, z = -6.0, sx = 19, sy = 0.5, sz = 12, mat = "farm_stone", tint = PAL.stone })
			add(cf, { y = 4.3, z = -6.4, sx = 17, sy = 7.4, sz = 9.6, mat = "farm_plaster", tint = PAL.plaster })
			for _, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 8.4,
						y = 4.3,
						z = -1.7,
						sx = 0.8,
						sy = 7.4,
						sz = 0.8,
						mat = "farm_boards",
						tint = PAL.timber,
					}
				)
				add(
					cf,
					{
						x = sx * 4.4,
						y = 4.3,
						z = -1.6,
						sx = 0.65,
						sy = 7.4,
						sz = 0.35,
						mat = "farm_boards",
						tint = PAL.timber,
					}
				)
				add(
					cf,
					{
						x = sx * 8.4,
						y = 4.3,
						z = -11.0,
						sx = 0.8,
						sy = 7.4,
						sz = 0.8,
						mat = "farm_boards",
						tint = PAL.timber,
					}
				)
			end
			add(cf, { y = 7.9, z = -1.6, sx = 17.6, sy = 0.65, sz = 0.4, mat = "farm_boards", tint = PAL.timber })
			-- crossed swords in the gable
			for _, sx in { -1, 1 } do
				add(
					cf,
					{
						x = 0,
						y = 7.6,
						z = -1.42,
						sx = 0.42,
						sy = 4.2,
						sz = 0.16,
						roll = sx * 32,
						color = hex("#C9CED8"),
						base = Enum.Material.Metal,
					}
				)
				add(
					cf,
					{
						x = sx * 1.15,
						y = 5.75,
						z = -1.36,
						sx = 1.0,
						sy = 0.26,
						sz = 0.2,
						roll = sx * 32,
						color = hex(PAL.gold),
						base = Enum.Material.Metal,
					}
				)
				add(
					cf,
					{
						x = sx * 1.7,
						y = 5.0,
						z = -1.36,
						sx = 0.3,
						sy = 0.9,
						sz = 0.2,
						roll = sx * 32,
						mat = "farm_boards",
						tint = PAL.timber,
					}
				)
			end
			-- porch canopy and posts
			add(
				cf,
				{ y = 6.95, z = 0.3, sx = 12.2, sy = 0.32, sz = 5.0, pitch = 13, mat = "farm_roof", tint = "#788294" }
			)
			for _, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 5.2,
						y = 3.5,
						z = 2.3,
						sx = 0.5,
						sy = 5.9,
						sz = 0.5,
						mat = "farm_boards",
						tint = PAL.timber,
					}
				)
				add(
					cf,
					{
						x = sx * 6.4,
						y = 4.6,
						z = -1.5,
						sx = 1.3,
						sy = 2.8,
						sz = 0.16,
						color = hex(PAL.fabric[sx < 0 and 5 or 1]),
					}
				)
			end
			-- training dummies either side of the entrance
			for _, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 7.3,
						y = 0.85,
						z = 0.4,
						sx = 0.4,
						sy = 1.5,
						sz = 1.5,
						mat = "farm_boards",
						tint = PAL.timber,
					}
				)
				add(
					cf,
					{
						x = sx * 7.3,
						y = 2.25,
						z = 0.4,
						sx = 0.5,
						sy = 2.9,
						sz = 0.5,
						mat = "farm_boards",
						tint = PAL.timber,
					}
				)
				add(
					cf,
					{
						x = sx * 7.3,
						y = 3.2,
						z = 0.4,
						sx = 2.6,
						sy = 0.45,
						sz = 0.45,
						mat = "farm_boards",
						tint = PAL.timber,
					}
				)
				add(
					cf,
					{
						x = sx * 7.3,
						y = 4.0,
						z = 0.4,
						sx = 1.1,
						sy = 1.15,
						sz = 1.1,
						shape = Enum.PartType.Ball,
						mat = "farm_siding",
						tint = "#C9A876",
					}
				)
			end
			add(cf, { y = 0.35, z = 0.9, sx = 13, sy = 0.5, sz = 1.2, mat = "farm_stone", tint = PAL.court })
			add(cf, { y = 0.25, z = 1.9, sx = 14, sy = 0.3, sz = 1.0, mat = "farm_stone", tint = PAL.court })
			-- ridge runs along local X: eaves face the plaza
			gableRoofX(cf, items, {
				name = "ClassRoof",
				x0 = -9.6,
				x1 = 9.6,
				z0 = -6.4,
				halfD = 6.5,
				eaveY = 8.0,
				ridgeY = 11.8,
				tint = "#7B8698",
				thickness = 0.8,
			})
			tri(
				cf,
				Vector3.new(-9.0, 8.0, -11.0),
				Vector3.new(-9.0, 8.0, -1.8),
				Vector3.new(-9.0, 11.7, -6.4),
				0.45,
				"farm_plaster",
				PAL.plaster,
				Vector3.new(-4, 9.5, -6.4),
				items
			)
			tri(
				cf,
				Vector3.new(9.0, 8.0, -11.0),
				Vector3.new(9.0, 8.0, -1.8),
				Vector3.new(9.0, 11.7, -6.4),
				0.45,
				"farm_plaster",
				PAL.plaster,
				Vector3.new(4, 9.5, -6.4),
				items
			)
		end

		-- 7. Guild Hall (north-west landmark, tall gable facing the Gathering Court to the east)
		do
			local cf = CFrame.new(p(-44, 0, -60)) * CFrame.Angles(0, math.rad(90), 0)
			add(cf, { y = 0.5, z = -21, sx = 42, sy = 0.8, sz = 42, mat = "farm_stone", tint = PAL.stone })
			add(cf, { y = 6.9, z = -21.95, sx = 39.5, sy = 12.0, sz = 38.9, mat = "farm_plaster", tint = PAL.plaster })
			-- stone wainscot and corner quoins on the front facade
			add(cf, { y = 1.65, z = -2.3, sx = 40.0, sy = 1.5, sz = 0.5, mat = "farm_stone", tint = PAL.stone })
			for _, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 19.2,
						y = 6.9,
						z = -2.35,
						sx = 1.8,
						sy = 12.0,
						sz = 1.8,
						mat = "farm_stone",
						tint = PAL.stone,
					}
				)
				add(
					cf,
					{
						x = sx * 19.2,
						y = 6.9,
						z = -41.5,
						sx = 1.8,
						sy = 12.0,
						sz = 1.8,
						mat = "farm_stone",
						tint = PAL.stone,
					}
				)
				add(
					cf,
					{
						x = sx * 8.1,
						y = 6.0,
						z = -2.2,
						sx = 1.1,
						sy = 10.2,
						sz = 0.7,
						mat = "farm_stone",
						tint = PAL.stoneDark,
					}
				)
			end
			-- timber framing: beams, posts and braces
			add(cf, { y = 9.8, z = -2.25, sx = 39.6, sy = 0.7, sz = 0.4, mat = "farm_boards", tint = PAL.timber })
			add(cf, { y = 12.5, z = -2.25, sx = 39.6, sy = 0.7, sz = 0.4, mat = "farm_boards", tint = PAL.timber })
			for _, x in { -13.0, 13.0 } do
				add(
					cf,
					{ x = x, y = 6.9, z = -2.3, sx = 0.75, sy = 12.0, sz = 0.4, mat = "farm_boards", tint = PAL.timber }
				)
			end
			for _, sx in { -1, 1 } do
				for _, x in { 5.5, 10.7, 15.8 } do
					add(
						cf,
						{
							x = sx * x,
							y = 11.2,
							z = -2.25,
							sx = 0.55,
							sy = 2.6,
							sz = 0.35,
							roll = sx * (x > 8 and -1 or 1) * 35,
							mat = "farm_boards",
							tint = PAL.timber,
						}
					)
				end
			end
			-- main doorway: stone arch surround, double doors and handles
			for _, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 5.3,
						y = 5.3,
						z = -2.0,
						sx = 1.4,
						sy = 8.8,
						sz = 1.2,
						mat = "farm_stone",
						tint = PAL.stoneDark,
					}
				)
				add(
					cf,
					{
						x = sx * 2.0,
						y = 5.3,
						z = -2.15,
						sx = 3.8,
						sy = 8.8,
						sz = 0.4,
						mat = "farm_boards",
						tint = PAL.timber,
					}
				)
				add(
					cf,
					{
						x = sx * 0.65,
						y = 5.1,
						z = -1.85,
						sx = 0.35,
						sy = 1.0,
						sz = 0.35,
						color = hex(PAL.gold),
						base = Enum.Material.Metal,
					}
				)
			end
			add(cf, { y = 10.0, z = -2.0, sx = 12.0, sy = 1.4, sz = 1.3, mat = "farm_stone", tint = PAL.stoneDark })
			add(
				cf,
				{
					y = 11.15,
					z = -1.95,
					sx = 5.2,
					sy = 2.2,
					sz = 0.7,
					roll = 45,
					color = hex(PAL.stone),
					base = Enum.Material.SmoothPlastic,
				}
			)
			-- warm sconces beside the doorway
			for _, sx in { -1, 1 } do
				local sconce = add(
					cf,
					{
						x = sx * 6.9,
						y = 6.2,
						z = -1.9,
						sx = 0.6,
						sy = 1.0,
						sz = 0.5,
						color = hex("#FFD9A0"),
						base = Enum.Material.Neon,
					}
				)
				light(sconce, 16, 2.0, PAL.warm)
			end
			-- tall windows either side of the door
			for _, sx in { -1, 1 } do
				for _, x in { 10.7, 15.8 } do
					add(
						cf,
						{
							x = sx * x,
							y = 5.8,
							z = -2.4,
							sx = 2.5,
							sy = 5.3,
							sz = 0.3,
							mat = "farm_stone",
							tint = PAL.stoneDark,
						}
					)
					local win = add(
						cf,
						{
							x = sx * x,
							y = 5.8,
							z = -2.22,
							sx = 1.6,
							sy = 4.4,
							sz = 0.28,
							color = hex("#FFD08A"),
							transparency = 0.1,
							base = Enum.Material.Neon,
						}
					)
					add(cf, { x = sx * x, y = 5.8, z = -2.05, sx = 0.18, sy = 4.4, sz = 0.14, color = hex(PAL.timber) })
					add(cf, { x = sx * x, y = 6.4, z = -2.05, sx = 1.6, sy = 0.18, sz = 0.14, color = hex(PAL.timber) })
					if x == 10.7 then
						light(win, 12, 1.2, "#FFD9A0")
					end
				end
			end
			-- round oculus window in the gable
			add(
				cf,
				{
					y = 15.7,
					z = -2.5,
					sx = 0.45,
					sy = 5.0,
					sz = 5.0,
					yaw = 90,
					shape = Enum.PartType.Cylinder,
					mat = "farm_stone",
					tint = PAL.stoneDark,
				}
			)
			local oculus = add(
				cf,
				{
					y = 15.7,
					z = -2.25,
					sx = 0.35,
					sy = 3.9,
					sz = 3.9,
					yaw = 90,
					shape = Enum.PartType.Cylinder,
					color = hex("#FFD9A0"),
					base = Enum.Material.Neon,
				}
			)
			light(oculus, 14, 1.4, "#FFE0A8")
			-- huge roofs with plaster gables
			gableRoofZ(cf, items, {
				name = "HallRoof",
				x0 = 0,
				halfW = 20.3,
				eaveY = 12.9,
				ridgeY = 22.2,
				z0 = -41.7,
				z1 = -2.3,
				tint = "#7F8A9D",
				thickness = 0.95,
			})
			tri(
				cf,
				Vector3.new(-19.4, 12.9, -2.5),
				Vector3.new(19.4, 12.9, -2.5),
				Vector3.new(0, 22.0, -2.5),
				0.65,
				"farm_plaster",
				PAL.plaster,
				Vector3.new(0, 15, -12),
				items
			)
			tri(
				cf,
				Vector3.new(-19.4, 12.9, -41.4),
				Vector3.new(19.4, 12.9, -41.4),
				Vector3.new(0, 22.0, -41.4),
				0.65,
				"farm_plaster",
				PAL.plaster,
				Vector3.new(0, 15, -30),
				items
			)
			-- gable king post and heraldic banners
			add(cf, { y = 17.3, z = -2.35, sx = 0.65, sy = 8.4, sz = 0.4, mat = "farm_boards", tint = PAL.timber })
			for i, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 8.0,
						y = 7.6,
						z = -1.85,
						sx = 1.3,
						sy = 4.2,
						sz = 0.18,
						color = hex(PAL.fabric[i == 1 and 1 or 4]),
					}
				)
				add(
					cf,
					{
						x = sx * 8.0,
						y = 9.85,
						z = -1.8,
						sx = 1.7,
						sy = 0.25,
						sz = 0.25,
						color = hex(PAL.gold),
						base = Enum.Material.Metal,
					}
				)
				add(
					cf,
					{
						x = sx * 8.0,
						y = 8.0,
						z = -1.7,
						sx = 0.65,
						sy = 0.65,
						sz = 0.2,
						roll = 45,
						color = hex(PAL.gold),
						base = Enum.Material.Metal,
					}
				)
			end
			-- chimneys
			for _, cx in { -12.0, 12.0 } do
				add(
					cf,
					{ x = cx, y = 20.0, z = -10.0, sx = 2.8, sy = 10.5, sz = 2.8, mat = "farm_stone", tint = PAL.stone }
				)
				add(
					cf,
					{
						x = cx,
						y = 25.4,
						z = -10.0,
						sx = 3.5,
						sy = 0.8,
						sz = 3.5,
						mat = "farm_stone",
						tint = PAL.stoneDark,
					}
				)
			end
			-- stone steps down to the court (stacked from the cobble, clear of the 34x34 zone box)
			add(cf, { y = 0.5, z = 0.6, sx = 12.0, sy = 0.8, sz = 1.6, mat = "farm_stone", tint = PAL.court })
			add(cf, { y = 0.425, z = 1.9, sx = 13.0, sy = 0.65, sz = 1.6, mat = "farm_stone", tint = PAL.court })
			add(cf, { y = 0.325, z = 3.2, sx = 14.0, sy = 0.45, sz = 1.6, mat = "farm_stone", tint = PAL.court })
		end

		-- 8. Forge (north-east landmark, open smithy bay facing the Gathering Court to the west)
		do
			local cf = CFrame.new(p(44, 0, -60)) * CFrame.Angles(0, math.rad(-90), 0)
			add(cf, { y = 0.45, z = -20.5, sx = 37, sy = 0.7, sz = 41, mat = "farm_stone", tint = PAL.stone })
			-- side and back walls, front wall segments around the 20-wide bay
			for _, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 17.4,
						y = 5.55,
						z = -20.5,
						sx = 1.2,
						sy = 9.5,
						sz = 37,
						mat = "farm_plaster",
						tint = PAL.plaster,
					}
				)
				add(
					cf,
					{
						x = sx * 14.0,
						y = 4.7,
						z = -1.8,
						sx = 8.0,
						sy = 7.8,
						sz = 1.2,
						mat = "farm_plaster",
						tint = PAL.plaster,
					}
				)
				add(
					cf,
					{
						x = sx * 14.0,
						y = 1.55,
						z = -1.15,
						sx = 8.0,
						sy = 1.5,
						sz = 0.35,
						mat = "farm_stone",
						tint = PAL.stone,
					}
				)
				add(
					cf,
					{
						x = sx * 17.4,
						y = 1.55,
						z = -20.5,
						sx = 1.5,
						sy = 1.5,
						sz = 37,
						mat = "farm_stone",
						tint = PAL.stone,
					}
				)
			end
			add(cf, { y = 5.55, z = -39.2, sx = 36, sy = 9.5, sz = 1.2, mat = "farm_plaster", tint = PAL.plaster })
			add(cf, { y = 9.3, z = -1.8, sx = 36.8, sy = 1.4, sz = 1.4, mat = "farm_stone", tint = PAL.stone })
			-- bay posts and beam
			for _, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 10.4,
						y = 4.7,
						z = -1.9,
						sx = 1.0,
						sy = 7.8,
						sz = 1.0,
						mat = "farm_boards",
						tint = PAL.timber,
					}
				)
				add(
					cf,
					{
						x = sx * 14.0,
						y = 5.1,
						z = -1.12,
						sx = 1.4,
						sy = 3.2,
						sz = 0.16,
						color = hex(PAL.fabric[sx < 0 and 1 or 3]),
					}
				)
				local l = add(
					cf,
					{
						x = sx * 10.4,
						y = 6.6,
						z = -1.15,
						sx = 0.6,
						sy = 0.95,
						sz = 0.55,
						color = hex("#FFD9A0"),
						base = Enum.Material.Neon,
					}
				)
				light(l, 14, 1.7, PAL.warm)
			end
			add(cf, { y = 8.5, z = -1.85, sx = 21.2, sy = 0.7, sz = 0.6, mat = "farm_boards", tint = PAL.timber })
			-- hearth inside the bay: stone furnace, glowing mouth and warm light
			add(cf, { y = 2.6, z = -24.0, sx = 14.0, sy = 3.6, sz = 6.0, mat = "farm_stone", tint = PAL.stoneDark })
			add(cf, { y = 4.65, z = -24.0, sx = 15.2, sy = 0.5, sz = 7.2, mat = "farm_stone", tint = PAL.stone })
			add(cf, { y = 2.35, z = -20.85, sx = 7.0, sy = 2.3, sz = 0.5, mat = "farm_stone", tint = PAL.iron })
			local fire = add(
				cf,
				{ y = 2.35, z = -20.55, sx = 5.6, sy = 1.8, sz = 0.3, color = hex(PAL.ember), base = Enum.Material.Neon }
			)
			light(fire, 26, 2.8, "#FF7A3A")
			-- anvil on a stump
			add(cf, { x = 0, y = 1.75, z = -9.0, sx = 2.2, sy = 1.8, sz = 2.2, mat = "farm_boards", tint = PAL.timber })
			add(
				cf,
				{
					x = 0,
					y = 2.85,
					z = -9.0,
					sx = 3.4,
					sy = 0.9,
					sz = 1.4,
					color = hex("#4B4F58"),
					base = Enum.Material.Metal,
				}
			)
			add(
				cf,
				{
					x = 1.9,
					y = 2.9,
					z = -9.0,
					sx = 1.0,
					sy = 0.5,
					sz = 0.6,
					color = hex("#4B4F58"),
					base = Enum.Material.Metal,
				}
			)
			add(
				cf,
				{
					x = 0,
					y = 3.45,
					z = -9.0,
					sx = 3.8,
					sy = 0.35,
					sz = 1.7,
					color = hex("#5C616B"),
					base = Enum.Material.Metal,
				}
			)
			-- big stone chimney
			add(
				cf,
				{ x = -11.0, y = 12.6, z = -30.0, sx = 5.2, sy = 18.0, sz = 5.2, mat = "farm_stone", tint = PAL.stone }
			)
			add(
				cf,
				{
					x = -11.0,
					y = 21.9,
					z = -30.0,
					sx = 6.2,
					sy = 1.0,
					sz = 6.2,
					mat = "farm_stone",
					tint = PAL.stoneDark,
				}
			)
			-- workbench + crates in the bay
			add(
				cf,
				{ x = 12.4, y = 2.0, z = -8.0, sx = 3.0, sy = 2.2, sz = 6.0, mat = "farm_boards", tint = PAL.timber }
			)
			add(
				cf,
				{ x = 12.4, y = 3.25, z = -8.0, sx = 3.4, sy = 0.35, sz = 6.6, mat = "farm_boards", tint = "#7A5A3E" }
			)
			for _, sx in { -1, 1 } do
				add(
					cf,
					{
						x = sx * 12.8,
						y = 1.2,
						z = 0.8,
						sx = 1.7,
						sy = 2.2,
						sz = 1.7,
						shape = Enum.PartType.Cylinder,
						roll = 90,
						mat = "farm_boards",
						tint = PAL.timber,
					}
				)
				add(cf, {
					x = sx * 12.8,
					y = 0.85,
					z = 2.6,
					sx = 1.6,
					sy = 1.6,
					sz = 1.6,
					yaw = sx * 12,
					mat = "farm_boards",
					tint = "#C89460",
				})
			end
			-- roof and gables with a round vent
			gableRoofZ(cf, items, {
				name = "ForgeRoof",
				x0 = 0,
				halfW = 19.4,
				eaveY = 10.3,
				ridgeY = 16.5,
				z0 = -39.8,
				z1 = -1.2,
				tint = "#76808F",
				thickness = 0.9,
			})
			tri(
				cf,
				Vector3.new(-18.2, 10.3, -1.35),
				Vector3.new(18.2, 10.3, -1.35),
				Vector3.new(0, 16.35, -1.35),
				0.6,
				"farm_plaster",
				PAL.plaster,
				Vector3.new(0, 12, -8),
				items
			)
			tri(
				cf,
				Vector3.new(-18.2, 10.3, -39.65),
				Vector3.new(18.2, 10.3, -39.65),
				Vector3.new(0, 16.35, -39.65),
				0.6,
				"farm_plaster",
				PAL.plaster,
				Vector3.new(0, 12, -30),
				items
			)
			add(
				cf,
				{
					y = 12.9,
					z = -1.15,
					sx = 0.4,
					sy = 4.6,
					sz = 4.6,
					yaw = 90,
					shape = Enum.PartType.Cylinder,
					mat = "farm_stone",
					tint = PAL.stoneDark,
				}
			)
			add(
				cf,
				{
					y = 12.9,
					z = -0.92,
					sx = 0.3,
					sy = 3.4,
					sz = 3.4,
					yaw = 90,
					shape = Enum.PartType.Cylinder,
					color = hex("#2A2A30"),
					base = Enum.Material.SmoothPlastic,
				}
			)
		end

		Build.flush(items, layer)
		return ("six station buildings, guild hall, forge: %d parts"):format(#items)
	end

	-- ================================================================ scatter ====
	function phases.scatter()
		Materials.install(MATS)
		local layer = Root.clear(id, "Props")
		local items = {}
		local rng2 = Random.new((spec.seed or 41) + 17)

		-- leafy trees in the side and corner lawn beds (keep clear of shops, lamps and paths)
		local trees = {
			{ -66, -22, 1.15 },
			{ -77, 2, 1.3 },
			{ -62, 16, 1.0 },
			{ -76, 36, 1.2 },
			{ -67, 46, 1.05 },
			{ 66, -22, 1.2 },
			{ 77, 2, 1.05 },
			{ 63, 16, 1.25 },
			{ 76, 36, 1.1 },
			{ 67, 46, 1.0 },
			{ -71, 65, 1.15 },
			{ -66, 78, 1.0 },
			{ 71, 65, 1.1 },
			{ 66, 78, 1.2 },
		}
		for _, t in trees do
			table.insert(
				items,
				Props.tree(
					CFrame.new(p(t[1], 0.16, t[2])) * CFrame.Angles(0, rng2:NextNumber(0, 6.28), 0),
					{ rng = rng2, scale = t[3], leaf = "#5E9B4F", leafDark = "#3C7D46" }
				)
			)
		end
		-- pines in the corner beds
		for _, t in
			{
				{ -79, 62, 1.15 },
				{ -81, 72, 1.35 },
				{ -76, 81, 1.0 },
				{ 79, 62, 1.2 },
				{ 81, 72, 1.05 },
				{ 76, 81, 1.3 },
			}
		do
			table.insert(items, Props.pine(CFrame.new(p(t[1], 0.16, t[2])), { rng = rng2, scale = t[3] }))
		end

		-- bushes along the bed edges and against buildings
		for _, b in
			{
				{ -58, -28 },
				{ -82, -30 },
				{ -58, 30 },
				{ -83, 44 },
				{ -60, 60 },
				{ -73, 84 },
				{ 58, -28 },
				{ 82, -30 },
				{ 58, 30 },
				{ 83, 44 },
				{ 60, 60 },
				{ 73, 84 },
				{ 31, -19 },
				{ 17, -22 },
				{ -31, -19 },
				{ -17, -22 },
				{ 34, 40 },
				{ -34, 40 },
				{ 31, 0 },
				{ -31, 0 },
				{ 51, 44 },
				{ -51, 44 },
			}
		do
			table.insert(
				items,
				Props.bush(CFrame.new(p(b[1], 0.16, b[2])), { rng = rng2, scale = rng2:NextNumber(0.85, 1.25) })
			)
		end

		-- flowers: clusters in the beds and planters by the plaza edge
		for _, f in
			{
				{ -60, 6 },
				{ -63, 9 },
				{ -80, 20 },
				{ -79, 24 },
				{ -62, 38 },
				{ -60, 41 },
				{ -76, 56 },
				{ -68, 72 },
				{ -63, 74 },
				{ 60, 6 },
				{ 63, 9 },
				{ 80, 20 },
				{ 79, 24 },
				{ 62, 38 },
				{ 60, 41 },
				{ 76, 56 },
				{ 68, 72 },
				{ 63, 74 },
				{ 14, 42 },
				{ -14, 42 },
				{ 14, 50 },
				{ -14, 50 },
			}
		do
			table.insert(items, Props.flower(CFrame.new(p(f[1], 0.16, f[2])), { rng = rng2 }))
		end

		-- small rocks in the beds
		for _, r in { { -80, -24 }, { -59, 40 }, { 80, -24 }, { 59, 40 }, { -64, 70 }, { 64, 70 } } do
			table.insert(
				items,
				Props.rock(CFrame.new(p(r[1], 0.16, r[2])), { rng = rng2, scale = rng2:NextNumber(0.8, 1.2) })
			)
		end

		-- crates beside the bazaar and the forge
		for _, c in
			{ { 33.5, 32.0, 10 }, { 35.0, 33.0, -18 }, { 34.2, 31.0, 28 }, { 42.0, -44.6, 8 }, { 42.2, -45.8, -14 } }
		do
			table.insert(
				items,
				Props.crate(
					CFrame.new(p(c[1], 0.17, c[2])) * CFrame.Angles(0, math.rad(c[3]), 0),
					{ rng = rng2, scale = 0.95 }
				)
			)
		end

		-- two decorative vendor carts flanking the bazaar approach (not a row of stalls)
		local function cart(x, z, yaw, color)
			local cf = CFrame.new(p(x, 0.1, z)) * CFrame.Angles(0, math.rad(yaw), 0)
			local function a(t)
				table.insert(items, partIn(cf, t))
			end
			a({ y = 1.45, sx = 3.0, sy = 0.55, sz = 4.4, mat = "farm_boards", tint = PAL.timber })
			for _, sx in { -1, 1 } do
				a({ x = sx * 1.5, y = 2.0, sx = 0.2, sy = 0.6, sz = 4.4, mat = "farm_boards", tint = PAL.timber })
				a({
					x = sx * 1.62,
					y = 0.9,
					sx = 0.3,
					sy = 1.75,
					sz = 1.75,
					shape = Enum.PartType.Cylinder,
					color = hex(PAL.wood),
					base = Enum.Material.WoodPlanks,
				})
				a({
					x = sx * 1.8,
					y = 0.9,
					sx = 0.16,
					sy = 0.55,
					sz = 0.55,
					shape = Enum.PartType.Cylinder,
					color = hex(PAL.gold),
					base = Enum.Material.Metal,
				})
				for _, sz in { -1.8, 1.8 } do
					a({
						x = sx * 1.25,
						y = 3.5,
						z = sz,
						sx = 0.22,
						sy = 3.6,
						sz = 0.22,
						mat = "farm_boards",
						tint = PAL.timber,
					})
				end
				a({
					x = sx * 0.95,
					y = 1.35,
					z = 3.1,
					sx = 0.2,
					sy = 0.2,
					sz = 2.0,
					mat = "farm_boards",
					tint = PAL.timber,
				})
			end
			for i = 0, 3 do
				a({
					x = -1.65 + (i + 0.5) * 0.825,
					y = 5.35,
					z = 0.15,
					sx = 0.82,
					sy = 0.18,
					sz = 4.9,
					color = hex(i % 2 == 0 and color or PAL.cream),
				})
			end
			-- produce baskets on the bed
			for i, bx in { -0.85, 0.0, 0.85 } do
				a({
					x = bx,
					y = 1.95,
					z = -0.9 + i * 0.8,
					sx = 0.8,
					sy = 0.75,
					sz = 0.75,
					shape = Enum.PartType.Cylinder,
					roll = 90,
					mat = "farm_boards",
					tint = "#C89460",
				})
				a({
					x = bx,
					y = 2.2,
					z = -0.9 + i * 0.8,
					sx = 0.65,
					sy = 0.7,
					sz = 0.7,
					shape = Enum.PartType.Ball,
					color = hex(i == 2 and "#E3A33A" or (i == 1 and "#C8483F" or "#7FA650")),
					base = Enum.Material.SmoothPlastic,
				})
			end
		end
		cart(26.5, 7.5, 20, PAL.fabric[3])
		cart(26.5, 33.5, -25, PAL.fabric[2])

		Build.flush(items, layer)
		return ("trees/pines, bushes, flowers, rocks, crates, 2 carts: %d objects"):format(#items)
	end

	-- =============================================================== lighting ====
	function phases.lighting()
		Root.clear(id, "Lights")
		-- The game owns Lighting at runtime (PhaseService / LobbyClockTime); in edit mode the map
		-- only parks the clock at the same golden-hour value so shots and hand edits match.
		game:GetService("Lighting").ClockTime = 17.6
		return "local warm lights live on their lamp/forge/portal parts; edit ClockTime 17.6"
	end

	function phases.all()
		local out = {}
		for _, name in { "base", "route", "landmarks", "scatter", "lighting" } do
			table.insert(out, name .. ": " .. tostring(phases[name]()))
		end
		return table.concat(out, "\n")
	end

	return phases
end
