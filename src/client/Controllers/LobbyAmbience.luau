--!strict
-- LobbyAmbience: what makes the lobby feel alive, on the client only and only while the camera is there: sunlight
-- made for the plaza, moving props (tag `LobbyMotion`, attributes set by src/tools/LobbyDresser.luau), translated
-- signs (tag `LobbySign`) and music. It owns the ambient light, so the moonlight of the island (GameConfig.Visual.Night) is here too.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Locale = require(ReplicatedStorage.Shared.Locale)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local UIKit = require(script.Parent.UIKit)

local CENTER = WorldConfig.Lobby.Center
local NEAR = 600 -- studs from the lobby centre
local LOAD_SECONDS = 15
local FADE = TweenInfo.new(2)

-- The lights of the plaza; the island gets its own values back when the camera leaves.
local LIGHT: { [string]: any } = {
	GeographicLatitude = 70,
	Ambient = Color3.fromRGB(104, 98, 116),
	OutdoorAmbient = Color3.fromRGB(146, 138, 156),
	ColorShift_Top = Color3.fromRGB(48, 28, 6),
	ExposureCompensation = 0.1,
}
local AIR: { [string]: any } = {
	Density = 0.26,
	Haze = 1,
	Glare = 0.2,
	Color = Color3.fromRGB(196, 216, 250),
	Decay = Color3.fromRGB(150, 176, 235),
}

type Prop = {
	home: CFrame,
	parts: { BasePart },
	offsets: { CFrame },
	spin: Vector3, -- degrees per second
	bob: number,
	bobSeconds: number,
	orbit: number, -- degrees per second round the lobby
}

local LobbyAmbience = {}

local props: { [Model]: Prop } = {}
local here = false
local musicOn = true

local function swap(target: Instance, values: { [string]: any }): { [string]: any }
	local old: { [string]: any } = {}
	for name, value in values do
		old[name] = (target :: any)[name];
		(target :: any)[name] = value
	end
	return old
end

local NIGHT = GameConfig.Visual.Night
local DAY = { -- what the place file has
	Ambient = Lighting.Ambient,
	OutdoorAmbient = Lighting.OutdoorAmbient,
	ExposureCompensation = Lighting.ExposureCompensation,
}
local function rgb(list: { number }): Color3
	return Color3.fromRGB(list[1], list[2], list[3])
end
local MOON = rgb(NIGHT.Ambient)
local MOON_OUTDOOR = rgb(NIGHT.OutdoorAmbient)
local shownNight = 0

-- 0 = day, 1 = night.
local function nightShare(clock: number): number
	if clock >= 12 then
		return math.clamp((clock - NIGHT.Dusk.From) / (NIGHT.Dusk.To - NIGHT.Dusk.From), 0, 1)
	end
	return 1 - math.clamp((clock - NIGHT.Dawn.From) / (NIGHT.Dawn.To - NIGHT.Dawn.From), 0, 1)
end

local function setNight(share: number)
	-- small steps: changing the light every frame costs more than anyone can see
	share = math.round(share * 50) / 50
	if share == shownNight then
		return
	end
	shownNight = share
	Lighting.Ambient = DAY.Ambient:Lerp(MOON, share)
	Lighting.OutdoorAmbient = DAY.OutdoorAmbient:Lerp(MOON_OUTDOOR, share)
	Lighting.ExposureCompensation = DAY.ExposureCompensation
		+ (NIGHT.ExposureCompensation - DAY.ExposureCompensation) * share
end

local islandLight: { [string]: any }? = nil
local islandAir: { [string]: any }? = nil

local function setLight(lobby: boolean)
	local air = Lighting:FindFirstChildOfClass("Atmosphere")
	if lobby and not islandLight then
		islandLight = swap(Lighting, LIGHT)
		islandAir = if air then swap(air, AIR) else nil
	elseif not lobby and islandLight then
		swap(Lighting, islandLight)
		if air and islandAir then
			swap(air, islandAir)
		end
		islandLight, islandAir = nil, nil
	end
end

