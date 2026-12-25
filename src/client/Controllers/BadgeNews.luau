--!strict
-- BadgeNews: which badges are new, i.e. earned after the player last looked at the badge panel (badgesSeenAt in the saved
-- progression, so a badge from a match still shows as new in the lobby). Every menu that contains badges gets a red dot.
-- Not a controller; display only.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local ProgressionController = require(script.Parent.ProgressionController)
local UIKit = require(script.Parent.UIKit)

local BadgeNews = {}

-- Fires when the set of new badges may have changed.
BadgeNews.Changed = Signal.new()

local seenHere: { [string]: boolean } = {} -- looked at on this visit; the server's answer comes a moment later

function BadgeNews.isNew(id: string): boolean
	local payload = ProgressionController.Get()
	local data = if payload and payload.available then payload.progression else nil
	local at = if data then data.achievements[id] else nil
	return data ~= nil and at ~= nil and not seenHere[id] and at > data.badgesSeenAt
end

function BadgeNews.count(): number
	local payload = ProgressionController.Get()
	local data = if payload and payload.available then payload.progression else nil
	local total = 0
	if data then
		for id in data.achievements do
			if BadgeNews.isNew(id) then
				total += 1
			end
		end
	end
	return total
end

-- The player is looking at the badge panel.
function BadgeNews.markSeen()
	local payload = ProgressionController.Get()
	local data = if payload and payload.available then payload.progression else nil
	if not data or BadgeNews.count() == 0 then
		return
	end
	for id in data.achievements do
		seenHere[id] = true
	end
	Remotes.get("BadgesSeen"):FireServer()
	BadgeNews.Changed:Fire()
end

-- A red dot in the top right corner of `parent` (MenuHUD looks for the name "Dot").
function BadgeNews.dot(parent: Instance): any
	local dot = UIKit.make("Frame", {
		Name = "Dot",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -4, 0, 4),
		Size = UDim2.fromOffset(13, 13),
		BackgroundColor3 = UIKit.COLOR_DANGER,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 6,
	}, parent)
	UIKit.corner(dot, UIKit.RADIUS_PILL)
	UIKit.stroke(dot, UIKit.COLOR_GOLD_BRIGHT, 1, 0.2)
	return dot
end

-- The dot of a menu button: on while there is a new badge.
function BadgeNews.watch(button: Instance)
	local dot = BadgeNews.dot(button)
	local function update()
		dot.Visible = BadgeNews.count() > 0
	end
	BadgeNews.Changed:Connect(update)
	update()
end

ProgressionController.Changed:Connect(function()
	BadgeNews.Changed:Fire()
end)

return BadgeNews
