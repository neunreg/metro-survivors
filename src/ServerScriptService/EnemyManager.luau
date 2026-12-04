--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EnemiesConfig = require(ReplicatedStorage.Config.EnemiesConfig)
local WavesConfig = require(ReplicatedStorage.Config.WavesConfig)
local SpatialGrid = require(ReplicatedStorage.Shared.SpatialGrid)
local Types = require(ReplicatedStorage.Shared.Types)

export type EnemyId = Types.EnemyId
export type EnemyState = Types.EnemyState
export type EnemySnapshotItem = Types.EnemySnapshotItem
export type CombatVFXPayload = Types.CombatVFXPayload

export type PlayerTarget = {
	player: Player,
	x: number,
	z: number,
	alive: boolean,
}

export type EnemyManagerDeps = {
	enemySnapshotRemote: UnreliableRemoteEvent,
	combatVfxRemote: UnreliableRemoteEvent,
}

export type EnemyManagerCallbacks = {
	onEnemyKilled: ((enemy: EnemyState, killer: Player?) -> ())?,
	onPlayerDamaged: ((player: Player, damage: number, sourceEnemy: EnemyState?) -> ())?,
}

type BossAIState = {
	phase: "Chase" | "Telegraph" | "Dash",
	phaseTimer: number,
	dashCooldownTimer: number,
	dashDirX: number,
	dashDirZ: number,
	spiralAngle: number,
}

type EnemyProjectile = {
	x: number,
	z: number,
	vx: number,
	vz: number,
	radius: number,
	damage: number,
	lifetime: number,
}

local EnemyManager = {}

local SNAPSHOT_INTERVAL = 1 / 20 -- 20 Hz replication
local PLAYER_HIT_RADIUS = 2.0
local CONTACT_ATTACK_COOLDOWN = 0.65
local KNOCKBACK_DECAY_RATE = 9.0
local SEPARATION_STRENGTH = 14.0
local MAX_SEPARATION_NEIGHBORS = 6
local HARD_MAX_ENEMIES = 500
local ARENA_HALF_SIZE = WavesConfig.ARENA_HALF_SIZE

local _enemies: { EnemyState } = {}
local _idToIndex: { [number]: number } = {}
local _bossStates: { [number]: BossAIState } = {}
local _projectiles: { EnemyProjectile } = {}
local _grid: SpatialGrid.SpatialGrid<EnemyState> = SpatialGrid.new(14)

local _nextEnemyId = 0
local _snapshotAccumulator = 0
local _lastSentNonEmpty = false

local _enemySnapshotRemote: UnreliableRemoteEvent? = nil
local _combatVfxRemote: UnreliableRemoteEvent? = nil
local _callbacks: EnemyManagerCallbacks = {}

local _arenaLockActive = false
local _arenaLockCenterX = 0
local _arenaLockCenterZ = 0
local _arenaLockRadius = WavesConfig.FINAL_BOSS_RING_RADIUS

local function clampToArena(x: number, z: number, radius: number): (number, number)
	local limit = ARENA_HALF_SIZE - math.max(radius, 2.0) - 2.0
	local cx = math.clamp(x, -limit, limit)
	local cz = math.clamp(z, -limit, limit)

	if _arenaLockActive then
		local dx = cx - _arenaLockCenterX
		local dz = cz - _arenaLockCenterZ
		local maxDist = math.max(8, _arenaLockRadius - radius - 2.0)
		local distSq = dx * dx + dz * dz
		if distSq > maxDist * maxDist then
			local invDist = maxDist / math.sqrt(distSq)
			cx = _arenaLockCenterX + dx * invDist
			cz = _arenaLockCenterZ + dz * invDist
		end
	end

	return cx, cz
end

local function emitVfx(payload: CombatVFXPayload)
	if _combatVfxRemote then
		_combatVfxRemote:FireAllClients(payload)
	end
end

