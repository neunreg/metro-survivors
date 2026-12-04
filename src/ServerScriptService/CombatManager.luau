--!strict

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local SpatialGrid = require(ReplicatedStorage.Shared.SpatialGrid)
local WeaponsConfig = require(ReplicatedStorage.Config.WeaponsConfig)
local PassivesConfig = require(ReplicatedStorage.Config.PassivesConfig)
local WavesConfig = require(ReplicatedStorage.Config.WavesConfig)
local DataManager = require(script.Parent.DataManager)
local MonetizationManager = require(script.Parent.MonetizationManager)
local GemManager = require(script.Parent.GemManager)

export type WeaponId = Types.WeaponId
export type PassiveId = Types.PassiveId
export type EnemyState = Types.EnemyState
export type CombatVFXPayload = Types.CombatVFXPayload
export type UpgradeChoice = Types.UpgradeChoice

export type ComputedPlayerStats = {
	damageMult: number,
	flatAtkBonus: number,
	cooldownMult: number,
	durationMult: number,
	xpGainMult: number,
	pickupRadiusMult: number,
	moveSpeedMult: number,
	maxHpMult: number,
	hpRegenPerSec: number,
	flatHpBonus: number,
}

export type CombatManagerHooks = {
	getPlayerPosition: (player: Player) -> Vector3?,
	damageEnemy: (
		enemy: EnemyState,
		damage: number,
		attacker: Player,
		knockbackX: number,
		knockbackZ: number,
		slowFactor: number?,
		slowDuration: number?
	) -> boolean,
	onHealPlayer: ((player: Player, hpPercent: number) -> ())?,
	onStatsChanged: ((player: Player, stats: ComputedPlayerStats) -> ())?,
}

type OrbitState = {
	active: boolean,
	remaining: number,
	angle: number,
	vfxTimer: number,
	hitCooldowns: { [number]: number },
}

type PlayerCombatState = {
	player: Player,
	activeWeapons: { [WeaponId]: number },
	passives: { [PassiveId]: number },
	weaponTimers: { [WeaponId]: number },
	orbit: OrbitState,
	stats: ComputedPlayerStats,
	regenTimer: number,
}

type ActiveProjectile = {
	owner: Player,
	weaponId: WeaponId,
	evolved: boolean,
	isMini: boolean,
	bouncing: boolean,
	x: number,
	z: number,
	vx: number,
	vz: number,
	speed: number,
	radius: number,
	damage: number,
	knockback: number,
	critChance: number,
	critMultiplier: number,
	remainingHits: number,
	remainingLife: number,
	splitCount: number,
	color: Color3,
	hitCooldowns: { [number]: number },
}

local ARENA_Y = 2.4
local ORBIT_HIT_COOLDOWN = 0.35
local ORBIT_VFX_INTERVAL = 0.12
local BOUNCE_REHIT_COOLDOWN = 0.22
local SUPERCELL_CHAIN_RADIUS = 24
local SUPERCELL_CHAIN_DAMAGE_MULT = 0.75
local QUANTUM_MINI_DAMAGE_MULT = 0.45

local CombatManager = {}

local _initialized = false
local _hooks: CombatManagerHooks? = nil
local _combatVfxRemote: UnreliableRemoteEvent? = nil
local _playerStates: { [number]: PlayerCombatState } = {}
local _projectiles: { ActiveProjectile } = {}
local _rng = Random.new()
local _queryScratch: { EnemyState } = {}

local function getOrCreateCombatVfxRemote(): UnreliableRemoteEvent
	local remotes = ReplicatedStorage:FindFirstChild("Remotes")
	if not remotes or not remotes:IsA("Folder") then
		local folder = Instance.new("Folder")
		folder.Name = "Remotes"
		folder.Parent = ReplicatedStorage
		remotes = folder
	end
	local existing = (remotes :: Folder):FindFirstChild("CombatVFX")
	if existing and existing:IsA("UnreliableRemoteEvent") then
		return existing
	end
	local remote = Instance.new("UnreliableRemoteEvent")
	remote.Name = "CombatVFX"
	remote.Parent = remotes
	return remote
end

