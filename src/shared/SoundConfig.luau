--!strict
-- Combat, monster and raid sounds (all Pro Sound Effects from the Creator Store, free). Played by Controllers/WorldSound.
-- Volume was set from the measured peak of each file (AudioPlayer:GetWaveformAsync), so quiet recordings are lifted to the
-- same loudness; Start skips the silence at the beginning, or a swing would be heard late.

export type Sound = {
	Asset: string,
	Volume: number, -- 0..10
	Start: number?, -- seconds skipped at the beginning
	Speed: number?, -- 1 = as recorded; every play varies it a little
	Far: boolean?, -- heard across a district and never dropped (boss)
}

local function sound(
	id: number,
	volume: number,
	start: number?,
	speed: number?,
	far: boolean?
): Sound
	local entry: Sound = {
		Asset = `rbxassetid://{id}`,
		Volume = volume,
		Start = start,
		Speed = speed,
		Far = far,
	}
	return entry
end

-- Sounds all dragons share (0 would be silent).
local DRAGON = {
	Claw = 130217659472009,
	TakeOff = 132490466678967,
	Land = 88620728502605,
	Flap = 102815915866474,
	Step = 121043300541874,
	Breath = 77371511631389,
}

local SoundConfig = {}

SoundConfig.Combat = table.freeze({
	Swing = sound(9117999914, 1.2, 0.06),
	HeavySwing = sound(9117999914, 1.6, 0.06, 0.7),
	BowShot = sound(9113942267, 2.4, 0.1, 1.2),
	ArrowHit = sound(9120951616, 1.6, 0.05), -- ground, wood, stone
	Hit = sound(9113566254, 0.9), -- a hit on a player or monster that the server confirmed
	Hurt = sound(9120417632, 3), -- voice of a player who was hit
	Down = sound(9113524242, 0.7, 0.25),
	RaidStart = sound(9125484367, 0.7, nil, 0.8),
	BossRoar = sound(9113987603, 2, 0.5),
})

SoundConfig.Reward = sound(1841209502, 2, 0.2) -- "Beautiful Shimmer" (APM Music): a boss reward (RewardUI)

export type MonsterSounds = {
	Attack: Sound,
	Death: Sound,
	Slam: Sound?, -- played when the blow lands, or
	SlamFromStart: boolean?, -- ... together with the start of the clip
	-- Dragons (every sound starts on frame 0 of its clip)
	Hurt: Sound?,
	Roar: Sound?,
	TakeOff: Sound?,
	Land: Sound?,
	Flap: Sound?,
	Step: Sound?,
	Breath: Sound?,
}

-- Synthesised in Blender (art/blender/monsters/dragons/make_sfx.py -> sfx/*.ogg), uploaded by the owner of the game.
local function dragon(slam: number, hurt: number, roar: number, death: number): MonsterSounds
	return {
		Attack = sound(DRAGON.Claw, 1.4, nil, nil, true),
		Slam = sound(slam, 1.6, nil, nil, true),
		SlamFromStart = true,
		Hurt = sound(hurt, 1, nil, nil, true),
		Roar = sound(roar, 1.8, nil, nil, true),
		Death = sound(death, 1.8, nil, nil, true),
		TakeOff = sound(DRAGON.TakeOff, 1.3, nil, nil, true),
		Land = sound(DRAGON.Land, 1.6, nil, nil, true),
		Flap = sound(DRAGON.Flap, 1, nil, nil, true),
		Step = sound(DRAGON.Step, 0.8),
		Breath = sound(DRAGON.Breath, 0.8),
	}
end

-- By MonsterConfig id. A kind without an entry only makes the hit sound.
SoundConfig.Monsters = table.freeze({
	WildBoar = { Attack = sound(9117361030, 4, 0.07), Death = sound(9117367644, 1.6) },
	FeralLynx = {
		Attack = sound(9120039644, 1.4, 0.22, 1.35),
		Death = sound(9120041028, 1, 0.3, 1.4),
	},
	Goblin = {
		Attack = sound(9125477256, 1.3, 0.03, 1.1),
		Death = sound(9125475724, 3, nil, 1.15),
	},
	AlphaBeast = {
		Attack = sound(9120041028, 1.6, 0.3, 0.7, true),
		Slam = sound(9125484367, 1.1, nil, nil, true),
		Death = sound(9113987603, 2, 0.5, 0.8, true),
	},
	FireDragon = dragon(72859118096154, 83325331318302, 92990837949959, 134882772087891),
	EarthDragon = dragon(97036537069504, 112717124665814, 77267563284603, 72850525015815),
	WindDragon = dragon(90010794436232, 83823865270319, 76379277878132, 84370433004239),
	WaterDragon = dragon(133580136771650, 74529400748395, 131019250508594, 87398922765477),
}) :: { [string]: MonsterSounds }

return SoundConfig
