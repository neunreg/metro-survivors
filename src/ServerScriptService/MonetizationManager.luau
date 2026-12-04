--!strict

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local ShopConfig = require(ReplicatedStorage.Config.ShopConfig)
local DataManager = require(script.Parent.DataManager)

export type DevProductKey = Types.DevProductKey
export type GamepassKey = Types.GamepassKey

export type MonetizationHooks = {
	onReviveNuke: ((player: Player) -> boolean)?,
	onRerollCards: ((player: Player) -> boolean)?,
	onInstantHealMagnet: ((player: Player) -> boolean)?,
	onServerBoostChanged: ((expiresAt: number, buyerName: string) -> ())?,
	onProfileUpdated: ((player: Player) -> ())?,
}

local MonetizationManager = {}

local _initialized = false
local _hooks: MonetizationHooks = {}
local _ownedPasses: { [number]: { [GamepassKey]: boolean } } = {}
local _doubleSpeedEnabled: { [number]: boolean } = {}
local _serverBoostExpiresAt = 0

local function syncPlayerAttributes(player: Player)
	local passes = _ownedPasses[player.UserId]
	if not passes then
		return
	end
	player:SetAttribute("HasDoubleSpeed", passes.DoubleSpeed == true)
	player:SetAttribute("IsVIP", passes.VipExtraChoice == true)
	player:SetAttribute("HasAutoMagnet", passes.AutoMagnet == true)
	player:SetAttribute("HasDoubleGoldXp", passes.DoubleGoldXp == true)
	player:SetAttribute("HasStarterSGrade", passes.StarterSGrade == true)
	player:SetAttribute("DoubleSpeedEnabled", _doubleSpeedEnabled[player.UserId] == true)
end

local function findGamepassKeyById(gamepassId: number): GamepassKey?
	if gamepassId <= 0 then
		return nil
	end
	for key, entry in ShopConfig.Gamepasses do
		if entry.gamepassId == gamepassId then
			return key
		end
	end
	return nil
end

local function applyDevProductEffect(player: Player, entry: ShopConfig.DevProductEntry): boolean
	local key = entry.key

	if key == "GemPackSmall" or key == "GemPackMedium" or key == "GemPackMega" then
		local amount = entry.gemAmount or 0
		if amount <= 0 then
			return false
		end
		DataManager.addGems(player, amount)
		if _hooks.onProfileUpdated then
			_hooks.onProfileUpdated(player)
		end
		return true
	elseif key == "ServerDoubleLuckGold" then
		local duration = entry.durationSeconds or 900
		local now = os.time()
		local baseTime = if _serverBoostExpiresAt > now then _serverBoostExpiresAt else now
		_serverBoostExpiresAt = baseTime + duration
		workspace:SetAttribute("ServerBoostExpiresAt", _serverBoostExpiresAt)
		if _hooks.onServerBoostChanged then
			_hooks.onServerBoostChanged(_serverBoostExpiresAt, player.Name)
		end
		return true
	elseif key == "ReviveNuke" then
		if _hooks.onReviveNuke then
			return _hooks.onReviveNuke(player)
		end
		return false
	elseif key == "RerollCards" then
		if _hooks.onRerollCards then
			return _hooks.onRerollCards(player)
		end
		return false
	elseif key == "InstantHealMagnet" then
		if _hooks.onInstantHealMagnet then
			return _hooks.onInstantHealMagnet(player)
		end
		return false
	end

	return false
end

local function processReceipt(receiptInfo: {
	PlayerId: number,
	PlaceIdWherePurchased: number,
	PurchaseId: string,
	ProductId: number,
	CurrencyType: Enum.CurrencyType,
	CurrencySpent: number,
}): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local profile = DataManager.getProfile(player)
	if not profile then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	-- Idempotency check: never double-grant a receipt that was already processed
	if DataManager.isReceiptProcessed(player, receiptInfo.PurchaseId) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end

	local entry = ShopConfig.findDevProductById(receiptInfo.ProductId)
	if not entry then
		warn(string.format("[MonetizationManager] Unknown DevProduct ID %d in ProcessReceipt.", receiptInfo.ProductId))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local ok, granted = pcall(applyDevProductEffect, player, entry)
	if not ok or not granted then
		if not ok then
			warn(string.format("[MonetizationManager] Error granting %s to %s: %s", entry.key, player.Name, tostring(granted)))
		end
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	DataManager.markReceiptProcessed(player, receiptInfo.PurchaseId)
	local saved = DataManager.savePlayer(player, false)
	if not saved then
		-- Keep marked in memory; Roblox may retry if NotProcessedYet, so returning PurchaseGranted
		-- avoids double-granting when DataStore is temporarily unavailable in Studio.
		warn(string.format("[MonetizationManager] Granted %s to %s but immediate save failed; will retry on autosave.", entry.key, player.Name))
	end

	return Enum.ProductPurchaseDecision.PurchaseGranted
end

function MonetizationManager.init(hooks: MonetizationHooks?)
	if hooks then
		MonetizationManager.setHooks(hooks)
	end

	if _initialized then
		return
	end
	_initialized = true

	MarketplaceService.ProcessReceipt = processReceipt

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, gamepassId: number, wasPurchased: boolean)
		if not wasPurchased then
			return
		end
		local key = findGamepassKeyById(gamepassId)
		if not key then
			return
		end
		local passes = _ownedPasses[player.UserId]
		if not passes then
			passes = {}
			_ownedPasses[player.UserId] = passes
		end
		passes[key] = true
		syncPlayerAttributes(player)
		if _hooks.onProfileUpdated then
			_hooks.onProfileUpdated(player)
		end
	end)
end