local function emitVfx(payload: CombatVFXPayload)
	if _combatVfxRemote then
		_combatVfxRemote:FireAllClients(payload)
	end
end

local function recomputeStats(state: PlayerCombatState)
	local player = state.player
	local passives = state.passives
	local meta = DataManager.getMetaBonuses(player)

	local damageBonus = PassivesConfig.getBonus("HiPowerBullet", passives.HiPowerBullet or 0)
	local cooldownDelta = PassivesConfig.getBonus("EnergyCube", passives.EnergyCube or 0)
	local durationBonus = PassivesConfig.getBonus("ExoBracer", passives.ExoBracer or 0)
	local xpBonus = PassivesConfig.getBonus("XPScroll", passives.XPScroll or 0)
	local pickupBonus = PassivesConfig.getBonus("Magnet", passives.Magnet or 0)
	local speedBonus = PassivesConfig.getBonus("Sneakers", passives.Sneakers or 0)
	local maxHpBonus = PassivesConfig.getBonus("FitnessGuide", passives.FitnessGuide or 0)
	local regenPerSec = PassivesConfig.getBonus("EnergyDrink", passives.EnergyDrink or 0)

	state.stats = {
		damageMult = 1.0 + damageBonus + meta.atkMultBonus,
		flatAtkBonus = meta.flatAtkBonus,
		cooldownMult = math.max(0.25, 1.0 + cooldownDelta),
		durationMult = 1.0 + durationBonus,
		xpGainMult = 1.0 + xpBonus,
		pickupRadiusMult = 1.0 + pickupBonus,
		moveSpeedMult = 1.0 + speedBonus + meta.moveSpeedBonus,
		maxHpMult = 1.0 + maxHpBonus,
		hpRegenPerSec = regenPerSec,
		flatHpBonus = meta.flatHpBonus,
	}

	if _hooks and _hooks.onStatsChanged then
		_hooks.onStatsChanged(player, state.stats)
	end
end

local function computeWeaponDamage(
	state: PlayerCombatState,
	weaponId: WeaponId,
	baseDamage: number,
	critChance: number?,
	critMultiplier: number?
): (number, boolean)
	local sGradeBonus = if weaponId == WeaponsConfig.DEFAULT_STARTER_WEAPON
			and MonetizationManager.hasStarterSGrade(state.player)
		then 0.25
		else 0

	local dmg = (baseDamage + state.stats.flatAtkBonus) * (state.stats.damageMult + sGradeBonus)
	local isCrit = false
	if critChance and critChance > 0 and _rng:NextNumber() < critChance then
		isCrit = true
		dmg *= (critMultiplier or 1.75)
	end
	return math.max(1, math.floor(dmg + 0.5)), isCrit
end

local function normalize2D(dx: number, dz: number): (number, number)
	local len = math.sqrt(dx * dx + dz * dz)
	if len <= 1e-6 then
		local angle = _rng:NextNumber(0, math.pi * 2)
		return math.cos(angle), math.sin(angle)
	end
	return dx / len, dz / len
end

local function isEnemyAlive(enemy: EnemyState): boolean
	return enemy.alive and enemy.hp > 0
end

