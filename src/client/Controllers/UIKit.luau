--!strict
-- Small shared helpers for client UI modules (colours and instance builders).
-- Not a controller: required by UI modules, never listed in CONTROLLER_ORDER.

local UIKit = {}

UIKit.COLOR_PANEL = Color3.fromRGB(28, 32, 42)
UIKit.COLOR_CARD = Color3.fromRGB(44, 50, 64)
UIKit.COLOR_ACCENT = Color3.fromRGB(70, 130, 220)
UIKit.COLOR_DAY = Color3.fromRGB(240, 190, 80)
UIKit.COLOR_NIGHT = Color3.fromRGB(120, 130, 230)
UIKit.COLOR_DANGER = Color3.fromRGB(200, 70, 70)
UIKit.COLOR_TEXT = Color3.fromRGB(235, 238, 245)
UIKit.COLOR_MUTED = Color3.fromRGB(150, 158, 175)

function UIKit.make(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end

function UIKit.makeLabel(text: string, parent: Instance, props: { [string]: any }?): any
	local label = UIKit.make("TextLabel", {
		Text = text,
		TextScaled = true,
		Font = Enum.Font.Gotham,
		TextColor3 = UIKit.COLOR_TEXT,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
	}, nil)
	if props then
		for key, value in props do
			label[key] = value
		end
	end
	UIKit.make("UITextSizeConstraint", { MaxTextSize = 20 }, label)
	label.Parent = parent
	return label
end

-- Smallest comfortable touch target in screen pixels (GDD 16). New panels size their buttons with
-- UIKit.touchHeight so they keep this size after applyScale shrinks them.
UIKit.TOUCH_MIN = 44

-- Scales a ScreenGui with the viewport height so fixed-size panels still fit a phone (never below
-- 0.7) and are not tiny on a big monitor (never above 1.2). Opt-in per ScreenGui.
function UIKit.applyScale(gui: Instance): any
	local scale = UIKit.make("UIScale", {}, gui)
	local function update()
		local camera = workspace.CurrentCamera
		if camera then
			scale.Scale = math.clamp(camera.ViewportSize.Y / 800, 0.7, 1.2)
		end
	end
	update()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
	end
	return scale
end

-- A button height (offset) that is at least TOUCH_MIN on screen once the gui's UIScale is applied.
function UIKit.touchHeight(height: number, gui: Instance?): number
	local scale = 1
	local found = if gui then gui:FindFirstChildOfClass("UIScale") else nil
	if found then
		scale = found.Scale
	end
	return math.max(height, math.ceil(UIKit.TOUCH_MIN / scale))
end

-- "07:05" style clock from a number of seconds (rounded up so 0:00 only shows at zero).
function UIKit.formatClock(seconds: number): string
	local total = math.max(0, math.ceil(seconds))
	return string.format("%02d:%02d", total // 60, total % 60)
end

return UIKit
