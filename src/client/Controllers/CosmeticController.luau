--!strict
-- CosmeticController (L7): keeps the player's own cosmetics snapshot (owned items + loadout) pushed by the server
-- through `CosmeticsUpdated`, sends loadout / emote requests, and plays the emotes the server announces
-- (`EmotePlayed`) on the right character. Display only: the server decides ownership, slots and when an
-- edit is allowed. Other UI (LockerUI, EmoteBar) reads it through `Get()` / `Changed` / UIState "cosmetics".

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CosmeticConfig = require(ReplicatedStorage.Shared.CosmeticConfig)
local CosmeticData = require(ReplicatedStorage.Shared.CosmeticData)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local UIState = require(script.Parent.UIState)

local CosmeticController = {}

-- Fires (payload: CosmeticData.Payload) on every snapshot.
CosmeticController.Changed = Signal.new()
-- Fires (result: { ok: boolean, reason: string?, slot: string }) with the server's answer to a LoadoutSet.
CosmeticController.Result = Signal.new()

local state: CosmeticData.Payload? = nil
local loadoutRemote: RemoteEvent
local emotePlayRemote: RemoteEvent

-- nil until the first snapshot; `available = false` means the cosmetics could not be loaded this visit.
function CosmeticController.Get(): CosmeticData.Payload?
	return state
end

-- True when the item can be used (Starter items count). Display hint only; the server re-checks.
function CosmeticController.Owns(itemId: string): boolean
	local current = state
	if not current or not current.available or not current.cosmetics then
		return false
	end
	return CosmeticData.Owns(
		current.cosmetics,
		itemId,
		(CosmeticConfig :: any) :: CosmeticData.Catalog
	)
end

-- slot: "Skin" | "Nametag" | "Effect" | "Emote"; itemId nil clears; index only for Emote.
function CosmeticController.SetLoadout(slot: string, itemId: string?, index: number?)
	loadoutRemote:FireServer(slot, itemId, index)
end

function CosmeticController.PlayEmote(index: number)
	emotePlayRemote:FireServer(index)
end

-- One running emote track per character; a new emote replaces it.
local running: { [Model]: AnimationTrack } = setmetatable({}, { __mode = "k" }) :: any
local animations: { [string]: Animation } = {}

local function animationFor(emoteId: string, assetId: string): Animation
	local animation = animations[emoteId]
	if not animation then
		animation = Instance.new("Animation")
		animation.AnimationId = assetId
		animations[emoteId] = animation
	end
	return animation
end

local function playEmote(userId: number, emoteId: string)
	local item = CosmeticConfig.ById[emoteId]
	if not item or item.Category ~= "Emote" or not item.AnimationId or item.AnimationId == "" then
		return
	end
	local player = Players:GetPlayerByUserId(userId)
	local character = if player then player.Character else nil
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local animator = if humanoid then humanoid:FindFirstChildOfClass("Animator") else nil
	if not character or not humanoid or not animator then
		return
	end
	local previous = running[character]
	if previous then
		previous:Stop(0.1)
	end
	local ok, track = pcall(function()
		return animator:LoadAnimation(animationFor(emoteId, item.AnimationId))
	end)
	if not ok then
		return
	end
	local loaded = track :: AnimationTrack
	loaded.Priority = Enum.AnimationPriority.Action
	loaded.Looped = false
	running[character] = loaded
	loaded:Play(0.2)
	if player == Players.LocalPlayer then
		-- Walking away ends your own emote.
		local connection: RBXScriptConnection? = nil
		connection = humanoid:GetPropertyChangedSignal("MoveDirection"):Connect(function()
			if humanoid.MoveDirection.Magnitude > 0.1 then
				loaded:Stop(0.2)
			end
		end)
		loaded.Stopped:Once(function()
			if connection then
				connection:Disconnect()
			end
		end)
	end
end

function CosmeticController.Start()
	local updatedRemote = Remotes.get("CosmeticsUpdated")
	local requestRemote = Remotes.get("RequestCosmetics")
	loadoutRemote = Remotes.get("LoadoutSet")
	emotePlayRemote = Remotes.get("EmotePlay")

	updatedRemote.OnClientEvent:Connect(function(payload: CosmeticData.Payload)
		state = payload
		UIState.set("cosmetics", payload)
		CosmeticController.Changed:Fire(payload)
	end)
	Remotes.get("LoadoutResult").OnClientEvent:Connect(function(result: any)
		if type(result) == "table" then
			CosmeticController.Result:Fire(result)
		end
	end)
	Remotes.get("EmotePlayed").OnClientEvent:Connect(function(userId: any, emoteId: any)
		if type(userId) == "number" and type(emoteId) == "string" then
			playEmote(userId, emoteId)
		end
	end)

	requestRemote:FireServer()
end

return CosmeticController