local function fireNearestProjectile(
	state: PlayerCombatState,
	weaponId: WeaponId,
	level: number,
	px: number,
	pz: number,
	enemyGrid: SpatialGrid.SpatialGrid<EnemyState>
): boolean
	local cfg = WeaponsConfig.get(weaponId)
	local stats = WeaponsConfig.getStats(weaponId, level)
	local evolved = level >= cfg.evolvedLevel

	local nearest, _ = enemyGrid:findNearest(px, pz, stats.range, isEnemyAlive)
	if not nearest then
		return false
	end

	local baseDirX, baseDirZ = normalize2D(nearest.x - px, nearest.z - pz)
	local baseAngle = math.atan2(baseDirZ, baseDirX)
	local speed = stats.speed or 95
	local hitRadius = stats.radius or 2.2
	local pierce = stats.pierce or 1
	local knockback = stats.knockback or 4
	local life = (stats.range / math.max(1, speed)) * 1.15
	local color = if evolved then cfg.evolvedColor else cfg.color

	local count = stats.count
	local spreadStep = math.rad(7)
	local startOffset = -((count - 1) * 0.5) * spreadStep

	for i = 1, count do
		local angle = baseAngle + startOffset + (i - 1) * spreadStep
		local dx = math.cos(angle)
		local dz = math.sin(angle)

		table.insert(_projectiles, {
			owner = state.player,
			weaponId = weaponId,
			evolved = evolved,
			isMini = false,
			bouncing = false,
			x = px,
			z = pz,
			vx = dx * speed,
			vz = dz * speed,
			speed = speed,
			radius = hitRadius,
			damage = stats.damage,
			knockback = knockback,
			critChance = stats.critChance or 0,
			critMultiplier = stats.critMultiplier or 1.75,
			remainingHits = pierce,
			remainingLife = life,
			splitCount = 0,
			color = color,
			hitCooldowns = {},
		})

		emitVfx({
			kind = if evolved then "SpiritShuriken" else "Kunai",
			origin = Vector3.new(px, ARENA_Y, pz),
			target = Vector3.new(px + dx * math.min(stats.range, 48), ARENA_Y, pz + dz * math.min(stats.range, 48)),
			radius = hitRadius,
			color = color,
		})
	end

	return true
end

local function stepOrbitWeapon(
	state: PlayerCombatState,
	weaponId: WeaponId,
	level: number,
	dt: number,
	px: number,
	pz: number,
	enemyGrid: SpatialGrid.SpatialGrid<EnemyState>,
	isCoop: boolean
)
	local hooks = _hooks
	if not hooks then
		return
	end

	local cfg = WeaponsConfig.get(weaponId)
	local stats = WeaponsConfig.getStats(weaponId, level)
	local evolved = level >= cfg.evolvedLevel
	local orbit = state.orbit

	-- Decay per-enemy orbit hit cooldowns
	for enemyId, remaining in orbit.hitCooldowns do
		local nextCd = remaining - dt
		if nextCd <= 0 then
			orbit.hitCooldowns[enemyId] = nil
		else
			orbit.hitCooldowns[enemyId] = nextCd
		end
	end

	if evolved then
		-- Defender (Lv.6) is permanently active
		orbit.active = true
		orbit.remaining = 9999
	elseif orbit.active then
		orbit.remaining -= dt
		if orbit.remaining <= 0 then
			orbit.active = false
			state.weaponTimers[weaponId] = stats.cooldown * state.stats.cooldownMult
			return
		end
	else
		local cd = (state.weaponTimers[weaponId] or 0) - dt
		if cd <= 0 then
			orbit.active = true
			orbit.remaining = (stats.duration or 3.2) * state.stats.durationMult
		else
			state.weaponTimers[weaponId] = cd
			return
		end
	end

	local angularSpeed = stats.speed or 3.5
	orbit.angle = (orbit.angle + angularSpeed * dt) % (math.pi * 2)

	local orbitRadius = stats.range
	local bladeRadius = stats.radius or 3.2
	local bladeCount = stats.count
	local knockback = stats.knockback or 12
	local color = if evolved then cfg.evolvedColor else cfg.color
	local twoPi = math.pi * 2

	for b = 1, bladeCount do
		local theta = orbit.angle + (twoPi * (b - 1) / bladeCount)
		local bx = px + math.cos(theta) * orbitRadius
		local bz = pz + math.sin(theta) * orbitRadius

		local hits = enemyGrid:queryRadius(bx, bz, bladeRadius + 2.5, _queryScratch)
		for i = 1, #hits do
			local enemy = hits[i]
			if isEnemyAlive(enemy) and orbit.hitCooldowns[enemy.id] == nil then
				local dx = enemy.x - bx
				local dz = enemy.z - bz
				local hitDist = bladeRadius + enemy.radius
				if dx * dx + dz * dz <= hitDist * hitDist then
					orbit.hitCooldowns[enemy.id] = ORBIT_HIT_COOLDOWN
					local dmg, isCrit = computeWeaponDamage(state, weaponId, stats.damage, stats.critChance, stats.critMultiplier)
					local kbX, kbZ = normalize2D(enemy.x - px, enemy.z - pz)
					hooks.damageEnemy(enemy, dmg, state.player, kbX * knockback, kbZ * knockback, nil, nil)

					emitVfx({
						kind = "Hit",
						origin = Vector3.new(enemy.x, ARENA_Y, enemy.z),
						damage = dmg,
						isCrit = isCrit,
						color = color,
					})
				end
			end
		end

		GemManager.damageCratesInRadius(bx, bz, bladeRadius, stats.damage, state.player, isCoop)
	end

	orbit.vfxTimer += dt
	if orbit.vfxTimer >= ORBIT_VFX_INTERVAL then
		orbit.vfxTimer = 0
		emitVfx({
			kind = if evolved then "DefenderOrbit" else "GuardianOrbit",
			origin = Vector3.new(px, ARENA_Y, pz),
			target = Vector3.new(orbit.angle, bladeCount, bladeRadius),
			radius = orbitRadius,
			color = color,
		})
	end
