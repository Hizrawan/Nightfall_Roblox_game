--!strict
-- WorldSound: one-shot 3D sound effects on the client (AudioPlayer -> AudioEmitter -> AudioListener on the
-- camera -> AudioDeviceOutput). Not a controller, like UIKit: other controllers call Play.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local SoundConfig = require(ReplicatedStorage.Shared.SoundConfig)

local WorldSound = {}

local MAX_PLAYING = 12
local NO_SOUND = "rbxassetid://0" -- an entry of SoundConfig that has not been uploaded yet

local RETRY_SECONDS = 10
local SAME_GAP = 0.06 -- seconds between two plays of one sound: a crowd hitting at once is not one loud bang
local NEAR = { [0] = 1, [12] = 0.9, [45] = 0.35, [90] = 0 } -- studs -> loudness
local FAR = { [0] = 1, [60] = 0.8, [180] = 0.3, [350] = 0 }
local NEAR_RANGE, FAR_RANGE = 90, 350

local playing = 0
local ready = false
local loaded: { [string]: boolean } = {} -- assets that really arrived
local wanted: { [string]: boolean } = {}
local lastPlayed: { [SoundConfig.Sound]: number } = {}
local output: AudioDeviceOutput
local rng = Random.new()

local function wire(from: Instance, to: Instance)
	local link = Instance.new("Wire")
	link.SourceInstance = from
	link.TargetInstance = to
	link.Parent = to
end

local function setup()
	ready = true
	output = Instance.new("AudioDeviceOutput")
	output.Name = "RAXWorldOutput"
	output.Parent = SoundService
	local listener = Instance.new("AudioListener")
	listener.Name = "RAXWorldListener"
	listener.AudioInteractionGroup = "RAXWorld"
	listener.Parent = workspace.CurrentCamera
	wire(listener, output)
	-- The engine may replace the camera; the listener follows it.
	workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		listener.Parent = workspace.CurrentCamera
	end)
end

-- Downloads the sounds ahead of time and tries again while the connection is down, so a lost connection
-- costs some silence instead of an error for every hit.
function WorldSound.Preload(assets: { [string]: string })
	local holder = Instance.new("Folder")
	holder.Name = "RAXSoundCache"
	holder.Parent = SoundService
	for _, asset in assets do
		if wanted[asset] or asset == NO_SOUND then
			continue
		end
		wanted[asset] = true
		task.spawn(function()
			while true do
				local probe = Instance.new("AudioPlayer")
				probe.Asset = asset
				probe.Parent = holder
				local deadline = os.clock() + RETRY_SECONDS
				while not probe.IsReady and os.clock() < deadline do
					task.wait(0.25)
				end
				if probe.IsReady then
					loaded[asset] = true -- the probe stays: it keeps the sound in memory
					return
				end
				probe:Destroy()
				task.wait(RETRY_SECONDS)
			end
		end)
	end
end

function WorldSound.Play(asset: string, position: Vector3, volume: number, speed: number?)
	if playing >= MAX_PLAYING or (wanted[asset] and not loaded[asset]) then
		return
	end
	if not ready then
		setup()
	end
	playing += 1
	local holder = Instance.new("Attachment")
	holder.Name = "RAXSound"
	holder.Parent = workspace.Terrain
	holder.WorldPosition = position
	local emitter = Instance.new("AudioEmitter")
	emitter.AudioInteractionGroup = "RAXWorld"
	emitter:SetDistanceAttenuation({ [0] = 1, [12] = 0.9, [45] = 0.35, [90] = 0 })
	emitter.Parent = holder
	local player = Instance.new("AudioPlayer")
	player.Asset = asset
	player.Volume = volume
	player.PlaybackSpeed = speed or 1
	player.Parent = holder
	wire(player, emitter)
	player:Play()
	task.delay(5, function()
		playing -= 1
		holder:Destroy()
	end)
end

-- Plays an entry of SoundConfig. No position = heard everywhere at the same loudness (raid, boss arrival). Sounds out of
-- earshot are not created at all, so fights elsewhere on the island never use up the places of the near ones.
function WorldSound.PlaySpec(spec: SoundConfig.Sound, position: Vector3?)
	local camera = workspace.CurrentCamera
	local now = os.clock()
	local important = spec.Far or not position
	if
		spec.Asset == NO_SOUND
		or (wanted[spec.Asset] and not loaded[spec.Asset])
		or (not important and playing >= MAX_PLAYING)
		or now - (lastPlayed[spec] or 0) < SAME_GAP
	then
		return
	end
	if position and camera then
		local range = if spec.Far then FAR_RANGE else NEAR_RANGE
		if (camera.CFrame.Position - position).Magnitude > range then
			return
		end
	end
	if not ready then
		setup()
	end
	lastPlayed[spec] = now
	playing += 1
	local holder = Instance.new("Attachment")
	holder.Name = "RAXSound"
	holder.Parent = workspace.Terrain
	local player = Instance.new("AudioPlayer")
	player.Asset = spec.Asset
	player.Volume = spec.Volume
	player.PlaybackSpeed = (spec.Speed or 1) * rng:NextNumber(0.94, 1.06)
	player.TimePosition = spec.Start or 0
	player.Parent = holder
	if position then
		holder.WorldPosition = position
		local emitter = Instance.new("AudioEmitter")
		emitter.AudioInteractionGroup = "RAXWorld"
		emitter:SetDistanceAttenuation(if spec.Far then FAR else NEAR)
		emitter.Parent = holder
		wire(player, emitter)
	else
		wire(player, output)
	end
	local done = false
	local function finish()
		if not done then
			done = true
			playing -= 1
			holder:Destroy()
		end
	end
	player.Ended:Connect(finish)
	task.delay(10, finish)
	player:Play()
end

return WorldSound
