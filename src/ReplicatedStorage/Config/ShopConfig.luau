--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Types = require(ReplicatedStorage.Shared.Types)

export type DevProductKey = Types.DevProductKey
export type GamepassKey = Types.GamepassKey
export type TalentId = Types.TalentId
export type TalentConfig = Types.TalentConfig
export type GearRarity = Types.GearRarity
export type GearSlot = Types.GearSlot

export type DevProductEntry = {
	key: DevProductKey,
	productId: number, -- Replace 0 with your Roblox Developer Product ID
	name: string,
	description: string,
	robuxPrice: number,
	gemAmount: number?,
	durationSeconds: number?,
}

export type GamepassEntry = {
	key: GamepassKey,
	gamepassId: number, -- Replace 0 with your Roblox Gamepass ID
	name: string,
	description: string,
	robuxPrice: number,
}

export type CrateDropRate = {
	rarity: GearRarity,
	chancePercent: number, -- Displayed verbatim on Crate UI for Roblox compliance
}

export type CrateConfig = {
	id: string,
	name: string,
	description: string,
	currency: "Gold" | "Gems",
	cost: number,
	rates: { CrateDropRate },
}

export type GearTemplate = {
	templateId: string,
	name: string,
	slot: GearSlot,
	baseAtk: number,
	baseHp: number,
	baseSpeed: number,
}

local ShopConfig = {}

-- Developer Products (Repeatable Consumables)
ShopConfig.DevProducts = {
	ReviveNuke = {
		key = "ReviveNuke",
		productId = 0,
		name = "Revive + Screen Nuke",
		description = "Respawn at 100% HP and wipe all nearby zombies.",
		robuxPrice = 49,
	},
	RerollCards = {
		key = "RerollCards",
		productId = 0,
		name = "Reroll Upgrade Cards",
		description = "Roll a fresh set of level-up upgrade cards immediately.",
		robuxPrice = 25,
	},
	InstantHealMagnet = {
		key = "InstantHealMagnet",
		productId = 0,
		name = "Instant Full Heal + Magnet",
		description = "Restore 100% HP and pull every XP gem on the map.",
		robuxPrice = 39,
	},
	ServerDoubleLuckGold = {
		key = "ServerDoubleLuckGold",
		productId = 0,
		name = "Server 2x Luck & 2x Gold (15m)",
		description = "Boosts Gold earned and Crate Luck for the entire server for 15 minutes.",
		robuxPrice = 99,
		durationSeconds = 900,
	},
	GemPackSmall = {
		key = "GemPackSmall",
		productId = 0,
		name = "Small Gem Pack",
		description = "150 Gems for Equipment Crates and lobby upgrades.",
		robuxPrice = 99,
		gemAmount = 150,
	},
	GemPackMedium = {
		key = "GemPackMedium",
		productId = 0,
		name = "Medium Gem Pack",
		description = "500 Gems (+bonus) for Equipment Crates.",
		robuxPrice = 299,
		gemAmount = 500,
	},
	GemPackMega = {
		key = "GemPackMega",
		productId = 0,
		name = "Mega Gem Pack",
		description = "1,600 Gems (best value) for Equipment Crates.",
		robuxPrice = 799,
		gemAmount = 1600,
	},
} :: { [DevProductKey]: DevProductEntry }

-- Gamepasses (One-Time Permanent Passes)
ShopConfig.Gamepasses = {
	DoubleSpeed = {
		key = "DoubleSpeed",
		gamepassId = 0,
		name = "2x Game Speed",
		description = "Toggle 2x arena speed during solo runs for faster farming.",
		robuxPrice = 199,
	},
	VipExtraChoice = {
		key = "VipExtraChoice",
		gamepassId = 0,
		name = "+1 Upgrade Choice (VIP)",
		description = "Draft from 4 cards instead of 3 on every level-up + VIP chat tag.",
		robuxPrice = 249,
	},
	AutoMagnet = {
		key = "AutoMagnet",
		gamepassId = 0,
		name = "Auto-Magnet",
		description = "+100% permanent XP pickup radius and periodic map-wide gem pulls.",
		robuxPrice = 149,
	},
	DoubleGoldXp = {
		key = "DoubleGoldXp",
		gamepassId = 0,
		name = "2x Gold & XP",
		description = "Doubles post-run Gold and account XP rewards.",
		robuxPrice = 299,
	},
	StarterSGrade = {
		key = "StarterSGrade",
		gamepassId = 0,
		name = "Starter S-Grade Weapon",
		description = "Unlocks the S-Grade Street Katana skin and +25% starter weapon ATK.",
		robuxPrice = 399,
	},
} :: { [GamepassKey]: GamepassEntry }

