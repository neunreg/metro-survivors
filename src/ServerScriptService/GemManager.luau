--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local SpatialGrid = require(ReplicatedStorage.Shared.SpatialGrid)
local WeaponsConfig = require(ReplicatedStorage.Config.WeaponsConfig)
local PassivesConfig = require(ReplicatedStorage.Config.PassivesConfig)
local EnemiesConfig = require(ReplicatedStorage.Config.EnemiesConfig)
local WavesConfig = require(ReplicatedStorage.Config.WavesConfig)
local MonetizationManager = require(script.Parent.MonetizationManager)

export type GemTier = Types.GemTier
export type GemEventItem = Types.GemEventItem
export type GemEventPayload = Types.GemEventPayload
export type UpgradeChoice = Types.UpgradeChoice
export type LevelUpOfferPayload = Types.LevelUpOfferPayload
export type PickUpgradePayload = Types.PickUpgradePayload
export type WeaponId = Types.WeaponId
export type PassiveId = Types.PassiveId
export type CrateDropKind = Types.CrateDropKind

type GemEntry = {
	gemId: number,
	x: number,
	z: number,
	tier: GemTier,
	xpValue: number,
}

type CrateEntry = {
	id: number,
	x: number,
	z: number,
	hp: number,
	maxHp: number,
	part: BasePart?,
}

type PendingOffer = {
	choices: { UpgradeChoice },
	expiresAt: number?,
	isCoop: boolean,
}

type WeightedChoice = {
	choice: UpgradeChoice,
	weight: number,
}

export type PlayerLoadoutView = {
	activeWeapons: { [WeaponId]: number },
	passives: { [PassiveId]: number },
	xpGainMult: number,
	pickupRadiusMult: number,
}

export type GemManagerHooks = {
	getPlayerPosition: (player: Player) -> Vector3?,
	getPlayerLoadout: (player: Player) -> PlayerLoadoutView?,
	onApplyUpgrade: (player: Player, choice: UpgradeChoice) -> (),
	onXpChanged: ((player: Player, level: number, xp: number, xpToNext: number) -> ())?,
	onHealPlayer: ((player: Player, hpPercent: number) -> ())?,
	onGrantGold: ((player: Player, amount: number) -> ())?,
	onBombClear: ((player: Player) -> ())?,
	onGrantShield: ((player: Player, durationSeconds: number) -> ())?,
	onSoloPauseChanged: ((paused: boolean) -> ())?,
	onCrateDrop: ((player: Player, kind: CrateDropKind, value: number) -> ())?,
	onLuckyChestGranted: ((player: Player, rewards: { UpgradeChoice }) -> ())?,
}

local MAX_ACTIVE_GEMS = 600
local AUTO_MAGNET_INTERVAL = 20
local CRATE_HIT_RADIUS = 3.2
local ARENA_Y = 2.0

local GemManager = {}

local _initialized = false
local _hooks: GemManagerHooks? = nil
local _rng = Random.new()

local _gemEventsRemote: RemoteEvent? = nil
local _levelUpOfferRemote: RemoteEvent? = nil
local _pickUpgradeRemote: RemoteEvent? = nil
local _combatVfxRemote: UnreliableRemoteEvent? = nil

local _gemGrid = SpatialGrid.new(16) :: SpatialGrid.SpatialGrid<GemEntry>
local _gemsById: { [number]: GemEntry } = {}
local _gemOrder: { number } = {}
local _activeGemCount = 0
local _nextGemId = 1
local _pendingSpawnBatch: { GemEventItem } = {}

local _crates: { CrateEntry } = {}
local _nextCrateId = 1
local _crateSpawnTimer = 0
local _cratesFolder: Folder? = nil

local _playerLevel: { [number]: number } = {}
local _playerXp: { [number]: number } = {}
local _pendingLevelUps: { [number]: number } = {}
local _activeOffers: { [number]: PendingOffer } = {}
local _autoMagnetTimers: { [number]: number } = {}

local function getOrCreateRemotesFolder(): Folder
	local existing = ReplicatedStorage:FindFirstChild("Remotes")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "Remotes"
	folder.Parent = ReplicatedStorage
	return folder
