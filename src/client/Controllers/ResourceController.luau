--!strict
-- ResourceController: client side of gathering. Gathering itself is a server-created
-- ProximityPrompt, so this module only (1) relays the server's GatherFeedback to the UI and
-- (2) swaps prompt text for the player's language. It decides nothing.

local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Locale = require(ReplicatedStorage.Shared.Locale)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Signal = require(ReplicatedStorage.Shared.Util.Signal)
local Types = require(ReplicatedStorage.Shared.Types)

local ResourceController = {}

-- Fires (payload: GatherFeedbackPayload) for every server answer to a gather attempt.
ResourceController.Feedback = Signal.new()

-- Human-readable line for a feedback payload ("+3 Wood" or the failure reason).
function ResourceController.Describe(payload: Types.GatherFeedbackPayload): string
	if payload.ok then
		local itemId = payload.itemId or ""
		return Locale.format("gather.gained", payload.qty or 0, Locale.get("item." .. itemId))
	end
	local key = "gather.err." .. (payload.reason or "Unknown")
	local text = Locale.get(key)
	if text == key then
		text = Locale.get("gather.err.Unknown")
	end
	return text
end

function ResourceController.Start()
	Remotes.get("GatherFeedback").OnClientEvent
		:Connect(function(payload: Types.GatherFeedbackPayload)
			ResourceController.Feedback:Fire(payload)
		end)

	-- The server cannot know the player's language, so it tags each prompt with locale keys
	-- and the client rewrites the visible text when the prompt appears (local change only).
	ProximityPromptService.PromptShown:Connect(function(prompt: ProximityPrompt)
		local actionKey = prompt:GetAttribute("ActionKey")
		if typeof(actionKey) == "string" then
			prompt.ActionText = Locale.get(actionKey)
		end
		local nameKey = prompt:GetAttribute("NameKey")
		if typeof(nameKey) == "string" then
			prompt.ObjectText = Locale.get(nameKey)
		end
	end)
end

return ResourceController
