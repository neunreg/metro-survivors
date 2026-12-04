--!strict

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Types = require(ReplicatedStorage.Shared.Types)
local ShopConfig = require(ReplicatedStorage.Config.ShopConfig)

export type PlayerProfile = Types.PlayerProfile
export type GearItem = Types.GearItem
export type GearRarity = Types.GearRarity
export type GearSlot = Types.GearSlot
export type TalentId = Types.TalentId

export type MetaBonuses = {
	atkMultBonus: number,
	flatAtkBonus: number,
	flatHpBonus: number,
	moveSpeedBonus: number,
	startingGold: number,
}

type StoredEnvelope = {
	sessionId: string?,
	lockedAt: number?,
	data: PlayerProfile,
}

local DATASTORE_NAME = "MetroSurvivors_PlayerData_v1"
local KEY_PREFIX = "player_"
local MAX_RETRIES = 4
local RETRY_BASE_DELAY = 0.6
local STALE_LOCK_SECONDS = 30 * 60
local AUTO_SAVE_INTERVAL = 120
local MAX_STORED_RECEIPTS = 150

local SERVER_SESSION_ID = if game.JobId ~= "" then game.JobId else HttpService:GenerateGUID(false)

local DataManager = {}

local _dataStore: DataStore? = nil
local _storeAvailable = false
local _initialized = false
local _shuttingDown = false
local _profiles: { [number]: PlayerProfile } = {}
local _dirty: { [number]: boolean } = {}
local _loading: { [number]: boolean } = {}
local _rng = Random.new()

local function initDataStore()
	local ok, storeOrErr = pcall(function()
		return DataStoreService:GetDataStore(DATASTORE_NAME)
	end)
	if ok and storeOrErr then
		_dataStore = storeOrErr
		_storeAvailable = true
	else
		_dataStore = nil
		_storeAvailable = false
		warn("[DataManager] DataStore unavailable (Studio API access may be disabled); using in-memory profiles.", storeOrErr)
	end
end

local function createDefaultProfile(): PlayerProfile
	return {
		gold = 0,
		gems = 0,
		accountXp = 0,
		talents = {
			BaseAtk = 0,
			BaseHp = 0,
			StartingGold = 0,
		},
		inventory = {},
		equipped = {
			Weapon = nil,
			Armor = nil,
			Boots = nil,
			Accessory = nil,
		},
		lastLogoutTime = os.time(),
		processedReceipts = {},
	}
end