end

local function ensureRemoteEvent(folder: Folder, name: string): RemoteEvent
	local existing = folder:FindFirstChild(name)
	if existing and existing:IsA("RemoteEvent") then
		return existing
	end
	local remote = Instance.new("RemoteEvent")
	remote.Name = name
	remote.Parent = folder
	return remote
end

local function ensureUnreliableRemote(folder: Folder, name: string): UnreliableRemoteEvent
	local existing = folder:FindFirstChild(name)
	if existing and existing:IsA("UnreliableRemoteEvent") then
		return existing
	end
	local remote = Instance.new("UnreliableRemoteEvent")
	remote.Name = name
	remote.Parent = folder
	return remote
end

local function getOrCreateCratesFolder(): Folder
	if _cratesFolder and _cratesFolder.Parent then
		return _cratesFolder
	end
	local existing = workspace:FindFirstChild("SupplyCrates")
	if existing and existing:IsA("Folder") then
		_cratesFolder = existing
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = "SupplyCrates"
	folder.Parent = workspace
	_cratesFolder = folder
	return folder
end

local function countMapEntries<K, V>(tbl: { [K]: V }): number
	local n = 0
	for _ in tbl do
		n += 1
	end
	return n
end

local function buildCandidatePool(loadout: PlayerLoadoutView): { WeightedChoice }
	local candidates: { WeightedChoice } = {}
	local activeWeapons = loadout.activeWeapons
	local passives = loadout.passives
	local weaponCount = countMapEntries(activeWeapons)
	local passiveCount = countMapEntries(passives)

	-- 1. Active weapons & Evolutions
	for _, weaponId in WeaponsConfig.WEAPON_ORDER do
		local cfg = WeaponsConfig.get(weaponId)
		local currentLevel = activeWeapons[weaponId] or 0

		if currentLevel > 0 and WeaponsConfig.canEvolve(weaponId, currentLevel, passives) then
			table.insert(candidates, {
				weight = 120, -- High priority for Evolutions
				choice = {
					kind = "Evolution",
					id = weaponId,
					title = cfg.evolvedName,
					description = cfg.evolvedDescription,
					currentLevel = currentLevel,
					nextLevel = cfg.evolvedLevel,
					isNew = false,
					isEvolution = true,
					pairedWith = PassivesConfig.get(cfg.pairedPassiveId).name,
				},
			})
		elseif currentLevel > 0 and currentLevel < cfg.maxLevel then
			table.insert(candidates, {
				weight = 36,
				choice = {
					kind = "Weapon",
					id = weaponId,
					title = cfg.name,
					description = cfg.description,
					currentLevel = currentLevel,
					nextLevel = currentLevel + 1,
					isNew = false,
					isEvolution = false,
					pairedWith = PassivesConfig.get(cfg.pairedPassiveId).name,
				},
			})
		elseif currentLevel == 0 and weaponCount < WeaponsConfig.MAX_ACTIVE_SLOTS then
			table.insert(candidates, {
				weight = 28,
				choice = {
					kind = "Weapon",
					id = weaponId,
					title = cfg.name,
					description = cfg.description,
					currentLevel = 0,
					nextLevel = 1,
					isNew = true,
					isEvolution = false,
					pairedWith = PassivesConfig.get(cfg.pairedPassiveId).name,
				},
			})
		end
	end

	-- 2. Passives
	for _, passiveId in PassivesConfig.PASSIVE_ORDER do
		local cfg = PassivesConfig.get(passiveId)
		local currentLevel = passives[passiveId] or 0
		local pairedOwned = cfg.pairedWeaponId ~= nil and (activeWeapons[cfg.pairedWeaponId] or 0) > 0
		local pairedName = if cfg.pairedWeaponId then WeaponsConfig.get(cfg.pairedWeaponId).name else nil

		if currentLevel > 0 and currentLevel < cfg.maxLevel then
			table.insert(candidates, {
				weight = if pairedOwned then 30 else 22,
				choice = {
					kind = "Passive",
					id = passiveId,
					title = cfg.name,
					description = cfg.description,
					currentLevel = currentLevel,
					nextLevel = currentLevel + 1,
					isNew = false,
					isEvolution = false,
					pairedWith = pairedName,
				},
			})
		elseif currentLevel == 0 and passiveCount < PassivesConfig.MAX_PASSIVE_SLOTS then
			table.insert(candidates, {
				weight = if pairedOwned then 34 else 20,
				choice = {
					kind = "Passive",
					id = passiveId,
					title = cfg.name,
					description = cfg.description,
					currentLevel = 0,
					nextLevel = 1,
					isNew = true,
					isEvolution = false,
					pairedWith = pairedName,
				},
			})
		end
	end

	return candidates
