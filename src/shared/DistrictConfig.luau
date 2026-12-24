--!strict
-- The twelve districts (docs/DISTRICTS.md): one team per district. They stand on ONE ring, so every district is
-- equally far from the centre and from its neighbours; what is in them is the same too (ResourceConfig / LootConfig
-- give one table for the kind "District"). Only the look differs: Theme selects the trees and scenery (IslandBuilder).
-- Angle: degrees clockwise from north (-Z). North (castle) and south (dock) stay free. No Roblox services here: Lune tests it.

export type District = {
	Index: number,
	Id: string, -- also the zone id in WorldConfig
	Theme: string,
	Angle: number,
	Color: { number }, -- 0-255, the flag colour
}

local RING = 575 -- studs from the island centre
local RADIUS = 105 -- resources spawn inside this
local CORE = 62 -- the claim radius around the flag: kept free of resource nodes

local function district(index: number, theme: string, angle: number, color: { number }): District
	return table.freeze({
		Index = index,
		Id = `District{index}`,
		Theme = theme,
		Angle = angle,
		Color = table.freeze(color) :: { number },
	})
end

local LIST: { District } = {
	district(1, "Autumn", 40, { 236, 126, 40 }),
	district(2, "Desert", 63, { 240, 200, 60 }),
	district(3, "Bamboo", 86, { 150, 210, 60 }),
	district(4, "Ancient", 109, { 50, 150, 80 }),
	district(5, "Tropic", 132, { 40, 200, 210 }),
	district(6, "Lake", 155, { 60, 110, 230 }),
	district(7, "Haunted", 205, { 130, 70, 200 }),
	district(8, "Mushroom", 228, { 220, 60, 160 }),
	district(9, "Blossom", 251, { 250, 150, 190 }),
	district(10, "Crystal", 274, { 180, 160, 250 }),
	district(11, "Snow", 297, { 235, 240, 250 }),
	district(12, "Ember", 320, { 60, 56, 64 }),
}

local DistrictConfig = {}

DistrictConfig.List = table.freeze(LIST)
DistrictConfig.Ring = RING
DistrictConfig.Radius = RADIUS
DistrictConfig.Core = CORE

function DistrictConfig.Get(index: unknown): District?
	return if type(index) == "number" then LIST[index] else nil
end

-- (x, z) of a point `distance` studs from the island centre in the direction of `angle`.
function DistrictConfig.Point(angle: number, distance: number): (number, number)
	local a = math.rad(angle)
	return math.sin(a) * distance, -math.cos(a) * distance
end

return DistrictConfig
