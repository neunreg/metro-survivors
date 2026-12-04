--!strict

-- Client-side pooled XP Gem renderer with smooth magnet-lerp visuals & BulkMoveTo.
-- Supports Green (10 XP), Blue (30 XP), and Gold (100 XP) gems plus MagnetAll screen pulls.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")

local EnemiesConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("EnemiesConfig"))
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))

type GemTier = Types.GemTier
type GemEventItem = Types.GemEventItem
type GemEventPayload = Types.GemEventPayload
type RunStateChangedPayload = Types.RunStateChangedPayload

local LocalPlayer = Players.LocalPlayer

local INITIAL_POOL_SIZE = 200
local MAX_POOL_SIZE = 480
local GROUND_Y = 1.35
local PARKED_CFRAME = CFrame.new(0, -500, 0)
local MAGNET_SPEED_BASE = 42
local MAGNET_ACCEL = 115
local COLLECT_ARRIVE_DIST_SQ = 4.5

local TIER_SIZES: { [GemTier]: Vector3 } = {
	Green = Vector3.new(0.95, 1.35, 0.95),
	Blue = Vector3.new(1.15, 1.65, 1.15),
	Gold = Vector3.new(1.45, 2.0, 1.45),
}

type ActiveGem = {
	gemId: number,
	tier: GemTier,
	part: Part,
	x: number,
	y: number,
	z: number,
	magnetActive: boolean,
	magnetSpeed: number,
	collectorUserId: number?,
	phase: number,
}

local gemFolder = Instance.new("Folder")
gemFolder.Name = "ClientGems"
gemFolder.Parent = workspace

local partPool: { Part } = {}
local totalAllocated = 0
local activeById: { [number]: ActiveGem } = {}
local activeList: { ActiveGem } = {}

local bulkParts: { BasePart } = {}
local bulkCFrames: { CFrame } = {}

-- Subtle ascending-pitch XP pickup chime
local pickupSound = Instance.new("Sound")
pickupSound.Name = "GemPickupSFX"
pickupSound.SoundId = "rbxassetid://12222242"
pickupSound.Volume = 0.16
pickupSound.Parent = SoundService

local lastChimeTime = 0
local chimeStreak = 0

local function playPickupChime()
	local now = os.clock()
	if now - lastChimeTime < 0.055 then
		return
	end
	if now - lastChimeTime < 0.35 then
		chimeStreak = math.min(chimeStreak + 1, 14)
	else
		chimeStreak = 0
	end
	lastChimeTime = now
	pickupSound.PlaybackSpeed = 1.0 + chimeStreak * 0.045
	pickupSound:Play()
end

local function createGemPart(): Part
	totalAllocated += 1
	local part = Instance.new("Part")
	part.Name = "Gem_" .. tostring(totalAllocated)
	part.Shape = Enum.PartType.Block
	part.Size = TIER_SIZES.Green
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CFrame = PARKED_CFRAME
	part.Parent = gemFolder
	return part
end

local function acquireGemPart(tier: GemTier): Part?
	local part: Part?
	local n = #partPool
	if n > 0 then
		part = partPool[n]
		partPool[n] = nil
	elseif totalAllocated < MAX_POOL_SIZE then
		part = createGemPart()
	else
		return nil
	end

	local validPart = part :: Part
	validPart.Color = EnemiesConfig.GEM_COLORS[tier] or EnemiesConfig.GEM_COLORS.Green
	validPart.Size = TIER_SIZES[tier] or TIER_SIZES.Green
	return validPart
end

-- Pre-allocate gem pool
task.spawn(function()
	for i = 1, INITIAL_POOL_SIZE do
		if totalAllocated >= INITIAL_POOL_SIZE then
			break
		end
		table.insert(partPool, createGemPart())
		if i % 50 == 0 then
			task.wait()
		end
	end
end)

