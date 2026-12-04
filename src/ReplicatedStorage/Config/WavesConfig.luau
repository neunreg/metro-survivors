--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage.Shared.Types)

export type WaveSegment = Types.WaveSegment
export type SwarmEvent = Types.SwarmEvent
export type BossSpawnEvent = Types.BossSpawnEvent
export type CrateDropKind = Types.CrateDropKind

local WavesConfig = {}

-- 8-minute City Block run
WavesConfig.RUN_DURATION_SECONDS = 480
WavesConfig.ARENA_SIZE = 240
WavesConfig.ARENA_HALF_SIZE = 120
WavesConfig.FINAL_BOSS_RING_RADIUS = 120
WavesConfig.SPAWN_RING_MIN = 48
WavesConfig.SPAWN_RING_MAX = 68

-- Player baseline stats & co-op scaling
WavesConfig.BASE_PLAYER_HP = 120
WavesConfig.BASE_PLAYER_SPEED = 20
WavesConfig.BASE_PICKUP_RADIUS = 10
WavesConfig.COOP_HP_SCALE_PER_PLAYER = 0.45
WavesConfig.COOP_DENSITY_SCALE_PER_PLAYER = 0.35
WavesConfig.COOP_GOLD_BONUS_PER_TEAMMATE = 0.15
WavesConfig.COOP_LEVELUP_SHIELD_SECONDS = 5
WavesConfig.COOP_LEVELUP_AUTOPICK_SECONDS = 12
WavesConfig.REVIVE_COUNTDOWN_SECONDS = 10

-- Destructible sidewalk supply crates
WavesConfig.CRATE_SPAWN_INTERVAL = 18
WavesConfig.MAX_ACTIVE_CRATES = 10
WavesConfig.CRATE_HP = 25
WavesConfig.CRATE_DROP_WEIGHTS = {
	{ kind = "Gold" :: CrateDropKind, weight = 45, value = 25 },
	{ kind = "Meat" :: CrateDropKind, weight = 28, value = 0.30 }, -- +30% Max HP
	{ kind = "Magnet" :: CrateDropKind, weight = 17, value = 1 },
	{ kind = "Bomb" :: CrateDropKind, weight = 10, value = 1 },
}

-- Escalating 8-minute timeline
WavesConfig.Segments = {
	{
		startTime = 0,
		endTime = 60,
		spawnInterval = 1.10,
		batchSize = 4,
		maxActive = 65,
		hpMultiplier = 1.0,
		speedMultiplier = 1.0,
		pool = {
			{ enemyId = "CityWalker", weight = 100 },
		},
	},
	{
		startTime = 60,
		endTime = 120,
		spawnInterval = 0.95,
		batchSize = 5,
		maxActive = 110,
		hpMultiplier = 1.2,
		speedMultiplier = 1.02,
		pool = {
			{ enemyId = "CityWalker", weight = 72 },
			{ enemyId = "StreetRunner", weight = 28 },
		},
	},
	{
		startTime = 120,
		endTime = 180,
		spawnInterval = 0.85,
		batchSize = 6,
		maxActive = 155,
		hpMultiplier = 1.5,
		speedMultiplier = 1.05,
		pool = {
			{ enemyId = "CityWalker", weight = 52 },
			{ enemyId = "StreetRunner", weight = 30 },
			{ enemyId = "RiotBrute", weight = 18 },
		},
	},
	{
		startTime = 180,
		endTime = 240,
		spawnInterval = 0.78,
		batchSize = 7,
		maxActive = 195,
		hpMultiplier = 1.9,
		speedMultiplier = 1.08,
		pool = {
			{ enemyId = "CityWalker", weight = 36 },
			{ enemyId = "StreetRunner", weight = 28 },
			{ enemyId = "RiotBrute", weight = 22 },
			{ enemyId = "ToxicSpitter", weight = 14 },
		},
	},
	{
		startTime = 240,
		endTime = 300,
		spawnInterval = 0.70,
		batchSize = 8,
		maxActive = 235,
		hpMultiplier = 2.4,
		speedMultiplier = 1.10,
		pool = {
			{ enemyId = "CityWalker", weight = 25 },
			{ enemyId = "StreetRunner", weight = 35 },
			{ enemyId = "RiotBrute", weight = 22 },
			{ enemyId = "ToxicSpitter", weight = 18 },
		},
	},
	{
		startTime = 300,
		endTime = 360,
		spawnInterval = 0.62,
		batchSize = 9,
		maxActive = 275,
		hpMultiplier = 3.1,
		speedMultiplier = 1.12,
		pool = {
			{ enemyId = "CityWalker", weight = 18 },
			{ enemyId = "StreetRunner", weight = 32 },
			{ enemyId = "RiotBrute", weight = 28 },
			{ enemyId = "ToxicSpitter", weight = 22 },
		},
	},
	{
		startTime = 360,
		endTime = 420,
		spawnInterval = 0.56,
		batchSize = 10,
		maxActive = 310,
		hpMultiplier = 4.0,
		speedMultiplier = 1.15,
		pool = {
			{ enemyId = "StreetRunner", weight = 36 },
			{ enemyId = "RiotBrute", weight = 34 },
			{ enemyId = "ToxicSpitter", weight = 30 },
		},
	},
	{
		startTime = 420,
		endTime = 480,
		spawnInterval = 0.50,
		batchSize = 12,
		maxActive = 350,
		hpMultiplier = 5.2,
		speedMultiplier = 1.18,
		pool = {
			{ enemyId = "StreetRunner", weight = 34 },
			{ enemyId = "RiotBrute", weight = 38 },
			{ enemyId = "ToxicSpitter", weight = 28 },
		},
	},
} :: { WaveSegment }