local function removeEnemyAtIndex(index: number)
	local count = #_enemies
	local removed = _enemies[index]
	if not removed then
		return
	end

	_idToIndex[removed.id] = nil
	_bossStates[removed.id] = nil

	if index ~= count then
		local last = _enemies[count]
		_enemies[index] = last
		_idToIndex[last.id] = index
	end
	_enemies[count] = nil :: any
end

local function findNearestTarget(x: number, z: number, targets: { PlayerTarget }): (PlayerTarget?, number, number, number)
	local best: PlayerTarget? = nil
	local bestDistSq = math.huge
	local bestDx = 0
	local bestDz = 0

	for i = 1, #targets do
		local target = targets[i]
		if target.alive then
			local dx = target.x - x
			local dz = target.z - z
			local distSq = dx * dx + dz * dz
			if distSq < bestDistSq then
				bestDistSq = distSq
				best = target
				bestDx = dx
				bestDz = dz
			end
		end
	end

	return best, bestDx, bestDz, bestDistSq
end

local function spawnEnemyProjectile(
	originX: number,
	originZ: number,
	dirX: number,
	dirZ: number,
	speed: number,
	damage: number,
	radius: number,
	lifetime: number,
	color: Color3
)
	local proj: EnemyProjectile = {
		x = originX,
		z = originZ,
		vx = dirX * speed,
		vz = dirZ * speed,
		radius = radius,
		damage = damage,
		lifetime = lifetime,
	}
	table.insert(_projectiles, proj)

	emitVfx({
		kind = "EnemyProjectile",
		origin = Vector3.new(originX, 2.2, originZ),
		target = Vector3.new(originX + dirX * speed * lifetime, 2.2, originZ + dirZ * speed * lifetime),
		radius = radius,
		damage = damage,
		color = color,
	})
end

function EnemyManager.init(deps: EnemyManagerDeps)
	_enemySnapshotRemote = deps.enemySnapshotRemote
	_combatVfxRemote = deps.combatVfxRemote
end

function EnemyManager.setCallbacks(callbacks: EnemyManagerCallbacks)
	_callbacks = callbacks
end

function EnemyManager.setArenaLock(centerX: number?, centerZ: number?, radius: number?)
	if radius and radius > 0 then
		_arenaLockActive = true
		_arenaLockCenterX = centerX or 0
		_arenaLockCenterZ = centerZ or 0
		_arenaLockRadius = radius
	else
		_arenaLockActive = false
	end
end

function EnemyManager.spawnEnemy(
	enemyId: EnemyId,
	x: number,
	z: number,
	hpMultiplier: number?,
	speedMultiplier: number?
): EnemyState?
	if #_enemies >= HARD_MAX_ENEMIES then
		local cfgCheck = EnemiesConfig.get(enemyId)
		if not cfgCheck.isBoss then
			return nil
		end
	end

	local config = EnemiesConfig.get(enemyId)
	local hpMult = hpMultiplier or 1
	local spdMult = speedMultiplier or 1
	local clampedX, clampedZ = clampToArena(x, z, config.radius)

	_nextEnemyId += 1
	local id = _nextEnemyId
	local maxHp = math.max(1, math.floor(config.maxHp * hpMult + 0.5))

	local state: EnemyState = {
		id = id,
		typeId = enemyId,
		x = clampedX,
		z = clampedZ,
		vx = 0,
		vz = 0,
		hp = maxHp,
		maxHp = maxHp,
		speed = config.speed * spdMult,
		radius = config.radius,
		damage = config.damage,
		knockbackResistance = config.knockbackResistance,
		attackTimer = 0,
		specialTimer = if config.projectileCooldown then config.projectileCooldown * 0.65 else 0,
		slowTimer = 0,
		slowFactor = 1,
		alive = true,
	}

	local index = #_enemies + 1
	_enemies[index] = state
	_idToIndex[id] = index

	if config.isBoss then
		_bossStates[id] = {
			phase = "Chase",
			phaseTimer = 0,
			dashCooldownTimer = (config.dashCooldown or 5.0) * 0.6,
			dashDirX = 0,
			dashDirZ = 1,
			spiralAngle = 0,
		}
	end

	_grid:insert(state, state.x, state.z)
	return state
