--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EnemiesConfig = require(ReplicatedStorage.Config.EnemiesConfig)
local PassivesConfig = require(ReplicatedStorage.Config.PassivesConfig)
local WavesConfig = require(ReplicatedStorage.Config.WavesConfig)
local WeaponsConfig = require(ReplicatedStorage.Config.WeaponsConfig)
local Types = require(ReplicatedStorage.Shared.Types)

local EnemyManager = require(script.Parent.EnemyManager)
local MapBuilder = require(script.Parent.MapBuilder)

export type RunState = Types.RunState
export type RunStats = Types.RunStats
export type RunStateChangedPayload = Types.RunStateChangedPayload
export type WeaponId = Types.WeaponId
export type PassiveId = Types.PassiveId
export type EnemyId = Types.EnemyId
export type EnemyState = Types.EnemyState

export type PlayerDerivedStats = {
	damageMult: number,
	cooldownMult: number,
	durationMult: number,
	moveSpeedMult: number,
	maxHpMult: number,
	pickupRadius: number,
	xpGainMult: number,
	hpRegenPerSec: number,
}

export type PlayerRunState = {
	player: Player,
	alive: boolean,
	downed: boolean,
	downedUntil: number?,
	hp: number,
	maxHp: number,
	baseMaxHp: number,
	baseMoveSpeed: number,
	baseAtkMult: number,
	kills: number,
	level: number,
	xp: number,
	xpToNext: number,
	goldEarned: number,
	activeWeapons: { [WeaponId]: number },
	passives: { [PassiveId]: number },
	shieldUntil: number?,
	iFrameUntil: number,
	isChoosingUpgrade: boolean,
	upgradeExpiresAt: number?,
	doubleSpeedEnabled: boolean,
}

export type RunManagerDeps = {
	runStateChangedRemote: RemoteEvent,
	combatVfxRemote: UnreliableRemoteEvent,
	dataManager: { [string]: any }?,
	combatManager: { [string]: any }?,
	gemManager: { [string]: any }?,
	monetizationManager: { [string]: any }?,
}

local RunManager = {}

local MAX_COOP_PLAYERS = 4
local MAX_SCALED_ACTIVE_ENEMIES = 450
local PLAYER_IFRAME_SECONDS = 0.35
local POST_REVIVE_SHIELD_SECONDS = 3.0
local STATE_SYNC_INTERVAL = 0.2 -- 5 Hz HUD sync
local POST_RUN_RETURN_DELAY = 6.0

local _state: RunState = "Lobby"
local _elapsed = 0
local _spawnTimer = 0
local _stateSyncTimer = 0
local _returnToLobbyTimer = 0
local _activeBossCount = 0
local _finalBossEnemyId: number? = nil
local _bossRingLocked = false
local _bossRingCenterX = 0
local _bossRingCenterZ = 0
local _bossRingRadius = WavesConfig.FINAL_BOSS_RING_RADIUS

local _participants: { [Player]: PlayerRunState } = {}
local _participantList: { Player } = {}
local _triggeredSwarms: { [string]: boolean } = {}
local _triggeredBosses: { [string]: boolean } = {}
local _miniBossIds: { [number]: boolean } = {}

local _deps: RunManagerDeps? = nil

local function getRootPart(player: Player): BasePart?
	local character = player.Character
	if not character then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function getHumanoid(player: Player): Humanoid?
	local character = player.Character
	if not character then
		return nil
	end
	local hum = character:FindFirstChildOfClass("Humanoid")
	return hum
end

local function ownsGamepass(player: Player, key: Types.GamepassKey): boolean
	if _deps and _deps.monetizationManager then
		local fn = _deps.monetizationManager.hasGamepass or _deps.monetizationManager.ownsGamepass
		if type(fn) == "function" then
			local ok, result = pcall(fn, player, key)
			if ok and type(result) == "boolean" then
				return result
			end
		end
	end
	return false
end

local function isServerDoubleGoldActive(): boolean
	if _deps and _deps.monetizationManager then
		local fn = _deps.monetizationManager.isServerBoostActive
		if type(fn) == "function" then
			local ok, result = pcall(fn)
			if ok and type(result) == "boolean" then
				return result
			end
		end
	end
	return false
end

