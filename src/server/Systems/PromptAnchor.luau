--!strict
-- PromptAnchor: puts a ProximityPrompt above a model instead of in the middle of it, so the E button never
-- hides the thing it belongs to. The prompt hangs on an attachment of `part`.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.GameConfig)

local PromptAnchor = {}

function PromptAnchor.Above(prompt: ProximityPrompt, model: Instance, part: BasePart)
	local top = part.Position.Y
	local parts: { Instance } = model:GetDescendants()
	table.insert(parts, model)
	for _, piece in parts do
		if piece:IsA("BasePart") and piece.Transparency < 1 then
			-- Half height of the (possibly turned) box along world up.
			local size, frame = piece.Size, piece.CFrame
			local half = (
				math.abs(frame.RightVector.Y) * size.X
				+ math.abs(frame.UpVector.Y) * size.Y
				+ math.abs(frame.LookVector.Y) * size.Z
			) / 2
			top = math.max(top, piece.Position.Y + half)
		end
	end
	local anchor = Instance.new("Attachment")
	anchor.Name = "PromptAnchor"
	anchor.CFrame = part.CFrame:ToObjectSpace(
		CFrame.new(part.Position.X, top + GameConfig.Interaction.PromptGap, part.Position.Z)
	)
	anchor.Parent = part
	prompt.UIOffset = Vector2.new(0, GameConfig.Interaction.PromptLift)
	prompt.Parent = anchor
end

return PromptAnchor
