--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Types = require(ReplicatedStorage.Shared.Types)

local EnemyManager = require(script.Parent.EnemyManager)
local MapBuilder = require(script.Parent.MapBuilder)
local RunManager = require(script.Parent.RunManager)

type RemoteBundle = {
	folder: Folder,
	EnemySnapshot: UnreliableRemoteEvent,
	CombatVFX: UnreliableRemoteEvent,
	GemEvents: RemoteEvent,
	LevelUpOffer: RemoteEvent,
	PickUpgrade: RemoteEvent,
	RunStateChanged: RemoteEvent,
	RequestAction: RemoteFunction,
}

local function ensureRemote(parent: Instance, name: string, className: string): Instance
	local existing = parent:FindFirstChild(name)
	if existing and existing.ClassName == className then
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local created = Instance.new(className)
	created.Name = name
	created.Parent = parent
	return created
end

local function ensureRemotes(): RemoteBundle
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	if not folder or not folder:IsA("Folder") then
		if folder then
			folder:Destroy()
		end
		local newFolder = Instance.new("Folder")
		newFolder.Name = "Remotes"
		newFolder.Parent = ReplicatedStorage
		folder = newFolder
	end

	local remotesFolder = folder :: Folder
	return {
		folder = remotesFolder,
		EnemySnapshot = ensureRemote(remotesFolder, "EnemySnapshot", "UnreliableRemoteEvent") :: UnreliableRemoteEvent,
		CombatVFX = ensureRemote(remotesFolder, "CombatVFX", "UnreliableRemoteEvent") :: UnreliableRemoteEvent,
		GemEvents = ensureRemote(remotesFolder, "GemEvents", "RemoteEvent") :: RemoteEvent,
		LevelUpOffer = ensureRemote(remotesFolder, "LevelUpOffer", "RemoteEvent") :: RemoteEvent,
		PickUpgrade = ensureRemote(remotesFolder, "PickUpgrade", "RemoteEvent") :: RemoteEvent,
		RunStateChanged = ensureRemote(remotesFolder, "RunStateChanged", "RemoteEvent") :: RemoteEvent,
		RequestAction = ensureRemote(remotesFolder, "RequestAction", "RemoteFunction") :: RemoteFunction,
	}
end

local function tryRequireSibling(name: string): { [string]: any }?
	local parent = script.Parent
	if not parent then
		return nil
	end
	local inst = parent:FindFirstChild(name)
	if inst and inst:IsA("ModuleScript") then
		local ok, mod = pcall(require, inst)
		if ok and type(mod) == "table" then
			return mod :: { [string]: any }
		else
			warn(string.format("[Main] Failed to require %s: %s", name, tostring(mod)))
		end
	end
	return nil
end

local function callOptionalInit(mod: { [string]: any }?, context: { [string]: any })
	if mod and type(mod.init) == "function" then
		local ok, err = pcall(mod.init, context)
		if not ok then
			warn(string.format("[Main] Module init error: %s", tostring(err)))
		end
	end
end

-- 1. Create/verify Remotes contract
local remotes = ensureRemotes()

-- 2. Programmatically build City Block Arena & Safe-Zone Lobby
local mapInfo = MapBuilder.build()

-- 3. Initialize core server managers
EnemyManager.init({
	enemySnapshotRemote = remotes.EnemySnapshot,
	combatVfxRemote = remotes.CombatVFX,
})

-- 4. Load optional sibling managers if present in ServerScriptService
local dataManager = tryRequireSibling("DataManager")
local combatManager = tryRequireSibling("CombatManager")
local gemManager = tryRequireSibling("GemManager")
local monetizationManager = tryRequireSibling("MonetizationManager")

RunManager.init({
	runStateChangedRemote = remotes.RunStateChanged,
	combatVfxRemote = remotes.CombatVFX,
	dataManager = dataManager,
	combatManager = combatManager,
	gemManager = gemManager,
	monetizationManager = monetizationManager,
})