local function addProp(model: Instance)
	if not model:IsA("Model") then
		return
	end
	local function number(name: string): number
		local value = model:GetAttribute(name)
		return if type(value) == "number" then value else 0
	end
	local prop: Prop = {
		home = model:GetPivot(), -- stays put: only the parts are moved
		parts = {},
		offsets = {},
		spin = Vector3.new(number("SpinX"), number("SpinY"), number("SpinZ")),
		bob = number("Bob"),
		bobSeconds = math.max(1, number("BobSeconds")),
		orbit = number("Orbit"),
	}
	local function addPart(part: Instance)
		if part:IsA("BasePart") and not table.find(prop.parts, part) then
			table.insert(prop.parts, part)
			prop.offsets[#prop.parts] = prop.home:ToObjectSpace(part.CFrame)
		end
	end
	for _, child in model:GetChildren() do
		addPart(child)
	end
	model.ChildAdded:Connect(addPart) -- parts may stream in later
	model.ChildRemoved:Connect(function(part: Instance)
		local index = table.find(prop.parts, part :: any)
		if index then
			table.remove(prop.parts, index)
			table.remove(prop.offsets, index)
		end
	end)
	props[model] = prop
end

local function step()
	local now = os.clock()
	local parts: { BasePart } = {}
	local frames: { CFrame } = {}
	for _, prop in props do
		local frame = prop.home
		if prop.orbit ~= 0 then
			frame = CFrame.new(CENTER)
				* CFrame.Angles(0, math.rad(prop.orbit * now), 0)
				* CFrame.new(-CENTER)
				* frame
		end
		if prop.bob ~= 0 then
			frame += Vector3.yAxis * math.sin(now * 2 * math.pi / prop.bobSeconds) * prop.bob
		end
		local spin = prop.spin * now
		frame *= CFrame.Angles(math.rad(spin.X), math.rad(spin.Y), math.rad(spin.Z))
		for index, part in prop.parts do
			table.insert(parts, part)
			frames[#frames + 1] = frame * prop.offsets[index]
		end
	end
	workspace:BulkMoveTo(parts, frames, Enum.BulkMoveMode.FireCFrameChanged)
end

-- One track after the other; a track that does not load is skipped.
local function runMusic()
	local tracks = GameConfig.Visual.LobbyMusic
	local volume = GameConfig.Visual.LobbyMusicVolume
	if #tracks == 0 or volume <= 0 then
		return
	end
	local output = Instance.new("AudioDeviceOutput")
	output.Name = "RAXMusicOutput"
	output.Parent = SoundService
	local player = Instance.new("AudioPlayer")
	player.Name = "RAXLobbyMusic"
	player.Volume = 0
	player.Parent = SoundService
	local wire = Instance.new("Wire")
	wire.SourceInstance = player
	wire.TargetInstance = output
	wire.Parent = output

	local index = 0
	while true do
		if not (here and musicOn) then
			if player.IsPlaying then
				TweenService:Create(player, FADE, { Volume = 0 }):Play()
				task.wait(FADE.Time)
				player:Stop()
			end
			task.wait(0.3)
			continue
		end
		if not player.IsPlaying then
			index = index % #tracks + 1
			player.Asset = tracks[index]
			player.TimePosition = 0
			local deadline = os.clock() + LOAD_SECONDS
			while not player.IsReady and os.clock() < deadline do
				task.wait(0.2)
			end
			if player.IsReady and here and musicOn then
				player.Volume = 0
				player:Play()
				TweenService:Create(player, FADE, { Volume = volume }):Play()
			end
		end
		task.wait(0.5)
	end
end

function LobbyAmbience.Start()
	for _, model in CollectionService:GetTagged("LobbyMotion") do
		addProp(model)
	end
	CollectionService:GetInstanceAddedSignal("LobbyMotion"):Connect(addProp)
	CollectionService:GetInstanceRemovedSignal("LobbyMotion"):Connect(function(model: Instance)
		props[model :: Model] = nil
	end)

	local toggle: TextButton
	toggle = UIKit.menuButton(
		Players.LocalPlayer:WaitForChild("PlayerGui"),
		Locale.get("menu.music"),
		"Music",
		function()
			musicOn = not musicOn
			local label = toggle:FindFirstChild("Label") :: TextLabel
			label.Text = Locale.get(if musicOn then "menu.music" else "menu.musicOff")
		end
	)

	RunService.RenderStepped:Connect(function()
		local camera = workspace.CurrentCamera
		local near = camera ~= nil and (camera.CFrame.Position - CENTER).Magnitude < NEAR
		if near ~= here then
			here = near
			setNight(0) -- the lobby starts from, and gives back, the daylight of the place
			setLight(near)
		end
		if near then
			step()
		else
			setNight(nightShare(Lighting.ClockTime))
		end
	end)
	task.spawn(runMusic)
end

return LobbyAmbience
