--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage.Shared.Types)

export type EnemyId = Types.EnemyId
export type EnemyConfig = Types.EnemyConfig
export type GemTier = Types.GemTier

local EnemiesConfig = {}

EnemiesConfig.GEM_VALUES = {
	Green = 10,
	Blue = 30,
	Gold = 100,
} :: { [GemTier]: number }

EnemiesConfig.GEM_COLORS = {
	Green = Color3.fromRGB(70, 235, 115),
	Blue = Color3.fromRGB(65, 175, 255),
	Gold = Color3.fromRGB(255, 210, 55),
} :: { [GemTier]: Color3 }

EnemiesConfig.Enemies = {
	CityWalker = {
		id = "CityWalker",
		name = "City Walker",
		role = "Fodder",
		maxHp = 35,
		speed = 10.5,
		damage = 8,
		radius = 2.0,
		xpTier = "Green",
		xpValue = 10,
		goldDrop = 1,
		knockbackResistance = 0.0,
		color = Color3.fromRGB(108, 158, 92),
		accentColor = Color3.fromRGB(78, 86, 98),
		scale = Vector3.new(1, 1, 1),
		isBoss = false,
	},

	StreetRunner = {
		id = "StreetRunner",
		name = "Street Runner",
		role = "Swarm",
		maxHp = 26,
		speed = 17.5,
		damage = 10,
		radius = 1.8,
		xpTier = "Green",
		xpValue = 10,
		goldDrop = 2,
		knockbackResistance = 0.05,
		color = Color3.fromRGB(178, 148, 148),
		accentColor = Color3.fromRGB(185, 42, 52),
		scale = Vector3.new(0.9, 0.95, 0.9),
		isBoss = false,
	},

	RiotBrute = {
		id = "RiotBrute",
		name = "Riot Brute",
		role = "Tank",
		maxHp = 190,
		speed = 8.5,
		damage = 18,
		radius = 3.1,
		xpTier = "Blue",
		xpValue = 30,
		goldDrop = 5,
		knockbackResistance = 0.75,
		color = Color3.fromRGB(72, 95, 76),
		accentColor = Color3.fromRGB(36, 44, 58),
		scale = Vector3.new(1.55, 1.5, 1.55),
		isBoss = false,
	},

	ToxicSpitter = {
		id = "ToxicSpitter",
		name = "Toxic Spitter",
		role = "Ranged",
		maxHp = 75,
		speed = 11.0,
		damage = 14,
		radius = 2.1,
		xpTier = "Blue",
		xpValue = 30,
		goldDrop = 4,
		knockbackResistance = 0.2,
		attackRange = 35,
		projectileSpeed = 32,
		projectileCooldown = 2.6,
		color = Color3.fromRGB(92, 245, 95),
		accentColor = Color3.fromRGB(225, 210, 45),
		scale = Vector3.new(1.05, 1.05, 1.05),
		isBoss = false,
	},

	ButcherBoss = {
		id = "ButcherBoss",
		name = "Butcher Boss",
		role = "MiniBoss",
		maxHp = 2600,
		speed = 12.0,
		damage = 28,
		radius = 4.6,
		xpTier = "Gold",
		xpValue = 100,
		goldDrop = 60,
		knockbackResistance = 0.92,
		attackRange = 45,
		projectileSpeed = 38,
		projectileCooldown = 3.8,
		dashCooldown = 5.5,
		dashSpeed = 38,
		dashDuration = 0.75,
		telegraphDuration = 0.9,
		color = Color3.fromRGB(132, 165, 108),
		accentColor = Color3.fromRGB(165, 32, 32),
		scale = Vector3.new(2.4, 2.4, 2.4),
		isBoss = true,
	},

	ApexMutant = {
		id = "ApexMutant",
		name = "Apex Mutant",
		role = "FinalBoss",
		maxHp = 11500,
		speed = 13.5,
		damage = 38,
		radius = 5.8,
		xpTier = "Gold",
		xpValue = 100,
		goldDrop = 250,
		knockbackResistance = 0.98,
		attackRange = 65,
		projectileSpeed = 42,
		projectileCooldown = 2.4,
		dashCooldown = 4.5,
		dashSpeed = 46,
		dashDuration = 0.85,
		telegraphDuration = 0.85,
		arenaLockRadius = 120,
		color = Color3.fromRGB(78, 52, 118),
		accentColor = Color3.fromRGB(95, 255, 120),
		scale = Vector3.new(3.2, 3.3, 3.2),
		isBoss = true,
	},
} :: { [EnemyId]: EnemyConfig }

function EnemiesConfig.get(enemyId: EnemyId): EnemyConfig
	return EnemiesConfig.Enemies[enemyId]
end

return EnemiesConfig
