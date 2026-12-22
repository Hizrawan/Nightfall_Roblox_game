#!/usr/bin/env python3
"""Patch file proyek Rojo RAX: tombol E sekali tap + perbaikan busur.
Jalankan di folder proyek (yang ada default.project.json):  python3 patch_rax.py
Semua file dicek dulu; kalau ada satu saja yang tidak cocok, tidak ada yang diubah."""
import pathlib, re, sys

def find(name, root):
    hits = [p for p in root.rglob("*") if p.is_file()
            and re.fullmatch(name + r"(\.client|\.server)?\.luau?", p.name)
            and not any(("Backup" in s) or s in ("Packages", "node_modules") for s in p.parts)]
    if len(hits) != 1:
        sys.exit(f"GAGAL: {name} ditemukan {len(hits)} file: {[str(h) for h in hits]}")
    return hits[0]

def rep(src, old, new, label):
    if old not in src:
        sys.exit(f"GAGAL: bagian tidak ditemukan di {label}:\n{old}")
    return src.replace(old, new, 1)

def resource(s):
    f = "ResourceService"
    s = rep(s, "local function gatherAttempt(player: Player, aim: unknown)",
            "local function gatherAttempt(player: Player, aim: unknown, chosen: Model?)", f)
    s = rep(s, "\tlocal model, nodeState = findTargetNode(root, aim)\n\tif not model or not nodeState then",
"""	-- A ProximityPrompt names its node, so no aim cone: only reach and depletion are checked.
	local model: Model? = nil
	local nodeState: NodeState? = nil
	if chosen then
		local state = nodes[chosen]
		if state and chosen.Parent and chosen:GetAttribute("Depleted") ~= true then
			local offset = chosen:GetBoundingBox().Position - root.Position
			local flat = Vector3.new(offset.X, 0, offset.Z).Magnitude
			if
				flat <= config.MaxGatherDistance + 3
				and math.abs(chosen:GetPivot().Position.Y - root.Position.Y) <= config.MaxGatherHeight
			then
				model, nodeState = chosen, state
			end
		end
	else
		model, nodeState = findTargetNode(root, aim)
	end
	if not model or not nodeState then""", f)
    s = rep(s, "local ok, tier, heldItemId = nodeTool(player, spec)\n\tif not ok then\n\t\treturn\n\tend\n\tlocal tierSpec",
"""local ok, tier, heldItemId = true, 0, nil :: string?
	if not chosen then
		ok, tier, heldItemId = nodeTool(player, spec)
	elseif spec.ToolClass then
		-- One tap: owning a good enough tool is enough, it does not have to be in hand.
		local best = InventoryService.GetBestToolTier(player, spec.ToolClass)
		if best == nil or best < spec.MinTier then
			sendFailure(player, spec.NodeType, "Need" .. spec.ToolClass)
			return
		end
		tier = best
	end
	if not ok then
		return
	end
	local tierSpec""", f)
    s = rep(s, "\tapplyNodeHit(player, model, nodeState, point, tierSpec)\nend",
"""	if not chosen then
		applyNodeHit(player, model, nodeState, point, tierSpec)
		return
	end
	-- Prompt gather takes the whole node at once (stops early when the bag is full).
	for _ = 1, 20 do
		if applyNodeHit(player, model, nodeState, point, tierSpec) <= 0 then
			break
		end
		if model:GetAttribute("Depleted") == true then
			break
		end
	end
end""", f)
    s = rep(s, "local model, _anchor = buildModel", "local model, anchor = buildModel", f)
    s = rep(s, "\tCollectionService:AddTag(model, TAG)\n\tmodel.Parent = getFolder()",
"""	-- Trees and rocks are hit with the held tool. Every other node is gathered with a prompt:
	-- E on keyboard, X on gamepad, the on-screen prompt button on touch.
	if not PHYSICAL_DROP_TYPES[spec.NodeType] then
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = "Gather"
		prompt.ObjectText = spec.ItemId
		prompt.KeyboardKeyCode = Enum.KeyCode.E
		prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
		prompt.HoldDuration = 0
		prompt.MaxActivationDistance = config.MaxGatherDistance
		prompt.RequiresLineOfSight = false
		prompt:SetAttribute("ActionKey", "gather.action." .. spec.NodeType)
		prompt:SetAttribute("NameKey", "item." .. spec.ItemId)
		prompt.Parent = anchor
		prompt.Triggered:Connect(function(player: Player)
			local ok, err = pcall(gatherAttempt, player, nil, model)
			if not ok then
				warn(`[ResourceService] prompt gather failed: {err}`)
			end
		end)
	end
	CollectionService:AddTag(model, TAG)
	model.Parent = getFolder()""", f)
    return s

TOUCH = """-- Touch has no pointer (the last touch is the attack button itself), so aim at the closest monster or
-- player in front of the camera, else level along the camera's facing.
local function touchAim(): Vector3?
	local camera = workspace.CurrentCamera
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if not camera or not root or not root:IsA("BasePart") then
		return nil
	end
	local look = camera.CFrame.LookVector * Vector3.new(1, 0, 1)
	look = if look.Magnitude > 0.05 then look.Unit else root.CFrame.LookVector
	local best: Vector3? = nil
	local bestScore = math.huge
	local function consider(model: Instance)
		if not model:IsA("Model") or model == character then
			return
		end
		local humanoid = model:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health <= 0 then
			return
		end
		local centre = model:GetBoundingBox().Position
		local delta = centre - root.Position
		local distance = delta.Magnitude
		if distance < 1 or distance > 90 then
			return
		end
		local facing = look:Dot((delta * Vector3.new(1, 0, 1)).Unit)
		if facing < 0.82 then -- about 35 degrees each side
			return
		end
		local score = distance * (2 - facing)
		if score < bestScore then
			best, bestScore = centre, score
		end
	end
	for _, descendant in workspace:GetDescendants() do
		if descendant:IsA("Model") and descendant:GetAttribute("MonsterId") ~= nil then
			consider(descendant)
		end
	end
	for _, other in Players:GetPlayers() do
		if other.Character then
			consider(other.Character)
		end
	end
	return best or (root.Position + Vector3.new(0, 1.5, 0) + look * 60)
end

local function aimRay(): (Vector3?, Instance?)"""

