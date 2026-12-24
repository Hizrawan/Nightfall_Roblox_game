--!strict
-- DownService (docs/DISTRICTS.md): 0 HP means DOWN, not dead. The character lies on the ground until a teammate (or
-- ally) revives it with a medkit, or the player uses Revive Now (Robux). Anybody may pick a downed player up and carry
-- them away for as long as they like, but only while the victim is in the server. A player who leaves is down too: a copy
-- of the character stays behind, nobody can pick it up, and one that was being carried stays on the shoulder until it
-- is put down, then it is gone. The player comes back lying at that spot, except a solo player who left in peace: they stand up again (`away`). When nobody of a team stands, a countdown runs and then the team loses.
--
-- How a character can be at 0 HP without dying: the humanoid state Dead is switched off (server here, client in DownUI),
-- so every existing "Health > 0" check in the other services already treats the player as out of action. If the
-- engine kills the character anyway (void), the respawned character is put down again at the same spot.
-- CombatService.PlayerKilled is the only way in; CombatService stays the owner of damage and kill credit.
-- It follows SessionService by its signals: the session cannot require it, because Shop (Revive Now) needs the session.

local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")
local MarketplaceService = game:GetService("MarketplaceService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local DistrictMath = require(ReplicatedStorage.Shared.DistrictMath)
local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local MatchAnimConfig = require(ReplicatedStorage.Shared.MatchAnimConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local Systems = ServerScriptService.Systems
local GroundProbe = require(Systems.GroundProbe)
local MoveSpeed = require(Systems.MoveSpeed)
local RateLimiter = require(Systems.RateLimiter)
local WorldText = require(Systems.WorldText)
local Services = ServerScriptService.Services
local CombatService = require(Services.CombatService)
local DistrictService = require(Services.DistrictService)
local GroupService = require(Services.GroupService)
local InventoryService = require(Services.InventoryService)
local MatchService = require(Services.MatchService)
local ProgressionService = require(Services.ProgressionService)
local SessionService = require(Services.SessionService)
local ShopService = require(Services.ShopService)
local SpawnService = require(Services.SpawnService)

local CONFIG = GameConfig.Down
local GROUP = "Carried" -- collision group that touches nothing

type Entry = {
	userId: number,
	name: string,
	groupId: string,
	cause: string,
	killerName: string?,
	position: Vector3,
	model: Model?, -- the character, or the body that stayed behind
	offline: boolean,
	away: number?, -- solo player who left in peace: the health to come back with
	carrier: Player?,
	weld: Weld?,
	track: AnimationTrack?,
	prompts: { ProximityPrompt },
}

local offset = CONFIG.CarryOffset
local CARRY_OFFSET = CFrame.new(offset.X, offset.Y, offset.Z)
	* CFrame.Angles(0, math.rad(offset.Yaw), 0)

local open = false
local entries: { [number]: Entry } = {}
local carrying: { [Player]: { entry: Entry, track: AnimationTrack? } } = {}
local wipedSince: { [string]: number } = {} -- groupId -> when its last member fell
local freeUsed: { [number]: number } = {} -- userId -> free revives used this session (kept when rejoining)
local limiter = RateLimiter.new(6, 4)

-- The character is already gone when PlayerRemoving fires, so a copy and the last position are kept ready.
local spares: { [Player]: { body: Model, frame: CFrame, health: number } } = {}

local DownService = {}

local function rootOf(model: Model?): BasePart?
	local root = if model then model:FindFirstChild("HumanoidRootPart") else nil
	return if root and root:IsA("BasePart") then root else nil
end

local function standing(player: Player): (Model?, BasePart?)
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if not entries[player.UserId] and humanoid and humanoid.Health > 0 then
		return character, rootOf(character)
	end
	return nil, nil
end

local function play(model: Model?, id: string): AnimationTrack?
	local humanoid = if model then model:FindFirstChildOfClass("Humanoid") else nil
	local animator = if humanoid then humanoid:FindFirstChildOfClass("Animator") else nil
	local assetId = MatchAnimConfig[id]
	if not animator or not assetId or assetId == "" then
		return nil
	end
	local animation = Instance.new("Animation")
	animation.AnimationId = assetId
	local ok, track = pcall(animator.LoadAnimation, animator, animation)
	if not ok then
		return nil
	end
	track.Priority = Enum.AnimationPriority.Action4
	track.Looped = id ~= "Grab"
	track:Play(0.2)
	return track
end

-- Who simulates the body: while carried the carrier, or the two clients pull it apart.
local function own(root: BasePart?, player: Player?)
	if root and root:IsDescendantOf(workspace) and root:CanSetNetworkOwnership() then
		root:SetNetworkOwner(player)
	end
end

local function setTrack(entry: Entry, id: string?)
	if entry.track then
		entry.track:Stop(0.15)
		entry.track:Destroy()
	end
	entry.track = if id then play(entry.model, id) else nil
end

-- Only a solo player has free revives (GameConfig.Down.SoloFreeRevives); a team has teammates with medkits.
local function hasFreeRevive(userId: number, group: Types.GroupData?): boolean
	return group ~= nil
		and group.kind == "Solo"
		and (freeUsed[userId] or 0) < CONFIG.SoloFreeRevives
end

-- How long this group may go on with nobody standing.
local function wipeSeconds(group: Types.GroupData): number
	for _, userId in group.members do
		local entry = entries[userId]
		if entry and entry.away then
			return CONFIG.SoloAwaySeconds
		end
	end
	return CONFIG.WipeSeconds
end

-- What each team member sees: who is down, and the countdown when nobody stands.
local function sendTeam(groupId: string)
	local group = GroupService.GetGroupById(groupId)
	if not group then
		return
	end
	local since = wipedSince[groupId]
	local down: { Types.DownMember } = {}
	for _, userId in group.members do
		local entry = entries[userId]
		if entry then
			table.insert(down, {
				userId = userId,
				name = entry.name,
				offline = entry.offline,
				carriedBy = if entry.carrier then entry.carrier.DisplayName else nil,
			})
		end
	end
	for _, player in GroupService.GetMemberPlayers(group) do
		local entry = entries[player.UserId]
		local progression = ProgressionService.Get(player)
		local payload: Types.DownPayload = {
			me = if entry then { cause = entry.cause, killerName = entry.killerName } else nil,
			members = down,
			losesAt = if since then since + wipeSeconds(group) else nil,
			solo = group.kind == "Solo",
			reviveNow = if hasFreeRevive(player.UserId, group)
				then "Free"
				elseif progression and progression.reviveTokens > 0 then "Token"
				elseif CONFIG.ReviveProductId ~= 0 then "Buy"
				else "Soon",
		}
		Remotes.get("DownUpdated"):FireClient(player, payload)
	end
end

local function setPhysics(entry: Entry, carried: boolean)
	local model = entry.model
	if not model then
		return
	end
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Massless = carried
			part.CollisionGroup = if carried then GROUP else "Default"
		end
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.PlatformStand = carried
		if not entry.offline then
			humanoid.EvaluateStateMachine = not carried
		end
	end
	local root = rootOf(model)
	if root and entry.offline then
		root.Anchored = not carried
	end
end

local function release(entry: Entry)
	local carrier = entry.carrier
	if not carrier then
		return
	end
	local state = carrying[carrier]
	carrying[carrier] = nil
	carrier:SetAttribute("Carrying", nil)
	MoveSpeed.SetModifier(carrier, "Carry", nil)
	if state and state.track then
		state.track:Stop(0.2)
	end
	entry.carrier = nil
	if entry.weld then
		entry.weld:Destroy()
		entry.weld = nil
	end
	-- Lay the player down in front of the carrier, never inside a wall or under the ground.
	local from = rootOf(carrier.Character)
	local at = if from then (from.CFrame * CFrame.new(0, 0, -3)).Position else entry.position
	local body = rootOf(entry.model)
	if body then
		body.RootPriority = 0
		own(body, Players:GetPlayerByUserId(entry.userId))
	end
	own(from, carrier)
	local ground = GroundProbe.CastOnStructures(at.X, at.Z, at.Y + 3)
		or GroundProbe.Cast(at.X, at.Z)
	if ground and math.abs(ground.Position.Y - at.Y) < 12 then
		at = ground.Position + Vector3.new(0, 3, 0)
	elseif from then
		at = from.Position
	end
	entry.position = at
	local model = entry.model
	if model and model.Parent then
		model:PivotTo(CFrame.new(at))
	end
	if entry.offline then
		-- The player left while being carried: put down = gone. The entry stays, with the place to come back to.
		setTrack(entry, nil)
		for _, prompt in entry.prompts do
			prompt:Destroy()
		end
		table.clear(entry.prompts)
		if model then
			model:Destroy()
		end
		entry.model = nil
		return
	end
	setPhysics(entry, false)
	setTrack(entry, "Down")
end

-- The medkit stands open beside the patient while a helper works.
local function showMedkit(entry: Entry): Model?
	local models = ServerStorage:FindFirstChild("ItemModels")
	local source = if models then models:FindFirstChild("MedKit") else nil
	local root = rootOf(entry.model)
	if not root or not source or not source:IsA("Model") then
		return nil
	end
	local spot = root.Position + root.CFrame.RightVector * Vector3.new(1, 0, 1) * 2.4
	local ground = GroundProbe.CastOnStructures(spot.X, spot.Z, root.Position.Y + 2)
		or GroundProbe.Cast(spot.X, spot.Z)
	local y = if ground then ground.Position.Y else root.Position.Y - 1
	local kit = source:Clone()
	for _, part in kit:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
		end
	end
	local frame, size = kit:GetBoundingBox()
	local lift = kit:GetPivot().Position.Y - (frame.Position.Y - size.Y / 2)
	kit:PivotTo(CFrame.new(spot.X, y + lift, spot.Z))
	kit.Parent = workspace:FindFirstChild("Runtime")
	return kit
end

local function makePrompt(entry: Entry, kind: "Revive" | "Carry", root: BasePart)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = kind
	WorldText.Prompt(prompt, "down.prompt." .. kind)
	prompt.ObjectText = entry.name
	prompt.HoldDuration = if kind == "Revive" then CONFIG.ReviveSeconds else CONFIG.CarrySeconds
	prompt.KeyboardKeyCode = if kind == "Revive" then Enum.KeyCode.E else Enum.KeyCode.T
	prompt.GamepadKeyCode = if kind == "Revive" then Enum.KeyCode.ButtonX else Enum.KeyCode.ButtonY
	prompt.UIOffset = Vector2.new(0, if kind == "Revive" then -40 else 34)
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
	prompt.MaxActivationDistance = CONFIG.PromptDistance
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("DownUserId", entry.userId)
	prompt:SetAttribute("DownGroupId", entry.groupId)
	prompt:SetAttribute("Offline", entry.offline)
	CollectionService:AddTag(prompt, "DownPrompt") -- DownUI hides the ones that are not for this player
	prompt.Parent = root
	prompt.Triggered:Connect(function(player: Player)
		if entries[entry.userId] ~= entry then
			return
		end
		if kind == "Revive" then
			DownService.TryRevive(player, entry.userId)
		else
			DownService.Carry(player, entry.userId)
		end
	end)
	if kind == "Revive" then
		-- The helper kneels for as long as the button is held.
		local tracks: { [Player]: AnimationTrack } = {}
		local kits: { [Player]: Model } = {}
		prompt.PromptButtonHoldBegan:Connect(function(player: Player)
			local track = if standing(player) then play(player.Character, "Revive") else nil
			if track then
				tracks[player] = track
			end
			local ready = standing(player)
				and InventoryService.CountItem(player, CONFIG.MedkitItemId) > 0
			local kit = if ready and not kits[player] then showMedkit(entry) else nil
			if kit then
				kits[player] = kit
				Debris:AddItem(kit, CONFIG.ReviveSeconds + 2) -- in case the prompt goes away first
			end
		end)
		prompt.PromptButtonHoldEnded:Connect(function(player: Player)
			local track = tracks[player]
			tracks[player] = nil
			if track then
				track:Stop(0.2)
			end
			local kit = kits[player]
			kits[player] = nil
			if kit then
				kit:Destroy()
			end
		end)
	end
	table.insert(entry.prompts, prompt)
end

local function attach(entry: Entry, model: Model)
	for _, prompt in entry.prompts do
		prompt:Destroy()
	end
	table.clear(entry.prompts)
	entry.model = model
	local root = rootOf(model)
	if root then
		makePrompt(entry, "Revive", root)
		if not entry.offline then
			makePrompt(entry, "Carry", root)
		end
	end
	model:SetAttribute("Downed", true)
	setTrack(entry, "Down")
end

-- Puts the current character of a downed player on the ground (first fall, respawn, reconnect).
local function layDown(player: Player, entry: Entry)
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if not character or not humanoid then
		return
	end
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	humanoid.Health = 0
	player:SetAttribute("Downed", true)
	MoveSpeed.SetModifier(player, "Down", 0.0001)
	attach(entry, character)
end

local function countStanding(group: Types.GroupData): number
	local count = 0
	for _, userId in group.members do
		if Players:GetPlayerByUserId(userId) and not entries[userId] then
			count += 1
		end
	end
	return count
end

local function forget(entry: Entry)
	release(entry)
	entries[entry.userId] = nil
	setTrack(entry, nil)
	for _, prompt in entry.prompts do
		prompt:Destroy()
	end
	table.clear(entry.prompts)
	if entry.model then
		entry.model:SetAttribute("Downed", nil)
	end
	if entry.offline and entry.model then
		entry.model:Destroy()
	end
	local player = Players:GetPlayerByUserId(entry.userId)
	if player then
		player:SetAttribute("Downed", nil)
		MoveSpeed.SetModifier(player, "Down", nil)
	end
end

local function add(player: Player, cause: string, killerName: string?): Entry?
	local group = GroupService.GetGroupOf(player)
	if not group then
		return nil
	end
	local root = rootOf(player.Character)
	local position = if root and root.Position.Y > CONFIG.VoidY
		then root.Position
		else (DistrictService.GetHome(group.id) or Vector3.zero) + Vector3.new(0, 4, 0)
	local entry: Entry = {
		userId = player.UserId,
		name = player.DisplayName,
		groupId = group.id,
		cause = cause,
		killerName = killerName,
		position = position,
		offline = false,
		prompts = {},
	}
	entries[player.UserId] = entry
	return entry
end

local function onDown(player: Player, killer: Player?, cause: string)
	if not open then
		return
	end
	local mine = carrying[player]
	if mine then
		local held = mine.entry
		release(held)
		sendTeam(held.groupId)
	end
	if entries[player.UserId] then
		return
	end
	local entry = add(player, cause, if killer then killer.DisplayName else nil)
	if entry then
		layDown(player, entry)
		sendTeam(entry.groupId)
	end
end

local function revive(entry: Entry)
	local player = Players:GetPlayerByUserId(entry.userId)
	forget(entry)
	if player then
		local character = player.Character
		local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		if humanoid then
			humanoid.Health = humanoid.MaxHealth * CONFIG.ReviveHealth
		end
		CombatService.ClearDown(player)
	end
	sendTeam(entry.groupId)
end

local function near(player: Player, entry: Entry): boolean
	local _, from = standing(player)
	local to = rootOf(entry.model)
	return from ~= nil
		and to ~= nil
		and (from.Position - to.Position).Magnitude <= CONFIG.PromptDistance + 5
end

-- A teammate or ally with a medkit. An offline player has to come back first, so no medkit is wasted.
function DownService.TryRevive(player: Player, targetId: number): boolean
	local entry = entries[targetId]
	local target = Players:GetPlayerByUserId(targetId)
	if not open or not entry or not target or entry.carrier or not near(player, entry) then
		return false
	end
	local relation = GroupService.GetRelation(player, target)
	if relation ~= "Team" and relation ~= "Alliance" then
		return false
	end
	if not InventoryService.RemoveItem(player, CONFIG.MedkitItemId, 1) then
		Remotes.get("DownNotice"):FireClient(player, "NoMedkit")
		return false
	end
	revive(entry)
	return true
end

-- `keep`: the victim just left while on this player's shoulder; nobody else may pick up a player who is gone.
function DownService.Carry(player: Player, targetId: number, keep: boolean?): boolean
	local entry = entries[targetId]
	if
		not open
		or not entry
		or entry.carrier
		or entry.offline and not keep
		or carrying[player]
		or player:GetAttribute("CarryingFlag") == true
		or not near(player, entry)
	then
		return false
	end
	local character = player.Character :: Model
	local shoulder = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
	local root = rootOf(entry.model)
	if not shoulder or not shoulder:IsA("BasePart") or not root then
		return false
	end
	entry.carrier = player
	setTrack(entry, "Carried")
	setPhysics(entry, true)
	root.Anchored = false
	root.RootPriority = -100
	-- A Weld with its own offset: a WeldConstraint takes over whatever position the client of the victim still reports.
	local weld = Instance.new("Weld")
	weld.C0 = CARRY_OFFSET
	weld.Part0 = shoulder
	weld.Part1 = root
	weld.Parent = root
	own(root, player)
	entry.weld = weld
	carrying[player] = { entry = entry, track = play(character, "Carry") }
	play(character, "Grab")
	player:SetAttribute("Carrying", entry.name)
	MoveSpeed.SetModifier(player, "Carry", CONFIG.CarrySpeed)
	sendTeam(entry.groupId)
	return true
end

-- Revive Now: the free one of a solo player first, else spends a token or opens the purchase.
local function reviveNow(player: Player)
	local entry = entries[player.UserId]
	if not open or not entry or not limiter:check(player) then
		return
	end
	if hasFreeRevive(player.UserId, GroupService.GetGroupById(entry.groupId)) then
		freeUsed[player.UserId] = (freeUsed[player.UserId] or 0) + 1
		revive(entry)
		return
	end
	local spent = ProgressionService.Mutate(player, function(data)
		if data.reviveTokens <= 0 then
			return false
		end
		data.reviveTokens -= 1
		return true
	end)
	if spent then
		revive(entry)
	elseif CONFIG.ReviveProductId ~= 0 then
		MarketplaceService:PromptProductPurchase(player, CONFIG.ReviveProductId)
	end
end

-- The purchase only adds a token, saved with its receipt, so it is never lost and never counted twice.
local function onReceipt(player: Player, receiptId: string): boolean
	local data = ProgressionService.Get(player)
	if not data then
		return false
	end
	if not data.reviveReceipts[receiptId] then
		local ok = ProgressionService.Mutate(player, function(copy)
			copy.reviveReceipts[receiptId] = os.time()
			copy.reviveTokens += 1
			return true
		end)
		if not ok then
			return false
		end
	end
	if not ProgressionService.Flush(player) then
		return false
	end
	task.defer(reviveNow, player)
	return true
end

local function keepSpare(player: Player, character: Model)
	character.Archivable = true
	local body = character:Clone()
	for _, item in body:GetDescendants() do
		if
			item:IsA("LuaSourceContainer")
			or item:IsA("ProximityPrompt")
			or item:IsA("BillboardGui")
		then
			item:Destroy()
		end
	end
	local old = spares[player]
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	spares[player] = {
		body = body,
		frame = character:GetPivot(),
		health = if humanoid then humanoid.Health else 0,
	}
	if old then
		old.body:Destroy()
	end
end

local function trackSpares()
	for player, spare in spares do
		local root = rootOf(player.Character)
		if root then
			spare.frame = root.CFrame
			local humanoid = (player.Character :: Model):FindFirstChildOfClass("Humanoid")
			spare.health = if humanoid then humanoid.Health else spare.health
		end
	end
end

-- Leaving the game = down. The copy of the character is what enemies can carry and what marks the place to come back to.
local function onLeaving(player: Player)
	limiter:clear(player)
	local mine = carrying[player]
	if mine then
		release(mine.entry)
		sendTeam(mine.entry.groupId)
	end
	if not open or not GroupService.GetGroupOf(player) then
		local unused = spares[player]
		spares[player] = nil
		if unused then
			unused.body:Destroy()
		end
		return
	end
	local spare = spares[player]
	spares[player] = nil
	local group = GroupService.GetGroupOf(player)
	local peaceful = group ~= nil
		and group.kind == "Solo"
		and not entries[player.UserId]
		and not CombatService.InCombat(player, CONFIG.AwayMonsterSeconds)
	local entry = entries[player.UserId] or add(player, "Left", nil)
	if not entry then
		return
	end
	if peaceful and spare and spare.health > 0 then
		entry.away = spare.health
	end
	local carrier = entry.carrier
	release(entry)
	entry.offline = true
	if spare then
		local body = spare.body
		local humanoid = body:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.EvaluateStateMachine = false
			humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
		end
		body.Name = player.DisplayName
		if spare.frame.Position.Y > CONFIG.VoidY then
			body:PivotTo(spare.frame)
			entry.position = spare.frame.Position
		else
			body:PivotTo(CFrame.new(entry.position))
		end
		body.Parent = workspace:FindFirstChild("Runtime")
		attach(entry, body)
		setPhysics(entry, false)
		if carrier then
			task.defer(DownService.Carry, carrier, entry.userId, true) -- stays on the shoulder until put down
		end
	end
	sendTeam(entry.groupId)
end

local function onCharacter(player: Player, character: Model)
	character:WaitForChild("HumanoidRootPart", 10)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not open or not humanoid or not humanoid:IsA("Humanoid") then
		return
	end
	if GroupService.GetGroupOf(player) then
		humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	end
	local entry = entries[player.UserId]
	if entry then
		if entry.offline then
			local root = rootOf(entry.model)
			entry.position = if root then root.Position else entry.position
			release(entry)
			if entry.model then
				entry.model:Destroy()
			end
			entry.offline = false
		end
		task.wait(0.5) -- SpawnService puts the character on the spot first
		if entries[player.UserId] ~= entry or player.Character ~= character then
			return
		end
		local health = entry.away
		if health then
			-- Back in time: up again, no revive used, with the health they left with.
			forget(entry)
			wipedSince[entry.groupId] = nil
			humanoid.Health = math.min(health, humanoid.MaxHealth)
			CombatService.ClearDown(player)
			sendTeam(entry.groupId)
		else
			layDown(player, entry)
			sendTeam(entry.groupId)
		end
	end
end

local function tick()
	if not open then
		return
	end
	local now = workspace:GetServerTimeNow()
	local groups = table.clone(GroupService.GetGroups())
	for groupId, group in groups do
		local before = wipedSince[groupId]
		local seconds = wipeSeconds(group)
		local deadline = DistrictMath.WipeDeadline(countStanding(group), before, now, seconds)
		if not deadline then
			wipedSince[groupId] = nil
		else
			wipedSince[groupId] = deadline - seconds
			if now >= deadline then
				MatchService.Defeat(group, "Wiped")
				continue
			end
		end
		if (before ~= nil) ~= (deadline ~= nil) then
			sendTeam(groupId)
		end
	end
	for player, state in carrying do
		if not standing(player) then
			release(state.entry)
			sendTeam(state.entry.groupId)
		else
			local root = rootOf(state.entry.model)
			if root then
				state.entry.position = root.Position
			end
		end
	end
end

function DownService.IsDown(player: Player): boolean
	return entries[player.UserId] ~= nil
end

-- Where a downed player lies, also the body of one who left the game.
function DownService.Locate(userId: number): Vector3?
	local entry = entries[userId]
	if not entry then
		return nil
	end
	local root = rootOf(entry.model)
	return if root then root.Position else entry.position
end

local function setOpen(isOpen: boolean)
	open = isOpen
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
		if humanoid and GroupService.GetGroupOf(player) then
			humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, not isOpen)
		end
	end
	if not isOpen then
		DownService.Reset()
	end
end

function DownService.Reset()
	open = false
	for _, entry in table.clone(entries) do
		forget(entry)
	end
	table.clear(entries)
	table.clear(carrying)
	table.clear(wipedSince)
	table.clear(freeUsed)
end

function DownService.Start()
	if not PhysicsService:IsCollisionGroupRegistered(GROUP) then
		PhysicsService:RegisterCollisionGroup(GROUP)
	end
	for _, info in PhysicsService:GetRegisteredCollisionGroups() do
		PhysicsService:CollisionGroupSetCollidable(GROUP, info.name, false)
	end

	SpawnService.SetRespawnResolver(function(player: Player): Vector3?
		local entry = entries[player.UserId]
		return if entry then entry.position else CombatService.PickBaseSpot(player)
	end)
	SessionService.StateChanged:Connect(function(state: string)
		setOpen(state == "InSession")
	end)
	CombatService.PlayerKilled:Connect(onDown)
	MatchService.Defeating:Connect(function(group: Types.GroupData)
		wipedSince[group.id] = nil
		for _, userId in group.members do
			local entry = entries[userId]
			if entry then
				forget(entry)
			end
			local player = Players:GetPlayerByUserId(userId)
			local state = if player then carrying[player] else nil
			if state then
				release(state.entry)
			end
		end
		for _, player in GroupService.GetMemberPlayers(group) do
			Remotes.get("DownUpdated")
				:FireClient(player, { members = {}, reviveNow = "Soon" } :: Types.DownPayload)
		end
	end)
	Remotes.get("ReviveNow").OnServerEvent:Connect(reviveNow)
	Remotes.get("CarryDrop").OnServerEvent:Connect(function(player: Player)
		local state = carrying[player]
		if state and limiter:check(player) then
			release(state.entry)
			sendTeam(state.entry.groupId)
		end
	end)
	if CONFIG.ReviveProductId ~= 0 then
		ShopService.RegisterProductHandler(CONFIG.ReviveProductId, onReceipt)
	end

	local function watch(player: Player)
		player.CharacterAdded:Connect(function(character: Model)
			onCharacter(player, character)
		end)
		player.CharacterAppearanceLoaded:Connect(function(character: Model)
			keepSpare(player, character)
		end)
		if player.Character then
			keepSpare(player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	Players.PlayerRemoving:Connect(onLeaving)

	RunService.Heartbeat:Connect(trackSpares)

	while true do
		task.wait(1)
		local ok, err = pcall(tick)
		if not ok then
			warn("[DownService] tick error: " .. tostring(err))
		end
	end
end

return DownService
