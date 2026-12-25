--!strict
-- DragonFx: plays the dragon effects exactly as they were animated in Blender (art/blender/monsters/dragons, exported by
-- export_roblox.py): shared/DragonFx/<Element> holds one keyed path per piece, ReplicatedStorage.Assets.DragonFx.<Element>
-- the meshes (tools/DragonInstaller). Looks only. MonsterAnim calls Play and Stop.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local MonsterConfig = require(ReplicatedStorage.Shared.MonsterConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local SoundConfig = require(ReplicatedStorage.Shared.SoundConfig)
local WorldSound = require(script.Parent.WorldSound)

local FAR = 400 -- studs from the camera; further away nothing is drawn

type RawPiece = { M: string, K: { { number } } } -- keys: time, position, quaternion, scale (relative to the dragon)
type Key = { t: number, at: CFrame, scale: Vector3 }
type Piece = { mesh: string, keys: { Key } }
type Playing = { owner: Instance, stop: () -> () }

local DATA: { [string]: ModuleScript } = {}
for _, module in (ReplicatedStorage.Shared :: any).DragonFx:GetChildren() do
	DATA[module.Name] = module
end

local clips: { [string]: { [string]: { Piece } } } = {}
local playing: { Playing } = {}

local DragonFx = {}

local function clipOf(element: string, name: string): { Piece }?
	local known = clips[element]
	if not known then
		local module = DATA[element]
		if not module then
			return nil
		end
		known = {}
		for clip, raw in (require :: any)(module) :: { [string]: { RawPiece } } do
			local pieces: { Piece } = {}
			for _, piece in raw do
				local keys: { Key } = {}
				for _, k in piece.K do
					table.insert(keys, {
						t = k[1],
						at = CFrame.new(k[2], k[3], k[4], k[5], k[6], k[7], k[8]),
						scale = Vector3.new(k[9], k[10], k[11]),
					})
				end
				table.insert(pieces, { mesh = piece.M, keys = keys })
			end
			known[clip] = pieces
		end
		clips[element] = known
	end
	return known[name]
end

local function templates(element: string): Instance?
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local all = if assets then assets:FindFirstChild("DragonFx") else nil
	return if all then all:FindFirstChild(element) else nil
end

-- Where the dragon stands: on the ground under its root, turned like the body.
local function groundOf(root: BasePart): CFrame
	local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
	local floor = root.Position - Vector3.new(0, root.Size.Y / 2 + 0.5, 0)
	return if look.Magnitude > 0.01 then CFrame.lookAlong(floor, look.Unit) else CFrame.new(floor)
end

function DragonFx.Play(owner: Model, element: string, clip: string)
	local pieces = clipOf(element, clip)
	local folder = templates(element)
	local root = owner:FindFirstChild("HumanoidRootPart")
	local camera = workspace.CurrentCamera
	if not pieces or not folder or not root or not root:IsA("BasePart") or not camera then
		return
	end
	if (camera.CFrame.Position - root.Position).Magnitude > FAR then
		return
	end
	local base = groundOf(root)
	local def = MonsterConfig.Get(element .. "Dragon")
	local size = if def then root.Size.Y / def.Size.Y else 1 -- the paths were made for a dragon of scale 1
	local started = os.clock()
	local step = if UserInputService.TouchEnabled then 2 else 1 -- phones draw every second piece of a big effect
	if #pieces < 60 then
		step = 1
	end
	local nextPiece = 1
	local active: { { piece: Piece, part: MeshPart, key: number, unit: Vector3, center: Vector3 } } =
		{}
	local connection: RBXScriptConnection
	local entry: Playing
	local function stop()
		connection:Disconnect()
		for _, item in active do
			item.part:Destroy()
		end
		local index = table.find(playing, entry)
		if index then
			table.remove(playing, index)
		end
	end
	entry = { owner = owner :: Instance, stop = stop }
	table.insert(playing, entry)
	connection = RunService.Heartbeat:Connect(function()
		local now = os.clock() - started
		while nextPiece <= #pieces and pieces[nextPiece].keys[1].t <= now do
			local piece = pieces[nextPiece]
			nextPiece += step
			local source = folder:FindFirstChild(piece.mesh)
			if source and source:IsA("MeshPart") and piece.keys[#piece.keys].t > now then
				local part = source:Clone()
				part.Parent = camera
				table.insert(active, {
					piece = piece,
					part = part,
					key = 1,
					unit = source.Size,
					center = source:GetAttribute("Center") :: Vector3? or Vector3.zero,
				})
			end
		end
		for index = #active, 1, -1 do
			local item = active[index]
			local keys = item.piece.keys
			while keys[item.key + 1] and keys[item.key + 1].t <= now do
				item.key += 1
			end
			local a, b = keys[item.key], keys[item.key + 1]
			if not b then
				item.part:Destroy()
				active[index] = active[#active]
				active[#active] = nil
				continue
			end
			local alpha = (now - a.t) / math.max(b.t - a.t, 0.001)
			local scale = a.scale:Lerp(b.scale, alpha) * size
			local at = a.at:Lerp(b.at, alpha)
			item.part.Size = item.unit * scale
			item.part.CFrame = base
				* (at.Rotation + at.Position * size)
				* CFrame.new(item.center * scale)
		end
		if nextPiece > #pieces and #active == 0 then
			stop()
		end
	end)
end

function DragonFx.Stop(owner: Instance)
	for index = #playing, 1, -1 do
		if playing[index].owner == owner then
			playing[index].stop()
		end
	end
end

-- Downloads clips, meshes and sounds when a dragon is announced, so its entrance is not missed.
local function preload(id: string)
	local def = MonsterConfig.Get(id)
	if not def or not def.Element then
		return
	end
	local wanted: { Instance } = {}
	for _, animationId in (def.Animations or {}) :: { [string]: number } do
		if animationId > 0 then
			local animation = Instance.new("Animation")
			animation.AnimationId = `rbxassetid://{animationId}`
			table.insert(wanted, animation)
		end
	end
	local folder = templates(def.Element)
	if folder then
		table.insert(wanted, folder)
	end
	local sounds: { [string]: string } = {}
	for name, spec in (SoundConfig.Monsters[id] or {}) :: any do
		if type(spec) == "table" and spec.Asset then
			sounds[name] = spec.Asset
		end
	end
	WorldSound.Preload(sounds)
	ContentProvider:PreloadAsync(wanted)
end

function DragonFx.Start()
	Remotes.get("BossAlert").OnClientEvent:Connect(function(event: string, defId: string)
		if event == "Coming" then
			preload(defId)
		end
	end)
end

return DragonFx
