--!strict

-- Client-side pooled low-poly zombie renderer with BulkMoveTo & smooth interpolation.
-- ZERO Humanoid instances are created: every zombie is a lightweight set of anchored,
-- non-colliding BaseParts moved in a single workspace:BulkMoveTo() batch each RenderStepped.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local EnemiesConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("EnemiesConfig"))
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))

type EnemyId = Types.EnemyId
type EnemyConfig = Types.EnemyConfig
type EnemySnapshotItem = Types.EnemySnapshotItem
type RunStateChangedPayload = Types.RunStateChangedPayload

local INITIAL_POOL_SIZE = 320
local MAX_POOL_SIZE = 520
local GROUND_Y = 0.5
local PARKED_CFRAME = CFrame.new(0, -500, 0)
local INTERP_RATE = 16
local HIT_FLASH_DURATION = 0.11

type ZombieRig = {
	model: Model,
	torso: Part,
	head: Part,
	leftArm: Part,
	rightArm: Part,
	accent: Part,
	hpBillboard: BillboardGui?,
	hpFill: Frame?,
	hpLabel: TextLabel?,
	currentTypeId: EnemyId?,
	isFlashing: boolean,
}

type ActiveEnemy = {
	id: number,
	typeId: EnemyId,
	rig: ZombieRig,
	renderX: number,
	renderZ: number,
	targetX: number,
	targetZ: number,
	facingYaw: number,
	hpRatio: number,
	hitFlashUntil: number,
	animPhase: number,
	lastSeenTick: number,
}

-- Container folder in Workspace for all pooled zombie visuals
local zombieFolder = Instance.new("Folder")
zombieFolder.Name = "ClientZombies"
zombieFolder.Parent = workspace

local rigPool: { ZombieRig } = {}
local totalAllocated = 0
local activeById: { [number]: ActiveEnemy } = {}
local activeList: { ActiveEnemy } = {}
local snapshotCounter = 0

-- Reusable arrays for zero-GC BulkMoveTo
local bulkParts: { BasePart } = {}
local bulkCFrames: { CFrame } = {}

local function makeStaticPart(name: string, size: Vector3, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Material = Enum.Material.SmoothPlastic
	part.CFrame = PARKED_CFRAME
	part.Parent = parent
	return part
end

local function createRig(): ZombieRig
	totalAllocated += 1
	local model = Instance.new("Model")
	model.Name = "Z_" .. tostring(totalAllocated)

	local torso = makeStaticPart("Torso", Vector3.new(2.0, 2.4, 1.1), model)
	local head = makeStaticPart("Head", Vector3.new(1.4, 1.4, 1.4), model)
	local leftArm = makeStaticPart("LeftArm", Vector3.new(0.65, 2.0, 0.65), model)
	local rightArm = makeStaticPart("RightArm", Vector3.new(0.65, 2.0, 0.65), model)
	local accent = makeStaticPart("Accent", Vector3.new(1.5, 0.6, 1.5), model)

	model.PrimaryPart = torso
	model.Parent = zombieFolder

	return {
		model = model,
		torso = torso,
		head = head,
		leftArm = leftArm,
		rightArm = rightArm,
		accent = accent,
		hpBillboard = nil,
		hpFill = nil,
		hpLabel = nil,
		currentTypeId = nil,
		isFlashing = false,
	}
end

local function ensureBossBar(rig: ZombieRig)
	if rig.hpBillboard then
		return
	end
	local bb = Instance.new("BillboardGui")
	bb.Name = "BossHP"
	bb.Size = UDim2.fromOffset(140, 28)
	bb.StudsOffset = Vector3.new(0, 6.5, 0)
	bb.AlwaysOnTop = true
	bb.MaxDistance = 160
	bb.Adornee = rig.head
	bb.Parent = rig.head

	local label = Instance.new("TextLabel")
	label.Name = "NameLabel"
	label.Size = UDim2.new(1, 0, 0, 14)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = 12
	label.TextColor3 = Color3.fromRGB(255, 235, 235)
	label.TextStrokeTransparency = 0.2
	label.Text = "BOSS"
	label.Parent = bb

	local bg = Instance.new("Frame")
	bg.Name = "BarBg"
	bg.Position = UDim2.fromOffset(0, 16)
	bg.Size = UDim2.new(1, 0, 0, 10)
	bg.BackgroundColor3 = Color3.fromRGB(25, 25, 32)
	bg.BorderSizePixel = 0
	bg.Parent = bb

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 4)
	corner.Parent = bg

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(235, 55, 65)
	fill.BorderSizePixel = 0
	fill.Parent = bg

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(0, 4)
	fillCorner.Parent = fill

	rig.hpBillboard = bb
	rig.hpFill = fill
	rig.hpLabel = label
