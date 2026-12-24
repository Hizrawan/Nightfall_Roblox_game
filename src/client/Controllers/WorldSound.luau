--!strict
-- WorldSound: one-shot 3D sound effects on the client (AudioPlayer -> AudioEmitter -> AudioListener on the
-- camera -> AudioDeviceOutput). Not a controller, like UIKit: other controllers call Play.

local SoundService = game:GetService("SoundService")

local WorldSound = {}

local MAX_PLAYING = 12

local RETRY_SECONDS = 10

local playing = 0
local ready = false
local loaded: { [string]: boolean } = {} -- assets that really arrived
local wanted: { [string]: boolean } = {}

local function wire(from: Instance, to: Instance)
	local link = Instance.new("Wire")
	link.SourceInstance = from
	link.TargetInstance = to
	link.Parent = to
end

local function setup()
	ready = true
	local output = Instance.new("AudioDeviceOutput")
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
		if wanted[asset] then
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

return WorldSound
