--!strict
-- Weapon data (GDD Bab 12.1). Melee plus one trial ranged weapon (HuntingBow, no GDD row yet:
-- PROPOSED). All values are PROPOSED and tuned by playtest.

export type WeaponSpec = {
	Damage: number,
	Range: number, -- studs, root to root (melee) or ray length (ranged)
	Cooldown: number, -- seconds between swings / shots
	Wear: number, -- durability lost per hit that lands
	Ranged: boolean?, -- true: hitscan ray instead of a melee cone (HuntingBow)
	AmmoItem: string?, -- consumed once per accepted shot (ranged only)
}

export type SwingStyle = "Punch" | "Slash" | "Chop" | "Mine" | "Thrust" | "Draw"

-- Presentation timing of one swing (used by the server hit wind-up and the client pose).
export type SwingAnim = {
	Style: SwingStyle,
	Windup: number, -- seconds from the click to the hit check (matches the strike in the pose)
	Duration: number, -- seconds of the visual swing; keep <= Cooldown
}

local FISTS: WeaponSpec = table.freeze({ Damage = 5, Range = 6, Cooldown = 0.8, Wear = 0 })

local WEAPONS: { [string]: WeaponSpec } = table.freeze({
	Machete = table.freeze({ Damage = 28, Range = 7, Cooldown = 0.7, Wear = 1 }),
	WoodenSpear = table.freeze({ Damage = 20, Range = 9, Cooldown = 1, Wear = 1 }),
	-- Gathering tools also fight (PROPOSED): Lv1 Wood < Lv2 Stone < Lv3 Iron.
	WoodAxe = table.freeze({ Damage = 8, Range = 6.5, Cooldown = 1, Wear = 1 }),
	WoodPickaxe = table.freeze({ Damage = 7, Range = 6.5, Cooldown = 1, Wear = 1 }),
	StoneAxe = table.freeze({ Damage = 12, Range = 6.5, Cooldown = 1, Wear = 1 }),
	StonePickaxe = table.freeze({ Damage = 10, Range = 6.5, Cooldown = 1, Wear = 1 }),
	IronAxe = table.freeze({ Damage = 18, Range = 6.5, Cooldown = 0.95, Wear = 1 }),
	IronPickaxe = table.freeze({ Damage = 15, Range = 6.5, Cooldown = 0.95, Wear = 1 }),
	-- Trial ranged weapon (GDD "Bow + Arrow" row, no stats yet): server hitscan ray, one Arrow
	-- per accepted shot, damage falls off never (flat) for now. PROPOSED.
	HuntingBow = table.freeze({
		Damage = 32,
		Range = 90,
		Cooldown = 1.3,
		Wear = 1,
		Ranged = true,
		AmmoItem = "Arrow",
	}),
})

local SWING_ANIMS: { [string]: SwingAnim } = table.freeze({
	Fists = table.freeze({ Style = "Punch", Windup = 0.09, Duration = 0.3 }),
	Machete = table.freeze({ Style = "Slash", Windup = 0.12, Duration = 0.38 }),
	WoodenSpear = table.freeze({ Style = "Thrust", Windup = 0.16, Duration = 0.45 }),
	WoodAxe = table.freeze({ Style = "Chop", Windup = 0.16, Duration = 0.42 }),
	WoodPickaxe = table.freeze({ Style = "Mine", Windup = 0.16, Duration = 0.42 }),
	StoneAxe = table.freeze({ Style = "Chop", Windup = 0.16, Duration = 0.42 }),
	StonePickaxe = table.freeze({ Style = "Mine", Windup = 0.16, Duration = 0.42 }),
	IronAxe = table.freeze({ Style = "Chop", Windup = 0.15, Duration = 0.4 }),
	IronPickaxe = table.freeze({ Style = "Mine", Windup = 0.15, Duration = 0.4 }),
	-- Draw = nock, pull to the cheek, release on the strike frame.
	HuntingBow = table.freeze({ Style = "Draw", Windup = 0.3, Duration = 0.6 }),
})

local CombatConfig = {}

CombatConfig.Fists = FISTS
CombatConfig.Weapons = WEAPONS

-- Animation timing for a weapon id (nil / unknown = bare-hand punch).
function CombatConfig.GetSwingAnimation(weaponId: string?): SwingAnim
	if weaponId then
		local anim = SWING_ANIMS[weaponId]
		if anim then
			return anim
		end
	end
	return SWING_ANIMS.Fists
end

return CombatConfig