def hud(s):
    f = "CombatHUD"
    s, n = re.subn(r"if point and nodeType and not ATTACK_NODE_TYPES\[nodeType\] then\s+gatherRemote:FireServer\(point\)\s+elseif point then",
                   "if point and not (nodeType and not ATTACK_NODE_TYPES[nodeType]) then", s)
    if n != 1:
        sys.exit("GAGAL: blok klik gather di CombatHUD tidak cocok")
    s = rep(s, "local function aimRay(): (Vector3?, Instance?)", TOUCH, f)
    s = rep(s, "\tlocal location = UserInputService:GetMouseLocation()\n\tlocal inset = GuiService:GetGuiInset()\n\tlocal ray = camera:ViewportPointToRay(location.X - inset.X, location.Y - inset.Y)",
"""	if UserInputService:GetLastInputType() == Enum.UserInputType.Touch then
		return touchAim(), nil
	end
	-- GetMouseLocation is already in viewport space: subtracting the GUI inset aimed too high.
	local location = UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(location.X, location.Y)""", f)
    return rep(s, "\t\tupdateAim()\n\t\tupdateCharge()",
"""		-- Keep facing the pointer for the whole draw, not only at the start and release.
		if drawing and UserInputService:GetLastInputType() ~= Enum.UserInputType.Touch then
			facePoint((aimRay()))
		end
		updateAim()
		updateCharge()""", f)

def combat(s):
    line = "rangedRemote:FireAllClients(player, origin, endPos, weaponId, speed, charge)"
    return rep(s, line, line + """
	-- Damage lands when the drawn arrow arrives, not at release.
	task.wait(math.clamp((endPos - origin).Magnitude / speed, 0, 1.5))
	if not open or states[player.UserId] ~= state or state.died or not root.Parent then
		return
	end""", "CombatService")

def anim(s):
    a = s.find('local arrow = Instance.new("Part")')
    end = "arrow.Parent = workspace"
    b = s.find(end, a)
    if a < 0 or b < 0:
        sys.exit("GAGAL: blok panah di CombatAnim tidak cocok")
    s = s[:a] + """local models = ReplicatedStorage:FindFirstChild("WeaponModels")
	local template = models and models:FindFirstChild("Arrow")
	local source = template and template:FindFirstChild("Main")
	local turn = CFrame.new()
	local arrow: BasePart
	if source and source:IsA("BasePart") then
		arrow = source:Clone()
		turn = source.CFrame.Rotation
	else
		arrow = Instance.new("Part")
		arrow.Color = color
		arrow.Size = Vector3.new(0.12, 0.12, math.min(length, ARROW_SIZE))
	end
	arrow.Name = "ArrowInFlight"
	arrow.Anchored = true
	arrow.CanCollide = false
	arrow.CanQuery = false
	arrow.CanTouch = false
	arrow.CastShadow = false
	arrow.CFrame = CFrame.lookAt(origin, origin + direction) * turn
	arrow.Parent = workspace""" + s[b + len(end):]
    return rep(s, "{ CFrame = CFrame.lookAt(endPos, endPos + direction) }",
               "{ CFrame = CFrame.lookAt(endPos, endPos + direction) * turn }", "CombatAnim")

def locale(s):
    s = rep(s, "Dekati pohon, batu, atau semak lalu tahan tombol interaksi untuk mengumpulkan bahan.",
            "Pukul pohon dengan kapak dan batu dengan beliung. Untuk semak dan bahan lain, dekati lalu tekan E atau ketuk tombolnya.", "Locale")
    return rep(s, "Get close to a tree, rock, or bush and hold the interact button to gather materials.",
               "Hit trees with an axe and rocks with a pickaxe. For bushes and other items, get close and press E or tap the button.", "Locale")

JOBS = [("ResourceService", resource, "One tap: owning"), ("CombatHUD", hud, "local function touchAim"),
        ("CombatService", combat, "Damage lands when"), ("CombatAnim", anim, "local turn = CFrame.new()"),
        ("Locale", locale, "atau ketuk tombolnya")]

root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
if not list(root.glob("*.project.json")):
    sys.exit("GAGAL: jalankan di folder proyek Rojo (yang ada default.project.json)")
pending = []
for name, fn, marker in JOBS:
    path = find(name, root)
    raw = path.read_bytes().decode("utf-8")
    crlf = "\r\n" in raw
    src = raw.replace("\r\n", "\n")
    if marker in src:
        print("sudah terpasang:", path)
        continue
    new = fn(src)
    pending.append((path, raw, new.replace("\n", "\r\n") if crlf else new))
for path, raw, new in pending:
    path.with_name(path.name + ".bak").write_bytes(raw.encode("utf-8"))
    path.write_bytes(new.encode("utf-8"))
    print("ditambal:", path)
print("Selesai.")