end

local function applyArchetypeStyle(rig: ZombieRig, typeId: EnemyId)
	local cfg: EnemyConfig? = EnemiesConfig.Enemies[typeId]
	if not cfg then
		cfg = EnemiesConfig.Enemies.CityWalker
	end
	local config = cfg :: EnemyConfig
	local s = config.scale

	rig.torso.Size = Vector3.new(2.0 * s.X, 2.4 * s.Y, 1.1 * s.Z)
	rig.head.Size = Vector3.new(1.4 * s.X, 1.4 * s.Y, 1.4 * s.Z)
	rig.leftArm.Size = Vector3.new(0.65 * s.X, 2.0 * s.Y, 0.65 * s.Z)
	rig.rightArm.Size = Vector3.new(0.65 * s.X, 2.0 * s.Y, 0.65 * s.Z)

	-- Accent silhouette per archetype (hoodie/helmet/hazmat/cleaver/armor crest)
	if typeId == "ToxicSpitter" then
		rig.accent.Size = Vector3.new(1.6 * s.X, 1.6 * s.Y, 0.8 * s.Z)
		rig.accent.Material = Enum.Material.Neon
	elseif typeId == "RiotBrute" then
		rig.accent.Size = Vector3.new(1.7 * s.X, 0.75 * s.Y, 1.7 * s.Z)
		rig.accent.Material = Enum.Material.Metal
	elseif typeId == "ButcherBoss" then
		rig.accent.Size = Vector3.new(0.5 * s.X, 2.6 * s.Y, 1.4 * s.Z)
		rig.accent.Material = Enum.Material.Metal
	elseif typeId == "ApexMutant" then
		rig.accent.Size = Vector3.new(2.4 * s.X, 1.2 * s.Y, 1.6 * s.Z)
		rig.accent.Material = Enum.Material.Neon
	else
		rig.accent.Size = Vector3.new(1.55 * s.X, 0.55 * s.Y, 1.55 * s.Z)
		rig.accent.Material = Enum.Material.SmoothPlastic
	end

	rig.head.Color = config.color
	rig.leftArm.Color = config.color
	rig.rightArm.Color = config.color
	rig.torso.Color = config.accentColor
	rig.accent.Color = if typeId == "ToxicSpitter" or typeId == "ApexMutant" then config.color else config.accentColor

	if config.isBoss then
		ensureBossBar(rig)
		local bb = rig.hpBillboard
		if bb then
			bb.Enabled = true
			bb.StudsOffset = Vector3.new(0, 2.2 * s.Y + 2.0, 0)
		end
		if rig.hpLabel then
			rig.hpLabel.Text = config.name
		end
	elseif rig.hpBillboard then
		rig.hpBillboard.Enabled = false
	end

	rig.currentTypeId = typeId
	rig.isFlashing = false
end

local function setRigFlash(rig: ZombieRig, typeId: EnemyId, flashing: boolean)
	if rig.isFlashing == flashing then
		return
	end
	rig.isFlashing = flashing
	if flashing then
		local flashColor = Color3.fromRGB(255, 255, 255)
		rig.torso.Color = flashColor
		rig.head.Color = flashColor
		rig.leftArm.Color = flashColor
		rig.rightArm.Color = flashColor
	else
		local cfg = EnemiesConfig.Enemies[typeId] or EnemiesConfig.Enemies.CityWalker
		rig.head.Color = cfg.color
		rig.leftArm.Color = cfg.color
		rig.rightArm.Color = cfg.color
		rig.torso.Color = cfg.accentColor
	end
end

local function acquireRig(typeId: EnemyId): ZombieRig?
	local rig: ZombieRig?
	local poolCount = #rigPool
	if poolCount > 0 then
		rig = rigPool[poolCount]
		rigPool[poolCount] = nil
	elseif totalAllocated < MAX_POOL_SIZE then
		rig = createRig()
	else
		return nil
	end

	local validRig = rig :: ZombieRig
	if validRig.currentTypeId ~= typeId then
		applyArchetypeStyle(validRig, typeId)
	elseif validRig.isFlashing then
		setRigFlash(validRig, typeId, false)
	end
	return validRig