end

function EnemyManager.spawnRing(
	enemyId: EnemyId,
	centerX: number,
	centerZ: number,
	count: number,
	minRadius: number,
	maxRadius: number,
	hpMultiplier: number?,
	speedMultiplier: number?
): number
	local spawned = 0
	if count <= 0 then
		return 0
	end

	local angleStep = (math.pi * 2) / count
	local baseOffset = math.random() * math.pi * 2

	for i = 0, count - 1 do
		local angle = baseOffset + i * angleStep + (math.random() - 0.5) * (angleStep * 0.5)
		local dist = minRadius + math.random() * math.max(0, maxRadius - minRadius)
		local sx = centerX + math.cos(angle) * dist
		local sz = centerZ + math.sin(angle) * dist
		local enemy = EnemyManager.spawnEnemy(enemyId, sx, sz, hpMultiplier, speedMultiplier)
		if enemy then
			spawned += 1
		end
	end

	return spawned
end

function EnemyManager.getEnemyById(enemyId: number): EnemyState?
	local index = _idToIndex[enemyId]
	if not index then
		return nil
	end
	return _enemies[index]
end

function EnemyManager.getActiveEnemies(): { EnemyState }
	return _enemies
end

function EnemyManager.getActiveCount(): number
	return #_enemies
end

function EnemyManager.hasActiveBoss(): boolean
	for i = 1, #_enemies do
		local cfg = EnemiesConfig.get(_enemies[i].typeId)
		if cfg.isBoss then
			return true
		end
	end
	return false
end

function EnemyManager.getSpatialGrid(): SpatialGrid.SpatialGrid<EnemyState>
	return _grid
end

function EnemyManager.applyKnockback(enemyId: number, dirX: number, dirZ: number, force: number)
	local enemy = EnemyManager.getEnemyById(enemyId)
	if not enemy or not enemy.alive then
		return
	end

	local lenSq = dirX * dirX + dirZ * dirZ
	if lenSq <= 1e-6 then
		return
	end

	local resist = math.clamp(enemy.knockbackResistance, 0, 1)
	local effective = force * (1 - resist)
	if effective <= 0.05 then
		return
	end

	local invLen = 1 / math.sqrt(lenSq)
	enemy.vx += dirX * invLen * effective
	enemy.vz += dirZ * invLen * effective
end

function EnemyManager.applySlow(enemyId: number, slowFactor: number, duration: number)
	local enemy = EnemyManager.getEnemyById(enemyId)
	if not enemy or not enemy.alive then
		return
	end

	local clamped = math.clamp(slowFactor, 0.2, 1.0)
	if clamped < enemy.slowFactor or enemy.slowTimer <= 0 then
		enemy.slowFactor = clamped
	end
	enemy.slowTimer = math.max(enemy.slowTimer, duration)
end

function EnemyManager.damageEnemy(
	enemyId: number,
	amount: number,
	sourcePlayer: Player?,
	knockbackDirX: number?,
	knockbackDirZ: number?,
	knockbackForce: number?
): (boolean, EnemyState?)
	local index = _idToIndex[enemyId]
	if not index then
		return false, nil
	end

	local enemy = _enemies[index]
	if not enemy or not enemy.alive then
		return false, nil
	end

	enemy.hp -= amount

	if knockbackDirX and knockbackDirZ and knockbackForce and knockbackForce > 0 then
		EnemyManager.applyKnockback(enemyId, knockbackDirX, knockbackDirZ, knockbackForce)
	end

	if enemy.hp <= 0 then
		enemy.hp = 0
		enemy.alive = false
		removeEnemyAtIndex(index)

		if _callbacks.onEnemyKilled then
			_callbacks.onEnemyKilled(enemy, sourcePlayer)
		end
		return true, enemy
	end

	return false, enemy
