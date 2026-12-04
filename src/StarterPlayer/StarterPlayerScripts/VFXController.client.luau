--!strict

-- Client-side pooled VFX, floating damage numbers, and rate-limited SFX controller.
-- Renders all 5 MVP weapons + 5 Evolutions, enemy projectiles, boss telegraphs,
-- crate breaks, heals, bombs/nukes, and level-up bursts via BulkMoveTo.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))
local WeaponsConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("WeaponsConfig"))

type CombatVFXPayload = Types.CombatVFXPayload

local PARKED_CFRAME = CFrame.new(0, -500, 0)
local MAX_VFX_PARTS = 220
local MAX_DAMAGE_POPUPS = 64

type ActiveVFX = {
	part: Part,
	mode: "Projectile" | "Ring" | "Beam" | "OrbitBlade" | "Burst",
	startTime: number,
	duration: number,
	origin: Vector3,
	target: Vector3,
	startSize: Vector3,
	endSize: Vector3,
	startTransparency: number,
	endTransparency: number,
	spinSpeed: number,
	orbitRadius: number,
	orbitAngle: number,
}

type DamagePopup = {
	part: Part,
	billboard: BillboardGui,
	label: TextLabel,
	startTime: number,
	duration: number,
	startPos: Vector3,
	driftX: number,
	driftZ: number,
}

local vfxFolder = Instance.new("Folder")
vfxFolder.Name = "ClientVFX"
vfxFolder.Parent = workspace

local partPool: { Part } = {}
local totalParts = 0
local activeVFX: { ActiveVFX } = {}

local popupPool: { DamagePopup } = {}
local activePopups: { DamagePopup } = {}

local bulkParts: { BasePart } = {}
local bulkCFrames: { CFrame } = {}

-- Rate-limited SFX helper (uses clean built-in Roblox UI/action sound IDs)
local SFX_IDS: { [string]: string } = {
	Kunai = "rbxassetid://12222200",
	SpiritShuriken = "rbxassetid://12222200",
	Guardian = "rbxassetid://12222208",
	Defender = "rbxassetid://12222208",
	Forcefield = "rbxassetid://12222058",
	PressureField = "rbxassetid://12222058",
	LightningEmitter = "rbxassetid://12222030",
	Supercell = "rbxassetid://12222030",
	SoccerBall = "rbxassetid://12221967",
	QuantumBall = "rbxassetid://12221967",
	Bomb = "rbxassetid://12222084",
	Nuke = "rbxassetid://12222084",
	ReviveNuke = "rbxassetid://12222084",
	Heal = "rbxassetid://12222253",
	Meat = "rbxassetid://12222253",
	LevelUp = "rbxassetid://12222253",
	Evolution = "rbxassetid://12222253",
	Hit = "rbxassetid://12222140",
}

local lastSoundTime: { [string]: number } = {}
local soundPool: { Sound } = {}
local soundCursor = 0

for i = 1, 14 do
	local s = Instance.new("Sound")
	s.Name = "VFXSound_" .. tostring(i)
	s.Volume = 0.25
	s.Parent = SoundService
	soundPool[i] = s
end

