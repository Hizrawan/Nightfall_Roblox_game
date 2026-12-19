--!strict
-- Weapon data (GDD Bab 12.1). Melee with light combo + heavy attack, plus the trial ranged
-- weapon (HuntingBow, no GDD row yet: PROPOSED). All values are PROPOSED and tuned by playtest.

export type WeaponSpec = {
	Damage: number,
	Range: number, -- studs, root to root (melee) or ray length (ranged)
	Cooldown: number, -- seconds between light swings / shots
	Wear: number, -- durability lost per hit that lands
	Ranged: boolean?, -- true: charged projectile ray instead of a melee cone (HuntingBow)
	AmmoItem: string?, -- consumed once per accepted shot (ranged only)
}

export type SwingStyle = "Punch" | "Slash" | "Chop" | "Mine" | "Thrust" | "Draw" | "Heavy"

-- Presentation timing of one swing (used by the server hit wind-up and the client pose).
export type SwingAnim = {
	Style: SwingStyle,
	Windup: number, -- seconds from the click to the hit check (matches the strike in the pose)
	Duration: number, -- seconds of the visual swing; keep <= Cooldown
}

local FISTS: WeaponSpec = table.freeze({ Damage = 5, Range = 6, Cooldown = 0.45, Wear = 0 })

local WEAPONS: { [string]: WeaponSpec } = table.freeze({
	Machete = table.freeze({ Damage = 28, Range = 7, Cooldown = 0.55, Wear = 1 }),
	WoodenSpear = table.freeze({ Damage = 20, Range = 9, Cooldown = 0.8, Wear = 1 }),
	-- Gathering tools also fight (PROPOSED): Lv1 Wood < Lv2 Stone < Lv3 Iron.
	WoodAxe = table.freeze({ Damage = 8, Range = 6.5, Cooldown = 0.65, Wear = 1 }),
	WoodPickaxe = table.freeze({ Damage = 7, Range = 6.5, Cooldown = 0.65, Wear = 1 }),
	StoneAxe = table.freeze({ Damage = 12, Range = 6.5, Cooldown = 0.68, Wear = 1 }),
	StonePickaxe = table.freeze({ Damage = 10, Range = 6.5, Cooldown = 0.68, Wear = 1 }),
	IronAxe = table.freeze({ Damage = 18, Range = 6.5, Cooldown = 0.62, Wear = 1 }),
	IronPickaxe = table.freeze({ Damage = 15, Range = 6.5, Cooldown = 0.62, Wear = 1 }),
	-- Trial ranged weapon (GDD "Bow + Arrow" row, no stats yet): charged shot, one Arrow per
	-- accepted release, damage / speed / accuracy scale with how long the bow was drawn. PROPOSED.
	HuntingBow = table.freeze({
		Damage = 32,
		Range = 90,
		Cooldown = 1.05,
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
	-- Draw = the release itself; the draw wind-up is the separate BowDraw hold state.
	HuntingBow = table.freeze({ Style = "Draw", Windup = 0.04, Duration = 0.36 }),
})

-- Heavy attack overrides the light timings (the style is always "Heavy"): bigger wind-up,
-- longer recovery, wider reach.
local HEAVY_ANIM: SwingAnim = table.freeze({ Style = "Heavy", Windup = 0.34, Duration = 0.56 })

local CombatConfig = {}

CombatConfig.Fists = FISTS
CombatConfig.Weapons = WEAPONS

-- Animation timing for a weapon id (nil / unknown = bare-hand punch). `heavy` swaps in the
-- slow overhead heavy attack; `step` is only used by the client to pick a combo pose variant.
function CombatConfig.GetSwingAnimation(
	weaponId: string?,
	_step: number?,
	heavy: boolean?
): SwingAnim
	if heavy then
		return HEAVY_ANIM
	end
	if weaponId then
		local anim = SWING_ANIMS[weaponId]
		if anim then
			return anim
		end
	end
	return SWING_ANIMS.Fists
end

return CombatConfig
