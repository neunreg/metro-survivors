--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Types = require(ReplicatedStorage.Shared.Types)

local CombatManager = require(script.Parent.CombatManager)
local DataManager = require(script.Parent.DataManager)
local EnemyManager = require(script.Parent.EnemyManager)
local GemManager = require(script.Parent.GemManager)
local MapBuilder = require(script.Parent.MapBuilder)
local MonetizationManager = require(script.Parent.MonetizationManager)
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

local function getPlayerPosition(player: Player): Vector3?
	local character = player.Character
	if not character then
		return nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

-- 1. Create/verify Remotes contract
local remotes = ensureRemotes()

-- 2. Programmatically build City Block Arena & Safe-Zone Lobby
local mapInfo = MapBuilder.build()

-- 3. Initialize persistence & core world managers
DataManager.init()

EnemyManager.init({
	enemySnapshotRemote = remotes.EnemySnapshot,
	combatVfxRemote = remotes.CombatVFX,
})

RunManager.init({
	runStateChangedRemote = remotes.RunStateChanged,
	combatVfxRemote = remotes.CombatVFX,
	dataManager = DataManager,
	combatManager = CombatManager,
	gemManager = GemManager,
	monetizationManager = MonetizationManager,
})

-- 4. Wire CombatManager hooks to EnemyManager & RunManager
CombatManager.init({
	getPlayerPosition = getPlayerPosition,
	damageEnemy = function(
		enemy: Types.EnemyState,
		damage: number,
		attacker: Player,
		knockbackX: number,
		knockbackZ: number,
		slowFactor: number?,
		slowDuration: number?
	): boolean
		local kbForce = math.sqrt(knockbackX * knockbackX + knockbackZ * knockbackZ)
		local killed = EnemyManager.damageEnemy(
			enemy.id,
			damage,
			attacker,
			knockbackX,
			knockbackZ,
			kbForce
		)
		if not killed and slowFactor and slowDuration and slowDuration > 0 then
			EnemyManager.applySlow(enemy.id, slowFactor, slowDuration)
		end
		return killed
	end,
	onHealPlayer = function(player: Player, hpPercent: number)
		RunManager.healPlayer(player, hpPercent, true)
	end,
	onStatsChanged = function(player: Player, _stats)
		RunManager.syncPlayerLoadout(player)
	end,
})

-- 5. Wire GemManager hooks (owns PickUpgrade remote, XP gems, crates & level-up cards)
GemManager.init({
	getPlayerPosition = getPlayerPosition,
	getPlayerLoadout = CombatManager.getPlayerLoadoutView,
	onApplyUpgrade = function(player: Player, choice: Types.UpgradeChoice)
		CombatManager.applyUpgrade(player, choice)
		RunManager.syncPlayerLoadout(player)
	end,
	onXpChanged = function(player: Player, level: number, xp: number, xpToNext: number)
		RunManager.syncPlayerXp(player, level, xp, xpToNext)
	end,
	onHealPlayer = function(player: Player, hpPercent: number)
		RunManager.healPlayer(player, hpPercent, true)
	end,
	onGrantGold = function(player: Player, amount: number)
		RunManager.addGold(player, amount)
	end,
	onBombClear = function(player: Player)
		local pos = getPlayerPosition(player)
		EnemyManager.clearNormalEnemies(player, pos, 140)
		if pos then
			remotes.CombatVFX:FireAllClients({
				kind = "Bomb",
				origin = pos,
				radius = 90,
				color = Color3.fromRGB(255, 165, 45),
			})
		end
	end,
	onGrantShield = function(player: Player, durationSeconds: number)
		RunManager.grantShield(player, durationSeconds)
	end,
	onSoloPauseChanged = function(paused: boolean)
		RunManager.setSoloPause(paused)
	end,
})