end

function EnemyManager.clearNormalEnemies(sourcePlayer: Player?, center: Vector3?, radius: number?): number
	local killed = 0
	local hasRadius = center ~= nil and radius ~= nil and radius > 0
	local cx = if center then center.X else 0
	local cz = if center then center.Z else 0
	local radiusSq = if radius then radius * radius else math.huge

	local i = #_enemies
	while i >= 1 do
		local enemy = _enemies[i]
		local config = EnemiesConfig.get(enemy.typeId)
		if not config.isBoss then
			local inRange = true
			if hasRadius then
				local dx = enemy.x - cx
				local dz = enemy.z - cz
				inRange = (dx * dx + dz * dz) <= radiusSq
			end

			if inRange then
				enemy.hp = 0
				enemy.alive = false
				removeEnemyAtIndex(i)
				killed += 1
				if _callbacks.onEnemyKilled then
					_callbacks.onEnemyKilled(enemy, sourcePlayer)
				end
			end
		end
		i -= 1
	end

	if center then
		emitVfx({
			kind = "ScreenNuke",
			origin = Vector3.new(center.X, 1.5, center.Z),
			radius = radius or 90,
			color = Color3.fromRGB(255, 165, 55),
		})
	end

	return killed
end

function EnemyManager.clearAllEnemies()
	table.clear(_enemies)
	table.clear(_idToIndex)
	table.clear(_bossStates)
	table.clear(_projectiles)
	_grid:clear()
	_arenaLockActive = false
	_snapshotAccumulator = 0
	EnemyManager.broadcastSnapshot()
end

function EnemyManager.broadcastSnapshot()
	if not _enemySnapshotRemote then
		return
	end

	local count = #_enemies
	if count == 0 then
		if _lastSentNonEmpty then
			_enemySnapshotRemote:FireAllClients({})
			_lastSentNonEmpty = false
		end
		return
	end

	local snapshot = table.create(count) :: { EnemySnapshotItem }
	for i = 1, count do
		local e = _enemies[i]
		snapshot[i] = {
			id = e.id,
			typeId = e.typeId,
			x = e.x,
			z = e.z,
			hpRatio = if e.maxHp > 0 then math.clamp(e.hp / e.maxHp, 0, 1) else 0,
		}
	end

	_enemySnapshotRemote:FireAllClients(snapshot)
	_lastSentNonEmpty = true
end

local function stepProjectiles(dt: number, targets: { PlayerTarget })
	local i = #_projectiles
	while i >= 1 do
		local p = _projectiles[i]
		p.lifetime -= dt
		p.x += p.vx * dt
		p.z += p.vz * dt

		local expired = p.lifetime <= 0
			or math.abs(p.x) > ARENA_HALF_SIZE + 8
			or math.abs(p.z) > ARENA_HALF_SIZE + 8

		if not expired then
			local hitRadius = p.radius + PLAYER_HIT_RADIUS
			local hitRadiusSq = hitRadius * hitRadius
			for tIdx = 1, #targets do
				local target = targets[tIdx]
				if target.alive then
					local dx = target.x - p.x
					local dz = target.z - p.z
					if dx * dx + dz * dz <= hitRadiusSq then
						if _callbacks.onPlayerDamaged then
							_callbacks.onPlayerDamaged(target.player, p.damage, nil)
						end
						expired = true
						break
					end
				end
			end
		end

		if expired then
			local last = #_projectiles
			if i ~= last then
				_projectiles[i] = _projectiles[last]
			end
			_projectiles[last] = nil :: any
		end

		i -= 1
	end
end

