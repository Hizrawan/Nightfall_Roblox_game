--!strict
-- WorldText: text the server puts into the world. The server cannot know a player's language, so it writes the
-- locale key next to the English text and every client swaps in its own language (client Controllers/WorldText).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)

local TAG = "LobbySign" -- also on the signs that LobbyDresser saved in the place

local WorldText = {}

-- `arg` fills the %s of the text.
function WorldText.Set(label: TextLabel, key: string, arg: string?)
	label:SetAttribute("Arg", arg)
	label:SetAttribute("Key", key)
	label.Text = if arg then Locale.format(key, arg) else Locale.get(key)
	CollectionService:AddTag(label, TAG)
end

-- Text that is the same in every language (names, numbers).
function WorldText.Plain(label: TextLabel, text: string)
	label:SetAttribute("Key", nil)
	label.Text = text
end

function WorldText.Prompt(
	prompt: ProximityPrompt,
	actionKey: string,
	nameKey: string?,
	nameArg: string?
)
	prompt:SetAttribute("ActionKey", actionKey)
	prompt.ActionText = Locale.get(actionKey)
	if nameKey then
		prompt:SetAttribute("NameKey", nameKey)
		prompt:SetAttribute("NameArg", nameArg)
		prompt.ObjectText = if nameArg then Locale.format(nameKey, nameArg) else Locale.get(nameKey)
	end
end

return WorldText
