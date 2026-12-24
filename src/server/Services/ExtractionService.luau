--!strict
-- ExtractionService (docs/DISTRICTS.md): the way to win. Once ONE team is left it may build a boat at the dock
-- (GameConfig.Extraction.Cost, pooled from the members who stand there), and sail away whenever it likes. There is no
-- rush: the team can stay for as many days as it wants, the days are what the leaderboard counts.
-- Steps: Locked (more teams alive) -> Ready (pay) -> Building (BuildSeconds) -> Built (sail) -> Sailing -> victory "Flee".

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")
local TweenService = game:GetService("TweenService")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local WorldConfig = require(ReplicatedStorage.Shared.WorldConfig)
local ActionAnim = require(ServerScriptService.Systems.ActionAnim)
local WorldText = require(ServerScriptService.Systems.WorldText)
local MatchMode = require(ServerScriptService.Systems.MatchMode)
local Services = ServerScriptService.Services
local GroupService = require(Services.GroupService)
local InventoryService = require(Services.InventoryService)
local MatchService = require(Services.MatchService)
local PhaseService = require(Services.PhaseService)
local SpawnService = require(Services.SpawnService)
local VictoryService = require(Services.VictoryService)

local CONFIG = GameConfig.Extraction
local COST: { [string]: number } = CONFIG.Cost
local POST = Vector3.new(CONFIG.PostPosition[1], CONFIG.PostPosition[2], CONFIG.PostPosition[3])
local BOAT = Vector3.new(CONFIG.BoatPosition[1], CONFIG.BoatPosition[2], CONFIG.BoatPosition[3])

type Step = "Idle" | "Building" | "Built" | "Sailing"

local ExtractionService = {}

local open = false
local step: Step = "Idle"
local builtAt = 0
local folder: Folder? = nil
local post: BasePart? = nil
local prompt: ProximityPrompt? = nil
local boat: Model? = nil
local token = 0

local function now(): number
	return workspace:GetServerTimeNow()
end

local function send(state: string, extra: { [string]: any }?, only: Player?)
	local payload: Types.BoatPayload = {
		state = state,
		position = if post then post.Position else nil,
		cost = COST,
		endsAt = if step == "Building" then builtAt else nil,
	}
	for key, value in extra or {} do
		(payload :: any)[key] = value
	end
	local remote = Remotes.get("ExtractionUpdate")
	if only then
		remote:FireClient(only, payload)
	else
		remote:FireAllClients(payload)
	end
end

local function atDock(player: Player): boolean
	local character = player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") or not post then
		return false
	end
	local offset = root.Position - post.Position
	return Vector2.new(offset.X, offset.Z).Magnitude <= CONFIG.ZoneRadius
end

local function template(name: string): Model?
	local store = ServerStorage:FindFirstChild("PropModels")
	local found = if store then store:FindFirstChild(name) else nil
	return if found and found:IsA("Model") then found:Clone() else nil
end

-- The boat lies in the water at the end of the dock, bow to the open sea (+Z).
local function placeBoat(alpha: number)
	local old = boat
	if old then
		old:Destroy()
	end
	local model = template("Boat")
	if not model then
		local created = Instance.new("Model")
		local hull = Instance.new("Part")
		hull.Size = Vector3.new(12, 4, 26)
		hull.Material = Enum.Material.Wood
		hull.Color = Color3.fromRGB(143, 98, 58)
		hull.Parent = created
		created.PrimaryPart = hull
		model = created
	end
	local made = model :: Model
	made.Name = "Boat"
	for _, part in made:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanTouch = false
			part.Transparency = math.max(part.Transparency, alpha)
			part.CanCollide = alpha == 0 and part.CanCollide
		end
	end
	made:PivotTo(CFrame.new(BOAT))
	made.Parent = folder
	boat = made
end

local function setPrompt(key: string)
	if prompt then
		WorldText.Prompt(prompt, "boat.prompt." .. key, "boat.name")
		prompt.Enabled = step ~= "Building" and step ~= "Sailing"
	end
end

local function build(player: Player)
	local group = GroupService.GetGroupOf(player) :: Types.GroupData
	local team: { Player } = {}
	for _, member in GroupService.GetMemberPlayers(group) do
		if atDock(member) then
			table.insert(team, member)
		end
	end
	-- Nothing here yields between the check and the payment.
	for itemId, needed in COST do
		local held = 0
		for _, member in team do
			held += InventoryService.CountItem(member, itemId)
		end
		if held < needed then
			send("Missing", nil, player)
			return
		end
	end
	for itemId, needed in COST do
		local left = needed
		for _, member in team do
			local take = math.min(left, InventoryService.CountItem(member, itemId))
			if take > 0 and InventoryService.RemoveItem(member, itemId, take) then
				left -= take
			end
		end
	end
	step = "Building"
	builtAt = now() + CONFIG.BuildSeconds
	setPrompt("Build")
	placeBoat(0.65)
	send("Building")
	for _, member in team do
		ActionAnim.Player(member, "Build")
	end
	local mine = token
	task.delay(CONFIG.BuildSeconds, function()
		if mine == token and open then
			step = "Built"
			placeBoat(0)
			setPrompt("Sail")
			send("Built")
		end
	end)