function EnemyManager.step(dt: number, targets: { PlayerTarget })
	if dt <= 0 then
		return
	end

	-- Clamp dt to avoid huge teleports during studio hiccups
	local clampedDt = math.min(dt, 0.1)

	-- 1. Rebuild spatial grid once per frame for fast neighbor separation & combat queries
	_grid:clear()
	local count = #_enemies
	for i = 1, count do
		local e = _enemies[i]
		_grid:insert(e, e.x, e.z)
	end

	local knockbackDecay = math.exp(-KNOCKBACK_DECAY_RATE * clampedDt)

	-- 2. Update every enemy with 2D vector steering + spatial grid separation
	for i = 1, count do
		local e = _enemies[i]
		if not e or not e.alive then
			continue
		end
		local config = EnemiesConfig.get(e.typeId)

		if e.attackTimer > 0 then
			e.attackTimer = math.max(0, e.attackTimer - clampedDt)
		end
		if e.specialTimer > 0 then
			e.specialTimer = math.max(0, e.specialTimer - clampedDt)
		end
		if e.slowTimer > 0 then
			e.slowTimer -= clampedDt
			if e.slowTimer <= 0 then
				e.slowTimer = 0
				e.slowFactor = 1
			end
		end

		local target, dx, dz, distSq = findNearestTarget(e.x, e.z, targets)
		local moveX = 0
		local moveZ = 0

		if target then
			local dist = math.sqrt(distSq)
			local dirX = if dist > 1e-4 then dx / dist else 0
			local dirZ = if dist > 1e-4 then dz / dist else 1
			local effectiveSpeed = e.speed * e.slowFactor

			if config.isBoss then
				local bossState = _bossStates[e.id]
				if bossState then
					if bossState.phase == "Telegraph" then
						bossState.phaseTimer -= clampedDt
						-- Hold position during dash telegraph
						if bossState.phaseTimer <= 0 then
							bossState.phase = "Dash"
							bossState.phaseTimer = config.dashDuration or 0.75
						end
					elseif bossState.phase == "Dash" then
						bossState.phaseTimer -= clampedDt
						local dashSpeed = (config.dashSpeed or 38) * e.slowFactor
						moveX = bossState.dashDirX * dashSpeed
						moveZ = bossState.dashDirZ * dashSpeed
						if bossState.phaseTimer <= 0 then
							bossState.phase = "Chase"
							bossState.dashCooldownTimer = config.dashCooldown or 5.0
						end
					else
						-- Chase phase
						moveX = dirX * effectiveSpeed
						moveZ = dirZ * effectiveSpeed

						bossState.dashCooldownTimer -= clampedDt
						if bossState.dashCooldownTimer <= 0 and dist <= (config.attackRange or 50) + 18 then
							bossState.phase = "Telegraph"
							bossState.phaseTimer = config.telegraphDuration or 0.85
							bossState.dashDirX = dirX
							bossState.dashDirZ = dirZ
							emitVfx({
								kind = "BossTelegraph",
								origin = Vector3.new(e.x, 0.4, e.z),
								target = Vector3.new(
									e.x + dirX * (config.dashSpeed or 38) * (config.dashDuration or 0.75),
									0.4,
									e.z + dirZ * (config.dashSpeed or 38) * (config.dashDuration or 0.75)
								),
								radius = e.radius,
								color = config.accentColor,
							})
						elseif e.specialTimer <= 0 and config.projectileSpeed and config.projectileCooldown then
							e.specialTimer = config.projectileCooldown
							if e.typeId == "ApexMutant" then
								-- Rotating toxic bullet spiral (8 orbs)
								local orbCount = 8
								bossState.spiralAngle += 0.45
								for k = 0, orbCount - 1 do
									local angle = bossState.spiralAngle + (k / orbCount) * math.pi * 2
									spawnEnemyProjectile(
										e.x,
										e.z,
										math.cos(angle),
										math.sin(angle),
										config.projectileSpeed,
										math.floor(e.damage * 0.75),
										2.2,
										3.2,
										config.accentColor
									)
								end
							else
								-- Butcher Boss radial cleave volley (6 shots)
								local baseAngle = math.atan2(dirZ, dirX)
								local shotCount = 6
								for k = 0, shotCount - 1 do
									local angle = baseAngle + (k / shotCount) * math.pi * 2
									spawnEnemyProjectile(
										e.x,
										e.z,
										math.cos(angle),
										math.sin(angle),
										config.projectileSpeed,
										math.floor(e.damage * 0.7),
										2.0,
										2.8,
										config.accentColor
									)
								end
							end
						end
					end
				end
			elseif config.role == "Ranged" and config.attackRange then
				if dist > config.attackRange then
					moveX = dirX * effectiveSpeed
					moveZ = dirZ * effectiveSpeed
				else
					-- Gentle strafe at preferred range and fire acid orb
					moveX = -dirZ * (effectiveSpeed * 0.25)
					moveZ = dirX * (effectiveSpeed * 0.25)
					if e.specialTimer <= 0 and config.projectileSpeed and config.projectileCooldown then
						e.specialTimer = config.projectileCooldown
						spawnEnemyProjectile(
							e.x,
							e.z,
							dirX,
							dirZ,
							config.projectileSpeed,
							e.damage,
							1.8,
							2.6,
							config.color
						)
					end
				end
			else
				-- Direct chase (CityWalker, StreetRunner, RiotBrute)
				moveX = dirX * effectiveSpeed
				moveZ = dirZ * effectiveSpeed
			end

			-- Contact damage check against nearest alive player
			local contactDist = e.radius + PLAYER_HIT_RADIUS
			if distSq <= contactDist * contactDist and e.attackTimer <= 0 then
				e.attackTimer = CONTACT_ATTACK_COOLDOWN
				if _callbacks.onPlayerDamaged then
					_callbacks.onPlayerDamaged(target.player, e.damage, e)
				end
			end
		end

		-- Lightweight spatial grid neighbor separation (skip for bosses so they plow through fodder)
		local sepX = 0
		local sepZ = 0
		if not config.isBoss then
			local neighborCount = 0
			local queryRadius = e.radius * 2.2
			_grid:forEachInRadius(e.x, e.z, queryRadius, function(other: EnemyState, otherDistSq: number)
				if other.id == e.id or neighborCount >= MAX_SEPARATION_NEIGHBORS then
					return
				end
				local minSep = e.radius + other.radius
				if otherDistSq < minSep * minSep then
					neighborCount += 1
					if otherDistSq > 1e-5 then
						local invD = 1 / math.sqrt(otherDistSq)
						local overlap = (minSep - (1 / invD)) / minSep
						sepX += (e.x - other.x) * invD * overlap
						sepZ += (e.z - other.z) * invD * overlap
					else
						sepX += (e.id % 2 == 0 and 1 or -1) * 0.5
						sepZ += (e.id % 3 == 0 and 1 or -1) * 0.5
					end
				end
			end)
		end

		-- Integrate movement + separation + decaying knockback velocity
		local nextX = e.x + (moveX + sepX * SEPARATION_STRENGTH + e.vx) * clampedDt
		local nextZ = e.z + (moveZ + sepZ * SEPARATION_STRENGTH + e.vz) * clampedDt
		e.vx *= knockbackDecay
		e.vz *= knockbackDecay
		if math.abs(e.vx) < 0.05 then
			e.vx = 0
		end
		if math.abs(e.vz) < 0.05 then
			e.vz = 0
		end

		e.x, e.z = clampToArena(nextX, nextZ, e.radius)
	end

	-- 3. Update enemy projectiles
	stepProjectiles(clampedDt, targets)

	-- 4. Replicate compact enemy snapshots at 20 Hz
	_snapshotAccumulator += clampedDt
	if _snapshotAccumulator >= SNAPSHOT_INTERVAL then
		_snapshotAccumulator %= SNAPSHOT_INTERVAL
		EnemyManager.broadcastSnapshot()
	end
end

return EnemyManager
