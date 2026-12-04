--!strict

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local WavesConfig = require(ReplicatedStorage.Config.WavesConfig)

export type MapInfo = {
	rootFolder: Folder,
	arenaFolder: Folder,
	lobbyFolder: Folder,
	portalPad: BasePart,
	crateSpawnPoints: { Vector3 },
	arenaSpawnPoints: { CFrame },
	lobbySpawnPoints: { CFrame },
}

local MapBuilder = {}

MapBuilder.ARENA_CENTER = Vector3.new(0, 0, 0)
MapBuilder.ARENA_GROUND_Y = 0
MapBuilder.ARENA_SIZE = WavesConfig.ARENA_SIZE
MapBuilder.ARENA_HALF_SIZE = WavesConfig.ARENA_HALF_SIZE

MapBuilder.LOBBY_CENTER = Vector3.new(0, 0, -320)
MapBuilder.LOBBY_SIZE = 96
MapBuilder.LOBBY_SPAWN_CFRAME = CFrame.new(0, 4, -320)

local MAP_FOLDER_NAME = "MetroSurvivorsMap"
local BOSS_RING_FOLDER_NAME = "FinalBossRing"

local _mapInfo: MapInfo? = nil
local _bossRingFolder: Folder? = nil

local function makePart(props: {
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?,
	transparency: number?,
	canCollide: boolean?,
	canQuery: boolean?,
	canTouch: boolean?,
	castShadow: boolean?,
	shape: Enum.PartType?,
	parent: Instance,
}): Part
	local part = Instance.new("Part")
	part.Name = props.name
	part.Size = props.size
	part.CFrame = props.cframe
	part.Color = props.color
	part.Material = props.material or Enum.Material.SmoothPlastic
	part.Transparency = props.transparency or 0
	part.Anchored = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CanCollide = if props.canCollide ~= nil then props.canCollide else true
	part.CanQuery = if props.canQuery ~= nil then props.canQuery else true
	part.CanTouch = if props.canTouch ~= nil then props.canTouch else false
	part.CastShadow = if props.castShadow ~= nil then props.castShadow else true
	if props.shape then
		part.Shape = props.shape
	end
	part.Parent = props.parent
	return part
end

local function configureLighting()
	Lighting.ClockTime = 18.2
	Lighting.Brightness = 2.4
	Lighting.Ambient = Color3.fromRGB(72, 78, 96)
	Lighting.OutdoorAmbient = Color3.fromRGB(98, 106, 128)
	Lighting.FogColor = Color3.fromRGB(36, 42, 58)
	Lighting.FogStart = 220
	Lighting.FogEnd = 680
	Lighting.GlobalShadows = true
end

local function createBillboardLabel(parent: BasePart, text: string, accentColor: Color3, yOffset: number)
	local gui = Instance.new("BillboardGui")
	gui.Name = "StationLabel"
	gui.Size = UDim2.fromOffset(220, 52)
	gui.StudsOffset = Vector3.new(0, yOffset, 0)
	gui.AlwaysOnTop = true
	gui.MaxDistance = 120
	gui.Parent = parent

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Color3.fromRGB(18, 22, 30)
	label.BackgroundTransparency = 0.25
	label.Text = text
	label.TextColor3 = accentColor
	label.TextScaled = true
	label.Font = Enum.Font.GothamBold
	label.Parent = gui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 8)
	corner.Parent = label

	local stroke = Instance.new("UIStroke")
	stroke.Color = accentColor
	stroke.Thickness = 1.5
	stroke.Parent = label
end