end

local function pickWeightedChoices(candidates: { WeightedChoice }, count: number): { UpgradeChoice }
	local pool: { WeightedChoice } = table.clone(candidates)
	local picked: { UpgradeChoice } = {}

	for _ = 1, count do
		if #pool == 0 then
			break
		end

		local totalWeight = 0
		for i = 1, #pool do
			totalWeight += pool[i].weight
		end

		local roll = _rng:NextNumber(0, totalWeight)
		local cumulative = 0
		local chosenIndex = #pool
		for i = 1, #pool do
			cumulative += pool[i].weight
			if roll <= cumulative then
				chosenIndex = i
				break
			end
		end

		table.insert(picked, pool[chosenIndex].choice)
		table.remove(pool, chosenIndex)
	end

	-- Fallback consumables when player has maxed out all weapons & passives
	while #picked < count do
		if #picked % 2 == 0 then
			table.insert(picked, {
				kind = "Consumable",
				id = "Meat",
				title = "Street Burger",
				description = "Restore 30% of your Max HP immediately.",
				currentLevel = 0,
				nextLevel = 1,
				isNew = false,
				isEvolution = false,
				pairedWith = nil,
			})
		else
			table.insert(picked, {
				kind = "Consumable",
				id = "GoldStash",
				title = "Gold Stash",
				description = "Gain +50 bonus Gold for this run.",
				currentLevel = 0,
				nextLevel = 1,
				isNew = false,
				isEvolution = false,
				pairedWith = nil,
			})
		end
	end

	return picked
end

local function openNextOfferForPlayer(player: Player, isCoop: boolean)
	local userId = player.UserId
	if _activeOffers[userId] then
		return
	end
	local pending = _pendingLevelUps[userId] or 0
	if pending <= 0 then
		return
	end

	local hooks = _hooks
	if not hooks then
		return
	end

	local loadout = hooks.getPlayerLoadout(player)
	if not loadout then
		return
	end

	_pendingLevelUps[userId] = pending - 1

	local choiceCount = MonetizationManager.getUpgradeChoiceCount(player)
	local candidates = buildCandidatePool(loadout)
	local choices = pickWeightedChoices(candidates, choiceCount)

	local expiresAt: number? = nil
	if isCoop then
		expiresAt = os.clock() + WavesConfig.COOP_LEVELUP_AUTOPICK_SECONDS
		if hooks.onGrantShield then
			hooks.onGrantShield(player, WavesConfig.COOP_LEVELUP_SHIELD_SECONDS)
		end
	else
		if hooks.onSoloPauseChanged then
			hooks.onSoloPauseChanged(true)
		end
	end

	_activeOffers[userId] = {
		choices = choices,
		expiresAt = expiresAt,
		isCoop = isCoop,
	}

	if _levelUpOfferRemote then
		local payload: LevelUpOfferPayload = {
			choices = choices,
			canReroll = true,
			expiresAt = expiresAt,
		}
		_levelUpOfferRemote:FireClient(player, payload)
	end
end