local function deepCopyProfile(profile: PlayerProfile): PlayerProfile
	local talentsCopy: { [TalentId]: number } = {
		BaseAtk = profile.talents.BaseAtk or 0,
		BaseHp = profile.talents.BaseHp or 0,
		StartingGold = profile.talents.StartingGold or 0,
	}

	local inventoryCopy: { GearItem } = table.create(#profile.inventory)
	for i = 1, #profile.inventory do
		local item = profile.inventory[i]
		inventoryCopy[i] = {
			uid = item.uid,
			templateId = item.templateId,
			name = item.name,
			slot = item.slot,
			rarity = item.rarity,
			atkBonus = item.atkBonus,
			hpBonus = item.hpBonus,
			speedBonus = item.speedBonus,
		}
	end

	local equippedCopy: { [GearSlot]: string? } = {
		Weapon = profile.equipped.Weapon,
		Armor = profile.equipped.Armor,
		Boots = profile.equipped.Boots,
		Accessory = profile.equipped.Accessory,
	}

	local receiptsCopy: { [string]: boolean } = {}
	for k, v in profile.processedReceipts do
		if v then
			receiptsCopy[k] = true
		end
	end

	return {
		gold = profile.gold,
		gems = profile.gems,
		accountXp = profile.accountXp,
		talents = talentsCopy,
		inventory = inventoryCopy,
		equipped = equippedCopy,
		lastLogoutTime = profile.lastLogoutTime,
		processedReceipts = receiptsCopy,
	}
end

local function reconcileProfile(raw: any): PlayerProfile
	local defaults = createDefaultProfile()
	if typeof(raw) ~= "table" then
		return defaults
	end

	if typeof(raw.gold) == "number" and raw.gold >= 0 then
		defaults.gold = math.floor(raw.gold)
	end
	if typeof(raw.gems) == "number" and raw.gems >= 0 then
		defaults.gems = math.floor(raw.gems)
	end
	if typeof(raw.accountXp) == "number" and raw.accountXp >= 0 then
		defaults.accountXp = math.floor(raw.accountXp)
	end
	if typeof(raw.lastLogoutTime) == "number" and raw.lastLogoutTime > 0 then
		defaults.lastLogoutTime = math.floor(raw.lastLogoutTime)
	end

	if typeof(raw.talents) == "table" then
		for _, talentId in ShopConfig.TALENT_ORDER do
			local value = raw.talents[talentId]
			if typeof(value) == "number" and value >= 0 then
				local maxLvl = ShopConfig.Talents[talentId].maxLevel
				defaults.talents[talentId] = math.clamp(math.floor(value), 0, maxLvl)
			end
		end
	end

	if typeof(raw.inventory) == "table" then
		for _, item in raw.inventory do
			if typeof(item) == "table" and typeof(item.uid) == "string" and typeof(item.templateId) == "string" then
				table.insert(defaults.inventory, {
					uid = item.uid,
					templateId = item.templateId,
					name = if typeof(item.name) == "string" then item.name else item.templateId,
					slot = item.slot :: GearSlot,
					rarity = item.rarity :: GearRarity,
					atkBonus = if typeof(item.atkBonus) == "number" then item.atkBonus else 0,
					hpBonus = if typeof(item.hpBonus) == "number" then item.hpBonus else 0,
					speedBonus = if typeof(item.speedBonus) == "number" then item.speedBonus else 0,
				})
			end
		end
	end

	if typeof(raw.equipped) == "table" then
		local slots: { GearSlot } = { "Weapon", "Armor", "Boots", "Accessory" }
		for _, slot in slots do
			local uid = raw.equipped[slot]
			if typeof(uid) == "string" then
				defaults.equipped[slot] = uid
			end
		end
	end

	if typeof(raw.processedReceipts) == "table" then
		local count = 0
		for receiptKey, flag in raw.processedReceipts do
			if typeof(receiptKey) == "string" and flag == true then
				defaults.processedReceipts[receiptKey] = true
				count += 1
				if count >= MAX_STORED_RECEIPTS then
					break
				end
			end
		end
	end

	return defaults
end

local function trimReceipts(profile: PlayerProfile)
	local keys: { string } = {}
	for k, v in profile.processedReceipts do
		if v then
			table.insert(keys, k)
		end
	end
	local excess = #keys - MAX_STORED_RECEIPTS
	if excess > 0 then
		for i = 1, excess do
			profile.processedReceipts[keys[i]] = nil
		end
	end
end

local function buildGearItem(template: ShopConfig.GearTemplate, rarity: GearRarity): GearItem
	local mult = ShopConfig.RARITY_MULTIPLIERS[rarity] or 1.0
	return {
		uid = HttpService:GenerateGUID(false),
		templateId = template.templateId,
		name = template.name,
		slot = template.slot,
		rarity = rarity,
		atkBonus = math.floor(template.baseAtk * mult + 0.5),
		hpBonus = math.floor(template.baseHp * mult + 0.5),
		speedBonus = math.floor(template.baseSpeed * mult * 1000 + 0.5) / 1000,
	}
end

local function findTemplateById(templateId: string): ShopConfig.GearTemplate?
	for _, tmpl in ShopConfig.GearTemplates do
		if tmpl.templateId == templateId then
			return tmpl
		end
	end
	return nil
end

local function retryDataStore<T>(operation: () -> T): (boolean, T | any)
	local lastErr: any = nil
	for attempt = 1, MAX_RETRIES do
		local ok, result = pcall(operation)
		if ok then
			return true, result
		end
		lastErr = result
		if attempt < MAX_RETRIES then
			task.wait(RETRY_BASE_DELAY * (2 ^ (attempt - 1)))
		end
	end
	return false, lastErr
end

function DataManager.init()
	if _initialized then
		return
	end
	_initialized = true
	initDataStore()

	-- Periodic background auto-save for dirty profiles
	task.spawn(function()
		while not _shuttingDown do
			task.wait(AUTO_SAVE_INTERVAL)
			if _shuttingDown then
				break
			end
			for _, player in Players:GetPlayers() do
				if _dirty[player.UserId] then
					DataManager.savePlayer(player, false)
				end
			end
		end
	end)

	-- Ensure all active profiles save and release session locks on server shutdown
	game:BindToClose(function()
		_shuttingDown = true
		local remaining = 0
		for _, player in Players:GetPlayers() do
			local profile = _profiles[player.UserId]
			if profile then
				profile.lastLogoutTime = os.time()
				remaining += 1
				task.spawn(function()
					DataManager.savePlayer(player, true)
					remaining -= 1
				end)
			end
		end

		local deadline = os.clock() + (if RunService:IsStudio() then 5 else 25)
		while remaining > 0 and os.clock() < deadline do
			task.wait(0.1)
		end
	end)
end

function DataManager.loadPlayer(player: Player): PlayerProfile
	local userId = player.UserId
	if _profiles[userId] then
		return _profiles[userId]
	end
	if _loading[userId] then
		while _loading[userId] do
			task.wait(0.05)
		end
		if _profiles[userId] then
			return _profiles[userId]
		end
	end

	_loading[userId] = true
	local profile: PlayerProfile = createDefaultProfile()

	if _storeAvailable and _dataStore then
		local store = _dataStore
		local key = KEY_PREFIX .. tostring(userId)
		local now = os.time()
		local lockConflict = false

		local ok, result = retryDataStore(function()
			return store:UpdateAsync(key, function(oldValue: any): any
				local envelope: StoredEnvelope? = if typeof(oldValue) == "table" and oldValue.data ~= nil
					then oldValue :: StoredEnvelope
					else nil

				if envelope and envelope.sessionId ~= nil and envelope.sessionId ~= SERVER_SESSION_ID then
					local lockedAt = envelope.lockedAt or 0
					if (now - lockedAt) < STALE_LOCK_SECONDS then
						lockConflict = true
						return nil -- Abort write; another active server owns the lock
					end
				end

				local rawData = if envelope then envelope.data else oldValue
				local reconciled = reconcileProfile(rawData)
				return {
					sessionId = SERVER_SESSION_ID,
					lockedAt = now,
					data = reconciled,
				}
			end)
		end)

		if ok and typeof(result) == "table" and result.data then
			profile = reconcileProfile(result.data)
		elseif lockConflict then
			warn(string.format("[DataManager] Session lock conflict for %s (%d); retrying once.", player.Name, userId))
			task.wait(1.5)
			local okFallback, raw = retryDataStore(function()
				return store:GetAsync(key)
			end)
			if okFallback and typeof(raw) == "table" then
				local rawData = if raw.data ~= nil then raw.data else raw
				profile = reconcileProfile(rawData)
			end
		elseif not ok then
			warn(string.format("[DataManager] Failed to load profile for %s (%d): %s", player.Name, userId, tostring(result)))
		end
	end

	_profiles[userId] = profile
	_dirty[userId] = false
	_loading[userId] = nil
	return profile
end

function DataManager.savePlayer(player: Player, releaseLock: boolean?): boolean
	local userId = player.UserId
	local profile = _profiles[userId]
	if not profile then
		return false
	end

	trimReceipts(profile)
	local snapshot = deepCopyProfile(profile)

	if not _storeAvailable or not _dataStore then
		_dirty[userId] = false
		return true
	end

	local store = _dataStore
	local key = KEY_PREFIX .. tostring(userId)
	local shouldRelease = releaseLock == true
	local now = os.time()

	local ok, err = retryDataStore(function()
		return store:UpdateAsync(key, function(oldValue: any): any
			local envelope: StoredEnvelope? = if typeof(oldValue) == "table" and oldValue.data ~= nil
				then oldValue :: StoredEnvelope
				else nil

			-- Do not overwrite if another server legitimately took ownership
			if envelope and envelope.sessionId ~= nil and envelope.sessionId ~= SERVER_SESSION_ID then
				local lockedAt = envelope.lockedAt or 0
				if (now - lockedAt) < STALE_LOCK_SECONDS then
					return nil
				end
			end

			return {
				sessionId = if shouldRelease then nil else SERVER_SESSION_ID,
				lockedAt = if shouldRelease then nil else now,
				data = snapshot,
			}
		end)
	end)

	if ok then
		_dirty[userId] = false
		return true
	end

	warn(string.format("[DataManager] Failed to save profile for %s (%d): %s", player.Name, userId, tostring(err)))
	return false
end

function DataManager.unloadPlayer(player: Player)
	local userId = player.UserId
	local profile = _profiles[userId]
	if not profile then
		return
	end
	profile.lastLogoutTime = os.time()
	DataManager.savePlayer(player, true)
	_profiles[userId] = nil
	_dirty[userId] = nil
end

function DataManager.getProfile(player: Player): PlayerProfile?
	return _profiles[player.UserId]
end

function DataManager.markDirty(player: Player)
	if _profiles[player.UserId] then
		_dirty[player.UserId] = true
	end
end

function DataManager.addGold(player: Player, amount: number): number
	local profile = _profiles[player.UserId]
	if not profile then
		return 0
	end
	local delta = math.floor(amount)
	if delta <= 0 then
		return profile.gold
	end
	profile.gold += delta
	_dirty[player.UserId] = true
	return profile.gold
end

function DataManager.spendGold(player: Player, amount: number): boolean
	local profile = _profiles[player.UserId]
	local cost = math.floor(amount)
	if not profile or cost < 0 or profile.gold < cost then
		return false
	end
	profile.gold -= cost
	_dirty[player.UserId] = true
	return true
end

function DataManager.addGems(player: Player, amount: number): number
	local profile = _profiles[player.UserId]
	if not profile then
		return 0
	end
	local delta = math.floor(amount)
	if delta <= 0 then
		return profile.gems
	end
	profile.gems += delta
	_dirty[player.UserId] = true
	return profile.gems
end

function DataManager.spendGems(player: Player, amount: number): boolean
	local profile = _profiles[player.UserId]
	local cost = math.floor(amount)
	if not profile or cost < 0 or profile.gems < cost then
		return false
	end
	profile.gems -= cost
	_dirty[player.UserId] = true
	return true
end

function DataManager.addAccountXp(player: Player, amount: number): number
	local profile = _profiles[player.UserId]
	if not profile then
		return 0
	end
	local delta = math.floor(amount)
	if delta <= 0 then
		return profile.accountXp
	end
	profile.accountXp += delta
	_dirty[player.UserId] = true
	return profile.accountXp
end

function DataManager.isReceiptProcessed(player: Player, purchaseId: string): boolean
	local profile = _profiles[player.UserId]
	if not profile then
		return false
	end
	return profile.processedReceipts[purchaseId] == true
end

function DataManager.markReceiptProcessed(player: Player, purchaseId: string): boolean
	local profile = _profiles[player.UserId]
	if not profile then
		return false
	end
	profile.processedReceipts[purchaseId] = true
	trimReceipts(profile)
	_dirty[player.UserId] = true
	return true
end

function DataManager.buyTalent(player: Player, talentId: TalentId): (boolean, string, number?)
	local profile = _profiles[player.UserId]
	if not profile then
		return false, "Profile not loaded.", nil
	end

	local talent = ShopConfig.Talents[talentId]
	if not talent then
		return false, "Invalid talent.", nil
	end

	local currentLevel = profile.talents[talentId] or 0
	if currentLevel >= talent.maxLevel then
		return false, "Talent is already at max rank.", currentLevel
	end

	local cost = ShopConfig.getTalentCost(talentId, currentLevel)
	if profile.gold < cost then
		return false, "Not enough Gold.", currentLevel
	end

	profile.gold -= cost
	local newLevel = currentLevel + 1
	profile.talents[talentId] = newLevel
	_dirty[player.UserId] = true
	return true, string.format("Upgraded %s to rank %d!", talent.name, newLevel), newLevel
end

local function rollCrateRarity(crate: ShopConfig.CrateConfig, luckMultiplier: number?): GearRarity
	local luck = if luckMultiplier and luckMultiplier > 1 then luckMultiplier else 1
	local totalWeight = 0
	local weights: { number } = table.create(#crate.rates)

	for i = 1, #crate.rates do
		local entry = crate.rates[i]
		local weight = entry.chancePercent
		if luck > 1 and (entry.rarity == "Epic" or entry.rarity == "Legendary") then
			weight *= luck
		end
		weights[i] = weight
		totalWeight += weight
	end

	local roll = _rng:NextNumber(0, totalWeight)
	local cumulative = 0
	for i = 1, #crate.rates do
		cumulative += weights[i]
		if roll <= cumulative then
			return crate.rates[i].rarity
		end
	end

	return crate.rates[#crate.rates].rarity
end

function DataManager.openCrate(player: Player, crateId: string, luckMultiplier: number?): (boolean, string, GearItem?)
	local profile = _profiles[player.UserId]
	if not profile then
		return false, "Profile not loaded.", nil
	end

	local crate = ShopConfig.Crates[crateId]
	if not crate then
		return false, "Unknown crate.", nil
	end

	if crate.currency == "Gold" then
		if profile.gold < crate.cost then
			return false, "Not enough Gold.", nil
		end
		profile.gold -= crate.cost
	else
		if profile.gems < crate.cost then
			return false, "Not enough Gems.", nil
		end
		profile.gems -= crate.cost
	end

	local rarity = rollCrateRarity(crate, luckMultiplier)
	local templates = ShopConfig.GearTemplates
	local chosenTemplate = templates[_rng:NextInteger(1, #templates)]
	local item = buildGearItem(chosenTemplate, rarity)

	table.insert(profile.inventory, item)

	-- Auto-equip if the player has nothing equipped in that slot
	if profile.equipped[item.slot] == nil then
		profile.equipped[item.slot] = item.uid
	end

	_dirty[player.UserId] = true
	return true, string.format("Unboxed %s %s!", rarity, item.name), item
end

function DataManager.equipGear(player: Player, gearUid: string): (boolean, string)
	local profile = _profiles[player.UserId]
	if not profile then
		return false, "Profile not loaded."
	end

	for _, item in profile.inventory do
		if item.uid == gearUid then
			profile.equipped[item.slot] = item.uid
			_dirty[player.UserId] = true
			return true, string.format("Equipped %s (%s).", item.name, item.rarity)
		end
	end

	return false, "Gear item not found in inventory."
end

function DataManager.mergeGear(player: Player, templateId: string, rarity: GearRarity): (boolean, string, GearItem?)
	local profile = _profiles[player.UserId]
	if not profile then
		return false, "Profile not loaded.", nil
	end

	local nextRarity = ShopConfig.getNextRarity(rarity)
	if not nextRarity then
		return false, "Already at Legendary rarity.", nil
	end

	local template = findTemplateById(templateId)
	if not template then
		return false, "Unknown gear template.", nil
	end

	local matchIndices: { number } = {}
	for i = 1, #profile.inventory do
		local item = profile.inventory[i]
		if item.templateId == templateId and item.rarity == rarity then
			table.insert(matchIndices, i)
			if #matchIndices >= ShopConfig.MERGE_REQUIRED_COUNT then
				break
			end
		end
	end

	if #matchIndices < ShopConfig.MERGE_REQUIRED_COUNT then
		return false, string.format("Need %d matching items to merge.", ShopConfig.MERGE_REQUIRED_COUNT), nil
	end

	local wasEquipped = false
	for i = #matchIndices, 1, -1 do
		local idx = matchIndices[i]
		local removed = table.remove(profile.inventory, idx)
		if removed and profile.equipped[removed.slot] == removed.uid then
			wasEquipped = true
		end
	end

	local mergedItem = buildGearItem(template, nextRarity)
	table.insert(profile.inventory, mergedItem)
	if wasEquipped or profile.equipped[mergedItem.slot] == nil then
		profile.equipped[mergedItem.slot] = mergedItem.uid
	end

	_dirty[player.UserId] = true
	return true, string.format("Merged into %s %s!", nextRarity, mergedItem.name), mergedItem
end

function DataManager.getPendingPatrolGold(player: Player): (number, number)
	local profile = _profiles[player.UserId]
	if not profile then
		return 0, 0
	end

	local elapsed = math.max(0, os.time() - profile.lastLogoutTime)
	local clamped = math.min(elapsed, ShopConfig.AfkPatrol.maxOfflineSeconds)
	if clamped < ShopConfig.AfkPatrol.minClaimSeconds then
		return 0, clamped
	end

	local minutes = math.floor(clamped / 60)
	local gold = minutes * ShopConfig.AfkPatrol.goldPerMinute
	return gold, clamped
end

function DataManager.claimPatrol(player: Player): (boolean, string, number)
	local profile = _profiles[player.UserId]
	if not profile then
		return false, "Profile not loaded.", 0
	end

	local gold, _ = DataManager.getPendingPatrolGold(player)
	if gold <= 0 then
		return false, "Patrol earnings not ready yet.", 0
	end

	profile.gold += gold
	profile.lastLogoutTime = os.time()
	_dirty[player.UserId] = true
	return true, string.format("Claimed %d AFK Patrol Gold!", gold), gold
end

function DataManager.getMetaBonuses(player: Player): MetaBonuses
	local bonuses: MetaBonuses = {
		atkMultBonus = 0,
		flatAtkBonus = 0,
		flatHpBonus = 0,
		moveSpeedBonus = 0,
		startingGold = 0,
	}

	local profile = _profiles[player.UserId]
	if not profile then
		return bonuses
	end

	local atkRank = profile.talents.BaseAtk or 0
	local hpRank = profile.talents.BaseHp or 0
	local goldRank = profile.talents.StartingGold or 0

	bonuses.atkMultBonus = atkRank * ShopConfig.Talents.BaseAtk.perLevelBonus
	bonuses.flatHpBonus = hpRank * ShopConfig.Talents.BaseHp.perLevelBonus
	bonuses.startingGold = goldRank * ShopConfig.Talents.StartingGold.perLevelBonus

	local equippedLookup: { [string]: boolean } = {}
	for _, uid in profile.equipped do
		if uid then
			equippedLookup[uid] = true
		end
	end

	for _, item in profile.inventory do
		if equippedLookup[item.uid] then
			bonuses.flatAtkBonus += item.atkBonus
			bonuses.flatHpBonus += item.hpBonus
			bonuses.moveSpeedBonus += item.speedBonus
		end
	end

	return bonuses
end

function DataManager.getClientSnapshot(player: Player): { [string]: any }?
	local profile = _profiles[player.UserId]
	if not profile then
		return nil
	end

	local pendingGold, patrolSeconds = DataManager.getPendingPatrolGold(player)
	return {
		profile = deepCopyProfile(profile),
		metaBonuses = DataManager.getMetaBonuses(player),
		pendingPatrolGold = pendingGold,
		patrolSeconds = patrolSeconds,
	}
end

return DataManager
