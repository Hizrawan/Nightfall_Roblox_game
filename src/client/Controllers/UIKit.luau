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

-- "07:05" style clock from a number of seconds (rounded up so 0:00 only shows at zero).
function UIKit.formatClock(seconds: number): string
	local total = math.max(0, math.ceil(seconds))
	return string.format("%02d:%02d", total // 60, total % 60)
end

return UIKit