local sharedContext: { [string]: any } = {
	remotes = remotes,
	mapBuilder = MapBuilder,
	enemyManager = EnemyManager,
	runManager = RunManager,
	dataManager = dataManager,
	combatManager = combatManager,
	gemManager = gemManager,
	monetizationManager = monetizationManager,
}

callOptionalInit(dataManager, sharedContext)
callOptionalInit(monetizationManager, sharedContext)
callOptionalInit(combatManager, sharedContext)
callOptionalInit(gemManager, sharedContext)

-- 5. Wire RequestAction RemoteFunction (Lobby & Run actions)
remotes.RequestAction.OnServerInvoke = function(player: Player, action: Types.RequestActionKind, payload: any): any
	if action == "StartRun" then
		local ok, msg = RunManager.startRun(player)
		return { success = ok, message = msg }
	elseif action == "ToggleDoubleSpeed" then
		local ok, enabled = RunManager.toggleDoubleSpeed(player)
		return { success = ok, enabled = enabled }
	end

	if dataManager and type(dataManager.handleAction) == "function" then
		local ok, result = pcall(dataManager.handleAction, player, action, payload)
		if ok then
			return result
		else
			warn(string.format("[Main] DataManager.handleAction error: %s", tostring(result)))
			return { success = false, message = "Server error processing action." }
		end
	end

	return { success = false, message = "Action handler not yet available." }
end

-- 6. Wire PickUpgrade RemoteEvent
remotes.PickUpgrade.OnServerEvent:Connect(function(player: Player, payload: Types.PickUpgradePayload)
	if type(payload) ~= "table" or type(payload.choiceIndex) ~= "number" then
		return
	end
	if gemManager and type(gemManager.handlePickUpgrade) == "function" then
		local ok, err = pcall(gemManager.handlePickUpgrade, player, payload.choiceIndex)
		if not ok then
			warn(string.format("[Main] GemManager.handlePickUpgrade error: %s", tostring(err)))
		end
	else
		RunManager.setPlayerChoosingUpgrade(player, false)
	end
end)

-- 7. Wire Lobby Portal Pad so stepping onto "ENTER CITY BLOCK" starts a run
local portalDebounceUntil = 0
mapInfo.portalPad.Touched:Connect(function(hit: BasePart)
	local now = os.clock()
	if now < portalDebounceUntil then
		return
	end
	if RunManager.getState() ~= "Lobby" then
		return
	end
	local character = hit.Parent
	if not character then
		return
	end
	local player = Players:GetPlayerFromCharacter(character)
	if not player then
		return
	end
	portalDebounceUntil = now + 2.0
	RunManager.startRun(player)
end)

-- 8. Player lifecycle
local function onPlayerAdded(player: Player)
	if dataManager and type(dataManager.loadPlayer) == "function" then
		pcall(dataManager.loadPlayer, player)
	end

	player.CharacterAdded:Connect(function(character: Model)
		local root = character:WaitForChild("HumanoidRootPart", 5)
		if root and root:IsA("BasePart") then
			if RunManager.getState() == "Lobby" then
				root.CFrame = MapBuilder.getLobbySpawnCFrame(1)
			elseif RunManager.getPlayerRunState(player) then
				root.CFrame = MapBuilder.getArenaSpawnCFrame(1)
			else
				root.CFrame = MapBuilder.getLobbySpawnCFrame(1)
			end
		end
	end)

	RunManager.sendStateToPlayer(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, existingPlayer in Players:GetPlayers() do
	task.spawn(onPlayerAdded, existingPlayer)
end

Players.PlayerRemoving:Connect(function(player: Player)
	RunManager.handlePlayerRemoving(player)
	if dataManager and type(dataManager.unloadPlayer) == "function" then
		pcall(dataManager.unloadPlayer, player)
	end
end)

-- 9. Main simulation loop
RunService.Heartbeat:Connect(function(dt: number)
	RunManager.step(dt)
end)
