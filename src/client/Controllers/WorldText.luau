--!strict
-- WorldText: shows signs, boards, name titles and ProximityPrompts in the player's own language. The server (and
-- LobbyDresser) leave the locale keys in attributes; only this client's copy of the text changes.

local CollectionService = game:GetService("CollectionService")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)

local TAG = "LobbySign"

local WorldText = {}

local function translate(label: TextLabel)
	local key = label:GetAttribute("Key")
	if type(key) == "string" then
		local arg = label:GetAttribute("Arg")
		label.Text = if type(arg) == "string" then Locale.format(key, arg) else Locale.get(key)
	end
end

local function watch(label: Instance)
	if not label:IsA("TextLabel") then
		return
	end
	translate(label)
	local function again()
		translate(label)
	end
	label:GetAttributeChangedSignal("Key"):Connect(again)
	label:GetAttributeChangedSignal("Arg"):Connect(again)
	label:GetPropertyChangedSignal("Text"):Connect(again) -- the server wrote its own text again
end

function WorldText.Start()
	for _, label in CollectionService:GetTagged(TAG) do
		watch(label)
	end
	CollectionService:GetInstanceAddedSignal(TAG):Connect(watch)

	ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
		local actionKey = prompt:GetAttribute("ActionKey")
		if type(actionKey) == "string" then
			prompt.ActionText = Locale.get(actionKey)
		end
		local nameKey = prompt:GetAttribute("NameKey")
		if type(nameKey) == "string" then
			local arg = prompt:GetAttribute("NameArg")
			local name = if type(arg) == "string"
				then Locale.format(nameKey, arg)
				else Locale.get(nameKey)
			local count = prompt:GetAttribute("Count")
			if type(count) == "number" and count > 0 then
				name = Locale.format("drop.label", name, count)
			end
			prompt.ObjectText = name
		end
	end)
end

return WorldText