end

local function parkRig(rig: ZombieRig, partsOut: { BasePart }, cframesOut: { CFrame })
	if rig.hpBillboard then
		rig.hpBillboard.Enabled = false
	end
	table.insert(partsOut, rig.torso)
	table.insert(cframesOut, PARKED_CFRAME)
	table.insert(partsOut, rig.head)
	table.insert(cframesOut, PARKED_CFRAME)
	table.insert(partsOut, rig.leftArm)
	table.insert(cframesOut, PARKED_CFRAME)
	table.insert(partsOut, rig.rightArm)
	table.insert(cframesOut, PARKED_CFRAME)
	table.insert(partsOut, rig.accent)
	table.insert(cframesOut, PARKED_CFRAME)
end

local function clearAllEnemies()
	if #activeList == 0 then
		return
	end
	table.clear(bulkParts)
	table.clear(bulkCFrames)
	for i = 1, #activeList do
		local enemy = activeList[i]
		parkRig(enemy.rig, bulkParts, bulkCFrames)
		table.insert(rigPool, enemy.rig)
	end
	table.clear(activeList)
	table.clear(activeById)
	if #bulkParts > 0 then
		workspace:BulkMoveTo(bulkParts, bulkCFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

-- Pre-allocate initial zombie pool in small slices to avoid startup freeze
task.spawn(function()
	for i = 1, INITIAL_POOL_SIZE do
		if totalAllocated >= INITIAL_POOL_SIZE then
			break
		end
		table.insert(rigPool, createRig())
		if i % 40 == 0 then
			task.wait()
		end
	end
end)

local function processSnapshot(items: { EnemySnapshotItem })
	snapshotCounter += 1
	local currentTick = snapshotCounter
	local now = os.clock()

	for i = 1, #items do
		local snap = items[i]
		local id = snap.id
		local existing = activeById[id]
		if existing then
			local dx = snap.x - existing.targetX
			local dz = snap.z - existing.targetZ
			if dx * dx + dz * dz > 0.0025 then
				existing.facingYaw = math.atan2(-dx, -dz)
			end
			if snap.hpRatio < existing.hpRatio - 0.001 then
				existing.hitFlashUntil = now + HIT_FLASH_DURATION
			end
			existing.targetX = snap.x
			existing.targetZ = snap.z
			existing.hpRatio = snap.hpRatio
			existing.lastSeenTick = currentTick
			if existing.typeId ~= snap.typeId then
				existing.typeId = snap.typeId
				applyArchetypeStyle(existing.rig, snap.typeId)
			end
		else
			local rig = acquireRig(snap.typeId)
			if rig then
				local entry: ActiveEnemy = {
					id = id,
					typeId = snap.typeId,
					rig = rig,
					renderX = snap.x,
					renderZ = snap.z,
					targetX = snap.x,
					targetZ = snap.z,
					facingYaw = 0,
					hpRatio = snap.hpRatio,
					hitFlashUntil = 0,
					animPhase = (id % 37) * 0.43,
					lastSeenTick = currentTick,
				}
				activeById[id] = entry
				table.insert(activeList, entry)
			end
		end
	end

	-- Recycle enemies absent from this snapshot
	local parkedAny = false
	table.clear(bulkParts)
	table.clear(bulkCFrames)

	local writeIdx = 1
	for readIdx = 1, #activeList do
		local enemy = activeList[readIdx]
		if enemy.lastSeenTick == currentTick then
			activeList[writeIdx] = enemy
			writeIdx += 1
		else
			activeById[enemy.id] = nil
			parkRig(enemy.rig, bulkParts, bulkCFrames)
			table.insert(rigPool, enemy.rig)
			parkedAny = true
		end
	end
	for i = writeIdx, #activeList do
		activeList[i] = nil :: any
	end

	if parkedAny and #bulkParts > 0 then
		workspace:BulkMoveTo(bulkParts, bulkCFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

-- Connect remotes
task.spawn(function()
	local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 20)
	if not remotesFolder then
		return
	end

	local snapshotRemote = remotesFolder:WaitForChild("EnemySnapshot", 20)
	if snapshotRemote and snapshotRemote:IsA("UnreliableRemoteEvent") then
		snapshotRemote.OnClientEvent:Connect(function(payload: any)
			if typeof(payload) ~= "table" then
				return
			end
			if payload.enemies ~= nil and typeof(payload.enemies) == "table" then
				processSnapshot(payload.enemies :: { EnemySnapshotItem })
			else
				processSnapshot(payload :: { EnemySnapshotItem })
			end
		end)
	end

	local runStateRemote = remotesFolder:WaitForChild("RunStateChanged", 20)
	if runStateRemote and runStateRemote:IsA("RemoteEvent") then
		runStateRemote.OnClientEvent:Connect(function(payload: RunStateChangedPayload)
			if payload and payload.state == "Lobby" then
				clearAllEnemies()
			end
		end)
	end
end)

-- Smooth per-frame interpolation & single-batch BulkMoveTo
RunService.RenderStepped:Connect(function(dt: number)
	local count = #activeList
	if count == 0 then
		return
	end

	local clampedDt = math.min(dt, 0.1)
	local lerpAlpha = 1 - math.exp(-INTERP_RATE * clampedDt)
	local now = os.clock()

	table.clear(bulkParts)
	table.clear(bulkCFrames)
	local outIdx = 0

	for i = 1, count do
		local enemy = activeList[i]
		enemy.renderX += (enemy.targetX - enemy.renderX) * lerpAlpha
		enemy.renderZ += (enemy.targetZ - enemy.renderZ) * lerpAlpha

		local cfg = EnemiesConfig.Enemies[enemy.typeId] or EnemiesConfig.Enemies.CityWalker
		local s = cfg.scale
		local rig = enemy.rig

		-- Update hit flash
		setRigFlash(rig, enemy.typeId, now < enemy.hitFlashUntil)

		-- Update boss HP bar if applicable
		if cfg.isBoss and rig.hpFill then
			rig.hpFill.Size = UDim2.fromScale(math.clamp(enemy.hpRatio, 0, 1), 1)
		end

		-- Procedural zombie shamble wobble
		local phase = now * (cfg.speed * 0.62) + enemy.animPhase
		local bobY = math.abs(math.sin(phase)) * 0.35 * s.Y
		local swayRoll = math.sin(phase) * 0.11
		local armSwing = math.sin(phase) * 0.25

		local baseY = GROUND_Y + 1.9 * s.Y + bobY
		local rootCF = CFrame.new(enemy.renderX, baseY, enemy.renderZ)
			* CFrame.Angles(0, enemy.facingYaw, swayRoll)

		local headCF = rootCF * CFrame.new(0, 1.85 * s.Y, 0)
		local leftArmCF = rootCF
			* CFrame.new(-1.35 * s.X, 0.35 * s.Y, -0.65 * s.Z)
			* CFrame.Angles(math.rad(-75) + armSwing, 0, 0)
		local rightArmCF = rootCF
			* CFrame.new(1.35 * s.X, 0.35 * s.Y, -0.65 * s.Z)
			* CFrame.Angles(math.rad(-75) - armSwing, 0, 0)

		local accentCF: CFrame
		if enemy.typeId == "ToxicSpitter" then
			-- Glowing backpack tank
			accentCF = rootCF * CFrame.new(0, 0.2 * s.Y, 0.85 * s.Z)
		elseif enemy.typeId == "ButcherBoss" then
			-- Oversized cleaver held in right hand
			accentCF = rightArmCF * CFrame.new(0, -1.1 * s.Y, -0.6 * s.Z)
		elseif enemy.typeId == "ApexMutant" then
			-- Shoulder energy crest
			accentCF = rootCF * CFrame.new(0, 1.55 * s.Y, 0.45 * s.Z)
		else
			-- Helmet / hood / hair cap on head
			accentCF = headCF * CFrame.new(0, 0.55 * s.Y, 0)
		end

		outIdx += 1
		bulkParts[outIdx] = rig.torso
		bulkCFrames[outIdx] = rootCF

		outIdx += 1
		bulkParts[outIdx] = rig.head
		bulkCFrames[outIdx] = headCF

		outIdx += 1
		bulkParts[outIdx] = rig.leftArm
		bulkCFrames[outIdx] = leftArmCF

		outIdx += 1
		bulkParts[outIdx] = rig.rightArm
		bulkCFrames[outIdx] = rightArmCF

		outIdx += 1
		bulkParts[outIdx] = rig.accent
		bulkCFrames[outIdx] = accentCF
	end

	if outIdx > 0 then
		workspace:BulkMoveTo(bulkParts, bulkCFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end)
