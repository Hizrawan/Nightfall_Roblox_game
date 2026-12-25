--!strict
-- MenuHUD: the only place that decides where a menu button (UIKit.menuButton) is. The lobby has a dock of pictures at the bottom;
-- everything else waits behind one Menu button in the top-right corner [M], so a match has a free screen.

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local ItemIcon = require(script.Parent.ItemIcon)
local LobbyTravel = require(script.Parent.LobbyTravel)
local PhaseController = require(script.Parent.PhaseController)
local PadInput = require(script.Parent.PadInput)
local UIKit = require(script.Parent.UIKit)
local UIState = require(script.Parent.UIState)

-- Bar = in the lobby dock (bottom centre). Menu = behind the Menu button. Side = below the Menu button while the
-- button's own attribute `Shown` is true. Left out = hidden: what has its stall in the lobby is not in the match menu.
-- In the lobby a menu also brings the player to its stall (LobbyTravel).
type Spot = "Bar" | "Menu" | "Side"
-- picture: an id of ItemIcon when the button has no "Icon<Name>" model of its own.
local PLACES: { [string]: { order: number, lobby: Spot?, session: Spot?, picture: string? } } = {
	Shop = { order = 1, lobby = "Bar" },
	Locker = { order = 2, lobby = "Bar" },
	Class = { order = 3, lobby = "Bar" },
	Rank = { order = 4, lobby = "Bar", picture = "IconTierWarden" },
	Badge = { order = 5, lobby = "Bar" },
	Mission = { order = 6, lobby = "Bar" },
	Daily = { order = 7, lobby = "Bar" },
	Goals = { order = 8, session = "Menu" },
	Base = { order = 9, session = "Menu" },
	Profile = { order = 10, lobby = "Menu" },
	Leaderboard = { order = 11, lobby = "Menu" },
	Tutorial = { order = 12, lobby = "Menu" },
	Music = { order = 13, lobby = "Menu" },
	Unstuck = { order = 13, session = "Menu", picture = "NavigationDevice" },
	Report = { order = 14, lobby = "Menu", session = "Menu" },
	Admin = { order = 15, lobby = "Menu", session = "Menu" },
	Alliance = { order = 16, session = "Side" },
}

-- Gives a menu button its shape: "Bar" = picture above a small name, else a row with the picture on the left.
local function shape(button: any, tile: boolean, height: number)
	local view = button:FindFirstChild("Icon")
	if not view then
		view = ItemIcon.new(button, { ZIndex = 2 })
		task.spawn(function()
			local place = PLACES[button.Name]
			local picture = place and place.picture or "Icon" .. button.Name
			while button.Parent and not ItemIcon.set(view, picture) do
				task.wait(1) -- the models come from the server
			end
		end)
	end
	local label = button:FindFirstChild("Label")
	if tile then
		button.Size = UDim2.fromOffset(UIKit.MENU_TILE, UIKit.MENU_TILE)
		view.AnchorPoint = Vector2.new(0.5, 0)
		view.Position = UDim2.new(0.5, 0, 0, 4)
		view.Size = UDim2.fromOffset(44, 44)
		label.Position = UDim2.new(0, 2, 1, -22)
		label.Size = UDim2.new(1, -4, 0, 18)
		label.TextSize = 14
		label.TextXAlignment = Enum.TextXAlignment.Center
	else
		button.Size = UDim2.fromOffset(UIKit.MENU_W, height)
		view.AnchorPoint = Vector2.new(0, 0.5)
		view.Position = UDim2.new(0, 8, 0.5, 0)
		view.Size = UDim2.fromOffset(32, 32)
		label.Position = UDim2.fromOffset(48, 0)
		label.Size = UDim2.new(1, -54, 1, 0)
		label.TextSize = 16
		label.TextXAlignment = Enum.TextXAlignment.Left
	end
end

local MenuHUD = {}