local function playSFX(kind: string, volume: number?, minInterval: number?)
	local soundId = SFX_IDS[kind]
	if not soundId then
		return
	end
	local now = os.clock()
	local cooldown = minInterval or 0.08
	if lastSoundTime[kind] and now - lastSoundTime[kind] < cooldown then
		return
	end
	lastSoundTime[kind] = now

	soundCursor = (soundCursor % #soundPool) + 1
	local s = soundPool[soundCursor]
	s.SoundId = soundId
	s.Volume = volume or 0.22
	s.PlaybackSpeed = 0.92 + math.random() * 0.18
	s:Play()
end

local function createVFXPart(): Part
	totalParts += 1
	local part = Instance.new("Part")
	part.Name = "VFX_" .. tostring(totalParts)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CFrame = PARKED_CFRAME
	part.Parent = vfxFolder
	return part
end

local function acquirePart(shape: Enum.PartType, color: Color3, material: Enum.Material?): Part?
	local part: Part?
	local n = #partPool
	if n > 0 then
		part = partPool[n]
		partPool[n] = nil
	elseif totalParts < MAX_VFX_PARTS then
		part = createVFXPart()
	else
		return nil
	end

	local validPart = part :: Part
	validPart.Shape = shape
	validPart.Color = color
	validPart.Material = material or Enum.Material.Neon
	validPart.Transparency = 0
	return validPart
end

local function createDamagePopup(): DamagePopup
	local part = Instance.new("Part")
	part.Name = "DmgAnchor"
	part.Size = Vector3.new(0.2, 0.2, 0.2)
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.CFrame = PARKED_CFRAME
	part.Parent = vfxFolder

	local bb = Instance.new("BillboardGui")
	bb.Name = "DmgGui"
	bb.Size = UDim2.fromOffset(90, 32)
	bb.AlwaysOnTop = true
	bb.MaxDistance = 140
	bb.Enabled = false
	bb.Adornee = part
	bb.Parent = part

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.TextStrokeTransparency = 0.15
	label.TextStrokeColor3 = Color3.fromRGB(15, 15, 22)
	label.Text = ""
	label.Parent = bb

	return {
		part = part,
		billboard = bb,
		label = label,
		startTime = 0,
		duration = 0.65,
		startPos = Vector3.zero,
		driftX = 0,
		driftZ = 0,
	}
end

-- Pre-allocate popup pool
for _ = 1, 32 do
	table.insert(popupPool, createDamagePopup())
end

local function spawnDamageNumber(worldPos: Vector3, amount: number, isCrit: boolean, isHeal: boolean?)
	local popup: DamagePopup?
	local n = #popupPool
	if n > 0 then
		popup = popupPool[n]
		popupPool[n] = nil
	elseif #activePopups < MAX_DAMAGE_POPUPS then
		popup = createDamagePopup()
	else
		return
	end

	local p = popup :: DamagePopup
	p.startTime = os.clock()
	p.duration = if isCrit then 0.85 else 0.6
	p.startPos = worldPos + Vector3.new(0, 2.4, 0)
	p.driftX = (math.random() * 2 - 1) * 2.2
	p.driftZ = (math.random() * 2 - 1) * 2.2

	local rounded = math.max(1, math.floor(amount + 0.5))
	if isHeal then
		p.label.Text = "+" .. tostring(rounded)
		p.label.TextColor3 = Color3.fromRGB(95, 255, 130)
		p.billboard.Size = UDim2.fromOffset(92, 34)
	elseif isCrit then
		p.label.Text = tostring(rounded) .. "!"
		p.label.TextColor3 = Color3.fromRGB(255, 210, 55)
		p.billboard.Size = UDim2.fromOffset(115, 42)
	else
		p.label.Text = tostring(rounded)
		p.label.TextColor3 = Color3.fromRGB(250, 250, 255)
		p.billboard.Size = UDim2.fromOffset(78, 28)
	end

	p.label.TextTransparency = 0
	p.label.TextStrokeTransparency = 0.15
	p.billboard.Enabled = true
	table.insert(activePopups, p)
end

local function spawnRing(
	origin: Vector3,
	startRadius: number,
	endRadius: number,
	duration: number,
	color: Color3,
	startTrans: number,
	endTrans: number
)
	local part = acquirePart(Enum.PartType.Cylinder, color, Enum.Material.Neon)
	if not part then
		return
	end
	table.insert(activeVFX, {
		part = part,
		mode = "Ring",
		startTime = os.clock(),
		duration = duration,
		origin = Vector3.new(origin.X, 0.7, origin.Z),
		target = origin,
		startSize = Vector3.new(0.25, startRadius * 2, startRadius * 2),
		endSize = Vector3.new(0.25, endRadius * 2, endRadius * 2),
		startTransparency = startTrans,
		endTransparency = endTrans,
		spinSpeed = 0,
		orbitRadius = 0,
		orbitAngle = 0,
	})
end

local function spawnProjectile(
	origin: Vector3,
	target: Vector3,
	size: Vector3,
	duration: number,
	color: Color3,
	shape: Enum.PartType,
	spinSpeed: number?
)
	local part = acquirePart(shape, color, Enum.Material.Neon)
	if not part then
		return
	end
	table.insert(activeVFX, {
		part = part,
		mode = "Projectile",
		startTime = os.clock(),
		duration = duration,
		origin = Vector3.new(origin.X, math.max(origin.Y, 2.2), origin.Z),
		target = Vector3.new(target.X, math.max(target.Y, 2.2), target.Z),
		startSize = size,
		endSize = size,
		startTransparency = 0.05,
		endTransparency = 0.55,
		spinSpeed = spinSpeed or 0,
		orbitRadius = 0,
		orbitAngle = 0,
	})
end

local function spawnBeam(origin: Vector3, target: Vector3, thickness: number, duration: number, color: Color3)
	local part = acquirePart(Enum.PartType.Block, color, Enum.Material.Neon)
	if not part then
		return
	end
	local dist = math.max(0.5, (target - origin).Magnitude)
	table.insert(activeVFX, {
		part = part,
		mode = "Beam",
		startTime = os.clock(),
		duration = duration,
		origin = origin,
		target = target,
		startSize = Vector3.new(thickness, thickness, dist),
		endSize = Vector3.new(thickness * 0.25, thickness * 0.25, dist),
		startTransparency = 0,
		endTransparency = 1,
		spinSpeed = 0,
		orbitRadius = 0,
		orbitAngle = 0,
	})
end

local function handleVFXPayload(payload: CombatVFXPayload)
	local kind = payload.kind
	local origin = payload.origin
	local target = payload.target or origin
	local radius = payload.radius or 8
	local isCrit = payload.isCrit == true

	-- Always show floating damage popup if damage > 0
	if payload.damage and payload.damage > 0 then
		local popupPos = if payload.target then payload.target else origin
		local isHeal = kind == "Heal" or kind == "Meat"
		spawnDamageNumber(popupPos, payload.damage, isCrit, isHeal)
	end

	if kind == "Kunai" or kind == "SpiritShuriken" then
		local isEvo = kind == "SpiritShuriken"
		local col = payload.color
			or (if isEvo then WeaponsConfig.Weapons.Kunai.evolvedColor else WeaponsConfig.Weapons.Kunai.color)
		local size = if isEvo then Vector3.new(0.65, 0.25, 2.6) else Vector3.new(0.45, 0.2, 2.1)
		spawnProjectile(origin, target, size, if isEvo then 0.16 else 0.22, col, Enum.PartType.Block, if isEvo then 22 else 0)
		playSFX(kind, 0.14, 0.07)
	elseif kind == "Guardian" or kind == "Defender" then
		local isEvo = kind == "Defender"
		local col = payload.color
			or (if isEvo then WeaponsConfig.Weapons.Guardian.evolvedColor else WeaponsConfig.Weapons.Guardian.color)
		local blade = acquirePart(Enum.PartType.Cylinder, col, Enum.Material.Neon)
		if blade then
			local bladeSize = if isEvo then Vector3.new(0.35, 3.8, 3.8) else Vector3.new(0.3, 3.0, 3.0)
			table.insert(activeVFX, {
				part = blade,
				mode = "OrbitBlade",
				startTime = os.clock(),
				duration = if isEvo then 0.45 else 0.35,
				origin = origin,
				target = target,
				startSize = bladeSize,
				endSize = bladeSize,
				startTransparency = 0.05,
				endTransparency = 0.85,
				spinSpeed = if isEvo then 12 else 8,
				orbitRadius = radius,
				orbitAngle = math.atan2(target.Z - origin.Z, target.X - origin.X),
			})
		end
		playSFX(kind, 0.14, 0.18)
	elseif kind == "Forcefield" or kind == "PressureField" then
		local isEvo = kind == "PressureField"
		local col = payload.color
			or (if isEvo then WeaponsConfig.Weapons.Forcefield.evolvedColor else WeaponsConfig.Weapons.Forcefield.color)
		spawnRing(origin, radius * 0.45, radius, if isEvo then 0.4 else 0.32, col, 0.45, 0.96)
		playSFX(kind, 0.1, 0.35)
	elseif kind == "LightningEmitter" or kind == "Supercell" or kind == "Lightning" then
		local isEvo = kind == "Supercell"
		local col = payload.color
			or (if isEvo then WeaponsConfig.Weapons.LightningEmitter.evolvedColor else WeaponsConfig.Weapons.LightningEmitter.color)
		local strikePos = Vector3.new(target.X, 1.0, target.Z)
		local skyPos = strikePos + Vector3.new((math.random() * 2 - 1) * 4, 42, (math.random() * 2 - 1) * 4)
		local midPos = strikePos:Lerp(skyPos, 0.5) + Vector3.new((math.random() * 2 - 1) * 3.5, 0, (math.random() * 2 - 1) * 3.5)
		spawnBeam(skyPos, midPos, if isEvo then 1.35 else 0.9, 0.24, col)
		spawnBeam(midPos, strikePos, if isEvo then 1.25 else 0.85, 0.24, col)
		if (origin - target).Magnitude > 2 and isEvo then
			-- Chain lightning arc from previous target
			spawnBeam(Vector3.new(origin.X, 2.5, origin.Z), Vector3.new(target.X, 2.5, target.Z), 0.75, 0.22, col)
		end
		spawnRing(strikePos, 1.5, radius, 0.28, col, 0.2, 0.95)
		playSFX(kind, 0.2, 0.12)
	elseif kind == "SoccerBall" or kind == "QuantumBall" then
		local isEvo = kind == "QuantumBall"
		local col = payload.color
			or (if isEvo then WeaponsConfig.Weapons.SoccerBall.evolvedColor else WeaponsConfig.Weapons.SoccerBall.color)
		local sz = if isEvo then Vector3.new(2.2, 2.2, 2.2) else Vector3.new(2.6, 2.6, 2.6)
		spawnProjectile(origin, target, sz, 0.26, col, Enum.PartType.Ball, 14)
		playSFX(kind, 0.15, 0.12)
	elseif kind == "ToxicSpit" or kind == "AcidOrb" or kind == "BossProjectile" then
		local col = payload.color or Color3.fromRGB(95, 255, 105)
		spawnProjectile(origin, target, Vector3.new(2.0, 2.0, 2.0), 0.45, col, Enum.PartType.Ball, 0)
	elseif kind == "BossTelegraph" then
		local col = payload.color or Color3.fromRGB(255, 55, 65)
		spawnRing(origin, radius * 0.9, radius, 0.75, col, 0.35, 0.85)
		if (target - origin).Magnitude > 2 then
			spawnBeam(Vector3.new(origin.X, 0.8, origin.Z), Vector3.new(target.X, 0.8, target.Z), 2.2, 0.75, col)
		end
	elseif kind == "BossDash" or kind == "BossCleave" then
		local col = payload.color or Color3.fromRGB(255, 80, 45)
		spawnRing(origin, 2, radius, 0.38, col, 0.15, 0.95)
	elseif kind == "Bomb" or kind == "Nuke" or kind == "ReviveNuke" then
		local col = payload.color or Color3.fromRGB(255, 170, 50)
		spawnRing(origin, 4, math.max(radius, 55), 0.65, col, 0.1, 0.98)
		spawnRing(origin, 2, math.max(radius * 0.65, 36), 0.48, Color3.fromRGB(255, 240, 170), 0.05, 0.98)
		playSFX(kind, 0.36, 0.25)
	elseif kind == "Heal" or kind == "Meat" then
		local col = payload.color or Color3.fromRGB(85, 245, 125)
		spawnRing(origin, 1.5, 8.5, 0.45, col, 0.2, 0.95)
		playSFX(kind, 0.24, 0.2)
	elseif kind == "LevelUp" or kind == "Evolution" then
		local col = payload.color
			or (if kind == "Evolution" then Color3.fromRGB(255, 195, 50) else Color3.fromRGB(95, 225, 255))
		spawnRing(origin, 2, 16, 0.65, col, 0.1, 0.98)
		spawnBeam(origin, origin + Vector3.new(0, 32, 0), if kind == "Evolution" then 4.5 else 2.6, 0.6, col)
		playSFX(kind, 0.3, 0.3)
	elseif kind == "CrateBreak" then
		local col = payload.color or Color3.fromRGB(215, 165, 85)
		spawnRing(origin, 1.0, 7.0, 0.3, col, 0.2, 0.95)
		playSFX("Hit", 0.2, 0.1)
	else
		-- Hit spark / fallback
		local col = payload.color or (if isCrit then Color3.fromRGB(255, 210, 60) else Color3.fromRGB(255, 255, 255))
		spawnRing(target, 0.6, math.min(radius, 4.5), 0.18, col, 0.25, 0.95)
		playSFX("Hit", 0.12, 0.09)
	end
end

-- Connect CombatVFX remote
task.spawn(function()
	local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 20)
	if not remotesFolder then
		return
	end
	local combatVfx = remotesFolder:WaitForChild("CombatVFX", 20)
	if combatVfx and combatVfx:IsA("UnreliableRemoteEvent") then
		combatVfx.OnClientEvent:Connect(function(data: any)
			if typeof(data) ~= "table" then
				return
			end
			if data.kind ~= nil then
				handleVFXPayload(data :: CombatVFXPayload)
			else
				for i = 1, #data do
					local item = data[i]
					if typeof(item) == "table" and item.kind ~= nil then
						handleVFXPayload(item :: CombatVFXPayload)
					end
				end
			end
		end)
	end
end)