end

local function sail(player: Player)
	local group = GroupService.GetGroupOf(player)
	local model = boat
	if not group or not model then
		return
	end
	step = "Sailing"
	setPrompt("Sail")
	send("Sailing")
	local members = GroupService.GetMemberPlayers(group)
	local seat = 0
	for _, member in members do
		local character = member.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		if character and root and root:IsA("BasePart") then
			-- On deck and held there while the boat leaves.
			seat += 1
			local spot = CFrame.new(((seat % 2) * 2 - 1) * 2.2, CONFIG.DeckHeight, -7 + seat * 3.5)
			character:PivotTo(model:GetPivot() * spot * CFrame.Angles(0, math.pi, 0))
			root.Anchored = true
		end
	end
	local value = Instance.new("CFrameValue")
	value.Value = model:GetPivot()
	local start = value.Value
	value.Changed:Connect(function(frame: CFrame)
		local delta = frame * model:GetPivot():Inverse()
		model:PivotTo(frame)
		for _, member in members do
			local character = member.Character
			if character then
				character:PivotTo(delta * character:GetPivot())
			end
		end
	end)
	local tween = TweenService:Create(
		value,
		TweenInfo.new(CONFIG.SailSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
		{ Value = start * CFrame.new(0, 0, CONFIG.SailDistance) }
	)
	tween:Play()
	tween.Completed:Wait()
	value:Destroy()
	if not open then
		return
	end
	local ids: { number } = {}
	for _, member in GroupService.GetMemberPlayers(group) do
		table.insert(ids, member.UserId)
	end
	VictoryService.Record("Flee", ids, { winnerName = group.name })
	for _, member in GroupService.GetMemberPlayers(group) do
		InventoryService.Clear(member)
		SpawnService.SendToLobby(member)
	end
	send("Escaped")
end

-- Solo Mode: nights that still have to pass before the boat can be built.
local function nightsLeft(): number
	if not MatchMode.IsSolo() then
		return 0
	end
	local phase = PhaseService.GetPhase()
	return math.max(0, GameConfig.SoloMode.BoatAfterNights + 1 - (if phase then phase.day else 1))
end

local function use(player: Player)
	if not open or not atDock(player) then
		return
	end
	if not MatchService.IsLast(player) then
		send("Locked", { teams = MatchService.CountTeams() }, player)
	elseif nightsLeft() > 0 then
		send("TooEarly", { nights = nightsLeft() }, player)
	elseif step == "Idle" then
		build(player)
	elseif step == "Built" then
		sail(player)
	end
end

local function buildPost()
	local zone = WorldConfig.GetZone("Dock")
	if not zone then
		return
	end
	local created = Instance.new("Folder")
	created.Name = "Boat"
	created.Parent = workspace:FindFirstChild("Runtime")
	folder = created
	local part = Instance.new("Part")
	part.Name = "BoatPost"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.Transparency = 1
	part.Size = Vector3.new(3, 5, 3)
	part.Position = POST
	local newPrompt = Instance.new("ProximityPrompt")
	newPrompt.HoldDuration = 1.5
	newPrompt.MaxActivationDistance = 14
	newPrompt.RequiresLineOfSight = false
	newPrompt.Parent = part
	newPrompt.Triggered:Connect(function(player: Player)
		local ok, err = pcall(use, player)
		if not ok then
			warn(`[ExtractionService] boat request failed: {err}`)
		end
	end)
	part.Parent = created
	post = part
	prompt = newPrompt
	setPrompt("Build")
end

function ExtractionService.SetOpen(isOpen: boolean)
	open = isOpen
	if isOpen and not post then
		buildPost()
	end
end

function ExtractionService.Reset()
	token += 1
	step = "Idle"
	if folder then
		folder:Destroy()
	end
	folder, post, prompt, boat = nil, nil, nil, nil
	send("Reset")
end

function ExtractionService.Start()
	Players.PlayerAdded:Connect(function(player: Player)
		task.delay(4, function()
			if open and step ~= "Idle" then
				send(step, nil, player)
			end
		end)
	end)
end

return ExtractionService