-- 6. Wire MonetizationManager hooks (ProcessReceipt & Gamepasses)
MonetizationManager.init({
	onReviveNuke = function(player: Player): boolean
		return RunManager.revivePlayer(player, true)
	end,
	onRerollCards = function(player: Player): boolean
		return GemManager.rerollOffer(player)
	end,
	onInstantHealMagnet = function(player: Player): boolean
		local runState = RunManager.getPlayerRunState(player)
		if not runState or not runState.alive or runState.downed then
			return false
		end
		RunManager.healPlayer(player, 1.0, true)
		local isCoop = #RunManager.getParticipants() > 1
		GemManager.triggerScreenMagnet(player, isCoop)
		return true
	end,
})

-- 7. Wire RequestAction RemoteFunction (Lobby & Run actions)
remotes.RequestAction.OnServerInvoke = function(player: Player, action: Types.RequestActionKind, payload: any): any
	if action == "StartRun" then
		local ok, msg = RunManager.startRun(player)
		return { success = ok, message = msg }
	elseif action == "ToggleDoubleSpeed" then
		if not MonetizationManager.hasGamepass(player, "DoubleSpeed") then
			return {
				success = false,
				needsGamepass = true,
				message = "Requires the 2x Game Speed pass.",
			}
		end
		local ok, enabled = RunManager.toggleDoubleSpeed(player)
		return { success = ok, enabled = enabled }
	elseif action == "GetProfile" then
		local profile = DataManager.getProfile(player) or DataManager.loadPlayer(player)
		return {
			success = true,
			profile = profile,
			snapshot = DataManager.getClientSnapshot(player),
		}
	elseif action == "BuyTalent" then
		local talentId = if type(payload) == "table" then payload.talentId else payload
		if type(talentId) ~= "string" then
			return { success = false, message = "Invalid talent." }
		end
		local ok, msg, newLevel = DataManager.buyTalent(player, talentId :: Types.TalentId)
		return {
			success = ok,
			message = msg,
			level = newLevel,
			profile = DataManager.getProfile(player),
		}
	elseif action == "OpenCrate" then
		local crateId = if type(payload) == "table" then payload.crateId else payload
		if type(crateId) ~= "string" then
			return { success = false, message = "Invalid crate." }
		end
		local luckMult = MonetizationManager.getCrateLuckMultiplier()
		local ok, msg, item = DataManager.openCrate(player, crateId, luckMult)
		return {
			success = ok,
			message = msg,
			item = item,
			profile = DataManager.getProfile(player),
		}
	elseif action == "EquipGear" then
		local uid = if type(payload) == "table" then (payload.uid or payload.gearUid) else payload
		if type(uid) ~= "string" then
			return { success = false, message = "Invalid gear item." }
		end
		local ok, msg = DataManager.equipGear(player, uid)
		return {
			success = ok,
			message = msg,
			profile = DataManager.getProfile(player),
		}
	elseif action == "MergeGear" then
		if type(payload) ~= "table" or type(payload.templateId) ~= "string" or type(payload.rarity) ~= "string" then
			return { success = false, message = "Invalid merge request." }
		end
		local ok, msg, item = DataManager.mergeGear(
			player,
			payload.templateId,
			payload.rarity :: Types.GearRarity
		)
		return {
			success = ok,
			message = msg,
			item = item,
			profile = DataManager.getProfile(player),
		}
	elseif action == "ClaimPatrol" then
		local ok, msg, goldAwarded = DataManager.claimPatrol(player)
		return {
			success = ok,
			message = msg,
			goldAwarded = goldAwarded,
			profile = DataManager.getProfile(player),
		}
	end

	return { success = false, message = "Unknown action: " .. tostring(action) }
end

-- 8. Wire Lobby Portal Pad so stepping onto "ENTER CITY BLOCK" starts a run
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

-- 9. Player lifecycle
local function onPlayerAdded(player: Player)
	DataManager.loadPlayer(player)
	MonetizationManager.loadPlayer(player)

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
	MonetizationManager.unloadPlayer(player)
	DataManager.unloadPlayer(player)
end)

-- 10. Main simulation loop
RunService.Heartbeat:Connect(function(dt: number)
	RunManager.step(dt)
end)
