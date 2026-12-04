--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage.Shared.Types)

export type PassiveId = Types.PassiveId
export type PassiveConfig = Types.PassiveConfig
export type WeaponId = Types.WeaponId

local PassivesConfig = {}

PassivesConfig.MAX_PASSIVE_SLOTS = 6

PassivesConfig.PASSIVE_ORDER = {
	"XPScroll",
	"ExoBracer",
	"EnergyDrink",
	"EnergyCube",
	"Sneakers",
	"HiPowerBullet",
	"FitnessGuide",
	"Magnet",
} :: { PassiveId }

PassivesConfig.Passives = {
	XPScroll = {
		id = "XPScroll",
		name = "XP Scroll",
		description = "Increases XP gained from gems by +10% per level. Evolves Kunai.",
		statKey = "XpGainMult",
		perLevelBonus = 0.10,
		maxLevel = 5,
		pairedWeaponId = "Kunai",
		color = Color3.fromRGB(90, 215, 255),
	},

	ExoBracer = {
		id = "ExoBracer",
		name = "Exo-Bracer",
		description = "Increases weapon effect duration by +12% per level. Evolves Guardian.",
		statKey = "DurationMult",
		perLevelBonus = 0.12,
		maxLevel = 5,
		pairedWeaponId = "Guardian",
		color = Color3.fromRGB(255, 175, 70),
	},

	EnergyDrink = {
		id = "EnergyDrink",
		name = "Energy Drink",
		description = "Restores +1.5% Max HP per second per level. Evolves Forcefield.",
		statKey = "HpRegenPerSec",
		perLevelBonus = 0.015,
		maxLevel = 5,
		pairedWeaponId = "Forcefield",
		color = Color3.fromRGB(95, 240, 145),
	},

	EnergyCube = {
		id = "EnergyCube",
		name = "Energy Cube",
		description = "Reduces all weapon cooldowns by 8% per level. Evolves Lightning Emitter.",
		statKey = "CooldownMult",
		perLevelBonus = -0.08,
		maxLevel = 5,
		pairedWeaponId = "LightningEmitter",
		color = Color3.fromRGB(130, 175, 255),
	},

	Sneakers = {
		id = "Sneakers",
		name = "Sneakers",
		description = "Increases movement speed by +10% per level. Evolves Soccer Ball.",
		statKey = "MoveSpeedMult",
		perLevelBonus = 0.10,
		maxLevel = 5,
		pairedWeaponId = "SoccerBall",
		color = Color3.fromRGB(255, 110, 110),
	},

	HiPowerBullet = {
		id = "HiPowerBullet",
		name = "Hi-Power Bullet",
		description = "Increases all weapon damage by +12% per level.",
		statKey = "DamageMult",
		perLevelBonus = 0.12,
		maxLevel = 5,
		pairedWeaponId = nil,
		color = Color3.fromRGB(255, 85, 65),
	},

	FitnessGuide = {
		id = "FitnessGuide",
		name = "Fitness Guide",
		description = "Increases Max HP by +20% per level.",
		statKey = "MaxHpMult",
		perLevelBonus = 0.20,
		maxLevel = 5,
		pairedWeaponId = nil,
		color = Color3.fromRGB(255, 125, 185),
	},

	Magnet = {
		id = "Magnet",
		name = "Hi-Power Magnet",
		description = "Increases XP gem pickup radius by +30% per level.",
		statKey = "PickupRadiusMult",
		perLevelBonus = 0.30,
		maxLevel = 5,
		pairedWeaponId = nil,
		color = Color3.fromRGB(190, 125, 255),
	},
} :: { [PassiveId]: PassiveConfig }

function PassivesConfig.get(passiveId: PassiveId): PassiveConfig
	return PassivesConfig.Passives[passiveId]
end

function PassivesConfig.getBonus(passiveId: PassiveId, level: number): number
	local config = PassivesConfig.Passives[passiveId]
	local clamped = math.clamp(math.floor(level), 0, config.maxLevel)
	return config.perLevelBonus * clamped
end

return PassivesConfig