-- Permanent Lobby Talent Tree (purchased with Gold)
ShopConfig.Talents = {
	BaseAtk = {
		id = "BaseAtk",
		name = "Combat Training",
		description = "Permanently increases Base ATK by +6% per rank.",
		maxLevel = 20,
		baseCost = 100,
		costGrowth = 1.35,
		perLevelBonus = 0.06,
	},
	BaseHp = {
		id = "BaseHp",
		name = "Kevlar Conditioning",
		description = "Permanently increases Base Max HP by +15 per rank.",
		maxLevel = 20,
		baseCost = 100,
		costGrowth = 1.35,
		perLevelBonus = 15,
	},
	StartingGold = {
		id = "StartingGold",
		name = "Street Scavenger",
		description = "Grants +25 bonus Gold at the start of every run per rank.",
		maxLevel = 15,
		baseCost = 120,
		costGrowth = 1.40,
		perLevelBonus = 25,
	},
} :: { [TalentId]: TalentConfig }

ShopConfig.TALENT_ORDER = {
	"BaseAtk",
	"BaseHp",
	"StartingGold",
} :: { TalentId }

-- Equipment Crates (exact drop-rate percentages always sum to 100%)
ShopConfig.Crates = {
	Standard = {
		id = "Standard",
		name = "City Supply Crate",
		description = "Reliable street gear funded with Gold.",
		currency = "Gold",
		cost = 250,
		rates = {
			{ rarity = "Common", chancePercent = 65 },
			{ rarity = "Rare", chancePercent = 27 },
			{ rarity = "Epic", chancePercent = 7 },
			{ rarity = "Legendary", chancePercent = 1 },
		},
	},
	Elite = {
		id = "Elite",
		name = "Tactical Gem Crate",
		description = "High-tier military gear with boosted Epic & Legendary odds.",
		currency = "Gems",
		cost = 120,
		rates = {
			{ rarity = "Common", chancePercent = 25 },
			{ rarity = "Rare", chancePercent = 45 },
			{ rarity = "Epic", chancePercent = 23 },
			{ rarity = "Legendary", chancePercent = 7 },
		},
	},
} :: { [string]: CrateConfig }

ShopConfig.RARITY_ORDER = {
	"Common",
	"Rare",
	"Epic",
	"Legendary",
} :: { GearRarity }

ShopConfig.RARITY_MULTIPLIERS = {
	Common = 1.0,
	Rare = 1.6,
	Epic = 2.5,
	Legendary = 4.0,
} :: { [GearRarity]: number }

ShopConfig.RARITY_COLORS = {
	Common = Color3.fromRGB(180, 190, 200),
	Rare = Color3.fromRGB(70, 165, 255),
	Epic = Color3.fromRGB(185, 95, 255),
	Legendary = Color3.fromRGB(255, 195, 50),
} :: { [GearRarity]: Color3 }

-- Merge 3 duplicates of same template + rarity -> next rarity tier
ShopConfig.MERGE_REQUIRED_COUNT = 3

ShopConfig.GearTemplates = {
	{
		templateId = "StreetKunai",
		name = "Street Kunai Kit",
		slot = "Weapon",
		baseAtk = 8,
		baseHp = 0,
		baseSpeed = 0,
	},
	{
		templateId = "RiotVest",
		name = "Riot Kevlar Vest",
		slot = "Armor",
		baseAtk = 0,
		baseHp = 30,
		baseSpeed = 0,
	},
	{
		templateId = "MetroRunners",
		name = "Metro Runner Boots",
		slot = "Boots",
		baseAtk = 0,
		baseHp = 10,
		baseSpeed = 0.04,
	},
	{
		templateId = "TacticalWatch",
		name = "Tactical Chrono Watch",
		slot = "Accessory",
		baseAtk = 4,
		baseHp = 15,
		baseSpeed = 0.02,
	},
} :: { GearTemplate }

-- AFK Patrol offline earnings (capped at 12 hours)
ShopConfig.AfkPatrol = {
	goldPerMinute = 3,
	maxOfflineSeconds = 12 * 60 * 60,
	minClaimSeconds = 60,
}

function ShopConfig.getTalentCost(talentId: TalentId, currentLevel: number): number
	local talent = ShopConfig.Talents[talentId]
	return math.floor(talent.baseCost * (talent.costGrowth ^ currentLevel))
end

function ShopConfig.getNextRarity(rarity: GearRarity): GearRarity?
	for i = 1, #ShopConfig.RARITY_ORDER - 1 do
		if ShopConfig.RARITY_ORDER[i] == rarity then
			return ShopConfig.RARITY_ORDER[i + 1]
		end
	end
	return nil
end

function ShopConfig.findDevProductById(productId: number): DevProductEntry?
	if productId <= 0 then
		return nil
	end
	for _, entry in ShopConfig.DevProducts do
		if entry.productId == productId then
			return entry
		end
	end
	return nil
end

return ShopConfig