local function clearAllGems()
	if #activeList == 0 then
		return
	end
	table.clear(bulkParts)
	table.clear(bulkCFrames)
	for i = 1, #activeList do
		local gem = activeList[i]
		table.insert(bulkParts, gem.part)
		table.insert(bulkCFrames, PARKED_CFRAME)
		table.insert(partPool, gem.part)
	end
	table.clear(activeList)
	table.clear(activeById)
	if #bulkParts > 0 then
		workspace:BulkMoveTo(bulkParts, bulkCFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

local function spawnGems(items: { GemEventItem })
	for i = 1, #items do
		local item = items[i]
		local existing = activeById[item.gemId]
		if existing then
			existing.x = item.x
			existing.z = item.z
			existing.tier = item.tier
			existing.part.Color = EnemiesConfig.GEM_COLORS[item.tier] or EnemiesConfig.GEM_COLORS.Green
			existing.part.Size = TIER_SIZES[item.tier] or TIER_SIZES.Green
		else
			local part = acquireGemPart(item.tier)
			if part then
				local gem: ActiveGem = {
					gemId = item.gemId,
					tier = item.tier,
					part = part,
					x = item.x,
					y = GROUND_Y,
					z = item.z,
					magnetActive = false,
					magnetSpeed = MAGNET_SPEED_BASE,
					collectorUserId = nil,
					phase = (item.gemId % 29) * 0.31,
				}
				activeById[item.gemId] = gem
				table.insert(activeList, gem)
			end
		end
	end
end

local function startCollectGems(gemIds: { number }, collectorUserId: number?)
	for i = 1, #gemIds do
		local gem = activeById[gemIds[i]]
		if gem then
			gem.magnetActive = true
			gem.collectorUserId = collectorUserId
		end
	end
end

local function triggerMagnetAll(collectorUserId: number?)
	for i = 1, #activeList do
		local gem = activeList[i]
		gem.magnetActive = true
		gem.collectorUserId = collectorUserId
	end
end

local function getCollectorPosition(userId: number?): Vector3?
	local targetPlayer: Player? = nil
	if userId ~= nil then
		targetPlayer = Players:GetPlayerByUserId(userId)
	end
	if not targetPlayer then
		targetPlayer = LocalPlayer
	end
	if not targetPlayer then
		return nil
	end
	local char = targetPlayer.Character
	if not char then
		return nil
	end
	local hrp = char:FindFirstChild("HumanoidRootPart")
	if hrp and hrp:IsA("BasePart") then
		return hrp.Position
	end
	return nil
end

-- Connect remotes
task.spawn(function()
	local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 20)
	if not remotesFolder then
		return
	end

	local gemRemote = remotesFolder:WaitForChild("GemEvents", 20)
	if gemRemote and gemRemote:IsA("RemoteEvent") then
		gemRemote.OnClientEvent:Connect(function(payload: GemEventPayload)
			if typeof(payload) ~= "table" then
				return
			end
			if payload.action == "Spawn" and payload.gems then
				spawnGems(payload.gems)
			elseif payload.action == "Collect" and payload.gemIds then
				startCollectGems(payload.gemIds, payload.collectorUserId)
			elseif payload.action == "MagnetAll" then
				triggerMagnetAll(payload.collectorUserId)
			elseif payload.action == "Clear" then
				clearAllGems()
			end
		end)
	end

	local runStateRemote = remotesFolder:WaitForChild("RunStateChanged", 20)
	if runStateRemote and runStateRemote:IsA("RemoteEvent") then
		runStateRemote.OnClientEvent:Connect(function(payload: RunStateChangedPayload)
			if payload and payload.state == "Lobby" then
				clearAllGems()
			end
		end)
	end
end)

-- Animate bobbing & magnet lerp every RenderStepped in a single BulkMoveTo call
RunService.RenderStepped:Connect(function(dt: number)
	local count = #activeList
	if count == 0 then
		return
	end

	local clampedDt = math.min(dt, 0.1)
	local now = os.clock()

	table.clear(bulkParts)
	table.clear(bulkCFrames)
	local outIdx = 0
	local writeIdx = 1

	for i = 1, count do
		local gem = activeList[i]
		local recycled = false

		if gem.magnetActive then
			local targetPos = getCollectorPosition(gem.collectorUserId)
			if not targetPos then
				recycled = true
			else
				gem.magnetSpeed += MAGNET_ACCEL * clampedDt
				local dx = targetPos.X - gem.x
				local dy = (targetPos.Y + 0.5) - gem.y
				local dz = targetPos.Z - gem.z
				local distSq = dx * dx + dy * dy + dz * dz
				local step = gem.magnetSpeed * clampedDt

				if distSq <= COLLECT_ARRIVE_DIST_SQ or step * step >= distSq then
					recycled = true
					if gem.collectorUserId == nil or gem.collectorUserId == LocalPlayer.UserId then
						playPickupChime()
					end
				else
					local invDist = 1 / math.sqrt(distSq)
					gem.x += dx * invDist * step
					gem.y += dy * invDist * step
					gem.z += dz * invDist * step
				end
			end
		end

		if recycled then
			activeById[gem.gemId] = nil
			outIdx += 1
			bulkParts[outIdx] = gem.part
			bulkCFrames[outIdx] = PARKED_CFRAME
			table.insert(partPool, gem.part)
		else
			local bob = if gem.magnetActive then 0 else math.sin(now * 3.4 + gem.phase) * 0.25
			local spin = now * 2.2 + gem.phase
			-- Diamond orientation (45-degree tilt on X/Z)
			local cf = CFrame.new(gem.x, gem.y + bob, gem.z)
				* CFrame.Angles(0, spin, 0)
				* CFrame.Angles(math.rad(35), 0, math.rad(45))

			outIdx += 1
			bulkParts[outIdx] = gem.part
			bulkCFrames[outIdx] = cf

			activeList[writeIdx] = gem
			writeIdx += 1
		end
	end

	for i = writeIdx, count do
		activeList[i] = nil :: any
	end

	if outIdx > 0 then
		workspace:BulkMoveTo(bulkParts, bulkCFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
end)