local function buildStreetlight(parent: Instance, position: Vector3, yawRadians: number)
	local model = Instance.new("Model")
	model.Name = "Streetlight"
	model.Parent = parent

	local baseCFrame = CFrame.new(position) * CFrame.Angles(0, yawRadians, 0)

	makePart({
		name = "PoleBase",
		size = Vector3.new(1.8, 1.0, 1.8),
		cframe = baseCFrame * CFrame.new(0, 0.5, 0),
		color = Color3.fromRGB(70, 76, 84),
		material = Enum.Material.Concrete,
		canCollide = false,
		parent = model,
	})

	makePart({
		name = "Pole",
		size = Vector3.new(0.7, 16, 0.7),
		cframe = baseCFrame * CFrame.new(0, 8.5, 0),
		color = Color3.fromRGB(52, 58, 68),
		material = Enum.Material.Metal,
		canCollide = false,
		parent = model,
	})

	makePart({
		name = "Arm",
		size = Vector3.new(0.5, 0.5, 4.5),
		cframe = baseCFrame * CFrame.new(0, 16.2, -2.0),
		color = Color3.fromRGB(52, 58, 68),
		material = Enum.Material.Metal,
		canCollide = false,
		parent = model,
	})

	local bulb = makePart({
		name = "Lamp",
		size = Vector3.new(1.4, 0.5, 2.2),
		cframe = baseCFrame * CFrame.new(0, 15.85, -3.6),
		color = Color3.fromRGB(255, 224, 150),
		material = Enum.Material.Neon,
		canCollide = false,
		castShadow = false,
		parent = model,
	})

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 214, 138)
	light.Brightness = 1.6
	light.Range = 34
	light.Shadows = false
	light.Parent = bulb
end

local function buildAbandonedCar(parent: Instance, cframe: CFrame, bodyColor: Color3)
	local model = Instance.new("Model")
	model.Name = "AbandonedCar"
	model.Parent = parent

	makePart({
		name = "Chassis",
		size = Vector3.new(6.8, 2.2, 13.5),
		cframe = cframe * CFrame.new(0, 1.6, 0),
		color = bodyColor,
		material = Enum.Material.Metal,
		canCollide = true,
		parent = model,
	})

	makePart({
		name = "Cabin",
		size = Vector3.new(6.0, 2.0, 6.8),
		cframe = cframe * CFrame.new(0, 3.6, -0.5),
		color = Color3.fromRGB(48, 56, 68),
		material = Enum.Material.Glass,
		transparency = 0.2,
		canCollide = true,
		parent = model,
	})

	local wheelOffsets = {
		Vector3.new(-3.4, 1.0, -4.2),
		Vector3.new(3.4, 1.0, -4.2),
		Vector3.new(-3.4, 1.0, 4.2),
		Vector3.new(3.4, 1.0, 4.2),
	}
	for i, offset in wheelOffsets do
		makePart({
			name = "Wheel" .. tostring(i),
			size = Vector3.new(1.1, 2.0, 2.0),
			cframe = cframe * CFrame.new(offset),
			color = Color3.fromRGB(28, 30, 34),
			material = Enum.Material.Rubber,
			canCollide = false,
			parent = model,
		})
	end
end

local function buildBarricade(parent: Instance, cframe: CFrame, length: number)
	local model = Instance.new("Model")
	model.Name = "Barricade"
	model.Parent = parent

	makePart({
		name = "ConcreteBase",
		size = Vector3.new(length, 3.0, 2.4),
		cframe = cframe * CFrame.new(0, 1.5, 0),
		color = Color3.fromRGB(132, 136, 142),
		material = Enum.Material.Concrete,
		canCollide = true,
		parent = model,
	})

	makePart({
		name = "HazardStripe",
		size = Vector3.new(length + 0.1, 0.7, 2.5),
		cframe = cframe * CFrame.new(0, 2.35, 0),
		color = Color3.fromRGB(235, 178, 38),
		material = Enum.Material.SmoothPlastic,
		canCollide = false,
		parent = model,
	})
end