local function getMetaBonuses(player: Player): (number, number, number, number)
	-- Returns (atkMult, flatHpBonus, speedBonusMult, startingGold)
	if _deps and _deps.dataManager then
		local metaFn = _deps.dataManager.getMetaBonuses
		if type(metaFn) == "function" then
			local ok, bonuses = pcall(metaFn, player)
			if ok and type(bonuses) == "table" then
				return (1 + (bonuses.atkMultBonus or 0)),
					(bonuses.flatHpBonus or 0),
					(bonuses.moveSpeedBonus or 0),
					(bonuses.startingGold or 0)
			end
		end
		local fn = _deps.dataManager.getPlayerBonuses
		if type(fn) == "function" then
			local ok, bonuses = pcall(fn, player)
			if ok and type(bonuses) == "table" then
				return (bonuses.atkMult or 1),
					(bonuses.hpBonus or 0),
					(bonuses.speedBonus or 0),
					(bonuses.startingGold or 0)
			end
		end
	end
	return 1, 0, 0, 0
end

function RunManager.getDerivedStats(player: Player): PlayerDerivedStats
	local runState = _participants[player]
	local damageMult = if runState then runState.baseAtkMult else 1
	local cooldownMult = 1
	local durationMult = 1
	local moveSpeedMult = 1
	local maxHpMult = 1
	local pickupRadiusMult = 1
	local xpGainMult = 1
	local hpRegenPerSec = 0

	if runState then
		for passiveId, level in runState.passives do
			local cfg = PassivesConfig.get(passiveId)
			local bonus = PassivesConfig.getBonus(passiveId, level)
			if cfg.statKey == "DamageMult" then
				damageMult += bonus
			elseif cfg.statKey == "CooldownMult" then
				cooldownMult += bonus
			elseif cfg.statKey == "DurationMult" then
				durationMult += bonus
			elseif cfg.statKey == "MoveSpeedMult" then
				moveSpeedMult += bonus
			elseif cfg.statKey == "MaxHpMult" then
				maxHpMult += bonus
			elseif cfg.statKey == "PickupRadiusMult" then
				pickupRadiusMult += bonus
			elseif cfg.statKey == "XpGainMult" then
				xpGainMult += bonus
			elseif cfg.statKey == "HpRegenPerSec" then
				hpRegenPerSec += bonus
			end
		end
	end

	if ownsGamepass(player, "AutoMagnet") then
		pickupRadiusMult += 1.0
	end
	if ownsGamepass(player, "StarterSGrade") then
		damageMult += 0.25
	end

	return {
		damageMult = math.max(0.25, damageMult),
		cooldownMult = math.clamp(cooldownMult, 0.35, 2.0),
		durationMult = math.max(0.5, durationMult),
		moveSpeedMult = math.clamp(moveSpeedMult, 0.5, 2.5),
		maxHpMult = math.max(0.5, maxHpMult),
		pickupRadius = WavesConfig.BASE_PICKUP_RADIUS * pickupRadiusMult,
		xpGainMult = math.max(0.5, xpGainMult),
		hpRegenPerSec = math.max(0, hpRegenPerSec),
	}
end

local function applyCharacterStats(runState: PlayerRunState)
	local derived = RunManager.getDerivedStats(runState.player)
	local newMaxHp = math.max(10, math.floor(runState.baseMaxHp * derived.maxHpMult + 0.5))
	if newMaxHp ~= runState.maxHp then
		local ratio = if runState.maxHp > 0 then runState.hp / runState.maxHp else 1
		runState.maxHp = newMaxHp
		runState.hp = math.clamp(math.floor(newMaxHp * ratio + 0.5), 0, newMaxHp)
	end

	local hum = getHumanoid(runState.player)
	if hum then
		hum.MaxHealth = runState.maxHp
		hum.Health = math.clamp(runState.hp, 1, runState.maxHp)
		hum.WalkSpeed = if runState.downed then 0 else runState.baseMoveSpeed * derived.moveSpeedMult
	end
end

local function buildRunStats(runState: PlayerRunState): RunStats
	return {
		elapsed = _elapsed,
		kills = runState.kills,
		level = runState.level,
		xp = runState.xp,
		xpToNext = runState.xpToNext,
		hp = runState.hp,
		maxHp = runState.maxHp,
		goldEarned = runState.goldEarned,
		activeWeapons = table.clone(runState.activeWeapons),
		passives = table.clone(runState.passives),
		shieldUntil = runState.shieldUntil,
	}
end

function RunManager.sendStateToPlayer(player: Player)
	if not _deps then
		return
	end
	local runState = _participants[player]
	local clientState: RunState = _state
	if runState and runState.downed and (_state == "Playing" or _state == "Boss") then
		clientState = "Defeat"
	end
	local payload: RunStateChangedPayload = {
		state = clientState,
		timer = _elapsed,
		stats = if runState then buildRunStats(runState) else nil,
	}
	_deps.runStateChangedRemote:FireClient(player, payload)
