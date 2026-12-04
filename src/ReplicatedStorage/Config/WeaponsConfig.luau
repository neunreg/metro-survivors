--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage.Shared.Types)

export type WeaponId = Types.WeaponId
export type PassiveId = Types.PassiveId
export type WeaponConfig = Types.WeaponConfig
export type WeaponLevelStats = Types.WeaponLevelStats

local WeaponsConfig = {}

WeaponsConfig.MAX_ACTIVE_SLOTS = 6
WeaponsConfig.DEFAULT_STARTER_WEAPON = "Kunai" :: WeaponId
WeaponsConfig.WEAPON_ORDER = {
	"Kunai",
	"Guardian",
	"Forcefield",
	"LightningEmitter",
	"SoccerBall",
} :: { WeaponId }

WeaponsConfig.Weapons = {
	Kunai = {
		id = "Kunai",
		name = "Kunai",
		description = "Auto-aims fast throwing blades at the nearest zombie.",
		evolvedName = "Spirit Shuriken",
		evolvedDescription = "Fires a relentless rapid-fire stream of piercing spectral shurikens.",
		behavior = "NearestProjectile",
		pairedPassiveId = "XPScroll",
		maxLevel = 5,
		evolvedLevel = 6,
		color = Color3.fromRGB(220, 232, 245),
		evolvedColor = Color3.fromRGB(95, 225, 255),
		levels = {
			[1] = {
				damage = 24,
				cooldown = 0.85,
				count = 1,
				range = 65,
				speed = 95,
				radius = 2.2,
				pierce = 1,
				knockback = 4,
			},
			[2] = {
				damage = 32,
				cooldown = 0.78,
				count = 2,
				range = 70,
				speed = 100,
				radius = 2.2,
				pierce = 1,
				knockback = 4,
			},
			[3] = {
				damage = 42,
				cooldown = 0.70,
				count = 2,
				range = 75,
				speed = 105,
				radius = 2.4,
				pierce = 2,
				knockback = 5,
			},
			[4] = {
				damage = 54,
				cooldown = 0.62,
				count = 3,
				range = 80,
				speed = 112,
				radius = 2.4,
				pierce = 2,
				knockback = 5,
			},
			[5] = {
				damage = 68,
				cooldown = 0.54,
				count = 4,
				range = 85,
				speed = 120,
				radius = 2.6,
				pierce = 3,
				knockback = 6,
			},
			[6] = {
				damage = 78,
				cooldown = 0.14,
				count = 1,
				range = 95,
				speed = 145,
				radius = 3.0,
				pierce = 4,
				knockback = 7,
				critChance = 0.2,
				critMultiplier = 1.75,
			},
		},
	},

	Guardian = {
		id = "Guardian",
		name = "Guardian",
		description = "Spinning saw-blades orbit around you, knocking zombies back.",
		evolvedName = "Defender",
		evolvedDescription = "Permanent high-speed ring of heavy blades that shreds and repels hordes.",
		behavior = "Orbit",
		pairedPassiveId = "ExoBracer",
		maxLevel = 5,
		evolvedLevel = 6,
		color = Color3.fromRGB(255, 196, 70),
		evolvedColor = Color3.fromRGB(255, 105, 50),
		levels = {
			[1] = {
				damage = 18,
				cooldown = 5.5,
				count = 2,
				range = 11,
				speed = 3.2,
				radius = 3.0,
				duration = 3.2,
				knockback = 12,
			},
			[2] = {
				damage = 24,
				cooldown = 5.2,
				count = 3,
				range = 12,
				speed = 3.6,
				radius = 3.2,
				duration = 3.5,
				knockback = 14,
			},
			[3] = {
				damage = 32,
				cooldown = 4.9,
				count = 4,
				range = 13,
				speed = 4.0,
				radius = 3.4,
				duration = 3.8,
				knockback = 16,
			},
			[4] = {
				damage = 42,
				cooldown = 4.6,
				count = 5,
				range = 14,
				speed = 4.4,
				radius = 3.6,
				duration = 4.1,
				knockback = 18,
			},
			[5] = {
				damage = 54,
				cooldown = 4.2,
				count = 6,
				range = 15,
				speed = 4.8,
				radius = 3.8,
				duration = 4.4,
				knockback = 20,
			},
			[6] = {
				damage = 72,
				cooldown = 0.1,
				count = 6,
				range = 16.5,
				speed = 6.5,
				radius = 4.2,
				duration = 9999,
				knockback = 28,
			},
		},
	},

	Forcefield = {
		id = "Forcefield",
		name = "Forcefield",
		description = "Emits a constant energy pulse that damages nearby zombies.",
		evolvedName = "Pressure Field",
		evolvedDescription = "Massive pulsing gravity aura that crushes and slows zombies inside.",
		behavior = "Aura",
		pairedPassiveId = "EnergyDrink",
		maxLevel = 5,
		evolvedLevel = 6,
		color = Color3.fromRGB(110, 235, 165),
		evolvedColor = Color3.fromRGB(185, 85, 255),
		levels = {
			[1] = {
				damage = 10,
				cooldown = 0.55,
				count = 1,
				range = 12,
				radius = 12,
				knockback = 2,
			},
			[2] = {
				damage = 15,
				cooldown = 0.52,
				count = 1,
				range = 14,
				radius = 14,
				knockback = 2.5,
			},
			[3] = {
				damage = 22,
				cooldown = 0.48,
				count = 1,
				range = 16,
				radius = 16,
				knockback = 3,
			},
			[4] = {
				damage = 30,
				cooldown = 0.45,
				count = 1,
				range = 18.5,
				radius = 18.5,
				knockback = 3.5,
			},
			[5] = {
				damage = 40,
				cooldown = 0.42,
				count = 1,
				range = 21,
				radius = 21,
				knockback = 4,
			},
			[6] = {
				damage = 64,
				cooldown = 0.35,
				count = 1,
				range = 26,
				radius = 26,
				knockback = 6,
				slowFactor = 0.45,
				duration = 1.2,
			},
		},
	},

	LightningEmitter = {
		id = "LightningEmitter",
		name = "Lightning Emitter",
		description = "Calls down high-voltage AoE bolts onto random nearby zombies.",
		evolvedName = "Supercell",
		evolvedDescription = "Unleashes chaining storm bolts with devastating critical bursts.",
		behavior = "RandomStrike",
		pairedPassiveId = "EnergyCube",
		maxLevel = 5,
		evolvedLevel = 6,
		color = Color3.fromRGB(115, 200, 255),
		evolvedColor = Color3.fromRGB(255, 240, 110),
		levels = {
			[1] = {
				damage = 45,
				cooldown = 2.4,
				count = 1,
				range = 55,
				radius = 7,
				critChance = 0.1,
				critMultiplier = 1.6,
			},
			[2] = {
				damage = 62,
				cooldown = 2.2,
				count = 2,
				range = 60,
				radius = 7.5,
				critChance = 0.12,
				critMultiplier = 1.65,
			},
			[3] = {
				damage = 84,
				cooldown = 2.0,
				count = 3,
				range = 65,
				radius = 8,
				critChance = 0.15,
				critMultiplier = 1.7,
			},
			[4] = {
				damage = 112,
				cooldown = 1.8,
				count = 4,
				range = 70,
				radius = 8.5,
				critChance = 0.18,
				critMultiplier = 1.75,
			},
			[5] = {
				damage = 148,
				cooldown = 1.6,
				count = 5,
				range = 75,
				radius = 9.5,
				critChance = 0.22,
				critMultiplier = 1.85,
			},
			[6] = {
				damage = 210,
				cooldown = 1.15,
				count = 6,
				range = 85,
				radius = 11,
				chainCount = 3,
				critChance = 0.45,
				critMultiplier = 2.25,
			},
		},
	},

	SoccerBall = {
		id = "SoccerBall",
		name = "Soccer Ball",
		description = "Kicks a fast ball that ricochets wildly between zombies.",
		evolvedName = "Quantum Ball",
		evolvedDescription = "Hyper-speed energy spheres that split into mini-balls on impact.",
		behavior = "BounceProjectile",
		pairedPassiveId = "Sneakers",
		maxLevel = 5,
		evolvedLevel = 6,
		color = Color3.fromRGB(245, 245, 245),
		evolvedColor = Color3.fromRGB(65, 255, 215),
		levels = {
			[1] = {
				damage = 28,
				cooldown = 2.6,
				count = 1,
				range = 60,
				speed = 65,
				radius = 3.0,
				duration = 3.0,
				pierce = 4,
				knockback = 8,
			},
			[2] = {
				damage = 38,
				cooldown = 2.4,
				count = 2,
				range = 65,
				speed = 70,
				radius = 3.2,
				duration = 3.3,
				pierce = 5,
				knockback = 9,
			},
			[3] = {
				damage = 50,
				cooldown = 2.2,
				count = 2,
				range = 70,
				speed = 76,
				radius = 3.4,
				duration = 3.6,
				pierce = 6,
				knockback = 10,
			},
			[4] = {
				damage = 66,
				cooldown = 2.0,
				count = 3,
				range = 75,
				speed = 82,
				radius = 3.6,
				duration = 3.9,
				pierce = 7,
				knockback = 11,
			},
			[5] = {
				damage = 85,
				cooldown = 1.8,
				count = 4,
				range = 80,
				speed = 88,
				radius = 3.8,
				duration = 4.2,
				pierce = 8,
				knockback = 12,
			},
			[6] = {
				damage = 115,
				cooldown = 1.35,
				count = 4,
				range = 90,
				speed = 108,
				radius = 4.2,
				duration = 4.8,
				pierce = 12,
				knockback = 15,
				splitCount = 3,
			},
		},
	},
} :: { [WeaponId]: WeaponConfig }

function WeaponsConfig.get(weaponId: WeaponId): WeaponConfig
	return WeaponsConfig.Weapons[weaponId]
end

function WeaponsConfig.getStats(weaponId: WeaponId, level: number): WeaponLevelStats
	local config = WeaponsConfig.Weapons[weaponId]
	local clamped = math.clamp(math.floor(level), 1, config.evolvedLevel)
	return config.levels[clamped]
end

function WeaponsConfig.canEvolve(
	weaponId: WeaponId,
	currentWeaponLevel: number,
	ownedPassives: { [PassiveId]: number }
): boolean
	local config = WeaponsConfig.Weapons[weaponId]
	if currentWeaponLevel ~= config.maxLevel then
		return false
	end
	local passiveLevel = ownedPassives[config.pairedPassiveId]
	return passiveLevel ~= nil and passiveLevel >= 1
end

return WeaponsConfig
