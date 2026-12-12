--!strict
-- Weapon data (GDD Bab 12.1). Melee only in the MVP. All values are PROPOSED and tuned by playtest.

export type WeaponSpec = {
	Damage: number,
	Range: number, -- studs, root to root
	Cooldown: number, -- seconds between swings
	Wear: number, -- durability lost per hit that lands
}

local FISTS: WeaponSpec = table.freeze({ Damage = 5, Range = 6, Cooldown = 0.8, Wear = 0 })

local WEAPONS: { [string]: WeaponSpec } = table.freeze({
	Machete = table.freeze({ Damage = 28, Range = 7, Cooldown = 0.7, Wear = 1 }),
	WoodenSpear = table.freeze({ Damage = 20, Range = 9, Cooldown = 1, Wear = 1 }),
	StoneAxe = table.freeze({ Damage = 12, Range = 6.5, Cooldown = 1, Wear = 1 }),
	StonePickaxe = table.freeze({ Damage = 10, Range = 6.5, Cooldown = 1, Wear = 1 }),
})

local CombatConfig = {}

CombatConfig.Fists = FISTS
CombatConfig.Weapons = WEAPONS

return CombatConfig