end

local function fireAuraPulse(
	state: PlayerCombatState,
	weaponId: WeaponId,
	level: number,
	px: number,
	pz: number,
	enemyGrid: SpatialGrid.SpatialGrid<EnemyState>,
	isCoop: boolean
)
	local hooks = _hooks
	if not hooks then
		return
	end

	local cfg = WeaponsConfig.get(weaponId)
	local stats = WeaponsConfig.getStats(weaponId, level)
	local evolved = level >= cfg.evolvedLevel
	local radius = stats.radius or stats.range
	local knockback = stats.knockback or 2
	local slowFactor = stats.slowFactor
	local slowDuration = if stats.duration then stats.duration * state.stats.durationMult else nil
	local color = if evolved then cfg.evolvedColor else cfg.color

	local hits = enemyGrid:queryRadius(px, pz, radius + 3, _queryScratch)
	for i = 1, #hits do
		local enemy = hits[i]
		if isEnemyAlive(enemy) then
			local dx = enemy.x - px
			local dz = enemy.z - pz
			local maxDist = radius + enemy.radius
			if dx * dx + dz * dz <= maxDist * maxDist then
				local dmg, _ = computeWeaponDamage(state, weaponId, stats.damage, stats.critChance, stats.critMultiplier)
				local kbX, kbZ = normalize2D(dx, dz)
				hooks.damageEnemy(enemy, dmg, state.player, kbX * knockback, kbZ * knockback, slowFactor, slowDuration)
			end
		end
	end

	GemManager.damageCratesInRadius(px, pz, radius, stats.damage, state.player, isCoop)

	emitVfx({
		kind = if evolved then "PressureField" else "Forcefield",
		origin = Vector3.new(px, ARENA_Y, pz),
		radius = radius,
		color = color,
	})
end