local function buildPerimeterBuildings(parent: Instance, halfSize: number)
	local facadeColors = {
		Color3.fromRGB(64, 70, 82),
		Color3.fromRGB(82, 74, 70),
		Color3.fromRGB(58, 66, 76),
		Color3.fromRGB(76, 80, 88),
	}

	local offsetDist = halfSize + 24
	local spacing = 44
	local index = 0

	for side = 1, 4 do
		for pos = -halfSize + 10, halfSize - 10, spacing do
			index += 1
			local width = 34
			local depth = 26
			local height = 38 + ((index * 17) % 42)
			local x: number
			local z: number
			if side == 1 then
				x = pos
				z = -offsetDist
			elseif side == 2 then
				x = pos
				z = offsetDist
			elseif side == 3 then
				x = -offsetDist
				z = pos
			else
				x = offsetDist
				z = pos
			end

			local color = facadeColors[((index - 1) % #facadeColors) + 1]
			makePart({
				name = "Building_" .. tostring(index),
				size = Vector3.new(
					if side <= 2 then width else depth,
					height,
					if side <= 2 then depth else width
				),
				cframe = CFrame.new(x, height * 0.5 - 2, z),
				color = color,
				material = Enum.Material.Concrete,
				canCollide = false,
				castShadow = false,
				parent = parent,
			})
		end
	end
end

local function buildCityArena(rootFolder: Folder): (Folder, { Vector3 }, { CFrame })
	local arenaFolder = Instance.new("Folder")
	arenaFolder.Name = "CityArena"
	arenaFolder.Parent = rootFolder

	local size = MapBuilder.ARENA_SIZE
	local half = MapBuilder.ARENA_HALF_SIZE
	local groundY = MapBuilder.ARENA_GROUND_Y

	-- Main asphalt block (top surface at Y = 0)
	makePart({
		name = "AsphaltGround",
		size = Vector3.new(size + 36, 4, size + 36),
		cframe = CFrame.new(0, groundY - 2, 0),
		color = Color3.fromRGB(48, 52, 58),
		material = Enum.Material.Asphalt,
		canCollide = true,
		parent = arenaFolder,
	})

	-- Subtle lighter avenue slabs forming the central crossroad (unobstructed kiting lanes)
	local roadWidth = 44
	makePart({
		name = "MainRoadNS",
		size = Vector3.new(roadWidth, 0.1, size),
		cframe = CFrame.new(0, groundY + 0.02, 0),
		color = Color3.fromRGB(42, 46, 52),
		material = Enum.Material.Asphalt,
		canCollide = false,
		castShadow = false,
		parent = arenaFolder,
	})

	makePart({
		name = "MainRoadEW",
		size = Vector3.new(size, 0.1, roadWidth),
		cframe = CFrame.new(0, groundY + 0.02, 0),
		color = Color3.fromRGB(42, 46, 52),
		material = Enum.Material.Asphalt,
		canCollide = false,
		castShadow = false,
		parent = arenaFolder,
	})

	-- Yellow dashed center road stripes
	for d = -half + 12, half - 12, 16 do
		if math.abs(d) > 26 then
			makePart({
				name = "RoadDashNS",
				size = Vector3.new(0.8, 0.06, 8),
				cframe = CFrame.new(0, groundY + 0.05, d),
				color = Color3.fromRGB(238, 194, 52),
				material = Enum.Material.SmoothPlastic,
				canCollide = false,
				castShadow = false,
				parent = arenaFolder,
			})
			makePart({
				name = "RoadDashEW",
				size = Vector3.new(8, 0.06, 0.8),
				cframe = CFrame.new(d, groundY + 0.05, 0),
				color = Color3.fromRGB(238, 194, 52),
				material = Enum.Material.SmoothPlastic,
				canCollide = false,
				castShadow = false,
				parent = arenaFolder,
			})
		end
	end

	-- White zebra crosswalk stripes at the central intersection
	for stripe = -16, 16, 6.4 do
		makePart({
			name = "CrosswalkN",
			size = Vector3.new(3.2, 0.06, 8),
			cframe = CFrame.new(stripe, groundY + 0.05, -26),
			color = Color3.fromRGB(232, 236, 240),
			material = Enum.Material.SmoothPlastic,
			canCollide = false,
			castShadow = false,
			parent = arenaFolder,
		})
		makePart({
			name = "CrosswalkS",
			size = Vector3.new(3.2, 0.06, 8),
			cframe = CFrame.new(stripe, groundY + 0.05, 26),
			color = Color3.fromRGB(232, 236, 240),
			material = Enum.Material.SmoothPlastic,
			canCollide = false,
			castShadow = false,
			parent = arenaFolder,
		})
		makePart({
			name = "CrosswalkW",
			size = Vector3.new(8, 0.06, 3.2),
			cframe = CFrame.new(-26, groundY + 0.05, stripe),
			color = Color3.fromRGB(232, 236, 240),
			material = Enum.Material.SmoothPlastic,
			canCollide = false,
			castShadow = false,
			parent = arenaFolder,
		})
		makePart({
			name = "CrosswalkE",
			size = Vector3.new(8, 0.06, 3.2),
			cframe = CFrame.new(26, groundY + 0.05, stripe),
			color = Color3.fromRGB(232, 236, 240),
			material = Enum.Material.SmoothPlastic,
			canCollide = false,
			castShadow = false,
			parent = arenaFolder,
		})
	end

	-- Cosmetic low-profile sidewalk plazas in the 4 quadrants (CanCollide = false so players kite smoothly)
	local quadSize = half - 32
	local quadCenter = 32 + quadSize * 0.5
	local quadrants = {
		Vector3.new(-quadCenter, groundY + 0.12, -quadCenter),
		Vector3.new(quadCenter, groundY + 0.12, -quadCenter),
		Vector3.new(-quadCenter, groundY + 0.12, quadCenter),
		Vector3.new(quadCenter, groundY + 0.12, quadCenter),
	}
	for i, pos in quadrants do
		makePart({
			name = "SidewalkPlaza_" .. tostring(i),
			size = Vector3.new(quadSize, 0.24, quadSize),
			cframe = CFrame.new(pos),
			color = Color3.fromRGB(116, 120, 128),
			material = Enum.Material.Concrete,
			canCollide = false,
			castShadow = false,
			parent = arenaFolder,
		})
	end

	-- Sidewalk crate spawn points along the four quadrant curbs
	local crateSpawnPoints: { Vector3 } = {
		Vector3.new(-36, groundY + 1.6, -36),
		Vector3.new(36, groundY + 1.6, -36),
		Vector3.new(-36, groundY + 1.6, 36),
		Vector3.new(36, groundY + 1.6, 36),
		Vector3.new(-76, groundY + 1.6, -36),
		Vector3.new(76, groundY + 1.6, -36),
		Vector3.new(-76, groundY + 1.6, 36),
		Vector3.new(76, groundY + 1.6, 36),
		Vector3.new(-36, groundY + 1.6, -76),
		Vector3.new(36, groundY + 1.6, -76),
		Vector3.new(-36, groundY + 1.6, 76),
		Vector3.new(36, groundY + 1.6, 76),
		Vector3.new(-82, groundY + 1.6, -82),
		Vector3.new(82, groundY + 1.6, -82),
		Vector3.new(-82, groundY + 1.6, 82),
		Vector3.new(82, groundY + 1.6, 82),
	}

	-- Streetlights along the curb corners & perimeter
	local lightSpots = {
		{ pos = Vector3.new(-28, groundY, -28), yaw = math.rad(45) },
		{ pos = Vector3.new(28, groundY, -28), yaw = math.rad(-45) },
		{ pos = Vector3.new(-28, groundY, 28), yaw = math.rad(135) },
		{ pos = Vector3.new(28, groundY, 28), yaw = math.rad(-135) },
		{ pos = Vector3.new(-92, groundY, -28), yaw = 0 },
		{ pos = Vector3.new(92, groundY, -28), yaw = 0 },
		{ pos = Vector3.new(-92, groundY, 28), yaw = math.pi },
		{ pos = Vector3.new(92, groundY, 28), yaw = math.pi },
		{ pos = Vector3.new(-28, groundY, -92), yaw = math.rad(90) },
		{ pos = Vector3.new(28, groundY, -92), yaw = math.rad(-90) },
		{ pos = Vector3.new(-28, groundY, 92), yaw = math.rad(90) },
		{ pos = Vector3.new(28, groundY, 92), yaw = math.rad(-90) },
	}
	for _, spot in lightSpots do
		buildStreetlight(arenaFolder, spot.pos, spot.yaw)
	end

	-- Perimeter barricades & abandoned cars (keep center lanes wide open)
	local perimeterOffset = half - 2
	for pos = -half + 20, half - 20, 32 do
		buildBarricade(arenaFolder, CFrame.new(pos, groundY, -perimeterOffset), 18)
		buildBarricade(arenaFolder, CFrame.new(pos, groundY, perimeterOffset), 18)
		buildBarricade(arenaFolder, CFrame.new(-perimeterOffset, groundY, pos) * CFrame.Angles(0, math.pi * 0.5, 0), 18)
		buildBarricade(arenaFolder, CFrame.new(perimeterOffset, groundY, pos) * CFrame.Angles(0, math.pi * 0.5, 0), 18)
	end

	buildAbandonedCar(arenaFolder, CFrame.new(-102, groundY, -104) * CFrame.Angles(0, math.rad(22), 0), Color3.fromRGB(162, 58, 58))
	buildAbandonedCar(arenaFolder, CFrame.new(104, groundY, -98) * CFrame.Angles(0, math.rad(-35), 0), Color3.fromRGB(58, 102, 148))
	buildAbandonedCar(arenaFolder, CFrame.new(-98, groundY, 104) * CFrame.Angles(0, math.rad(140), 0), Color3.fromRGB(196, 158, 52))
	buildAbandonedCar(arenaFolder, CFrame.new(102, groundY, 100) * CFrame.Angles(0, math.rad(-120), 0), Color3.fromRGB(88, 128, 92))

	-- Invisible containment walls at arena edge so players cannot walk off the city block
	local wallHeight = 28
	local wallThickness = 4
	makePart({
		name = "ArenaWallN",
		size = Vector3.new(size + 8, wallHeight, wallThickness),
		cframe = CFrame.new(0, wallHeight * 0.5, -half - wallThickness * 0.5),
		color = Color3.new(1, 1, 1),
		transparency = 1,
		canCollide = true,
		canQuery = false,
		castShadow = false,
		parent = arenaFolder,
	})
	makePart({
		name = "ArenaWallS",
		size = Vector3.new(size + 8, wallHeight, wallThickness),
		cframe = CFrame.new(0, wallHeight * 0.5, half + wallThickness * 0.5),
		color = Color3.new(1, 1, 1),
		transparency = 1,
		canCollide = true,
		canQuery = false,
		castShadow = false,
		parent = arenaFolder,
	})
	makePart({
		name = "ArenaWallW",
		size = Vector3.new(wallThickness, wallHeight, size + 8),
		cframe = CFrame.new(-half - wallThickness * 0.5, wallHeight * 0.5, 0),
		color = Color3.new(1, 1, 1),
		transparency = 1,
		canCollide = true,
		canQuery = false,
		castShadow = false,
		parent = arenaFolder,
	})
	makePart({
		name = "ArenaWallE",
		size = Vector3.new(wallThickness, wallHeight, size + 8),
		cframe = CFrame.new(half + wallThickness * 0.5, wallHeight * 0.5, 0),
		color = Color3.new(1, 1, 1),
		transparency = 1,
		canCollide = true,
		canQuery = false,
		castShadow = false,
		parent = arenaFolder,
	})

	-- Stylized low-poly skyline backdrop outside the arena
	buildPerimeterBuildings(arenaFolder, half)

	local arenaSpawnPoints: { CFrame } = {
		CFrame.new(0, groundY + 3.5, 0),
		CFrame.new(-8, groundY + 3.5, 0),
		CFrame.new(8, groundY + 3.5, 0),
		CFrame.new(0, groundY + 3.5, 8),
	}

	return arenaFolder, crateSpawnPoints, arenaSpawnPoints
end

local function buildSafeZoneLobby(rootFolder: Folder): (Folder, BasePart, { CFrame })
	local lobbyFolder = Instance.new("Folder")
	lobbyFolder.Name = "SafeZoneLobby"
	lobbyFolder.Parent = rootFolder

	local center = MapBuilder.LOBBY_CENTER
	local size = MapBuilder.LOBBY_SIZE
	local half = size * 0.5

	-- Lobby concrete courtyard
	makePart({
		name = "LobbyFloor",
		size = Vector3.new(size, 4, size),
		cframe = CFrame.new(center.X, center.Y - 2, center.Z),
		color = Color3.fromRGB(84, 92, 106),
		material = Enum.Material.Concrete,
		canCollide = true,
		parent = lobbyFolder,
	})

	-- Inner courtyard accent pad
	makePart({
		name = "LobbyPlazaCenter",
		size = Vector3.new(54, 0.2, 54),
		cframe = CFrame.new(center.X, center.Y + 0.08, center.Z),
		color = Color3.fromRGB(64, 72, 86),
		material = Enum.Material.SmoothPlastic,
		canCollide = false,
		castShadow = false,
		parent = lobbyFolder,
	})

	-- Roblox SpawnLocation so joining players spawn directly in the Safe-Zone Lobby
	local spawnLocation = Instance.new("SpawnLocation")
	spawnLocation.Name = "LobbySpawn"
	spawnLocation.Size = Vector3.new(14, 0.5, 14)
	spawnLocation.CFrame = CFrame.new(center.X, center.Y + 0.25, center.Z + 12)
	spawnLocation.Anchored = true
	spawnLocation.CanCollide = false
	spawnLocation.Neutral = true
	spawnLocation.Color = Color3.fromRGB(70, 155, 255)
	spawnLocation.Material = Enum.Material.SmoothPlastic
	spawnLocation.Transparency = 0.2
	spawnLocation.Parent = lobbyFolder

	-- Perimeter safety railings & corner floodlights
	local wallH = 6
	makePart({
		name = "LobbyFenceN",
		size = Vector3.new(size, wallH, 2),
		cframe = CFrame.new(center.X, center.Y + wallH * 0.5, center.Z - half + 1),
		color = Color3.fromRGB(58, 64, 74),
		material = Enum.Material.Metal,
		parent = lobbyFolder,
	})
	makePart({
		name = "LobbyFenceS",
		size = Vector3.new(size, wallH, 2),
		cframe = CFrame.new(center.X, center.Y + wallH * 0.5, center.Z + half - 1),
		color = Color3.fromRGB(58, 64, 74),
		material = Enum.Material.Metal,
		parent = lobbyFolder,
	})
	makePart({
		name = "LobbyFenceW",
		size = Vector3.new(2, wallH, size),
		cframe = CFrame.new(center.X - half + 1, center.Y + wallH * 0.5, center.Z),
		color = Color3.fromRGB(58, 64, 74),
		material = Enum.Material.Metal,
		parent = lobbyFolder,
	})
	makePart({
		name = "LobbyFenceE",
		size = Vector3.new(2, wallH, size),
		cframe = CFrame.new(center.X + half - 1, center.Y + wallH * 0.5, center.Z),
		color = Color3.fromRGB(58, 64, 74),
		material = Enum.Material.Metal,
		parent = lobbyFolder,
	})

	local cornerOffsets = {
		Vector3.new(-half + 6, 0, -half + 6),
		Vector3.new(half - 6, 0, -half + 6),
		Vector3.new(-half + 6, 0, half - 6),
		Vector3.new(half - 6, 0, half - 6),
	}
	for _, offset in cornerOffsets do
		buildStreetlight(lobbyFolder, center + offset, 0)
	end

	-- Glowing "ENTER CITY BLOCK" portal pad
	local portalPad = makePart({
		name = "EnterArenaPortal",
		size = Vector3.new(16, 0.8, 12),
		cframe = CFrame.new(center.X, center.Y + 0.4, center.Z - 22),
		color = Color3.fromRGB(55, 225, 115),
		material = Enum.Material.Neon,
		canCollide = false,
		canTouch = true,
		castShadow = false,
		parent = lobbyFolder,
	})
	createBillboardLabel(portalPad, "ENTER CITY BLOCK", Color3.fromRGB(80, 255, 140), 6.5)

	-- Lobby visual kiosks (Talents & Equipment Crates)
	local talentStation = makePart({
		name = "TalentStation",
		size = Vector3.new(10, 4, 6),
		cframe = CFrame.new(center.X - 24, center.Y + 2, center.Z - 6),
		color = Color3.fromRGB(68, 142, 235),
		material = Enum.Material.SmoothPlastic,
		parent = lobbyFolder,
	})
	createBillboardLabel(talentStation, "TALENT UPGRADES", Color3.fromRGB(110, 190, 255), 5)

	local crateStation = makePart({
		name = "GearCrateStation",
		size = Vector3.new(10, 4, 6),
		cframe = CFrame.new(center.X + 24, center.Y + 2, center.Z - 6),
		color = Color3.fromRGB(235, 175, 48),
		material = Enum.Material.SmoothPlastic,
		parent = lobbyFolder,
	})
	createBillboardLabel(crateStation, "EQUIPMENT CRATES", Color3.fromRGB(255, 210, 80), 5)

	local lobbySpawnPoints: { CFrame } = {
		CFrame.new(center.X, center.Y + 3.5, center.Z + 12),
		CFrame.new(center.X - 6, center.Y + 3.5, center.Z + 12),
		CFrame.new(center.X + 6, center.Y + 3.5, center.Z + 12),
		CFrame.new(center.X, center.Y + 3.5, center.Z + 18),
	}

	return lobbyFolder, portalPad, lobbySpawnPoints
end

function MapBuilder.build(): MapInfo
	local existing = Workspace:FindFirstChild(MAP_FOLDER_NAME)
	if existing then
		existing:Destroy()
	end

	-- Remove default Baseplate if present so our city block + lobby are clean
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate and baseplate:IsA("BasePart") then
		baseplate:Destroy()
	end

	configureLighting()

	local rootFolder = Instance.new("Folder")
	rootFolder.Name = MAP_FOLDER_NAME
	rootFolder.Parent = Workspace

	local arenaFolder, crateSpawnPoints, arenaSpawnPoints = buildCityArena(rootFolder)
	local lobbyFolder, portalPad, lobbySpawnPoints = buildSafeZoneLobby(rootFolder)

	_bossRingFolder = nil

	local info: MapInfo = {
		rootFolder = rootFolder,
		arenaFolder = arenaFolder,
		lobbyFolder = lobbyFolder,
		portalPad = portalPad,
		crateSpawnPoints = crateSpawnPoints,
		arenaSpawnPoints = arenaSpawnPoints,
		lobbySpawnPoints = lobbySpawnPoints,
	}
	_mapInfo = info
	return info
end

function MapBuilder.getMapInfo(): MapInfo?
	return _mapInfo
end

function MapBuilder.getArenaSpawnCFrame(slotIndex: number): CFrame
	if _mapInfo and #_mapInfo.arenaSpawnPoints > 0 then
		local idx = ((slotIndex - 1) % #_mapInfo.arenaSpawnPoints) + 1
		return _mapInfo.arenaSpawnPoints[idx]
	end
	return CFrame.new(0, MapBuilder.ARENA_GROUND_Y + 3.5, 0)
end

function MapBuilder.getLobbySpawnCFrame(slotIndex: number): CFrame
	if _mapInfo and #_mapInfo.lobbySpawnPoints > 0 then
		local idx = ((slotIndex - 1) % #_mapInfo.lobbySpawnPoints) + 1
		return _mapInfo.lobbySpawnPoints[idx]
	end
	return MapBuilder.LOBBY_SPAWN_CFRAME
end

function MapBuilder.getCrateSpawnPoints(): { Vector3 }
	if _mapInfo then
		return _mapInfo.crateSpawnPoints
	end
	return {}
end

function MapBuilder.setBossRingActive(active: boolean, center: Vector3?, radius: number?)
	if _bossRingFolder then
		_bossRingFolder:Destroy()
		_bossRingFolder = nil
	end

	if not active or not _mapInfo then
		return
	end

	local ringCenter = center or MapBuilder.ARENA_CENTER
	local ringRadius = radius or WavesConfig.FINAL_BOSS_RING_RADIUS

	local ringFolder = Instance.new("Folder")
	ringFolder.Name = BOSS_RING_FOLDER_NAME
	ringFolder.Parent = _mapInfo.arenaFolder
	_bossRingFolder = ringFolder

	local segments = 36
	local stepAngle = (math.pi * 2) / segments
	local segmentLength = 2 * ringRadius * math.sin(stepAngle * 0.5) + 0.6

	for i = 0, segments - 1 do
		local angle = i * stepAngle
		local x = ringCenter.X + math.cos(angle) * ringRadius
		local z = ringCenter.Z + math.sin(angle) * ringRadius
		local cf = CFrame.lookAt(
			Vector3.new(x, MapBuilder.ARENA_GROUND_Y + 2.5, z),
			Vector3.new(ringCenter.X, MapBuilder.ARENA_GROUND_Y + 2.5, ringCenter.Z)
		)

		makePart({
			name = "BossBarrier_" .. tostring(i + 1),
			size = Vector3.new(segmentLength, 5, 1.4),
			cframe = cf,
			color = Color3.fromRGB(255, 58, 58),
			material = Enum.Material.Neon,
			transparency = 0.25,
			canCollide = true,
			castShadow = false,
			parent = ringFolder,
		})
	end
end

function MapBuilder.createSupplyCrate(position: Vector3, crateId: number): Model
	local model = Instance.new("Model")
	model.Name = "SupplyCrate_" .. tostring(crateId)

	local body = makePart({
		name = "CrateBody",
		size = Vector3.new(3.2, 3.2, 3.2),
		cframe = CFrame.new(position),
		color = Color3.fromRGB(168, 114, 62),
		material = Enum.Material.WoodPlanks,
		canCollide = false,
		canQuery = false,
		parent = model,
	})

	makePart({
		name = "CrateBand",
		size = Vector3.new(3.35, 0.55, 3.35),
		cframe = CFrame.new(position),
		color = Color3.fromRGB(240, 192, 54),
		material = Enum.Material.Metal,
		canCollide = false,
		canQuery = false,
		parent = model,
	})

	model.PrimaryPart = body
	if _mapInfo then
		model.Parent = _mapInfo.arenaFolder
	else
		model.Parent = Workspace
	end

	return model
end

return MapBuilder
