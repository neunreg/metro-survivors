--!strict

export type WeaponId =
	"Kunai"
	| "Guardian"
	| "Forcefield"
	| "LightningEmitter"
	| "SoccerBall"

export type PassiveId =
	"XPScroll"
	| "ExoBracer"
	| "EnergyDrink"
	| "EnergyCube"
	| "Sneakers"
	| "HiPowerBullet"
	| "FitnessGuide"
	| "Magnet"

export type WeaponBehavior =
	"NearestProjectile"
	| "Orbit"
	| "Aura"
	| "RandomStrike"
	| "BounceProjectile"

export type WeaponLevelStats = {
	damage: number,
	cooldown: number,
	count: number,
	range: number,
	speed: number?,
	radius: number?,
	duration: number?,
	pierce: number?,
	knockback: number?,
	slowFactor: number?,
	chainCount: number?,
	splitCount: number?,
	critChance: number?,
	critMultiplier: number?,
}

export type WeaponConfig = {
	id: WeaponId,
	name: string,
	description: string,
	evolvedName: string,
	evolvedDescription: string,
	behavior: WeaponBehavior,
	pairedPassiveId: PassiveId,
	maxLevel: number,
	evolvedLevel: number,
	color: Color3,
	evolvedColor: Color3,
	levels: { [number]: WeaponLevelStats },
}

export type PassiveStatKey =
	"XpGainMult"
	| "DurationMult"
	| "HpRegenPerSec"
	| "CooldownMult"
	| "MoveSpeedMult"
	| "DamageMult"
	| "MaxHpMult"
	| "PickupRadiusMult"

export type PassiveConfig = {
	id: PassiveId,
	name: string,
	description: string,
	statKey: PassiveStatKey,
	perLevelBonus: number,
	maxLevel: number,
	pairedWeaponId: WeaponId?,
	color: Color3,
}

export type EnemyId =
	"CityWalker"
	| "StreetRunner"
	| "RiotBrute"
	| "ToxicSpitter"
	| "ButcherBoss"
	| "ApexMutant"

export type EnemyRole =
	"Fodder"
	| "Swarm"
	| "Tank"
	| "Ranged"
	| "MiniBoss"
	| "FinalBoss"

export type GemTier = "Green" | "Blue" | "Gold"

export type CrateDropKind = "Magnet" | "Meat" | "Bomb" | "Gold"

export type EnemyConfig = {
	id: EnemyId,
	name: string,
	role: EnemyRole,
	maxHp: number,
	speed: number,
	damage: number,
	radius: number,
	xpTier: GemTier,
	xpValue: number,
	goldDrop: number,
	knockbackResistance: number,
	attackRange: number?,
	projectileSpeed: number?,
	projectileCooldown: number?,
	dashCooldown: number?,
	dashSpeed: number?,
	dashDuration: number?,
	telegraphDuration: number?,
	arenaLockRadius: number?,
	color: Color3,
	accentColor: Color3,
	scale: Vector3,
	isBoss: boolean,
}

export type EnemyState = {
	id: number,
	typeId: EnemyId,
	x: number,
	z: number,
	vx: number,
	vz: number,
	hp: number,
	maxHp: number,
	speed: number,
	radius: number,
	damage: number,
	knockbackResistance: number,
	attackTimer: number,
	specialTimer: number,
	slowTimer: number,
	slowFactor: number,
	alive: boolean,
}

export type EnemySnapshotItem = {
	id: number,
	typeId: EnemyId,
	x: number,
	z: number,
	hpRatio: number,
}

export type CombatVFXPayload = {
	kind: string,
	origin: Vector3,
	target: Vector3?,
	radius: number?,
	damage: number?,
	isCrit: boolean?,
	color: Color3?,
}

export type GemEventItem = {
	gemId: number,
	x: number,
	z: number,
	tier: GemTier,
}

export type GemEventPayload = {
	action: "Spawn" | "Collect" | "MagnetAll" | "Clear",
	gems: { GemEventItem }?,
	gemIds: { number }?,
	collectorUserId: number?,
}

export type UpgradeChoiceKind = "Weapon" | "Passive" | "Evolution" | "Consumable"

export type UpgradeChoice = {
	kind: UpgradeChoiceKind,
	id: string,
	title: string,
	description: string,
	currentLevel: number,
	nextLevel: number,
	isNew: boolean,
	isEvolution: boolean,
	pairedWith: string?,
}

export type LevelUpOfferPayload = {
	choices: { UpgradeChoice },
	canReroll: boolean,
	expiresAt: number?,
}

export type PickUpgradePayload = {
	choiceIndex: number,
}

export type RunState = "Lobby" | "Playing" | "Boss" | "Victory" | "Defeat"

export type RunStats = {
	elapsed: number,
	kills: number,
	level: number,
	xp: number,
	xpToNext: number,
	hp: number,
	maxHp: number,
	goldEarned: number,
	activeWeapons: { [WeaponId]: number },
	passives: { [PassiveId]: number },
	shieldUntil: number?,
}

export type RunStateChangedPayload = {
	state: RunState,
	timer: number,
	stats: RunStats?,
}

export type WeightedEnemyEntry = {
	enemyId: EnemyId,
	weight: number,
}

export type WaveSegment = {
	startTime: number,
	endTime: number,
	spawnInterval: number,
	batchSize: number,
	maxActive: number,
	hpMultiplier: number,
	speedMultiplier: number,
	pool: { WeightedEnemyEntry },
}

export type SwarmEvent = {
	id: string,
	triggerTime: number,
	enemyId: EnemyId,
	count: number,
	spawnRadius: number,
	announcement: string,
}

export type BossSpawnEvent = {
	id: string,
	triggerTime: number,
	enemyId: EnemyId,
	isFinalBoss: boolean,
	dropsLuckyChest: boolean,
	arenaLockRadius: number?,
	announcement: string,
}

export type GearRarity = "Common" | "Rare" | "Epic" | "Legendary"

export type GearSlot = "Weapon" | "Armor" | "Boots" | "Accessory"

export type GearItem = {
	uid: string,
	templateId: string,
	name: string,
	slot: GearSlot,
	rarity: GearRarity,
	atkBonus: number,
	hpBonus: number,
	speedBonus: number,
}

export type TalentId = "BaseAtk" | "BaseHp" | "StartingGold"

export type TalentConfig = {
	id: TalentId,
	name: string,
	description: string,
	maxLevel: number,
	baseCost: number,
	costGrowth: number,
	perLevelBonus: number,
}

export type DevProductKey =
	"ReviveNuke"
	| "RerollCards"
	| "InstantHealMagnet"
	| "ServerDoubleLuckGold"
	| "GemPackSmall"
	| "GemPackMedium"
	| "GemPackMega"

export type GamepassKey =
	"DoubleSpeed"
	| "VipExtraChoice"
	| "AutoMagnet"
	| "DoubleGoldXp"
	| "StarterSGrade"

export type PlayerProfile = {
	gold: number,
	gems: number,
	accountXp: number,
	talents: { [TalentId]: number },
	inventory: { GearItem },
	equipped: { [GearSlot]: string? },
	lastLogoutTime: number,
	processedReceipts: { [string]: boolean },
}

export type RequestActionKind =
	"StartRun"
	| "BuyTalent"
	| "OpenCrate"
	| "EquipGear"
	| "MergeGear"
	| "ClaimPatrol"
	| "GetProfile"
	| "ToggleDoubleSpeed"

return nil