-- Update all active VFX & damage popups every RenderStepped in a single BulkMoveTo
RunService.RenderStepped:Connect(function()
	local now = os.clock()
	table.clear(bulkParts)
	table.clear(bulkCFrames)
	local outIdx = 0

	-- 1. Update geometric VFX
	local writeIdx = 1
	for i = 1, #activeVFX do
		local fx = activeVFX[i]
		local t = (now - fx.startTime) / fx.duration
		if t >= 1 then
			outIdx += 1
			bulkParts[outIdx] = fx.part
			bulkCFrames[outIdx] = PARKED_CFRAME
			table.insert(partPool, fx.part)
		else
			local eased = 1 - (1 - t) * (1 - t)
			fx.part.Size = fx.startSize:Lerp(fx.endSize, eased)
			fx.part.Transparency = fx.startTransparency + (fx.endTransparency - fx.startTransparency) * t

			local cf: CFrame
			if fx.mode == "Ring" then
				cf = CFrame.new(fx.origin) * CFrame.Angles(0, 0, math.rad(90))
			elseif fx.mode == "Projectile" then
				local pos = fx.origin:Lerp(fx.target, t)
				if (fx.target - fx.origin).Magnitude > 0.05 then
					cf = CFrame.lookAt(pos, fx.target)
				else
					cf = CFrame.new(pos)
				end
				if fx.spinSpeed ~= 0 then
					cf = cf * CFrame.Angles(0, now * fx.spinSpeed, 0)
				end
			elseif fx.mode == "Beam" then
				local mid = fx.origin:Lerp(fx.target, 0.5)
				if (fx.target - fx.origin).Magnitude > 0.05 then
					cf = CFrame.lookAt(mid, fx.target)
				else
					cf = CFrame.new(mid)
				end
			elseif fx.mode == "OrbitBlade" then
				local ang = fx.orbitAngle + (now - fx.startTime) * fx.spinSpeed
				local pos = Vector3.new(
					fx.origin.X + math.cos(ang) * fx.orbitRadius,
					2.2,
					fx.origin.Z + math.sin(ang) * fx.orbitRadius
				)
				cf = CFrame.new(pos) * CFrame.Angles(0, ang * 2, math.rad(90))
			else
				cf = CFrame.new(fx.origin)
			end

			outIdx += 1
			bulkParts[outIdx] = fx.part
			bulkCFrames[outIdx] = cf

			activeVFX[writeIdx] = fx
			writeIdx += 1
		end
	end
	for i = writeIdx, #activeVFX do
		activeVFX[i] = nil :: any
	end

	-- 2. Update floating damage numbers
	local popWrite = 1
	for i = 1, #activePopups do
		local p = activePopups[i]
		local t = (now - p.startTime) / p.duration
		if t >= 1 then
			p.billboard.Enabled = false
			outIdx += 1
			bulkParts[outIdx] = p.part
			bulkCFrames[outIdx] = PARKED_CFRAME
			table.insert(popupPool, p)
		else
			local rise = (1 - (1 - t) * (1 - t)) * 5.2
			local pos = Vector3.new(
				p.startPos.X + p.driftX * t,
				p.startPos.Y + rise,
				p.startPos.Z + p.driftZ * t
			)
			if t > 0.55 then
				local fade = (t - 0.55) / 0.45
				p.label.TextTransparency = fade
				p.label.TextStrokeTransparency = 0.15 + fade * 0.85
			end

			outIdx += 1
			bulkParts[outIdx] = p.part
			bulkCFrames[outIdx] = CFrame.new(pos)

			activePopups[popWrite] = p
			popWrite += 1
		end
	end
	for i = popWrite, #activePopups do
		activePopups[i] = nil :: any
	end

	if outIdx > 0 then
		workspace:BulkMoveTo(bulkParts, bulkCFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end)
