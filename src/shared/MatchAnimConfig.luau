--!strict
-- Animations of the down / carry system (R15). Made in Blender (scene RAX_Match in art/blender/map/RAX_Map.blend) and
-- uploaded by tools/MatchClipBuilder; an empty id plays nothing.

local MatchAnimConfig: { [string]: string } = {
	Down = "rbxassetid://86277132045454", -- lying wounded on the back
	Grab = "rbxassetid://89357388495168", -- kneel, take hold, heave onto the shoulder
	Carry = "rbxassetid://135766480272287", -- upper body of the carrier
	Carried = "rbxassetid://110401599030509", -- hanging over the right shoulder
	Revive = "rbxassetid://81293693525310", -- kneeling beside a teammate while the prompt is held
}

return table.freeze(MatchAnimConfig)
