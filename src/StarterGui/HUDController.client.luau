--!strict

-- In-run HUD Controller for Metro Survivors:
-- Top XP bar + level, 8-minute timer + kills + gold, Boss/Swarm alert banner,
-- 6 Active Weapon + 6 Passive loadout icons, bottom HP bar + co-op shield badge,
-- Emergency Full Heal + Magnet button, 2x Speed toggle, and Victory overlay.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local PassivesConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("PassivesConfig"))
local ShopConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("ShopConfig"))
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))
local WavesConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("WavesConfig"))
local WeaponsConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("WeaponsConfig"))

type WeaponId = Types.WeaponId
type PassiveId = Types.PassiveId
type RunState = Types.RunState
type RunStats = Types.RunStats
type RunStateChangedPayload = Types.RunStateChangedPayload

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

-- Remove any duplicate ScreenGui from previous spawn
local existingGui = PlayerGui:FindFirstChild("MetroHUD")
if existingGui then
	existingGui:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "MetroHUD"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 10
screenGui.Enabled = false
screenGui.Parent = PlayerGui

-- Helper to add UICorner
local function addCorner(parent: GuiObject, radius: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
end

local function addStroke(parent: GuiObject, color: Color3, thickness: number, transparency: number?)
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness
	s.Transparency = transparency or 0
	s.Parent = parent
end

-- 1. TOP XP BAR
local xpBarBg = Instance.new("Frame")
xpBarBg.Name = "XPBarBg"
xpBarBg.AnchorPoint = Vector2.new(0.5, 0)
xpBarBg.Position = UDim2.new(0.5, 0, 0, 8)
xpBarBg.Size = UDim2.new(0.94, 0, 0, 22)
xpBarBg.BackgroundColor3 = Color3.fromRGB(18, 22, 32)
xpBarBg.BorderSizePixel = 0
xpBarBg.Parent = screenGui
addCorner(xpBarBg, 8)
addStroke(xpBarBg, Color3.fromRGB(65, 90, 125), 1.5, 0.25)

local xpFill = Instance.new("Frame")
xpFill.Name = "XPFill"
xpFill.Size = UDim2.fromScale(0, 1)
xpFill.BackgroundColor3 = Color3.fromRGB(58, 195, 255)
xpFill.BorderSizePixel = 0
xpFill.Parent = xpBarBg
addCorner(xpFill, 8)

local xpText = Instance.new("TextLabel")
xpText.Name = "XPText"
xpText.Size = UDim2.fromScale(1, 1)
xpText.BackgroundTransparency = 1
xpText.Font = Enum.Font.GothamBold
xpText.TextSize = 13
xpText.TextColor3 = Color3.fromRGB(245, 250, 255)
xpText.TextStrokeTransparency = 0.35
xpText.Text = "LV 1  •  0 / 30 XP"
xpText.ZIndex = 2
xpText.Parent = xpBarBg

-- 2. TOP-CENTER TIMER & RUN STATS PILL
local topCenter = Instance.new("Frame")
topCenter.Name = "TopCenterStats"
topCenter.AnchorPoint = Vector2.new(0.5, 0)
topCenter.Position = UDim2.new(0.5, 0, 0, 38)
topCenter.Size = UDim2.fromOffset(290, 56)
topCenter.BackgroundColor3 = Color3.fromRGB(16, 20, 28)
topCenter.BackgroundTransparency = 0.15
topCenter.BorderSizePixel = 0
topCenter.Parent = screenGui
addCorner(topCenter, 12)
addStroke(topCenter, Color3.fromRGB(70, 82, 105), 1.5, 0.35)

local timerLabel = Instance.new("TextLabel")
timerLabel.Name = "TimerLabel"
timerLabel.Position = UDim2.fromOffset(0, 4)
timerLabel.Size = UDim2.new(1, 0, 0, 28)
timerLabel.BackgroundTransparency = 1
timerLabel.Font = Enum.Font.GothamBlack
timerLabel.TextSize = 24
timerLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
timerLabel.Text = "00:00"
timerLabel.Parent = topCenter

local subStatsLabel = Instance.new("TextLabel")
subStatsLabel.Name = "SubStatsLabel"
subStatsLabel.Position = UDim2.fromOffset(0, 32)
subStatsLabel.Size = UDim2.new(1, 0, 0, 20)
subStatsLabel.BackgroundTransparency = 1
subStatsLabel.Font = Enum.Font.GothamBold
subStatsLabel.TextSize = 13
subStatsLabel.TextColor3 = Color3.fromRGB(255, 215, 95)
subStatsLabel.Text = "Kills: 0   |   Gold: +0"
subStatsLabel.Parent = topCenter

-- 3. BOSS / SWARM ANNOUNCEMENT BANNER
local alertBanner = Instance.new("Frame")
alertBanner.Name = "AlertBanner"
alertBanner.AnchorPoint = Vector2.new(0.5, 0)
alertBanner.Position = UDim2.new(0.5, 0, 0, 102)
alertBanner.Size = UDim2.fromOffset(420, 34)
alertBanner.BackgroundColor3 = Color3.fromRGB(175, 32, 42)
alertBanner.BackgroundTransparency = 0.12
alertBanner.BorderSizePixel = 0
alertBanner.Visible = false
alertBanner.Parent = screenGui
addCorner(alertBanner, 8)
addStroke(alertBanner, Color3.fromRGB(255, 110, 110), 1.5, 0.2)

local alertText = Instance.new("TextLabel")
alertText.Size = UDim2.new(1, -16, 1, 0)
alertText.Position = UDim2.fromOffset(8, 0)
alertText.BackgroundTransparency = 1
alertText.Font = Enum.Font.GothamBlack
alertText.TextSize = 14
alertText.TextColor3 = Color3.fromRGB(255, 245, 245)
alertText.Text = "BOSS APPROACHING!"
alertText.Parent = alertBanner

-- 4. TOP-LEFT LOADOUT TRAY (6 Active Weapons + 6 Passives)
local loadoutContainer = Instance.new("Frame")
loadoutContainer.Name = "LoadoutTray"
loadoutContainer.Position = UDim2.fromOffset(16, 40)
loadoutContainer.Size = UDim2.fromOffset(296, 98)
loadoutContainer.BackgroundTransparency = 1
loadoutContainer.Parent = screenGui

type SlotUI = {
	frame: Frame,
	stroke: UIStroke,
	iconLabel: TextLabel,
	levelLabel: TextLabel,
}

local weaponSlots: { SlotUI } = {}
local passiveSlots: { SlotUI } = {}

local function createSlotRow(yOffset: number, slotCount: number, tag: string): { SlotUI }
	local slots: { SlotUI } = {}
	for i = 1, slotCount do
		local slot = Instance.new("Frame")
		slot.Name = tag .. "_" .. tostring(i)
		slot.Position = UDim2.fromOffset((i - 1) * 48, yOffset)
		slot.Size = UDim2.fromOffset(42, 42)
		slot.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
		slot.BackgroundTransparency = 0.2
		slot.BorderSizePixel = 0
		slot.Parent = loadoutContainer
		addCorner(slot, 8)

		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(70, 80, 100)
		stroke.Thickness = 1.5
		stroke.Transparency = 0.35
		stroke.Parent = slot

		local iconLabel = Instance.new("TextLabel")
		iconLabel.Size = UDim2.new(1, -4, 0, 24)
		iconLabel.Position = UDim2.fromOffset(2, 2)
		iconLabel.BackgroundTransparency = 1
		iconLabel.Font = Enum.Font.GothamBlack
		iconLabel.TextSize = 13
		iconLabel.TextColor3 = Color3.fromRGB(240, 245, 255)
		iconLabel.Text = ""
		iconLabel.Parent = slot

		local levelLabel = Instance.new("TextLabel")
		levelLabel.Size = UDim2.new(1, -4, 0, 14)
		levelLabel.Position = UDim2.fromOffset(2, 26)
		levelLabel.BackgroundTransparency = 1
		levelLabel.Font = Enum.Font.GothamBold
		levelLabel.TextSize = 10
		levelLabel.TextColor3 = Color3.fromRGB(255, 215, 95)
		levelLabel.Text = ""
		levelLabel.Parent = slot

		slots[i] = {
			frame = slot,
			stroke = stroke,
			iconLabel = iconLabel,
			levelLabel = levelLabel,
		}
	end
	return slots
end

weaponSlots = createSlotRow(0, WeaponsConfig.MAX_ACTIVE_SLOTS, "WeaponSlot")
passiveSlots = createSlotRow(50, PassivesConfig.MAX_PASSIVE_SLOTS, "PassiveSlot")

-- 5. BOTTOM-CENTER HP BAR + CO-OP SHIELD INDICATOR
local hpContainer = Instance.new("Frame")
hpContainer.Name = "HPContainer"
hpContainer.AnchorPoint = Vector2.new(0.5, 1)
hpContainer.Position = UDim2.new(0.5, 0, 1, -18)
hpContainer.Size = UDim2.fromOffset(320, 32)
hpContainer.BackgroundColor3 = Color3.fromRGB(18, 22, 30)
hpContainer.BorderSizePixel = 0
hpContainer.Parent = screenGui
addCorner(hpContainer, 10)
addStroke(hpContainer, Color3.fromRGB(80, 92, 112), 1.5, 0.25)

local hpFill = Instance.new("Frame")
hpFill.Name = "HPFill"
hpFill.Size = UDim2.fromScale(1, 1)
hpFill.BackgroundColor3 = Color3.fromRGB(70, 220, 110)
hpFill.BorderSizePixel = 0
hpFill.Parent = hpContainer
addCorner(hpFill, 10)

local hpText = Instance.new("TextLabel")
hpText.Size = UDim2.fromScale(1, 1)
hpText.BackgroundTransparency = 1
hpText.Font = Enum.Font.GothamBlack
hpText.TextSize = 14
hpText.TextColor3 = Color3.fromRGB(255, 255, 255)
hpText.TextStrokeTransparency = 0.3
hpText.Text = "HP 120 / 120"
hpText.ZIndex = 2
hpText.Parent = hpContainer

local shieldBadge = Instance.new("TextLabel")
shieldBadge.Name = "ShieldBadge"
shieldBadge.AnchorPoint = Vector2.new(0.5, 1)
shieldBadge.Position = UDim2.new(0.5, 0, 1, -56)
shieldBadge.Size = UDim2.fromOffset(180, 24)
shieldBadge.BackgroundColor3 = Color3.fromRGB(45, 145, 255)
shieldBadge.BackgroundTransparency = 0.15
shieldBadge.Font = Enum.Font.GothamBold
shieldBadge.TextSize = 12
shieldBadge.TextColor3 = Color3.fromRGB(255, 255, 255)
shieldBadge.Text = "SHIELD ACTIVE"
shieldBadge.Visible = false
shieldBadge.Parent = screenGui
addCorner(shieldBadge, 6)

-- 6. BOTTOM-RIGHT QUICK ACTION BUTTONS (Emergency Heal+Magnet & 2x Speed)
local actionsBox = Instance.new("Frame")
actionsBox.Name = "QuickActions"
actionsBox.AnchorPoint = Vector2.new(1, 1)
actionsBox.Position = UDim2.new(1, -18, 1, -18)
actionsBox.Size = UDim2.fromOffset(190, 94)
actionsBox.BackgroundTransparency = 1
actionsBox.Parent = screenGui

local healBtn = Instance.new("TextButton")
healBtn.Name = "EmergencyHealBtn"
healBtn.Position = UDim2.fromOffset(0, 0)
healBtn.Size = UDim2.fromOffset(190, 42)
healBtn.BackgroundColor3 = Color3.fromRGB(42, 175, 95)
healBtn.Font = Enum.Font.GothamBold
healBtn.TextSize = 13
healBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
healBtn.Text = "Heal + Magnet (" .. tostring(ShopConfig.DevProducts.InstantHealMagnet.robuxPrice) .. " R$)"
healBtn.AutoButtonColor = true
healBtn.Parent = actionsBox
addCorner(healBtn, 10)
addStroke(healBtn, Color3.fromRGB(140, 255, 175), 1.5, 0.25)

local speedBtn = Instance.new("TextButton")
speedBtn.Name = "DoubleSpeedBtn"
speedBtn.Position = UDim2.fromOffset(0, 50)
speedBtn.Size = UDim2.fromOffset(190, 38)
speedBtn.BackgroundColor3 = Color3.fromRGB(42, 52, 74)
speedBtn.Font = Enum.Font.GothamBold
speedBtn.TextSize = 13
speedBtn.TextColor3 = Color3.fromRGB(220, 232, 255)
speedBtn.Text = "Speed: 1x (Toggle 2x)"
speedBtn.AutoButtonColor = true
speedBtn.Parent = actionsBox
addCorner(speedBtn, 10)
addStroke(speedBtn, Color3.fromRGB(95, 120, 165), 1.5, 0.3)

-- 7. TOAST NOTIFICATION & VICTORY OVERLAY
local toastLabel = Instance.new("TextLabel")
toastLabel.Name = "Toast"
toastLabel.AnchorPoint = Vector2.new(0.5, 1)
toastLabel.Position = UDim2.new(0.5, 0, 1, -92)
toastLabel.Size = UDim2.fromOffset(360, 30)
toastLabel.BackgroundColor3 = Color3.fromRGB(20, 25, 36)
toastLabel.BackgroundTransparency = 0.15
toastLabel.Font = Enum.Font.GothamBold
toastLabel.TextSize = 13
toastLabel.TextColor3 = Color3.fromRGB(255, 225, 110)
toastLabel.Text = ""
toastLabel.Visible = false
toastLabel.Parent = screenGui
addCorner(toastLabel, 8)

local victoryOverlay = Instance.new("Frame")
victoryOverlay.Name = "VictoryOverlay"
victoryOverlay.AnchorPoint = Vector2.new(0.5, 0.5)
victoryOverlay.Position = UDim2.fromScale(0.5, 0.45)
victoryOverlay.Size = UDim2.fromOffset(420, 210)
victoryOverlay.BackgroundColor3 = Color3.fromRGB(18, 28, 42)
victoryOverlay.BackgroundTransparency = 0.08
victoryOverlay.Visible = false
victoryOverlay.Parent = screenGui
addCorner(victoryOverlay, 16)
addStroke(victoryOverlay, Color3.fromRGB(255, 205, 65), 2.5, 0.1)

local victoryTitle = Instance.new("TextLabel")
victoryTitle.Position = UDim2.fromOffset(0, 18)
victoryTitle.Size = UDim2.new(1, 0, 0, 42)
victoryTitle.BackgroundTransparency = 1
victoryTitle.Font = Enum.Font.GothamBlack
victoryTitle.TextSize = 32
victoryTitle.TextColor3 = Color3.fromRGB(255, 215, 70)
victoryTitle.Text = "CITY BLOCK CLEARED!"
victoryTitle.Parent = victoryOverlay

local victorySummary = Instance.new("TextLabel")
victorySummary.Position = UDim2.fromOffset(20, 72)
victorySummary.Size = UDim2.new(1, -40, 0, 110)
victorySummary.BackgroundTransparency = 1
victorySummary.Font = Enum.Font.GothamBold
victorySummary.TextSize = 16
victorySummary.TextColor3 = Color3.fromRGB(235, 242, 255)
victorySummary.TextWrapped = true
victorySummary.Text = "Victory! Returning to Safe-Zone Lobby..."
victorySummary.Parent = victoryOverlay

-- State tracking
local toastUntil = 0
local alertUntil = 0
local currentShieldUntil: number? = nil
local isDoubleSpeed = false
local requestActionRemote: RemoteFunction? = nil

local function showToast(msg: string, duration: number?)
	toastLabel.Text = msg
	toastLabel.Visible = true
	toastUntil = os.clock() + (duration or 2.8)
end

local function formatTime(seconds: number): string
	local clamped = math.max(0, math.floor(seconds))
	local mins = math.floor(clamped / 60)
	local secs = clamped % 60
	return string.format("%02d:%02d", mins, secs)
end

local function shortAbbrev(name: string): string
	local words = string.split(name, " ")
	if #words >= 2 then
		return string.upper(string.sub(words[1], 1, 1) .. string.sub(words[2], 1, 2))
	end
	return string.upper(string.sub(name, 1, 3))
end

local function updateLoadout(stats: RunStats)
	-- Active weapons
	local wIndex = 1
	for _, weaponId in WeaponsConfig.WEAPON_ORDER do
		local lvl = stats.activeWeapons[weaponId]
		if lvl and lvl > 0 and wIndex <= #weaponSlots then
			local cfg = WeaponsConfig.Weapons[weaponId]
			local slot = weaponSlots[wIndex]
			local isEvo = lvl >= cfg.evolvedLevel
			slot.frame.BackgroundColor3 = if isEvo then cfg.evolvedColor else cfg.color
			slot.frame.BackgroundTransparency = 0.25
			slot.stroke.Color = if isEvo then Color3.fromRGB(255, 215, 60) else Color3.fromRGB(230, 240, 255)
			slot.stroke.Thickness = if isEvo then 2.2 else 1.5
			slot.iconLabel.Text = shortAbbrev(if isEvo then cfg.evolvedName else cfg.name)
			slot.levelLabel.Text = if isEvo then "EVO" else ("Lv." .. tostring(lvl))
			slot.levelLabel.TextColor3 = if isEvo then Color3.fromRGB(255, 240, 120) else Color3.fromRGB(255, 255, 255)
			wIndex += 1
		end
	end
	for i = wIndex, #weaponSlots do
		local slot = weaponSlots[i]
		slot.frame.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
		slot.frame.BackgroundTransparency = 0.3
		slot.stroke.Color = Color3.fromRGB(70, 80, 100)
		slot.stroke.Thickness = 1.5
		slot.iconLabel.Text = ""
		slot.levelLabel.Text = ""
	end

	-- Passives
	local pIndex = 1
	for _, passiveId in PassivesConfig.PASSIVE_ORDER do
		local lvl = stats.passives[passiveId]
		if lvl and lvl > 0 and pIndex <= #passiveSlots then
			local cfg = PassivesConfig.Passives[passiveId]
			local slot = passiveSlots[pIndex]
			slot.frame.BackgroundColor3 = cfg.color
			slot.frame.BackgroundTransparency = 0.35
			slot.stroke.Color = cfg.color
			slot.iconLabel.Text = shortAbbrev(cfg.name)
			slot.levelLabel.Text = "Lv." .. tostring(lvl)
			slot.levelLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
			pIndex += 1
		end
	end
	for i = pIndex, #passiveSlots do
		local slot = passiveSlots[i]
		slot.frame.BackgroundColor3 = Color3.fromRGB(22, 26, 36)
		slot.frame.BackgroundTransparency = 0.3
		slot.stroke.Color = Color3.fromRGB(70, 80, 100)
		slot.iconLabel.Text = ""
		slot.levelLabel.Text = ""
	end
end

local function updateHUD(payload: RunStateChangedPayload)
	local state: RunState = payload.state
	local inRun = state == "Playing" or state == "Boss" or state == "Victory"
	screenGui.Enabled = inRun
	victoryOverlay.Visible = state == "Victory"

	if not inRun then
		currentShieldUntil = nil
		shieldBadge.Visible = false
		alertBanner.Visible = false
		return
	end

	local timerVal = payload.timer or 0
	timerLabel.Text = formatTime(timerVal) .. " / " .. formatTime(WavesConfig.RUN_DURATION_SECONDS)

	local stats = payload.stats
	if stats then
		local xpToNext = math.max(1, stats.xpToNext)
		local xpRatio = math.clamp(stats.xp / xpToNext, 0, 1)
		xpFill.Size = UDim2.fromScale(xpRatio, 1)
		xpText.Text = string.format(
			"LV %d  •  %d / %d XP",
			stats.level,
			math.floor(stats.xp),
			math.floor(xpToNext)
		)

		subStatsLabel.Text = string.format("Kills: %d   |   Gold: +%d", stats.kills, stats.goldEarned)

		local maxHp = math.max(1, stats.maxHp)
		local hpRatio = math.clamp(stats.hp / maxHp, 0, 1)
		hpFill.Size = UDim2.fromScale(hpRatio, 1)
		if hpRatio > 0.55 then
			hpFill.BackgroundColor3 = Color3.fromRGB(70, 220, 110)
		elseif hpRatio > 0.25 then
			hpFill.BackgroundColor3 = Color3.fromRGB(245, 195, 55)
		else
			hpFill.BackgroundColor3 = Color3.fromRGB(235, 65, 65)
		end
		hpText.Text = string.format("HP %d / %d", math.ceil(math.max(0, stats.hp)), math.ceil(maxHp))

		currentShieldUntil = stats.shieldUntil
		updateLoadout(stats)

		if state == "Victory" then
			victorySummary.Text = string.format(
				"Survived %s  •  Level %d\nKills: %d  •  Gold Earned: +%d\nReturning to Safe-Zone Lobby...",
				formatTime(stats.elapsed),
				stats.level,
				stats.kills,
				stats.goldEarned
			)
		end
	end

	-- Optional announcement field or Boss state banner
	local extra = payload :: any
	if typeof(extra.announcement) == "string" and extra.announcement ~= "" then
		alertText.Text = extra.announcement
		alertBanner.Visible = true
		alertUntil = os.clock() + 5.0
	elseif state == "Boss" then
		alertText.Text = "BOSS FIGHT ACTIVE — STAY SHARP!"
		alertBanner.Visible = true
		alertUntil = os.clock() + 3.0
	end
end

-- Emergency Full Heal + Magnet button
healBtn.Activated:Connect(function()
	local prod = ShopConfig.DevProducts.InstantHealMagnet
	if prod.productId <= 0 then
		showToast("Set InstantHealMagnet productId in ShopConfig to enable Robux prompt.")
		return
	end
	pcall(function()
		MarketplaceService:PromptProductPurchase(LocalPlayer, prod.productId)
	end)
end)

-- 2x Speed Toggle button
speedBtn.Activated:Connect(function()
	local rf = requestActionRemote
	if not rf then
		showToast("Connecting to server...")
		return
	end
	local ok, result = pcall(function()
		return rf:InvokeServer("ToggleDoubleSpeed")
	end)
	if not ok then
		showToast("Could not toggle speed right now.")
		return
	end
	if typeof(result) == "table" then
		if result.success or result.ok then
			isDoubleSpeed = if result.enabled ~= nil then result.enabled == true else not isDoubleSpeed
			speedBtn.Text = if isDoubleSpeed then "Speed: 2x ACTIVE" else "Speed: 1x (Toggle 2x)"
			speedBtn.BackgroundColor3 = if isDoubleSpeed
				then Color3.fromRGB(220, 145, 35)
				else Color3.fromRGB(42, 52, 74)
		elseif result.needsGamepass then
			local pass = ShopConfig.Gamepasses.DoubleSpeed
			if pass.gamepassId > 0 then
				pcall(function()
					MarketplaceService:PromptGamePassPurchase(LocalPlayer, pass.gamepassId)
				end)
			else
				showToast("2x Speed requires the 2x Game Speed pass (199 R$).")
			end
		elseif typeof(result.message) == "string" then
			showToast(result.message)
		end
	elseif result == true then
		isDoubleSpeed = not isDoubleSpeed
		speedBtn.Text = if isDoubleSpeed then "Speed: 2x ACTIVE" else "Speed: 1x (Toggle 2x)"
	end
end)

-- Connect remotes
task.spawn(function()
	local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 20)
	if not remotesFolder then
		return
	end

	local rf = remotesFolder:WaitForChild("RequestAction", 20)
	if rf and rf:IsA("RemoteFunction") then
		requestActionRemote = rf
	end

	local runStateRemote = remotesFolder:WaitForChild("RunStateChanged", 20)
	if runStateRemote and runStateRemote:IsA("RemoteEvent") then
		runStateRemote.OnClientEvent:Connect(function(payload: RunStateChangedPayload)
			if typeof(payload) == "table" then
				updateHUD(payload)
			end
		end)
	end
end)

-- Lightweight heartbeat for timers/toasts/shield countdown
RunService.RenderStepped:Connect(function()
	local now = os.clock()
	if toastLabel.Visible and now > toastUntil then
		toastLabel.Visible = false
	end
	if alertBanner.Visible and now > alertUntil then
		alertBanner.Visible = false
	end

	if currentShieldUntil ~= nil then
		local remaining = currentShieldUntil - workspace:GetServerTimeNow()
		if remaining > 0.05 then
			shieldBadge.Visible = true
			shieldBadge.Text = string.format("SHIELD ACTIVE (%.1fs)", remaining)
		else
			shieldBadge.Visible = false
			currentShieldUntil = nil
		end
	end
end)