-- Timed dense swarm rushes (1:30 & 4:30)
WavesConfig.SwarmEvents = {
	{
		id = "SwarmRush1",
		triggerTime = 90,
		enemyId = "StreetRunner",
		count = 45,
		spawnRadius = 56,
		announcement = "SWARM ALERT! Street Runners incoming!",
	},
	{
		id = "SwarmRush2",
		triggerTime = 270,
		enemyId = "StreetRunner",
		count = 75,
		spawnRadius = 58,
		announcement = "MEGA SWARM! Hold the street!",
	},
} :: { SwarmEvent }

-- Mini-Bosses (3:00 & 6:00) and Final Boss (8:00)
WavesConfig.BossEvents = {
	{
		id = "MiniBoss1",
		triggerTime = 180,
		enemyId = "ButcherBoss",
		isFinalBoss = false,
		dropsLuckyChest = true,
		arenaLockRadius = nil,
		announcement = "MINI-BOSS: Butcher Boss has entered the block!",
	},
	{
		id = "MiniBoss2",
		triggerTime = 360,
		enemyId = "ButcherBoss",
		isFinalBoss = false,
		dropsLuckyChest = true,
		arenaLockRadius = nil,
		announcement = "MINI-BOSS: Enraged Butcher Boss approaches!",
	},
	{
		id = "FinalBoss",
		triggerTime = 480,
		enemyId = "ApexMutant",
		isFinalBoss = true,
		dropsLuckyChest = false,
		arenaLockRadius = 120,
		announcement = "FINAL BOSS: Apex Mutant! Perimeter barricades locked!",
	},
} :: { BossSpawnEvent }

function WavesConfig.getSegment(elapsedSeconds: number): WaveSegment
	local segments = WavesConfig.Segments
	for i = 1, #segments do
		local seg = segments[i]
		if elapsedSeconds >= seg.startTime and elapsedSeconds < seg.endTime then
			return seg
		end
	end
	return segments[#segments]
end

function WavesConfig.getXpForLevel(level: number): number
	-- Smooth Survivor.io-style XP curve: fast early drafts, steady late scaling
	return math.floor(30 + (level - 1) * 22 + (level - 1) * (level - 1) * 4)
end

return WavesConfig
