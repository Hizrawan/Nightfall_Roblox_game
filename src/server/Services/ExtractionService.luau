--!strict
-- ExtractionService (M13, GDD 13.1): one Flee terminal. Reports wins to VictoryService only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local ActionAnim = require(ServerScriptService.Systems.ActionAnim)
local Services = ServerScriptService.Services
local GroupService = require(Services.GroupService)
local InventoryService = require(Services.InventoryService)
local LootService = require(Services.LootService)
local SpawnService = require(Services.SpawnService)
local VictoryService = require(Services.VictoryService)

local CONFIG = GameConfig.Extraction

type Run = {
	mode: any,
	members: { [Player]: number }, -- player -> last time seen inside the zone
	spent: { [string]: number },
	endsAt: number,
}

local ExtractionService = {}

local open = false
local run: Run? = nil
local terminal: Part? = nil
local cooldownUntil = 0

local function now(): number
	return workspace:GetServerTimeNow()
end

local function broadcast(state: string, extra: { [string]: any }?, only: Player?)
	local payload: { [string]: any } = extra or {}
	payload.state = state
	payload.position = if terminal then terminal.Position else nil
	for _, player in Players:GetPlayers() do
		if not only or player == only then
			Remotes.get("ExtractionUpdate"):FireClient(player, payload)
		end
	end
end

local function inZone(player: Player): boolean
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if humanoid then humanoid.RootPart else nil
	if not humanoid or humanoid.Health <= 0 or not root or not terminal then
		return false
	end
	local offset = root.Position - terminal.Position
	return Vector2.new(offset.X, offset.Z).Magnitude <= CONFIG.ZoneRadius
end

local function alive(player: Player): boolean
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	return player.Parent == Players and humanoid ~= nil and humanoid.Health > 0
end

local function fail(current: Run)
	run = nil
	cooldownUntil = now() + CONFIG.Cooldown
	local items = {}
	for itemId, qty in current.spent do
		local dropped = math.floor(qty * CONFIG.FailDropFraction)
		if dropped > 0 then
			table.insert(items, { id = itemId, qty = dropped })
		end
	end
	if terminal then
		LootService.Drop(terminal.Position, items)
	end
	broadcast("Failed")
end

local function activate(activator: Player)
	if not open or not inZone(activator) then
		return
	end
	if run or now() < cooldownUntil then
		broadcast("Busy", nil, activator)
		return
	end
	local team = { activator }
	for _, player in Players:GetPlayers() do
		local relation = GroupService.GetRelation(activator, player)
		if (relation == "Team" or relation == "Alliance") and inZone(player) then
			table.insert(team, player)
		end
	end
	local mode = if #team >= CONFIG.Group.MinPlayers then CONFIG.Group else CONFIG.Solo
	local cost = mode.Cost :: { [string]: number }
	-- Components are pooled from everyone in the manifest. Nothing here yields.
	for itemId, needed in cost do
		local held = 0
		for _, player in team do
			held += InventoryService.CountItem(player, itemId)
		end
		if held < needed then
			broadcast("Missing", { cost = cost }, activator)
			return
		end
	end
	for itemId, needed in cost do
		local left = needed
		for _, player in team do
			local take = math.min(left, InventoryService.CountItem(player, itemId))
			if take > 0 and InventoryService.RemoveItem(player, itemId, take) then
				left -= take
			end
		end
	end
	local members: { [Player]: number } = {}
	for _, player in team do
		members[player] = now()
	end
	run = {
		mode = mode,
		members = members,
		spent = table.clone(cost),
		endsAt = now() + mode.Duration,
	}
	broadcast("Active", { endsAt = now() + mode.Duration })
	for _, player in team do
		ActionAnim.Player(player, "Extract")
	end
end

local function tick()
	local current = run
	if not current then
		return
	end
	local present: { Player } = {}
	local remaining = 0
	for player, seenAt in current.members do
		if inZone(player) then
			current.members[player] = now()
			table.insert(present, player)
			remaining += 1
		elseif alive(player) and now() - seenAt <= CONFIG.LeaveGraceSeconds then
			remaining += 1
		else
			current.members[player] = nil -- dead, gone or left the zone
		end
	end
	if remaining < current.mode.MinPlayers then
		fail(current)
	elseif now() >= current.endsAt then
		if #present < current.mode.MinPlayers then
			fail(current)
			return
		end
		run = nil
		local ids = {}
		for _, player in present do
			table.insert(ids, player.UserId)
			InventoryService.Clear(player)
			SpawnService.SendToLobby(player)
		end
		VictoryService.Record("Flee", ids)
		broadcast("Succeeded")
	end
end

local function buildTerminal()
	for _, zone in WorldConfig.Zones do
		if zone.Id ~= "ExtractionPoint" then
			continue
		end
		local x, z = zone.Center.X, zone.Center.Y
		local hit = workspace:Raycast(Vector3.new(x, 500, z), Vector3.new(0, -1000, 0))
		local part = Instance.new("Part")
		part.Name = "ExtractionTerminal"
		part.Anchored = true
		part.Size = Vector3.new(4, 6, 4)
		part.Position = Vector3.new(x, (if hit then hit.Position.Y else 10) + 3, z)
		part.Material = Enum.Material.Neon
		part.Color = zone.Color
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Flee"
		prompt.HoldDuration = 2
		prompt.RequiresLineOfSight = false
		prompt.Parent = part
		prompt.Triggered:Connect(activate)
		part.Parent = workspace
		terminal = part
	end
end

function ExtractionService.SetOpen(isOpen: boolean)
	open = isOpen
	if isOpen and not terminal then
		buildTerminal()
	end
end

function ExtractionService.Reset()
	run = nil
	cooldownUntil = 0
	if terminal then
		terminal:Destroy()
		terminal = nil
	end
	broadcast("Reset")
end

function ExtractionService.Start()
	while true do
		task.wait(1)
		local ok, err = pcall(tick)
		if not ok then
			warn("[ExtractionService] tick error: " .. tostring(err))
		end
	end
end

return ExtractionService