local function applyChoiceAndContinue(player: Player, choiceIndex: number)
	local userId = player.UserId
	local offer = _activeOffers[userId]
	if not offer then
		return
	end

	local clampedIdx = math.clamp(math.floor(choiceIndex), 1, #offer.choices)
	local chosen = offer.choices[clampedIdx]
	_activeOffers[userId] = nil

	local hooks = _hooks
	if hooks then
		if chosen.kind == "Consumable" then
			if chosen.id == "Meat" and hooks.onHealPlayer then
				hooks.onHealPlayer(player, 0.30)
			elseif chosen.id == "GoldStash" and hooks.onGrantGold then
				hooks.onGrantGold(player, 50)
			end
		else
			hooks.onApplyUpgrade(player, chosen)
		end
	end

	if (_pendingLevelUps[userId] or 0) > 0 then
		openNextOfferForPlayer(player, offer.isCoop)
	elseif not offer.isCoop and hooks and hooks.onSoloPauseChanged then
		hooks.onSoloPauseChanged(false)
	end
end

local function awardXpToPlayer(player: Player, rawXp: number, isCoop: boolean)
	local userId = player.UserId
	local hooks = _hooks
	local xpMult = 1.0
	if hooks then
		local loadout = hooks.getPlayerLoadout(player)
		if loadout then
			xpMult = math.max(1.0, loadout.xpGainMult)
		end
	end

	local level = _playerLevel[userId] or 1
	local xp = (_playerXp[userId] or 0) + math.floor(rawXp * xpMult + 0.5)
	local xpToNext = WavesConfig.getXpForLevel(level)

	local leveledUp = false
	while xp >= xpToNext do
		xp -= xpToNext
		level += 1
		xpToNext = WavesConfig.getXpForLevel(level)
		_pendingLevelUps[userId] = (_pendingLevelUps[userId] or 0) + 1
		leveledUp = true
	end

	_playerLevel[userId] = level
	_playerXp[userId] = xp

	if hooks and hooks.onXpChanged then
		hooks.onXpChanged(player, level, xp, xpToNext)
	end

	if leveledUp then
		openNextOfferForPlayer(player, isCoop)
	end
end

local function removeGemInternal(gem: GemEntry)
	if _gemsById[gem.gemId] then
		_gemGrid:remove(gem, gem.x, gem.z)
		_gemsById[gem.gemId] = nil
		_activeGemCount = math.max(0, _activeGemCount - 1)
	end
end

local function createCrateVisual(x: number, z: number): BasePart
	local crate = Instance.new("Part")
	crate.Name = "SupplyCrate"
	crate.Size = Vector3.new(3.4, 3.4, 3.4)
	crate.Position = Vector3.new(x, 1.7, z)
	crate.Anchored = true
	crate.CanCollide = false
	crate.CanQuery = false
	crate.CanTouch = false
	crate.Material = Enum.Material.WoodPlanks
	crate.Color = Color3.fromRGB(165, 118, 68)

	local highlight = Instance.new("SelectionBox")
	highlight.Color3 = Color3.fromRGB(255, 210, 70)
	highlight.LineThickness = 0.04
	highlight.Adornee = crate
	highlight.Parent = crate

	crate.Parent = getOrCreateCratesFolder()
	return crate
end

local function rollCrateDrop(): (CrateDropKind, number)
	local weights = WavesConfig.CRATE_DROP_WEIGHTS
	local total = 0
	for i = 1, #weights do
		total += weights[i].weight
	end
	local roll = _rng:NextNumber(0, total)
	local acc = 0
	for i = 1, #weights do
		acc += weights[i].weight
		if roll <= acc then
			return weights[i].kind, weights[i].value
		end
	end
	local last = weights[#weights]
	return last.kind, last.value
end

local function spawnSupplyCrate()
	if #_crates >= WavesConfig.MAX_ACTIVE_CRATES then
		return
	end

	-- Spawn along outer/mid sidewalk lanes (avoiding dead center clutter)
	local half = WavesConfig.ARENA_HALF_SIZE - 14
	local x: number
	local z: number
	if _rng:NextNumber() < 0.5 then
		local sign = if _rng:NextNumber() < 0.5 then -1 else 1
		x = sign * _rng:NextNumber(26, half)
		z = _rng:NextNumber(-half, half)
	else
		local sign = if _rng:NextNumber() < 0.5 then -1 else 1
		x = _rng:NextNumber(-half, half)
		z = sign * _rng:NextNumber(26, half)
	end

	local id = _nextCrateId
	_nextCrateId += 1

	local entry: CrateEntry = {
		id = id,
		x = x,
		z = z,
		hp = WavesConfig.CRATE_HP,
		maxHp = WavesConfig.CRATE_HP,
		part = createCrateVisual(x, z),
	}
	table.insert(_crates, entry)
end

local function breakCrate(index: number, attacker: Player, isCoop: boolean)
	local crate = _crates[index]
	if not crate then
		return
	end

	if crate.part then
		crate.part:Destroy()
		crate.part = nil
	end
	table.remove(_crates, index)

	local kind, value = rollCrateDrop()
	local hooks = _hooks

	if kind == "Gold" then
		if hooks and hooks.onGrantGold then
			hooks.onGrantGold(attacker, value)
		end
	elseif kind == "Meat" then
		if hooks and hooks.onHealPlayer then
			hooks.onHealPlayer(attacker, value)
		end
	elseif kind == "Magnet" then
		GemManager.triggerScreenMagnet(attacker, isCoop)
	elseif kind == "Bomb" then
		if hooks and hooks.onBombClear then
			hooks.onBombClear(attacker)
		end
	end

	if hooks and hooks.onCrateDrop then
		hooks.onCrateDrop(attacker, kind, value)
	end

	if _combatVfxRemote then
		_combatVfxRemote:FireAllClients({
			kind = "CrateBreak_" .. kind,
			origin = Vector3.new(crate.x, ARENA_Y, crate.z),
			radius = 5,
			color = Color3.fromRGB(255, 215, 80),
		})
	end
end

function GemManager.init(hooks: GemManagerHooks)
	_hooks = hooks
	if _initialized then
		return
	end
	_initialized = true

	local remotes = getOrCreateRemotesFolder()
	_gemEventsRemote = ensureRemoteEvent(remotes, "GemEvents")
	_levelUpOfferRemote = ensureRemoteEvent(remotes, "LevelUpOffer")
	_pickUpgradeRemote = ensureRemoteEvent(remotes, "PickUpgrade")
	_combatVfxRemote = ensureUnreliableRemote(remotes, "CombatVFX")

	(_pickUpgradeRemote :: RemoteEvent).OnServerEvent:Connect(function(player: Player, payload: any)
		if typeof(payload) ~= "table" or typeof(payload.choiceIndex) ~= "number" then
			return
		end
		applyChoiceAndContinue(player, payload.choiceIndex)
	end)
end

function GemManager.resetPlayer(player: Player)
	local userId = player.UserId
	_playerLevel[userId] = 1
	_playerXp[userId] = 0
	_pendingLevelUps[userId] = 0
	_activeOffers[userId] = nil
	_autoMagnetTimers[userId] = 0

	if _hooks and _hooks.onXpChanged then
		_hooks.onXpChanged(player, 1, 0, WavesConfig.getXpForLevel(1))
	end
end

function GemManager.removePlayer(player: Player)
	local userId = player.UserId
	local offer = _activeOffers[userId]
	_playerLevel[userId] = nil
	_playerXp[userId] = nil
	_pendingLevelUps[userId] = nil
	_activeOffers[userId] = nil
	_autoMagnetTimers[userId] = nil

	if offer and not offer.isCoop and _hooks and _hooks.onSoloPauseChanged then
		_hooks.onSoloPauseChanged(false)
	end
end

function GemManager.getPlayerXpState(player: Player): (number, number, number)
	local userId = player.UserId
	local level = _playerLevel[userId] or 1
	local xp = _playerXp[userId] or 0
	return level, xp, WavesConfig.getXpForLevel(level)
end

function GemManager.hasActiveOffer(player: Player): boolean
	return _activeOffers[player.UserId] ~= nil
end

function GemManager.spawnGem(x: number, z: number, tier: GemTier, xpOverride: number?)
	-- Cap total live gems on the ground by culling oldest live entries
	while _activeGemCount >= MAX_ACTIVE_GEMS and #_gemOrder > 0 do
		local oldestId = table.remove(_gemOrder, 1)
		if oldestId then
			local oldest = _gemsById[oldestId]
			if oldest then
				removeGemInternal(oldest)
			end
		end
	end

	local gemId = _nextGemId
	_nextGemId += 1

	local xpValue = xpOverride or EnemiesConfig.GEM_VALUES[tier] or 10
	local entry: GemEntry = {
		gemId = gemId,
		x = x,
		z = z,
		tier = tier,
		xpValue = xpValue,
	}

	_gemsById[gemId] = entry
	_activeGemCount += 1
	table.insert(_gemOrder, gemId)
	_gemGrid:insert(entry, x, z)

	table.insert(_pendingSpawnBatch, {
		gemId = gemId,
		x = x,
		z = z,
		tier = tier,
	})
end

function GemManager.flushSpawnBatch()
	if #_pendingSpawnBatch == 0 then
		return
	end
	if _gemEventsRemote then
		local payload: GemEventPayload = {
			action = "Spawn",
			gems = table.clone(_pendingSpawnBatch),
		}
		_gemEventsRemote:FireAllClients(payload)
	end
	table.clear(_pendingSpawnBatch)
end

function GemManager.triggerScreenMagnet(player: Player, isCoop: boolean?)
	local totalXp = 0
	for _, gem in _gemsById do
		totalXp += gem.xpValue
	end

	table.clear(_gemsById)
	table.clear(_gemOrder)
	_activeGemCount = 0
	_gemGrid:clear()
	table.clear(_pendingSpawnBatch)

	if _gemEventsRemote then
		local payload: GemEventPayload = {
			action = "MagnetAll",
			collectorUserId = player.UserId,
		}
		_gemEventsRemote:FireAllClients(payload)
	end

	if totalXp > 0 then
		awardXpToPlayer(player, totalXp, isCoop == true)
	end
end

function GemManager.rerollOffer(player: Player): boolean
	local userId = player.UserId
	local offer = _activeOffers[userId]
	if not offer or not _hooks then
		return false
	end

	local loadout = _hooks.getPlayerLoadout(player)
	if not loadout then
		return false
	end

	local choiceCount = MonetizationManager.getUpgradeChoiceCount(player)
	local candidates = buildCandidatePool(loadout)
	local choices = pickWeightedChoices(candidates, choiceCount)

	offer.choices = choices
	if offer.isCoop then
		offer.expiresAt = os.clock() + WavesConfig.COOP_LEVELUP_AUTOPICK_SECONDS
	end

	if _levelUpOfferRemote then
		local payload: LevelUpOfferPayload = {
			choices = choices,
			canReroll = true,
			expiresAt = offer.expiresAt,
		}
		_levelUpOfferRemote:FireClient(player, payload)
	end

	return true
end

function GemManager.grantLuckyChest(player: Player): { UpgradeChoice }
	local hooks = _hooks
	if not hooks then
		return {}
	end

	-- Mini-Boss Lucky Supply Chest awards 1-3 instant upgrades (weighted 1: 45%, 2: 35%, 3: 20%)
	local roll = _rng:NextNumber()
	local rewardCount = if roll < 0.45 then 1 elseif roll < 0.80 then 2 else 3
	local granted: { UpgradeChoice } = {}

	for _ = 1, rewardCount do
		local loadout = hooks.getPlayerLoadout(player)
		if not loadout then
			break
		end
		local candidates = buildCandidatePool(loadout)
		local picked = pickWeightedChoices(candidates, 1)
		local choice = picked[1]
		if choice then
			if choice.kind == "Consumable" then
				if choice.id == "Meat" and hooks.onHealPlayer then
					hooks.onHealPlayer(player, 0.30)
				elseif choice.id == "GoldStash" and hooks.onGrantGold then
					hooks.onGrantGold(player, 50)
				end
			else
				hooks.onApplyUpgrade(player, choice)
			end
			table.insert(granted, choice)
		end
	end

	if hooks.onLuckyChestGranted and #granted > 0 then
		hooks.onLuckyChestGranted(player, granted)
	end

	return granted
end

function GemManager.damageCratesInRadius(
	x: number,
	z: number,
	radius: number,
	damage: number,
	attacker: Player,
	isCoop: boolean?
)
	if #_crates == 0 then
		return
	end
	local combinedRadius = radius + CRATE_HIT_RADIUS
	local radiusSq = combinedRadius * combinedRadius

	for i = #_crates, 1, -1 do
		local crate = _crates[i]
		local dx = crate.x - x
		local dz = crate.z - z
		if dx * dx + dz * dz <= radiusSq then
			crate.hp -= damage
			if crate.hp <= 0 then
				breakCrate(i, attacker, isCoop == true)
			end
		end
	end
end

function GemManager.step(dt: number, activePlayers: { Player }, isCoop: boolean)
	local hooks = _hooks
	if not hooks then
		return
	end

	-- 1. Flush any newly spawned gems to clients
	GemManager.flushSpawnBatch()

	-- 2. Spawn sidewalk supply crates periodically
	_crateSpawnTimer += dt
	if _crateSpawnTimer >= WavesConfig.CRATE_SPAWN_INTERVAL then
		_crateSpawnTimer -= WavesConfig.CRATE_SPAWN_INTERVAL
		spawnSupplyCrate()
	end

	local now = os.clock()
	local queryScratch: { GemEntry } = {}

	-- 3. Check pickups, Auto-Magnet pass, and co-op auto-pick timeouts
	for _, player in activePlayers do
		local userId = player.UserId

		-- Co-op auto-pick if player is idle > 12s
		local offer = _activeOffers[userId]
		if offer and offer.isCoop and offer.expiresAt and now >= offer.expiresAt then
			applyChoiceAndContinue(player, 1)
		end

		local pos = hooks.getPlayerPosition(player)
		local loadout = hooks.getPlayerLoadout(player)
		if pos and loadout then
			-- Periodic map-wide pull for Auto-Magnet gamepass holders
			if MonetizationManager.hasAutoMagnet(player) then
				local timer = (_autoMagnetTimers[userId] or 0) + dt
				if timer >= AUTO_MAGNET_INTERVAL then
					timer = 0
					if next(_gemsById) ~= nil then
						GemManager.triggerScreenMagnet(player, isCoop)
					end
				end
				_autoMagnetTimers[userId] = timer
			end

			local baseRadius = WavesConfig.BASE_PICKUP_RADIUS * math.max(1.0, loadout.pickupRadiusMult)
			if MonetizationManager.hasAutoMagnet(player) then
				baseRadius *= 2.0 -- +100% permanent pickup radius
			end

			local found = _gemGrid:queryRadius(pos.X, pos.Z, baseRadius, queryScratch)
			if #found > 0 then
				local collectedIds: { number } = table.create(#found)
				local totalXp = 0

				for i = 1, #found do
					local gem = found[i]
					if _gemsById[gem.gemId] then
						removeGemInternal(gem)
						table.insert(collectedIds, gem.gemId)
						totalXp += gem.xpValue
					end
				end

				if #collectedIds > 0 then
					if _gemEventsRemote then
						local payload: GemEventPayload = {
							action = "Collect",
							gemIds = collectedIds,
							collectorUserId = userId,
						}
						_gemEventsRemote:FireAllClients(payload)
					end
					awardXpToPlayer(player, totalXp, isCoop)
				end
			end
		end
	end
end

function GemManager.clearAll()
	table.clear(_gemsById)
	table.clear(_gemOrder)
	_activeGemCount = 0
	table.clear(_pendingSpawnBatch)
	_gemGrid:clear()

	for i = #_crates, 1, -1 do
		local crate = _crates[i]
		if crate.part then
			crate.part:Destroy()
		end
	end
	table.clear(_crates)
	_crateSpawnTimer = 0

	table.clear(_activeOffers)
	table.clear(_pendingLevelUps)
	table.clear(_autoMagnetTimers)

	if _gemEventsRemote then
		local payload: GemEventPayload = {
			action = "Clear",
		}
		_gemEventsRemote:FireAllClients(payload)
	end
end

return GemManager