function MenuHUD.Start()
	local gui = UIKit.menuGui(Players.LocalPlayer:WaitForChild("PlayerGui"))
	local size = UIKit.touchHeight(UIKit.MENU_H, gui)
	local buttons: { [string]: GuiButton } = {}

	local menu = UIKit.make("TextButton", {
		Name = "MenuButton",
		Text = "",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -UIKit.MENU_EDGE, 0, UIKit.MENU_EDGE),
		Size = UDim2.fromOffset(size, size),
		BackgroundColor3 = UIKit.COLOR_PANEL,
		BackgroundTransparency = 0.12,
		BorderSizePixel = 0,
		AutoButtonColor = false,
	}, gui)
	UIKit.corner(menu, 12)
	UIKit.stroke(menu, UIKit.COLOR_TRIM, 1.2, 0.5)
	UIKit.hover(menu, UIKit.COLOR_PANEL, UIKit.COLOR_CARD_HOVER, UIKit.COLOR_ACCENT_SOFT)
	for index = -1, 1 do
		local line = UIKit.make("Frame", {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(0.5, 0, 0.5, index * 8),
			Size = UDim2.fromOffset(22, 3),
			BackgroundColor3 = UIKit.COLOR_GOLD_BRIGHT,
			BorderSizePixel = 0,
		}, menu)
		UIKit.corner(line, 2)
	end
	local dot = UIKit.make("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 3, 0, -3),
		Size = UDim2.fromOffset(12, 12),
		BackgroundColor3 = UIKit.COLOR_DANGER,
		Visible = false,
	}, menu)
	UIKit.corner(dot, UIKit.RADIUS_PILL)

	local drop = UIKit.make("Frame", {
		Name = "Drop",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -UIKit.MENU_EDGE, 0, UIKit.MENU_EDGE + size + UIKit.MENU_GAP),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundColor3 = UIKit.COLOR_PANEL_DEEP,
		BackgroundTransparency = 0.15,
		BorderSizePixel = 0,
		Visible = false,
		Active = true,
		ZIndex = 5,
	}, gui)
	UIKit.corner(drop, 14)
	UIKit.pad(drop, UIKit.MENU_GAP)
	UIKit.vList(drop, UIKit.MENU_GAP)

	local function showDot()
		local any = false
		for _, button in buttons do
			local own = button:FindFirstChild("Dot")
			if button.Parent == drop and own and (own :: any).Visible then
				any = true
			end
		end
		dot.Visible = any
	end

	local function layout()
		local lobby = PhaseController.IsLobby()
		local bar: { GuiButton } = {}
		for key, button in buttons do
			local place = PLACES[key]
			local spot = if lobby then place.lobby else place.session
			if spot == "Side" and drop.Visible and button:GetAttribute("Shown") == true then
				spot = "Menu" -- reachable for a controller, and not covered by the open menu
			end
			button.LayoutOrder = place.order
			shape(button, spot == "Bar", size)
			button.Parent = if spot == "Menu" then drop else gui
			if spot == "Side" then
				button.AnchorPoint = Vector2.new(1, 0)
				button.Position = drop.Position
				button.Visible = button:GetAttribute("Shown") == true
			else
				button.AnchorPoint = Vector2.zero
				button.Visible = spot ~= nil
			end
			if spot == "Bar" then
				table.insert(bar, button)
			end
		end
		table.sort(bar, function(a: GuiButton, b: GuiButton): boolean
			return a.LayoutOrder < b.LayoutOrder
		end)
		local pitch = UIKit.MENU_TILE + UIKit.MENU_GAP
		for index, button in bar do
			button.AnchorPoint = Vector2.new(0.5, 1)
			button.Position = UDim2.new(0.5, (index - (#bar + 1) / 2) * pitch, 1, -UIKit.MENU_EDGE)
		end
		showDot()
	end

	local function setOpen(open: boolean)
		drop.Visible = open
		layout()
	end

	local function adopt(child: Instance)
		if not child:IsA("GuiButton") or not PLACES[child.Name] or buttons[child.Name] == child then
			return
		end
		buttons[child.Name] = child
		child.Activated:Connect(function()
			setOpen(false)
			task.defer(function()
				if UIState.get("panel") ~= nil then -- opened, not closed
					LobbyTravel.go(child.Name)
				end
			end)
		end)
		child:GetAttributeChangedSignal("Shown"):Connect(layout)
		local own: any = child:FindFirstChild("Dot")
		if own then
			own:GetPropertyChangedSignal("Visible"):Connect(showDot)
		end
		layout()
	end
	gui.ChildAdded:Connect(function(child: Instance)
		task.defer(adopt, child) -- its owner is still filling it
	end)
	for _, child in gui:GetChildren() do
		adopt(child)
	end

	menu.Activated:Connect(function()
		setOpen(not drop.Visible)
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if not processed and input.KeyCode == Enum.KeyCode.M then
			setOpen(not drop.Visible)
		end
	end)
	-- Controller: the lobby starts at the dock, a match at the top of the list.
	PadInput.addPanel({
		frame = drop,
		open = true,
		close = function()
			setOpen(false)
		end,
		first = function(): GuiObject?
			local best: GuiButton? = nil
			for _, button in buttons do
				local place = PLACES[button.Name]
				local wanted = if PhaseController.IsLobby()
					then place.lobby == "Bar"
					else button.Parent == drop
				if
					wanted
					and button.Visible
					and (not best or button.LayoutOrder < best.LayoutOrder)
				then
					best = button
				end
			end
			return best
		end,
	})
	PadInput.on("Menu", function()
		local panel = PadInput.topPanel()
		if not panel or panel.frame == drop or panel.passive then
			setOpen(not drop.Visible)
		end
	end)
	PhaseController.SessionChanged:Connect(function()
		setOpen(false)
	end)
end

return MenuHUD
