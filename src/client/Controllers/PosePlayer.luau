--!strict
-- PosePlayer: plays baked joint transforms on a character by writing the joints (Motor6D or AnimationConstraint)
-- right after the Animator did, so no uploaded animation is needed and it works the same in Studio and in the
-- published game. Local only: every client plays the clip for every character it sees.

local RunService = game:GetService("RunService")

export type Bake = {
	frames: { { [string]: CFrame } }, -- part name -> joint transform, evenly spaced over `duration`
	parts: { [string]: boolean }, -- every part that moves anywhere in the clip
	duration: number,
}

export type Track = {
	IsPlaying: boolean,
	Speed: number,
	AdjustSpeed: (self: Track, speed: number) -> (),
	Stop: (self: Track, fade: number?) -> (),
	character: Model,
	bake: Bake,
	joints: { [string]: any },
	looped: boolean,
	time: number,
	weight: number,
	rate: number, -- weight per second, negative while fading out
}

local tracks: { Track } = {} -- oldest first: a new clip is laid over the one that fades out

local PosePlayer = {}

local function adjustSpeed(self: Track, speed: number)
	self.Speed = speed
end

local function stop(self: Track, fade: number?)
	self.IsPlaying = false
	self.rate = -1 / math.max(fade or 0.1, 0.01)
end

-- The joint that moves each part of the clip.
local function jointsOf(character: Model, parts: { [string]: boolean }): { [string]: any }
	local joints: { [string]: any } = {}
	for _, item in character:GetDescendants() do
		local part: Instance? = nil
		if item:IsA("Motor6D") then
			part = item.Part1
		elseif item:IsA("AnimationConstraint") then
			local attachment = item.Attachment1
			part = if attachment then attachment.Parent else nil
		end
		if part and part.Parent == character and parts[part.Name] then
			joints[part.Name] = item
		end
	end
	return joints
end

function PosePlayer.Play(character: Model, bake: Bake, looped: boolean, fade: number): Track
	local track: Track = {
		IsPlaying = true,
		Speed = 1,
		AdjustSpeed = adjustSpeed,
		Stop = stop,
		character = character,
		bake = bake,
		joints = jointsOf(character, bake.parts),
		looped = looped,
		time = 0,
		weight = 0,
		rate = 1 / math.max(fade, 0.01),
	}
	table.insert(tracks, track)
	return track
end

local function step(track: Track, dt: number)
	local bake = track.bake
	track.time += dt * track.Speed
	if track.looped then
		track.time %= bake.duration
	else
		track.time = math.min(track.time, bake.duration)
	end
	track.weight = math.clamp(track.weight + track.rate * dt, 0, 1)
	local at = track.time / bake.duration * (#bake.frames - 1)
	local index = math.min(math.floor(at), #bake.frames - 2)
	local from, to = bake.frames[index + 1], bake.frames[index + 2]
	for part, joint in track.joints do
		local a = from[part] or CFrame.identity
		local b = to[part] or CFrame.identity
		joint.Transform = joint.Transform:Lerp(a:Lerp(b, at - index), track.weight)
	end
end

-- PreSimulation runs after the Animator wrote its pose for this frame and before the rig is moved.
RunService.PreSimulation:Connect(function(dt: number)
	for index = #tracks, 1, -1 do
		local track = tracks[index]
		local gone = track.character.Parent == nil
		if gone or (track.rate < 0 and track.weight <= 0) then
			table.remove(tracks, index)
			if not gone then
				for _, joint in track.joints do
					joint.Transform = CFrame.identity -- the Animator writes it again on the next frame
				end
			end
		end
	end
	for _, track in tracks do
		step(track, dt)
	end
end)

return PosePlayer
