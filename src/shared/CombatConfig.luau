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
	-- Dragon weapons
	Burn: boolean?, -- sets what it hits on fire (CombatConfig.Burn)
	Push: number?, -- knockback multiplier
	Structure: number?, -- damage multiplier against buildings
	DrawSeconds: number?, -- instead of GameConfig.Combat.Bow.FullDrawSeconds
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
	-- Boss weapon (only a boss reward, no recipe): a player in iron armor falls in 5 hits instead of the 6 of the Machete.
	AlphaBlade = table.freeze({ Damage = 34, Range = 7.5, Cooldown = 0.6, Wear = 1 }),
	-- Dragon weapons (rewards, no recipe).
	EmberBlade = table.freeze({ Damage = 31, Range = 7.5, Cooldown = 0.6, Wear = 1, Burn = true }),
	WaveTrident = table.freeze({ Damage = 32, Range = 9.8, Cooldown = 0.8, Wear = 1, Push = 2.4 }),
	QuakeHammer = table.freeze({
		Damage = 44,
		Range = 7.2,
		Cooldown = 1.05,
		Wear = 1,
		Push = 1.4,
		Structure = 2.5,
	}),
	StormBow = table.freeze({
		Damage = 34,
		Range = 170,
		Cooldown = 0.6,
		Wear = 1,
		Ranged = true,
		AmmoItem = "Arrow",
		DrawSeconds = 0.5,
	}),
	WoodenSpear = table.freeze({ Damage = 20, Range = 9, Cooldown = 0.8, Wear = 1 }),
	IronSpear = table.freeze({ Damage = 28, Range = 9.5, Cooldown = 0.8, Wear = 1 }), -- reach; the Machete is faster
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
		Range = 160, -- studs the arrow flies at most, before the charge multiplier
		Cooldown = 0.7, -- between a release and the next draw
		Wear = 1,
		Ranged = true,
		AmmoItem = "Arrow",
	}),
})

local function anim(style: SwingStyle, windup: number, duration: number): SwingAnim
	return table.freeze({ Style = style, Windup = windup, Duration = duration })
end

-- Windup is the moment the blade really passes through the target in WeaponPoses.
local SWING_ANIMS: { [string]: SwingAnim } = table.freeze({
	Fists = anim("Punch", 0.13, 0.42),
	Machete = anim("Slash", 0.17, 0.52),
	AlphaBlade = anim("Slash", 0.18, 0.56),
	EmberBlade = anim("Slash", 0.18, 0.56),
	WaveTrident = anim("Thrust", 0.22, 0.62),
	QuakeHammer = anim("Chop", 0.32, 0.86),
	WoodenSpear = anim("Thrust", 0.22, 0.62),
	IronSpear = anim("Thrust", 0.22, 0.62),
	WoodAxe = anim("Chop", 0.23, 0.62),
	WoodPickaxe = anim("Mine", 0.24, 0.62),
	StoneAxe = anim("Chop", 0.23, 0.64),
	StonePickaxe = anim("Mine", 0.24, 0.64),
	IronAxe = anim("Chop", 0.21, 0.59),
	IronPickaxe = anim("Mine", 0.22, 0.59),
	-- Draw = the release itself; the draw is the separate BowState hold.
	HuntingBow = anim("Draw", 0, 0.45),
	StormBow = anim("Draw", 0, 0.4),
})

-- Heavy attack overrides the light timings (the style is always "Heavy"): bigger wind-up,
-- longer recovery, wider reach.
local HEAVY_ANIM: SwingAnim = anim("Heavy", 0.42, 0.95)

local CombatConfig = {}

CombatConfig.Fists = FISTS
CombatConfig.Weapons = WEAPONS
-- Fire after a hit: Damage every Seconds, Ticks times. FireAmmo is shot before plain arrows. PROPOSED.
CombatConfig.Burn = table.freeze({ Damage = 4, Seconds = 1, Ticks = 4 })
CombatConfig.FireAmmo = "FireArrow"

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
		local found = SWING_ANIMS[weaponId]
		if found then
			return found
		end
	end
	return SWING_ANIMS.Fists
end

return CombatConfig