function MonetizationManager.setHooks(hooks: MonetizationHooks)
	if hooks.onReviveNuke then
		_hooks.onReviveNuke = hooks.onReviveNuke
	end
	if hooks.onRerollCards then
		_hooks.onRerollCards = hooks.onRerollCards
	end
	if hooks.onInstantHealMagnet then
		_hooks.onInstantHealMagnet = hooks.onInstantHealMagnet
	end
	if hooks.onServerBoostChanged then
		_hooks.onServerBoostChanged = hooks.onServerBoostChanged
	end
	if hooks.onProfileUpdated then
		_hooks.onProfileUpdated = hooks.onProfileUpdated
	end
end

function MonetizationManager.loadPlayer(player: Player)
	local userId = player.UserId
	local owned: { [GamepassKey]: boolean } = {
		DoubleSpeed = false,
		VipExtraChoice = false,
		AutoMagnet = false,
		DoubleGoldXp = false,
		StarterSGrade = false,
	}

	for key, entry in ShopConfig.Gamepasses do
		if entry.gamepassId > 0 then
			local ok, hasPass = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(userId, entry.gamepassId)
			end)
			if ok and hasPass then
				owned[key] = true
			end
		end
	end

	_ownedPasses[userId] = owned
	_doubleSpeedEnabled[userId] = false
	syncPlayerAttributes(player)
end

function MonetizationManager.unloadPlayer(player: Player)
	_ownedPasses[player.UserId] = nil
	_doubleSpeedEnabled[player.UserId] = nil
end

function MonetizationManager.hasGamepass(player: Player, key: GamepassKey): boolean
	local passes = _ownedPasses[player.UserId]
	return passes ~= nil and passes[key] == true
end

function MonetizationManager.getOwnedGamepasses(player: Player): { [GamepassKey]: boolean }
	local passes = _ownedPasses[player.UserId]
	if not passes then
		return {
			DoubleSpeed = false,
			VipExtraChoice = false,
			AutoMagnet = false,
			DoubleGoldXp = false,
			StarterSGrade = false,
		}
	end
	return {
		DoubleSpeed = passes.DoubleSpeed == true,
		VipExtraChoice = passes.VipExtraChoice == true,
		AutoMagnet = passes.AutoMagnet == true,
		DoubleGoldXp = passes.DoubleGoldXp == true,
		StarterSGrade = passes.StarterSGrade == true,
	}
end

function MonetizationManager.getUpgradeChoiceCount(player: Player): number
	return if MonetizationManager.hasGamepass(player, "VipExtraChoice") then 4 else 3
end

function MonetizationManager.hasAutoMagnet(player: Player): boolean
	return MonetizationManager.hasGamepass(player, "AutoMagnet")
end

function MonetizationManager.hasStarterSGrade(player: Player): boolean
	return MonetizationManager.hasGamepass(player, "StarterSGrade")
end

function MonetizationManager.isServerBoostActive(): boolean
	return os.time() < _serverBoostExpiresAt
end

function MonetizationManager.getServerBoostRemaining(): number
	return math.max(0, _serverBoostExpiresAt - os.time())
end

function MonetizationManager.getCrateLuckMultiplier(): number
	return if MonetizationManager.isServerBoostActive() then 2.0 else 1.0
end

function MonetizationManager.getGoldMultiplier(player: Player): number
	local mult = 1.0
	if MonetizationManager.hasGamepass(player, "DoubleGoldXp") then
		mult *= 2.0
	end
	if MonetizationManager.isServerBoostActive() then
		mult *= 2.0
	end
	return mult
end

function MonetizationManager.getAccountXpMultiplier(player: Player): number
	return if MonetizationManager.hasGamepass(player, "DoubleGoldXp") then 2.0 else 1.0
end

function MonetizationManager.isDoubleSpeedEnabled(player: Player): boolean
	return MonetizationManager.hasGamepass(player, "DoubleSpeed") and _doubleSpeedEnabled[player.UserId] == true
end

function MonetizationManager.toggleDoubleSpeed(player: Player, desiredState: boolean?): (boolean, string, boolean)
	if not MonetizationManager.hasGamepass(player, "DoubleSpeed") then
		return false, "Requires the 2x Game Speed pass.", false
	end

	local nextState = if desiredState ~= nil then desiredState else not (_doubleSpeedEnabled[player.UserId] == true)
	_doubleSpeedEnabled[player.UserId] = nextState
	player:SetAttribute("DoubleSpeedEnabled", nextState)
	return true, if nextState then "2x Game Speed enabled." else "2x Game Speed disabled.", nextState
end

function MonetizationManager.promptDevProduct(player: Player, key: DevProductKey): (boolean, string)
	local entry = ShopConfig.DevProducts[key]
	if not entry then
		return false, "Unknown developer product."
	end
	if entry.productId <= 0 then
		return false, string.format("Product '%s' has placeholder ID 0 in ShopConfig.", entry.name)
	end

	local ok, err = pcall(function()
		MarketplaceService:PromptProductPurchase(player, entry.productId)
	end)
	if not ok then
		return false, tostring(err)
	end
	return true, "Prompted product purchase."
end

function MonetizationManager.promptGamepass(player: Player, key: GamepassKey): (boolean, string)
	local entry = ShopConfig.Gamepasses[key]
	if not entry then
		return false, "Unknown gamepass."
	end
	if entry.gamepassId <= 0 then
		return false, string.format("Gamepass '%s' has placeholder ID 0 in ShopConfig.", entry.name)
	end

	local ok, err = pcall(function()
		MarketplaceService:PromptGamePassPurchase(player, entry.gamepassId)
	end)
	if not ok then
		return false, tostring(err)
	end
	return true, "Prompted gamepass purchase."
end

return MonetizationManager