local function fireRandomStrike(
	state: PlayerCombatState,
	weaponId: WeaponId,
	level: number,
	px: number,
	pz: number,
	enemyGrid: SpatialGrid.SpatialGrid<EnemyState>,
	isCoop: boolean
): boolean
	local hooks = _hooks
	if not hooks then
		return false
	end

	local cfg = WeaponsConfig.get(weaponId)
	local stats = WeaponsConfig.getStats(weaponId, level)
	local evolved = level >= cfg.evolvedLevel
	local color = if evolved then cfg.evolvedColor else cfg.color

	local inRange = enemyGrid:queryRadius(px, pz, stats.range, _queryScratch)
	local aliveTargets: { EnemyState } = {}
	for i = 1, #inRange do
		if isEnemyAlive(inRange[i]) then
			table.insert(aliveTargets, inRange[i])
		end
	end

	if #aliveTargets == 0 then
		return false
	end

	local boltRadius = stats.radius or 7
	local chainCount = stats.chainCount or 0
	local strikeCount = math.min(stats.count, #aliveTargets)

	for _ = 1, strikeCount do
		local idx = _rng:NextInteger(1, #aliveTargets)
		local target = aliveTargets[idx]
		table.remove(aliveTargets, idx)

		local tx = target.x
		local tz = target.z
		local dmg, isCrit = computeWeaponDamage(state, weaponId, stats.damage, stats.critChance, stats.critMultiplier)

		-- AoE splash around lightning impact
		local splashHits: { EnemyState } = {}
		enemyGrid:queryRadius(tx, tz, boltRadius + 3, splashHits)
		for j = 1, #splashHits do
			local enemy = splashHits[j]
			if isEnemyAlive(enemy) then
				local dx = enemy.x - tx
				local dz = enemy.z - tz
				local hitDist = boltRadius + enemy.radius
				if dx * dx + dz * dz <= hitDist * hitDist then
					hooks.damageEnemy(enemy, dmg, state.player, 0, 0, nil, nil)
				end
			end
		end

		GemManager.damageCratesInRadius(tx, tz, boltRadius, dmg, state.player, isCoop)

		emitVfx({
			kind = if evolved then "Supercell" else "Lightning",
			origin = Vector3.new(px, ARENA_Y, pz),
			target = Vector3.new(tx, ARENA_Y, tz),
			radius = boltRadius,
			damage = dmg,
			isCrit = isCrit,
			color = color,
		})

		-- Supercell (Lv.6) chain lightning hops
		if chainCount > 0 then
			local visited: { [number]: boolean } = { [target.id] = true }
			local curX = tx
			local curZ = tz
			local chainDmg = math.max(1, math.floor(dmg * SUPERCELL_CHAIN_DAMAGE_MULT + 0.5))

			for _ = 1, chainCount do
				local nextTarget, _ = enemyGrid:findNearest(curX, curZ, SUPERCELL_CHAIN_RADIUS, function(e: EnemyState): boolean
					return isEnemyAlive(e) and not visited[e.id]
				end)
				if not nextTarget then
					break
				end
				visited[nextTarget.id] = true
				hooks.damageEnemy(nextTarget, chainDmg, state.player, 0, 0, nil, nil)

				emitVfx({
					kind = "SupercellChain",
					origin = Vector3.new(curX, ARENA_Y, curZ),
					target = Vector3.new(nextTarget.x, ARENA_Y, nextTarget.z),
					damage = chainDmg,
					isCrit = isCrit,
					color = color,
				})

				curX = nextTarget.x
				curZ = nextTarget.z
			end
		end
	end

	return true
end

local function fireBounceProjectile(
	state: PlayerCombatState,
	weaponId: WeaponId,
	level: number,
	px: number,
	pz: number,
	enemyGrid: SpatialGrid.SpatialGrid<EnemyState>
)
	local cfg = WeaponsConfig.get(weaponId)
	local stats = WeaponsConfig.getStats(weaponId, level)
	local evolved = level >= cfg.evolvedLevel
	local speed = stats.speed or 65
	local radius = stats.radius or 3.0
	local life = (stats.duration or 3.0) * state.stats.durationMult
	local bounces = stats.pierce or 4
	local knockback = stats.knockback or 8
	local splitCount = stats.splitCount or 0
	local color = if evolved then cfg.evolvedColor else cfg.color

	local nearest, _ = enemyGrid:findNearest(px, pz, stats.range, isEnemyAlive)
	local baseAngle = if nearest
		then math.atan2(nearest.z - pz, nearest.x - px)
		else _rng:NextNumber(0, math.pi * 2)

	local count = stats.count
	for i = 1, count do
		local angle = baseAngle + ((i - 1) * (math.pi * 2 / math.max(1, count)))
		local dx = math.cos(angle)
		local dz = math.sin(angle)

		table.insert(_projectiles, {
			owner = state.player,
			weaponId = weaponId,
			evolved = evolved,
			isMini = false,
			bouncing = true,
			x = px,
			z = pz,
			vx = dx * speed,
			vz = dz * speed,
			speed = speed,
			radius = radius,
			damage = stats.damage,
			knockback = knockback,
			critChance = stats.critChance or 0,
			critMultiplier = stats.critMultiplier or 1.75,
			remainingHits = bounces,
			remainingLife = life,
			splitCount = splitCount,
			color = color,
			hitCooldowns = {},
		})

		emitVfx({
			kind = if evolved then "QuantumBall" else "SoccerBall",
			origin = Vector3.new(px, ARENA_Y, pz),
			target = Vector3.new(px + dx * 28, ARENA_Y, pz + dz * 28),
			radius = radius,
			color = color,
		})
	end
end

local function stepProjectiles(
	dt: number,
	enemyGrid: SpatialGrid.SpatialGrid<EnemyState>,
	isCoop: boolean
)
	local hooks = _hooks
	if not hooks then
		return
	end

	local arenaHalf = WavesConfig.ARENA_HALF_SIZE - 2
	local segScratch: { EnemyState } = {}
	local newlySpawned: { ActiveProjectile } = {}

	for i = #_projectiles, 1, -1 do
		local proj = _projectiles[i]
		proj.remainingLife -= dt

		if proj.remainingLife <= 0 or proj.remainingHits <= 0 then
			table.remove(_projectiles, i)
			continue
		end

		local ownerState = _playerStates[proj.owner.UserId]
		if not ownerState then
			table.remove(_projectiles, i)
			continue
		end

		-- Decay per-enemy re-hit cooldowns for bouncing projectiles
		if proj.bouncing then
			for enemyId, cd in proj.hitCooldowns do
				local nextCd = cd - dt
				if nextCd <= 0 then
					proj.hitCooldowns[enemyId] = nil
				else
					proj.hitCooldowns[enemyId] = nextCd
				end
			end
		end

		local prevX = proj.x
		local prevZ = proj.z
		local nextX = prevX + proj.vx * dt
		local nextZ = prevZ + proj.vz * dt

		-- Bounce off arena perimeter walls for Soccer Ball / Quantum Ball
		if proj.bouncing then
			if nextX < -arenaHalf then
				nextX = -arenaHalf
				proj.vx = math.abs(proj.vx)
			elseif nextX > arenaHalf then
				nextX = arenaHalf
				proj.vx = -math.abs(proj.vx)
			end
			if nextZ < -arenaHalf then
				nextZ = -arenaHalf
				proj.vz = math.abs(proj.vz)
			elseif nextZ > arenaHalf then
				nextZ = arenaHalf
				proj.vz = -math.abs(proj.vz)
			end
		end

		proj.x = nextX
		proj.z = nextZ

		GemManager.damageCratesInRadius(nextX, nextZ, proj.radius, proj.damage, proj.owner, isCoop)

		local hits = enemyGrid:querySegment(prevX, prevZ, nextX, nextZ, proj.radius + 2.6, segScratch)
		for h = 1, #hits do
			local enemy = hits[h]
			if isEnemyAlive(enemy) and proj.hitCooldowns[enemy.id] == nil then
				local dmg, isCrit = computeWeaponDamage(
					ownerState,
					proj.weaponId,
					proj.damage,
					proj.critChance,
					proj.critMultiplier
				)
				local kbX, kbZ = normalize2D(proj.vx, proj.vz)
				hooks.damageEnemy(enemy, dmg, proj.owner, kbX * proj.knockback, kbZ * proj.knockback, nil, nil)

				emitVfx({
					kind = "Hit",
					origin = Vector3.new(enemy.x, ARENA_Y, enemy.z),
					damage = dmg,
					isCrit = isCrit,
					color = proj.color,
				})

				proj.remainingHits -= 1

				if proj.bouncing then
					proj.hitCooldowns[enemy.id] = BOUNCE_REHIT_COOLDOWN

					-- Ricochet toward another nearby enemy if available, else reflect
					local nextTarget, _ = enemyGrid:findNearest(enemy.x, enemy.z, 45, function(candidate: EnemyState): boolean
						return isEnemyAlive(candidate) and candidate.id ~= enemy.id
					end)
					if nextTarget then
						local rx, rz = normalize2D(nextTarget.x - nextX, nextTarget.z - nextZ)
						proj.vx = rx * proj.speed
						proj.vz = rz * proj.speed
					else
						local nx, nz = normalize2D(nextX - enemy.x, nextZ - enemy.z)
						proj.vx = nx * proj.speed
						proj.vz = nz * proj.speed
					end

					-- Quantum Ball (Lv.6) splits into mini-balls on impact
					if proj.splitCount > 0 and not proj.isMini then
						local miniSpeed = proj.speed * 0.9
						local miniDmg = math.max(1, math.floor(proj.damage * QUANTUM_MINI_DAMAGE_MULT + 0.5))
						local baseAngle = _rng:NextNumber(0, math.pi * 2)
						for s = 1, proj.splitCount do
							local ang = baseAngle + (s - 1) * (math.pi * 2 / proj.splitCount)
							local sx = math.cos(ang)
							local sz = math.sin(ang)
							table.insert(newlySpawned, {
								owner = proj.owner,
								weaponId = proj.weaponId,
								evolved = true,
								isMini = true,
								bouncing = true,
								x = enemy.x,
								z = enemy.z,
								vx = sx * miniSpeed,
								vz = sz * miniSpeed,
								speed = miniSpeed,
								radius = proj.radius * 0.65,
								damage = miniDmg,
								knockback = proj.knockback * 0.5,
								critChance = proj.critChance,
								critMultiplier = proj.critMultiplier,
								remainingHits = 3,
								remainingLife = 1.4,
								splitCount = 0,
								color = proj.color,
								hitCooldowns = { [enemy.id] = BOUNCE_REHIT_COOLDOWN },
							})
						end
					end

					emitVfx({
						kind = if proj.evolved then "QuantumBall" else "SoccerBall",
						origin = Vector3.new(nextX, ARENA_Y, nextZ),
						target = Vector3.new(nextX + proj.vx * 0.35, ARENA_Y, nextZ + proj.vz * 0.35),
						radius = proj.radius,
						color = proj.color,
					})
					break -- One bounce per physics step
				else
					-- Piercing linear projectile: mark enemy permanently hit for this projectile
					proj.hitCooldowns[enemy.id] = 999
				end

				if proj.remainingHits <= 0 then
					break
				end
			end
		end

		if proj.remainingHits <= 0 then
			table.remove(_projectiles, i)
		end
	end

	for i = 1, #newlySpawned do
		table.insert(_projectiles, newlySpawned[i])
	end
end

function CombatManager.init(hooks: CombatManagerHooks)
	_hooks = hooks
	if _initialized then
		return
	end
	_initialized = true
	_combatVfxRemote = getOrCreateCombatVfxRemote()
end

function CombatManager.initPlayer(player: Player): ComputedPlayerStats
	local state: PlayerCombatState = {
		player = player,
		activeWeapons = {
			[WeaponsConfig.DEFAULT_STARTER_WEAPON] = 1,
		},
		passives = {},
		weaponTimers = {
			[WeaponsConfig.DEFAULT_STARTER_WEAPON] = 0.25,
		},
		orbit = {
			active = false,
			remaining = 0,
			angle = 0,
			vfxTimer = 0,
			hitCooldowns = {},
		},
		stats = {
			damageMult = 1,
			flatAtkBonus = 0,
			cooldownMult = 1,
			durationMult = 1,
			xpGainMult = 1,
			pickupRadiusMult = 1,
			moveSpeedMult = 1,
			maxHpMult = 1,
			hpRegenPerSec = 0,
			flatHpBonus = 0,
		},
		regenTimer = 0,
	}

	_playerStates[player.UserId] = state
	recomputeStats(state)
	return state.stats
end

function CombatManager.removePlayer(player: Player)
	local userId = player.UserId
	_playerStates[userId] = nil

	for i = #_projectiles, 1, -1 do
		if _projectiles[i].owner == player then
			table.remove(_projectiles, i)
		end
	end
end

function CombatManager.applyUpgrade(player: Player, choice: UpgradeChoice)
	local state = _playerStates[player.UserId]
	if not state then
		return
	end

	if choice.kind == "Weapon" or choice.kind == "Evolution" then
		local weaponId = choice.id :: WeaponId
		local cfg = WeaponsConfig.Weapons[weaponId]
		if not cfg then
			return
		end

		local nextLevel = if choice.kind == "Evolution"
			then cfg.evolvedLevel
			else math.clamp(choice.nextLevel, 1, cfg.maxLevel)

		state.activeWeapons[weaponId] = nextLevel
		if state.weaponTimers[weaponId] == nil then
			state.weaponTimers[weaponId] = 0.1
		end
		if weaponId == "Guardian" and nextLevel >= cfg.evolvedLevel then
			state.orbit.active = true
			state.orbit.remaining = 9999
		end
	elseif choice.kind == "Passive" then
		local passiveId = choice.id :: PassiveId
		local cfg = PassivesConfig.Passives[passiveId]
		if not cfg then
			return
		end
		state.passives[passiveId] = math.clamp(choice.nextLevel, 1, cfg.maxLevel)
		recomputeStats(state)
	end
end

function CombatManager.getPlayerLoadoutView(player: Player): GemManager.PlayerLoadoutView?
	local state = _playerStates[player.UserId]
	if not state then
		return nil
	end
	return {
		activeWeapons = state.activeWeapons,
		passives = state.passives,
		xpGainMult = state.stats.xpGainMult,
		pickupRadiusMult = state.stats.pickupRadiusMult,
	}
end

function CombatManager.getPlayerComputedStats(player: Player): ComputedPlayerStats?
	local state = _playerStates[player.UserId]
	return if state then state.stats else nil
end

function CombatManager.getPlayerLoadoutTables(player: Player): ({ [WeaponId]: number }, { [PassiveId]: number })
	local state = _playerStates[player.UserId]
	if not state then
		return {}, {}
	end
	return table.clone(state.activeWeapons), table.clone(state.passives)
end

function CombatManager.step(
	dt: number,
	activePlayers: { Player },
	enemyGrid: SpatialGrid.SpatialGrid<EnemyState>,
	isCoop: boolean
)
	local hooks = _hooks
	if not hooks then
		return
	end

	-- 1. Advance auto-weapons and passive HP regen for each active player
	for _, player in activePlayers do
		local state = _playerStates[player.UserId]
		if not state then
			continue
		end

		local pos = hooks.getPlayerPosition(player)
		if not pos then
			continue
		end

		local px = pos.X
		local pz = pos.Z

		-- Passive HP Regeneration (Energy Drink)
		if state.stats.hpRegenPerSec > 0 and hooks.onHealPlayer then
			state.regenTimer += dt
			if state.regenTimer >= 1.0 then
				local ticks = math.floor(state.regenTimer)
				state.regenTimer -= ticks
				hooks.onHealPlayer(player, state.stats.hpRegenPerSec * ticks)
			end
		end

		-- Fire / update each owned active weapon
		for weaponId, level in state.activeWeapons do
			local cfg = WeaponsConfig.get(weaponId)
			local behavior = cfg.behavior

			if behavior == "Orbit" then
				stepOrbitWeapon(state, weaponId, level, dt, px, pz, enemyGrid, isCoop)
			else
				local timer = (state.weaponTimers[weaponId] or 0) - dt
				if timer <= 0 then
					local stats = WeaponsConfig.getStats(weaponId, level)
					local fired = true

					if behavior == "NearestProjectile" then
						fired = fireNearestProjectile(state, weaponId, level, px, pz, enemyGrid)
					elseif behavior == "Aura" then
						fireAuraPulse(state, weaponId, level, px, pz, enemyGrid, isCoop)
					elseif behavior == "RandomStrike" then
						fired = fireRandomStrike(state, weaponId, level, px, pz, enemyGrid, isCoop)
					elseif behavior == "BounceProjectile" then
						fireBounceProjectile(state, weaponId, level, px, pz, enemyGrid)
					end

					if fired then
						state.weaponTimers[weaponId] = math.max(0.08, stats.cooldown * state.stats.cooldownMult)
					else
						-- No target in range yet; retry shortly without wasting cooldown
						state.weaponTimers[weaponId] = 0.15
					end
				else
					state.weaponTimers[weaponId] = timer
				end
			end
		end
	end

	-- 2. Advance all active data-only projectiles against the enemy SpatialGrid
	stepProjectiles(dt, enemyGrid, isCoop)
end

function CombatManager.clearAll()
	table.clear(_projectiles)
	table.clear(_playerStates)
end

return CombatManager