end

function RunManager.broadcastState()
	for _, player in Players:GetPlayers() do
		RunManager.sendStateToPlayer(player)
	end
end

local function teleportPlayer(player: Player, targetCFrame: CFrame)
	local root = getRootPart(player)
	if root then
		root.Anchored = false
		root.AssemblyLinearVelocity = Vector3.zero
		root.CFrame = targetCFrame
	end
end

local function pickWeightedEnemy(pool: { Types.WeightedEnemyEntry }): EnemyId
	local totalWeight = 0
	for i = 1, #pool do
		totalWeight += pool[i].weight
	end
	if totalWeight <= 0 then
		return "CityWalker"
	end

	local roll = math.random() * totalWeight
	local acc = 0
	for i = 1, #pool do
		acc += pool[i].weight
		if roll <= acc then
			return pool[i].enemyId
		end
	end
	return pool[#pool].enemyId
end

local function isSoloPaused(): boolean
	if #_participantList ~= 1 then
		return false
	end
	local soloPlayer = _participantList[1]
	local runState = _participants[soloPlayer]
	return runState ~= nil and runState.isChoosingUpgrade
end

local function getTimeScale(): number
	if #_participantList == 1 then
		local soloPlayer = _participantList[1]
		local runState = _participants[soloPlayer]
		if runState and runState.doubleSpeedEnabled and ownsGamepass(soloPlayer, "DoubleSpeed") then
			return 2.0
		end
	end
	return 1.0
end

local function awardEndOfRunRewards(victory: boolean)
	local playerCount = #_participantList
	local coopGoldBonus = 1 + math.max(0, playerCount - 1) * WavesConfig.COOP_GOLD_BONUS_PER_TEAMMATE
	local serverBoost = if isServerDoubleGoldActive() then 2.0 else 1.0
	local victoryBonusGold = if victory then 200 else 0
	local victoryAccountXp = if victory then 150 else 40

	for _, player in _participantList do
		local runState = _participants[player]
		if runState then
			local passMult = if ownsGamepass(player, "DoubleGoldXp") then 2.0 else 1.0
			local finalGold = math.floor((runState.goldEarned + victoryBonusGold) * coopGoldBonus * serverBoost * passMult)
			local finalAccountXp = math.floor((math.floor(_elapsed * 0.5) + runState.kills + victoryAccountXp) * passMult)
			runState.goldEarned = finalGold

			if _deps and _deps.dataManager then
				local awardFn = _deps.dataManager.awardRunRewards
				if type(awardFn) == "function" then
					pcall(awardFn, player, finalGold, finalAccountXp, victory)
				else
					if type(_deps.dataManager.addGold) == "function" then
						pcall(_deps.dataManager.addGold, player, finalGold)
					end
					if type(_deps.dataManager.addAccountXp) == "function" then
						pcall(_deps.dataManager.addAccountXp, player, finalAccountXp)
					end
					if type(_deps.dataManager.savePlayer) == "function" then
						task.spawn(pcall, _deps.dataManager.savePlayer, player, false)
					end
				end
			end
		end
	end
end

local function endRun(resultState: "Victory" | "Defeat")
	if _state == "Victory" or _state == "Defeat" or _state == "Lobby" then
		return
	end

	_state = resultState
	_returnToLobbyTimer = POST_RUN_RETURN_DELAY
	_bossRingLocked = false
	_activeBossCount = 0
	_finalBossEnemyId = nil

	MapBuilder.setBossRingActive(false)
	EnemyManager.clearAllEnemies()

	if _deps and _deps.combatManager then
		local clearCombatFn = _deps.combatManager.clearAll
		if type(clearCombatFn) == "function" then
			pcall(clearCombatFn)
		end
	end

	if _deps and _deps.gemManager then
		local clearFn = _deps.gemManager.clearAll
		if type(clearFn) == "function" then
			pcall(clearFn)
		end
	end

	awardEndOfRunRewards(resultState == "Victory")
	RunManager.broadcastState()
end

local function returnAllToLobby()
	for i, player in _participantList do
		local hum = getHumanoid(player)
		if hum then
			hum.WalkSpeed = WavesConfig.BASE_PLAYER_SPEED
			hum.MaxHealth = WavesConfig.BASE_PLAYER_HP
			hum.Health = WavesConfig.BASE_PLAYER_HP
		end
		teleportPlayer(player, MapBuilder.getLobbySpawnCFrame(i))
	end

	table.clear(_participants)
	table.clear(_participantList)
	table.clear(_triggeredSwarms)
	table.clear(_triggeredBosses)
	table.clear(_miniBossIds)

	_state = "Lobby"
	_elapsed = 0
	_spawnTimer = 0
	_returnToLobbyTimer = 0
	RunManager.broadcastState()
end

local function handleEnemyKilled(enemy: EnemyState, killer: Player?)
	local cfg = EnemiesConfig.get(enemy.typeId)

	if killer and _participants[killer] then
		local rs = _participants[killer]
		rs.kills += 1
		rs.goldEarned += cfg.goldDrop
	else
		-- Attribute kill/gold evenly to active participants if no specific killer
		for _, p in _participantList do
			local rs = _participants[p]
			if rs and rs.alive then
				rs.kills += 1
				rs.goldEarned += cfg.goldDrop
				break
			end
		end
	end

	-- Delegate gem drop to GemManager if present; otherwise award XP directly so solo/early tests still level up
	local gemHandled = false
	if _deps and _deps.gemManager then
		local spawnGemFn = _deps.gemManager.spawnGem
		local onKillFn = _deps.gemManager.onEnemyKilled
		if type(spawnGemFn) == "function" then
			local ok = pcall(spawnGemFn, enemy.x, enemy.z, cfg.xpTier, cfg.xpValue)
			gemHandled = ok
		elseif type(onKillFn) == "function" then
			local ok = pcall(onKillFn, enemy, killer)
			gemHandled = ok
		end
	end

	if not gemHandled then
		for _, p in _participantList do
			local rs = _participants[p]
			if rs and rs.alive then
				RunManager.addXp(p, cfg.xpValue)
			end
		end
	end

	-- Mini-Boss death -> Lucky Chest & return to Playing if no bosses left
	if _miniBossIds[enemy.id] then
		_miniBossIds[enemy.id] = nil
		_activeBossCount = math.max(0, _activeBossCount - 1)
		for _, p in _participantList do
			local rs = _participants[p]
			if rs and rs.alive then
				if _deps and _deps.gemManager and type(_deps.gemManager.grantLuckyChest) == "function" then
					pcall(_deps.gemManager.grantLuckyChest, p)
				else
					rs.goldEarned += 75
					RunManager.addXp(p, 120)
				end
			end
		end
		if _activeBossCount == 0 and _state == "Boss" then
			_state = "Playing"
			RunManager.broadcastState()
		end
	end

	-- Final Boss death -> Victory!
	if _finalBossEnemyId ~= nil and enemy.id == _finalBossEnemyId then
		_finalBossEnemyId = nil
		_activeBossCount = 0
		endRun("Victory")
	end
end

function RunManager.damagePlayer(player: Player, amount: number)
	if _state ~= "Playing" and _state ~= "Boss" then
		return
	end
	local runState = _participants[player]
	if not runState or not runState.alive or runState.downed then
		return
	end

	local now = os.clock()
	if runState.shieldUntil and now < runState.shieldUntil then
		return
	end
	if now < runState.iFrameUntil then
		return
	end

	runState.iFrameUntil = now + PLAYER_IFRAME_SECONDS
	runState.hp = math.max(0, runState.hp - amount)

	local hum = getHumanoid(player)
	if hum then
		hum.Health = math.max(1, runState.hp)
	end

	if runState.hp <= 0 then
		runState.downed = true
		runState.downedUntil = now + WavesConfig.REVIVE_COUNTDOWN_SECONDS
		local root = getRootPart(player)
		if root then
			root.Anchored = true
		end
		if hum then
			hum.WalkSpeed = 0
		end
	end

	RunManager.sendStateToPlayer(player)
end

function RunManager.healPlayer(player: Player, amount: number, isFraction: boolean?)
	local runState = _participants[player]
	if not runState or not runState.alive or runState.downed then
		return
	end

	local healAmount = if isFraction then math.floor(runState.maxHp * amount + 0.5) else amount
	runState.hp = math.clamp(runState.hp + healAmount, 0, runState.maxHp)

	local hum = getHumanoid(player)
	if hum then
		hum.Health = math.clamp(runState.hp, 1, runState.maxHp)
	end
	RunManager.sendStateToPlayer(player)
end

function RunManager.revivePlayer(player: Player, withScreenNuke: boolean?): boolean
	if _state ~= "Playing" and _state ~= "Boss" then
		return false
	end
	local runState = _participants[player]
	if not runState or (runState.alive and not runState.downed) then
		return false
	end

	runState.alive = true
	runState.downed = false
	runState.downedUntil = nil
	runState.hp = runState.maxHp
	runState.shieldUntil = os.clock() + POST_REVIVE_SHIELD_SECONDS

	local root = getRootPart(player)
	if root then
		root.Anchored = false
		if withScreenNuke then
			EnemyManager.clearNormalEnemies(player, root.Position, 95)
		end
	end

	applyCharacterStats(runState)
	RunManager.sendStateToPlayer(player)
	return true
end

function RunManager.addXp(player: Player, rawXp: number)
	if _state ~= "Playing" and _state ~= "Boss" then
		return
	end
	local runState = _participants[player]
	if not runState or not runState.alive or runState.downed then
		return
	end

	local derived = RunManager.getDerivedStats(player)
	runState.xp += math.max(1, math.floor(rawXp * derived.xpGainMult + 0.5))

	local leveledUp = false
	while runState.xp >= runState.xpToNext do
		runState.xp -= runState.xpToNext
		runState.level += 1
		runState.xpToNext = WavesConfig.getXpForLevel(runState.level)
		leveledUp = true
	end

	if leveledUp then
		if #_participantList > 1 then
			runState.shieldUntil = os.clock() + WavesConfig.COOP_LEVELUP_SHIELD_SECONDS
		end

		if _deps and _deps.gemManager and type(_deps.gemManager.offerLevelUp) == "function" then
			local expiresAt: number? = if #_participantList > 1
				then os.clock() + WavesConfig.COOP_LEVELUP_AUTOPICK_SECONDS
				else nil
			RunManager.setPlayerChoosingUpgrade(player, true, expiresAt)
			pcall(_deps.gemManager.offerLevelUp, player, runState, expiresAt)
		end
	end

	RunManager.sendStateToPlayer(player)
end

function RunManager.setPlayerChoosingUpgrade(player: Player, isChoosing: boolean, expiresAt: number?)
	local runState = _participants[player]
	if not runState then
		return
	end
	runState.isChoosingUpgrade = isChoosing
	runState.upgradeExpiresAt = if isChoosing then expiresAt else nil
end

function RunManager.setSoloPause(paused: boolean)
	if #_participantList == 1 then
		local soloPlayer = _participantList[1]
		local runState = _participants[soloPlayer]
		if runState then
			runState.isChoosingUpgrade = paused
		end
	end
end

function RunManager.grantShield(player: Player, durationSeconds: number)
	local runState = _participants[player]
	if not runState then
		return
	end
	local untilTime = os.clock() + math.max(0, durationSeconds)
	if not runState.shieldUntil or untilTime > runState.shieldUntil then
		runState.shieldUntil = untilTime
	end
	RunManager.sendStateToPlayer(player)
end

function RunManager.syncPlayerXp(player: Player, level: number, xp: number, xpToNext: number)
	local runState = _participants[player]
	if not runState then
		return
	end
	runState.level = level
	runState.xp = xp
	runState.xpToNext = xpToNext
	RunManager.sendStateToPlayer(player)
end

function RunManager.syncPlayerLoadout(player: Player)
	local runState = _participants[player]
	if not runState then
		return
	end
	if _deps and _deps.combatManager and type(_deps.combatManager.getPlayerLoadoutTables) == "function" then
		local ok, weapons, passives = pcall(_deps.combatManager.getPlayerLoadoutTables, player)
		if ok and type(weapons) == "table" and type(passives) == "table" then
			runState.activeWeapons = weapons
			runState.passives = passives
		end
	end
	applyCharacterStats(runState)
	RunManager.sendStateToPlayer(player)
end

function RunManager.applyWeaponUpgrade(player: Player, weaponId: WeaponId, nextLevel: number)
	local runState = _participants[player]
	if not runState then
		return
	end
	local cfg = WeaponsConfig.get(weaponId)
	runState.activeWeapons[weaponId] = math.clamp(nextLevel, 1, cfg.evolvedLevel)
	RunManager.sendStateToPlayer(player)
end

function RunManager.applyPassiveUpgrade(player: Player, passiveId: PassiveId, nextLevel: number)
	local runState = _participants[player]
	if not runState then
		return
	end
	local cfg = PassivesConfig.get(passiveId)
	runState.passives[passiveId] = math.clamp(nextLevel, 1, cfg.maxLevel)
	applyCharacterStats(runState)
	RunManager.sendStateToPlayer(player)
end

function RunManager.addGold(player: Player, amount: number)
	local runState = _participants[player]
	if not runState then
		return
	end
	runState.goldEarned += math.max(0, math.floor(amount))
	RunManager.sendStateToPlayer(player)
end

function RunManager.toggleDoubleSpeed(player: Player): (boolean, boolean)
	if not ownsGamepass(player, "DoubleSpeed") then
		return false, false
	end
	local runState = _participants[player]
	if not runState then
		return false, false
	end
	runState.doubleSpeedEnabled = not runState.doubleSpeedEnabled
	return true, runState.doubleSpeedEnabled
end

function RunManager.getState(): RunState
	return _state
end

function RunManager.getElapsed(): number
	return _elapsed
end

function RunManager.getPlayerRunState(player: Player): PlayerRunState?
	return _participants[player]
end

function RunManager.getParticipants(): { Player }
	return _participantList
end

function RunManager.init(deps: RunManagerDeps)
	_deps = deps
	EnemyManager.setCallbacks({
		onEnemyKilled = handleEnemyKilled,
		onPlayerDamaged = function(player: Player, damage: number)
			RunManager.damagePlayer(player, damage)
		end,
	})
end

function RunManager.startRun(initiator: Player?): (boolean, string)
	if _state == "Playing" or _state == "Boss" then
		return false, "A run is already in progress."
	end

	local allPlayers = Players:GetPlayers()
	if #allPlayers == 0 then
		return false, "No players available to start a run."
	end

	table.clear(_participants)
	table.clear(_participantList)
	table.clear(_triggeredSwarms)
	table.clear(_triggeredBosses)
	table.clear(_miniBossIds)

	EnemyManager.clearAllEnemies()
	MapBuilder.setBossRingActive(false)
	_bossRingLocked = false
	_activeBossCount = 0
	_finalBossEnemyId = nil
	_elapsed = 0
	_spawnTimer = 0
	_stateSyncTimer = 0
	_returnToLobbyTimer = 0

	-- Put initiator first, then up to MAX_COOP_PLAYERS teammates
	if initiator and initiator.Parent == Players then
		table.insert(_participantList, initiator)
	end
	for _, p in allPlayers do
		if #_participantList >= MAX_COOP_PLAYERS then
			break
		end
		if p ~= initiator then
			table.insert(_participantList, p)
		end
	end

	for slotIndex, player in _participantList do
		local atkMult, hpBonus, speedBonus, startingGold = getMetaBonuses(player)
		local baseMaxHp = WavesConfig.BASE_PLAYER_HP + hpBonus
		local baseMoveSpeed = WavesConfig.BASE_PLAYER_SPEED * (1 + speedBonus)

		local runState: PlayerRunState = {
			player = player,
			alive = true,
			downed = false,
			downedUntil = nil,
			hp = baseMaxHp,
			maxHp = baseMaxHp,
			baseMaxHp = baseMaxHp,
			baseMoveSpeed = baseMoveSpeed,
			baseAtkMult = atkMult,
			kills = 0,
			level = 1,
			xp = 0,
			xpToNext = WavesConfig.getXpForLevel(1),
			goldEarned = startingGold,
			activeWeapons = {
				[WeaponsConfig.DEFAULT_STARTER_WEAPON] = 1,
			},
			passives = {},
			shieldUntil = os.clock() + 2.0,
			iFrameUntil = 0,
			isChoosingUpgrade = false,
			upgradeExpiresAt = nil,
			doubleSpeedEnabled = false,
		}

		_participants[player] = runState
		teleportPlayer(player, MapBuilder.getArenaSpawnCFrame(slotIndex))
		applyCharacterStats(runState)
	end

	if _deps and _deps.combatManager then
		if type(_deps.combatManager.clearAll) == "function" then
			pcall(_deps.combatManager.clearAll)
		end
		if type(_deps.combatManager.initPlayer) == "function" then
			for _, player in _participantList do
				pcall(_deps.combatManager.initPlayer, player)
			end
		elseif type(_deps.combatManager.resetRun) == "function" then
			pcall(_deps.combatManager.resetRun, _participantList)
		end
	end
	if _deps and _deps.gemManager then
		if type(_deps.gemManager.clearAll) == "function" then
			pcall(_deps.gemManager.clearAll)
		end
		if type(_deps.gemManager.resetPlayer) == "function" then
			for _, player in _participantList do
				pcall(_deps.gemManager.resetPlayer, player)
			end
		elseif type(_deps.gemManager.resetRun) == "function" then
			pcall(_deps.gemManager.resetRun, _participantList)
		end
	end

	_state = "Playing"
	RunManager.broadcastState()
	return true, "Run started!"
end

function RunManager.handlePlayerRemoving(player: Player)
	if not _participants[player] then
		return
	end
	_participants[player] = nil
	for i = 1, #_participantList do
		if _participantList[i] == player then
			table.remove(_participantList, i)
			break
		end
	end

	if _deps and _deps.combatManager and type(_deps.combatManager.removePlayer) == "function" then
		pcall(_deps.combatManager.removePlayer, player)
	end
	if _deps and _deps.gemManager and type(_deps.gemManager.removePlayer) == "function" then
		pcall(_deps.gemManager.removePlayer, player)
	end

	if (_state == "Playing" or _state == "Boss") and #_participantList == 0 then
		EnemyManager.clearAllEnemies()
		MapBuilder.setBossRingActive(false)
		_bossRingLocked = false
		_state = "Lobby"
		_elapsed = 0
	end
end

local function stepWaveDirector(dt: number, targets: { EnemyManager.PlayerTarget })
	local aliveTargets: { EnemyManager.PlayerTarget } = {}
	for i = 1, #targets do
		if targets[i].alive then
			table.insert(aliveTargets, targets[i])
		end
	end
	if #aliveTargets == 0 then
		return
	end

	local playerCount = math.max(1, #_participantList)
	local coopHpMult = 1 + (playerCount - 1) * WavesConfig.COOP_HP_SCALE_PER_PLAYER
	local coopDensityMult = 1 + (playerCount - 1) * WavesConfig.COOP_DENSITY_SCALE_PER_PLAYER
	local segment = WavesConfig.getSegment(_elapsed)

	-- 1. Timed Swarm Events (1:30 & 4:30)
	for _, swarm in WavesConfig.SwarmEvents do
		if not _triggeredSwarms[swarm.id] and _elapsed >= swarm.triggerTime then
			_triggeredSwarms[swarm.id] = true
			local anchor = aliveTargets[math.random(1, #aliveTargets)]
			local count = math.floor(swarm.count * coopDensityMult + 0.5)
			EnemyManager.spawnRing(
				swarm.enemyId,
				anchor.x,
				anchor.z,
				count,
				swarm.spawnRadius - 6,
				swarm.spawnRadius + 6,
				segment.hpMultiplier * coopHpMult,
				segment.speedMultiplier
			)
			if _deps then
				_deps.combatVfxRemote:FireAllClients({
					kind = "Announcement",
					origin = Vector3.new(anchor.x, 2, anchor.z),
					color = Color3.fromRGB(255, 95, 75),
				})
			end
		end
	end

	-- 2. Timed Boss Events (3:00, 6:00, 8:00)
	for _, bossEvent in WavesConfig.BossEvents do
		if not _triggeredBosses[bossEvent.id] and _elapsed >= bossEvent.triggerTime then
			_triggeredBosses[bossEvent.id] = true
			local anchor = aliveTargets[math.random(1, #aliveTargets)]
			local angle = math.random() * math.pi * 2
			local spawnX = anchor.x + math.cos(angle) * 42
			local spawnZ = anchor.z + math.sin(angle) * 42

			local bossEnemy = EnemyManager.spawnEnemy(
				bossEvent.enemyId,
				spawnX,
				spawnZ,
				coopHpMult,
				1.0
			)

			if bossEnemy then
				_activeBossCount += 1
				if bossEvent.isFinalBoss then
					_finalBossEnemyId = bossEnemy.id
					if bossEvent.arenaLockRadius then
						_bossRingLocked = true
						_bossRingCenterX = 0
						_bossRingCenterZ = 0
						_bossRingRadius = bossEvent.arenaLockRadius
						MapBuilder.setBossRingActive(true, MapBuilder.ARENA_CENTER, bossEvent.arenaLockRadius)
						EnemyManager.setArenaLock(0, 0, bossEvent.arenaLockRadius)
					end
				elseif bossEvent.dropsLuckyChest then
					_miniBossIds[bossEnemy.id] = true
				end

				_state = "Boss"
				RunManager.broadcastState()
			end
		end
	end

	-- 3. Regular wave spawning (slows down slightly during Final Boss so player can dodge spiral)
	_spawnTimer += dt
	local interval = if _finalBossEnemyId ~= nil then segment.spawnInterval * 1.8 else segment.spawnInterval
	if _spawnTimer >= interval then
		_spawnTimer -= interval
		local maxActive = math.min(MAX_SCALED_ACTIVE_ENEMIES, math.floor(segment.maxActive * coopDensityMult))
		local currentCount = EnemyManager.getActiveCount()
		if currentCount < maxActive then
			local batch = math.min(
				maxActive - currentCount,
				math.max(1, math.floor(segment.batchSize * coopDensityMult + 0.5))
			)
			for _ = 1, batch do
				local anchor = aliveTargets[math.random(1, #aliveTargets)]
				local enemyId = pickWeightedEnemy(segment.pool)
				local angle = math.random() * math.pi * 2
				local dist = WavesConfig.SPAWN_RING_MIN
					+ math.random() * (WavesConfig.SPAWN_RING_MAX - WavesConfig.SPAWN_RING_MIN)
				EnemyManager.spawnEnemy(
					enemyId,
					anchor.x + math.cos(angle) * dist,
					anchor.z + math.sin(angle) * dist,
					segment.hpMultiplier * coopHpMult,
					segment.speedMultiplier
				)
			end
		end
	end
end

function RunManager.step(dt: number)
	if _state == "Lobby" then
		return
	end

	if _state == "Victory" or _state == "Defeat" then
		_returnToLobbyTimer -= dt
		if _returnToLobbyTimer <= 0 then
			returnAllToLobby()
		end
		return
	end

	-- Solo Level-Up pause freezes simulation cleanly
	if isSoloPaused() then
		return
	end

	local now = os.clock()
	local scaledDt = math.min(dt, 0.1) * getTimeScale()
	_elapsed += scaledDt

	-- Build player target snapshots, process regen, revive timeouts, and boss ring clamping
	local targets: { EnemyManager.PlayerTarget } = {}
	local anyAliveOrReviving = false

	for _, player in _participantList do
		local runState = _participants[player]
		if runState then
			-- Expire downed revive window
			if runState.downed and runState.downedUntil and now >= runState.downedUntil then
				runState.downed = false
				runState.alive = false
				runState.downedUntil = nil
				RunManager.sendStateToPlayer(player)
			end

			if runState.alive then
				anyAliveOrReviving = true
			end

			-- Passive HP regeneration (Energy Drink)
			if runState.alive and not runState.downed and runState.hp < runState.maxHp then
				local derived = RunManager.getDerivedStats(player)
				if derived.hpRegenPerSec > 0 then
					runState.hp = math.min(runState.maxHp, runState.hp + runState.maxHp * derived.hpRegenPerSec * scaledDt)
					local hum = getHumanoid(player)
					if hum then
						hum.Health = math.clamp(runState.hp, 1, runState.maxHp)
					end
				end
			end

			local root = getRootPart(player)
			if root then
				-- Clamp inside Final Boss lock ring if active
				if _bossRingLocked and runState.alive and not runState.downed then
					local dx = root.Position.X - _bossRingCenterX
					local dz = root.Position.Z - _bossRingCenterZ
					local maxR = _bossRingRadius - 3.5
					local distSq = dx * dx + dz * dz
					if distSq > maxR * maxR then
						local inv = maxR / math.sqrt(distSq)
						root.CFrame = CFrame.new(
							_bossRingCenterX + dx * inv,
							root.Position.Y,
							_bossRingCenterZ + dz * inv
						) * root.CFrame.Rotation
					end
				end

				table.insert(targets, {
					player = player,
					x = root.Position.X,
					z = root.Position.Z,
					alive = runState.alive and not runState.downed,
				})
			end
		end
	end

	if not anyAliveOrReviving then
		endRun("Defeat")
		return
	end

	-- Step Wave Director, Enemies, Combat, and Gems/Crates
	stepWaveDirector(scaledDt, targets)
	EnemyManager.step(scaledDt, targets)

	local alivePlayers: { Player } = {}
	for i = 1, #targets do
		if targets[i].alive then
			table.insert(alivePlayers, targets[i].player)
		end
	end
	local isCoop = #_participantList > 1

	if _deps and _deps.combatManager and type(_deps.combatManager.step) == "function" then
		local ok, err = pcall(_deps.combatManager.step, scaledDt, alivePlayers, EnemyManager.getSpatialGrid(), isCoop)
		if not ok then
			warn("[RunManager] CombatManager.step error:", err)
		end
	end
	if _deps and _deps.gemManager and type(_deps.gemManager.step) == "function" then
		local ok, err = pcall(_deps.gemManager.step, scaledDt, alivePlayers, isCoop)
		if not ok then
			warn("[RunManager] GemManager.step error:", err)
		end
	end

	-- Periodic HUD state sync (5 Hz)
	_stateSyncTimer += dt
	if _stateSyncTimer >= STATE_SYNC_INTERVAL then
		_stateSyncTimer %= STATE_SYNC_INTERVAL
		for _, player in _participantList do
			RunManager.sendStateToPlayer(player)
		end
	end
end

return RunManager
