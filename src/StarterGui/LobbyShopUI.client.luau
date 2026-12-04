--!strict

-- Safe-Zone Lobby Hub & Shop UI for Metro Survivors:
-- • Top currency bar (Gold, Gems), AFK Patrol claim, and Play / Enter Arena Run CTA
-- • Talents Tab (permanent Gold upgrades via ShopConfig.Talents)
-- • Crates Tab (Standard & Elite crates with exact Roblox-compliant drop-rate odds)
-- • Gear Tab (4 equipped slots, inventory equip, and 3-duplicate rarity merging)
-- • Store Tab (Gamepasses, Gem Packs, and Server 2x Luck/Gold Boost)

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ShopConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("ShopConfig"))
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))

type GearItem = Types.GearItem
type GearRarity = Types.GearRarity
type GearSlot = Types.GearSlot
type TalentId = Types.TalentId
type PlayerProfile = Types.PlayerProfile
type RunStateChangedPayload = Types.RunStateChangedPayload
type DevProductKey = Types.DevProductKey
type GamepassKey = Types.GamepassKey

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

local existingGui = PlayerGui:FindFirstChild("MetroLobbyShopUI")
if existingGui then
	existingGui:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "MetroLobbyShopUI"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 20
screenGui.Enabled = true
screenGui.Parent = PlayerGui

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

local function clearChildrenGui(container: Instance)
	for _, child in container:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

-- TOP BAR (Currency + Patrol + Hub Toggle)
local topBar = Instance.new("Frame")
topBar.Name = "TopBar"
topBar.AnchorPoint = Vector2.new(0.5, 0)
topBar.Position = UDim2.new(0.5, 0, 0, 12)
topBar.Size = UDim2.new(0.94, 0, 0, 48)
topBar.BackgroundColor3 = Color3.fromRGB(18, 22, 34)
topBar.BackgroundTransparency = 0.1
topBar.BorderSizePixel = 0
topBar.Parent = screenGui
addCorner(topBar, 12)
addStroke(topBar, Color3.fromRGB(70, 90, 125), 1.5, 0.3)

local topConstraint = Instance.new("UISizeConstraint")
topConstraint.MaxSize = Vector2.new(900, 48)
topConstraint.Parent = topBar

local currencyLabel = Instance.new("TextLabel")
currencyLabel.Position = UDim2.fromOffset(16, 0)
currencyLabel.Size = UDim2.new(0.45, 0, 1, 0)
currencyLabel.BackgroundTransparency = 1
currencyLabel.Font = Enum.Font.GothamBlack
currencyLabel.TextSize = 15
currencyLabel.TextXAlignment = Enum.TextXAlignment.Left
currencyLabel.TextColor3 = Color3.fromRGB(255, 220, 85)
currencyLabel.Text = "Gold: 0   •   Gems: 0"
currencyLabel.Parent = topBar

local patrolBtn = Instance.new("TextButton")
patrolBtn.Name = "PatrolBtn"
patrolBtn.AnchorPoint = Vector2.new(1, 0.5)
patrolBtn.Position = UDim2.new(1, -150, 0.5, 0)
patrolBtn.Size = UDim2.fromOffset(145, 34)
patrolBtn.BackgroundColor3 = Color3.fromRGB(48, 125, 225)
patrolBtn.Font = Enum.Font.GothamBold
patrolBtn.TextSize = 12
patrolBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
patrolBtn.Text = "Claim AFK Patrol"
patrolBtn.AutoButtonColor = true
patrolBtn.Parent = topBar
addCorner(patrolBtn, 8)

local toggleHubBtn = Instance.new("TextButton")
toggleHubBtn.Name = "ToggleHubBtn"
toggleHubBtn.AnchorPoint = Vector2.new(1, 0.5)
toggleHubBtn.Position = UDim2.new(1, -10, 0.5, 0)
toggleHubBtn.Size = UDim2.fromOffset(130, 34)
toggleHubBtn.BackgroundColor3 = Color3.fromRGB(55, 65, 90)
toggleHubBtn.Font = Enum.Font.GothamBold
toggleHubBtn.TextSize = 12
toggleHubBtn.TextColor3 = Color3.fromRGB(240, 245, 255)
toggleHubBtn.Text = "Hide Lobby Hub"
toggleHubBtn.AutoButtonColor = true
toggleHubBtn.Parent = topBar
addCorner(toggleHubBtn, 8)

-- BOTTOM PLAY BUTTON (Always accessible in Lobby)
local playBtn = Instance.new("TextButton")
playBtn.Name = "StartRunBtn"
playBtn.AnchorPoint = Vector2.new(0.5, 1)
playBtn.Position = UDim2.new(0.5, 0, 1, -18)
playBtn.Size = UDim2.fromOffset(290, 54)
playBtn.BackgroundColor3 = Color3.fromRGB(45, 195, 95)
playBtn.Font = Enum.Font.GothamBlack
playBtn.TextSize = 20
playBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
playBtn.Text = "▶  ENTER ARENA RUN"
playBtn.AutoButtonColor = true
playBtn.Parent = screenGui
addCorner(playBtn, 14)
addStroke(playBtn, Color3.fromRGB(155, 255, 185), 2, 0.15)

-- STATUS FEEDBACK BAR
local statusLabel = Instance.new("TextLabel")
statusLabel.Name = "StatusLabel"
statusLabel.AnchorPoint = Vector2.new(0.5, 1)
statusLabel.Position = UDim2.new(0.5, 0, 1, -78)
statusLabel.Size = UDim2.fromOffset(520, 24)
statusLabel.BackgroundColor3 = Color3.fromRGB(16, 20, 30)
statusLabel.BackgroundTransparency = 0.2
statusLabel.Font = Enum.Font.GothamBold
statusLabel.TextSize = 13
statusLabel.TextColor3 = Color3.fromRGB(255, 225, 115)
statusLabel.Text = ""
statusLabel.Visible = false
statusLabel.Parent = screenGui
addCorner(statusLabel, 8)

-- MAIN LOBBY HUB PANEL
local hubPanel = Instance.new("Frame")
hubPanel.Name = "HubPanel"
hubPanel.AnchorPoint = Vector2.new(0.5, 0.5)
hubPanel.Position = UDim2.new(0.5, 0, 0.49, 0)
hubPanel.Size = UDim2.new(0.92, 0, 0.68, 0)
hubPanel.BackgroundColor3 = Color3.fromRGB(16, 20, 30)
hubPanel.BackgroundTransparency = 0.06
hubPanel.BorderSizePixel = 0
hubPanel.Parent = screenGui
addCorner(hubPanel, 16)
addStroke(hubPanel, Color3.fromRGB(75, 95, 130), 2, 0.25)

local hubConstraint = Instance.new("UISizeConstraint")
hubConstraint.MaxSize = Vector2.new(880, 480)
hubConstraint.MinSize = Vector2.new(340, 320)
hubConstraint.Parent = hubPanel

-- Tab Bar
local tabBar = Instance.new("Frame")
tabBar.Name = "TabBar"
tabBar.Position = UDim2.fromOffset(14, 12)
tabBar.Size = UDim2.new(1, -28, 0, 40)
tabBar.BackgroundTransparency = 1
tabBar.Parent = hubPanel

local tabLayout = Instance.new("UIListLayout")
tabLayout.FillDirection = Enum.FillDirection.Horizontal
tabLayout.Padding = UDim.new(0, 10)
tabLayout.Parent = tabBar

local TAB_NAMES = { "Talents", "Crates", "Gear", "Store" }
local tabButtons: { [string]: TextButton } = {}
local activeTab = "Talents"

-- Scrolling content area
local contentScroll = Instance.new("ScrollingFrame")
contentScroll.Name = "ContentScroll"
contentScroll.Position = UDim2.fromOffset(14, 62)
contentScroll.Size = UDim2.new(1, -28, 1, -76)
contentScroll.BackgroundColor3 = Color3.fromRGB(22, 26, 38)
contentScroll.BackgroundTransparency = 0.35
contentScroll.BorderSizePixel = 0
contentScroll.ScrollBarThickness = 6
contentScroll.CanvasSize = UDim2.fromOffset(0, 0)
contentScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
contentScroll.Parent = hubPanel
addCorner(contentScroll, 12)

local contentPadding = Instance.new("UIPadding")
contentPadding.PaddingTop = UDim.new(0, 10)
contentPadding.PaddingBottom = UDim.new(0, 10)
contentPadding.PaddingLeft = UDim.new(0, 10)
contentPadding.PaddingRight = UDim.new(0, 10)
contentPadding.Parent = contentScroll

local contentList = Instance.new("UIListLayout")
contentList.Padding = UDim.new(0, 10)
contentList.SortOrder = Enum.SortOrder.LayoutOrder
contentList.Parent = contentScroll

-- State
local requestActionRemote: RemoteFunction? = nil
local profile: PlayerProfile = {
	gold = 0,
	gems = 0,
	accountXp = 0,
	talents = { BaseAtk = 0, BaseHp = 0, StartingGold = 0 },
	inventory = {},
	equipped = {},
	lastLogoutTime = 0,
	processedReceipts = {},
}
local lastCrateMessage = ""

local function setStatus(msg: string)
	statusLabel.Text = msg
	statusLabel.Visible = msg ~= ""
end

local function updateCurrencyBar()
	currencyLabel.Text = string.format(
		"Gold: %d   •   Gems: %d   •   Account XP: %d",
		math.floor(profile.gold),
		math.floor(profile.gems),
		math.floor(profile.accountXp)
	)
end

local function invokeServerAction(action: Types.RequestActionKind, payload: any?): (boolean, any)
	local rf = requestActionRemote
	if not rf then
		setStatus("Waiting for server connection...")
		return false, nil
	end
	local ok, result = pcall(function()
		return rf:InvokeServer(action, payload)
	end)
	if not ok then
		setStatus("Request failed. Please try again.")
		return false, nil
	end
	if typeof(result) == "table" and result.profile ~= nil then
		profile = result.profile :: PlayerProfile
		updateCurrencyBar()
	end
	return true, result
end

local renderActiveTab: () -> ()

local function refreshProfile()
	local ok, result = invokeServerAction("GetProfile", nil)
	if ok and typeof(result) == "table" then
		if result.profile then
			profile = result.profile :: PlayerProfile
		elseif result.gold ~= nil then
			profile = result :: PlayerProfile
		end
		updateCurrencyBar()
		renderActiveTab()
	end
end

-- TAB 1: TALENTS
local function renderTalentsTab()
	for idx, talentId in ShopConfig.TALENT_ORDER do
		local cfg = ShopConfig.Talents[talentId]
		local currentLvl = profile.talents[talentId] or 0
		local isMax = currentLvl >= cfg.maxLevel
		local cost = ShopConfig.getTalentCost(talentId, currentLvl)

		local row = Instance.new("Frame")
		row.LayoutOrder = idx
		row.Size = UDim2.new(1, 0, 0, 82)
		row.BackgroundColor3 = Color3.fromRGB(28, 34, 50)
		row.BorderSizePixel = 0
		row.Parent = contentScroll
		addCorner(row, 12)
		addStroke(row, Color3.fromRGB(70, 92, 130), 1.5, 0.35)

		local title = Instance.new("TextLabel")
		title.Position = UDim2.fromOffset(16, 10)
		title.Size = UDim2.new(0.65, 0, 0, 24)
		title.BackgroundTransparency = 1
		title.Font = Enum.Font.GothamBlack
		title.TextSize = 16
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.TextColor3 = Color3.fromRGB(245, 248, 255)
		title.Text = string.format("%s  (Lv.%d / %d)", cfg.name, currentLvl, cfg.maxLevel)
		title.Parent = row

		local desc = Instance.new("TextLabel")
		desc.Position = UDim2.fromOffset(16, 38)
		desc.Size = UDim2.new(0.66, 0, 0, 34)
		desc.BackgroundTransparency = 1
		desc.Font = Enum.Font.GothamMedium
		desc.TextSize = 13
		desc.TextXAlignment = Enum.TextXAlignment.Left
		desc.TextWrapped = true
		desc.TextColor3 = Color3.fromRGB(190, 205, 225)
		desc.Text = cfg.description
		desc.Parent = row

		local buyBtn = Instance.new("TextButton")
		buyBtn.AnchorPoint = Vector2.new(1, 0.5)
		buyBtn.Position = UDim2.new(1, -14, 0.5, 0)
		buyBtn.Size = UDim2.fromOffset(155, 44)
		buyBtn.BackgroundColor3 = if isMax
			then Color3.fromRGB(55, 62, 78)
			elseif profile.gold >= cost then Color3.fromRGB(48, 185, 98)
			else Color3.fromRGB(90, 62, 62)
		buyBtn.Font = Enum.Font.GothamBlack
		buyBtn.TextSize = 14
		buyBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
		buyBtn.Text = if isMax then "MAXED" else ("Upgrade (" .. tostring(cost) .. " G)")
		buyBtn.AutoButtonColor = not isMax
		buyBtn.Parent = row
		addCorner(buyBtn, 10)

		buyBtn.Activated:Connect(function()
			if isMax then
				return
			end
			local ok, res = invokeServerAction("BuyTalent", { talentId = talentId })
			if ok and typeof(res) == "table" then
				if res.success or res.ok then
					setStatus("Upgraded " .. cfg.name .. "!")
				elseif typeof(res.message) == "string" then
					setStatus(res.message)
				end
				renderActiveTab()
			end
		end)
	end
end

-- TAB 2: EQUIPMENT CRATES (with exact drop-rate percentages for Roblox compliance)
local function renderCratesTab()
	if lastCrateMessage ~= "" then
		local banner = Instance.new("TextLabel")
		banner.LayoutOrder = 0
		banner.Size = UDim2.new(1, 0, 0, 36)
		banner.BackgroundColor3 = Color3.fromRGB(36, 46, 68)
		banner.Font = Enum.Font.GothamBlack
		banner.TextSize = 14
		banner.TextColor3 = Color3.fromRGB(255, 220, 85)
		banner.Text = lastCrateMessage
		banner.Parent = contentScroll
		addCorner(banner, 10)
	end

	local crateOrder = { "Standard", "Elite" }
	for idx, crateId in crateOrder do
		local crate = ShopConfig.Crates[crateId]
		if crate then
			local row = Instance.new("Frame")
			row.LayoutOrder = idx
			row.Size = UDim2.new(1, 0, 0, 118)
			row.BackgroundColor3 = Color3.fromRGB(28, 34, 50)
			row.BorderSizePixel = 0
			row.Parent = contentScroll
			addCorner(row, 12)
			addStroke(
				row,
				if crate.currency == "Gems" then Color3.fromRGB(175, 105, 255) else Color3.fromRGB(245, 195, 65),
				1.8,
				0.25
			)

			local title = Instance.new("TextLabel")
			title.Position = UDim2.fromOffset(16, 10)
			title.Size = UDim2.new(0.65, 0, 0, 24)
			title.BackgroundTransparency = 1
			title.Font = Enum.Font.GothamBlack
			title.TextSize = 17
			title.TextXAlignment = Enum.TextXAlignment.Left
			title.TextColor3 = Color3.fromRGB(250, 250, 255)
			title.Text = crate.name
			title.Parent = row

			local desc = Instance.new("TextLabel")
			desc.Position = UDim2.fromOffset(16, 36)
			desc.Size = UDim2.new(0.66, 0, 0, 24)
			desc.BackgroundTransparency = 1
			desc.Font = Enum.Font.GothamMedium
			desc.TextSize = 13
			desc.TextXAlignment = Enum.TextXAlignment.Left
			desc.TextColor3 = Color3.fromRGB(190, 205, 225)
			desc.Text = crate.description
			desc.Parent = row

			-- Build exact compliance drop-rate string from ShopConfig.Crates[id].rates
			local rateParts: { string } = {}
			for _, rate in crate.rates do
				table.insert(rateParts, string.format("%s: %d%%", rate.rarity, rate.chancePercent))
			end
			local oddsLabel = Instance.new("TextLabel")
			oddsLabel.Position = UDim2.fromOffset(16, 66)
			oddsLabel.Size = UDim2.new(0.68, 0, 0, 40)
			oddsLabel.BackgroundTransparency = 1
			oddsLabel.Font = Enum.Font.GothamBold
			oddsLabel.TextSize = 12
			oddsLabel.TextXAlignment = Enum.TextXAlignment.Left
			oddsLabel.TextWrapped = true
			oddsLabel.TextColor3 = Color3.fromRGB(140, 215, 255)
			oddsLabel.Text = "Drop Rates: " .. table.concat(rateParts, "  •  ")
			oddsLabel.Parent = row

			local canAfford = if crate.currency == "Gold"
				then profile.gold >= crate.cost
				else profile.gems >= crate.cost

			local openBtn = Instance.new("TextButton")
			openBtn.AnchorPoint = Vector2.new(1, 0.5)
			openBtn.Position = UDim2.new(1, -14, 0.5, 0)
			openBtn.Size = UDim2.fromOffset(165, 48)
			openBtn.BackgroundColor3 = if canAfford
				then (if crate.currency == "Gems" then Color3.fromRGB(150, 75, 235) else Color3.fromRGB(225, 160, 35))
				else Color3.fromRGB(80, 62, 68)
			openBtn.Font = Enum.Font.GothamBlack
			openBtn.TextSize = 14
			openBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
			openBtn.Text = string.format("Open (%d %s)", crate.cost, crate.currency)
			openBtn.AutoButtonColor = true
			openBtn.Parent = row
			addCorner(openBtn, 10)

			openBtn.Activated:Connect(function()
				local ok, res = invokeServerAction("OpenCrate", { crateId = crate.id })
				if ok and typeof(res) == "table" then
					if (res.success or res.ok) and typeof(res.item) == "table" then
						local item = res.item :: GearItem
						lastCrateMessage = string.format("Unboxed [%s] %s!", item.rarity, item.name)
						setStatus(lastCrateMessage)
					elseif typeof(res.message) == "string" then
						setStatus(res.message)
					end
					renderActiveTab()
				end
			end)
		end
	end
end

-- TAB 3: GEAR LOADOUT, INVENTORY & MERGE
local function renderGearTab()
	-- Equipped summary header
	local totalAtk = 0
	local totalHp = 0
	local totalSpd = 0
	local itemByUid: { [string]: GearItem } = {}
	for _, item in profile.inventory do
		itemByUid[item.uid] = item
	end

	local slotsOrder: { GearSlot } = { "Weapon", "Armor", "Boots", "Accessory" }
	local equippedParts: { string } = {}
	for _, slot in slotsOrder do
		local uid = profile.equipped[slot]
		local item = if uid then itemByUid[uid] else nil
		if item then
			totalAtk += item.atkBonus
			totalHp += item.hpBonus
			totalSpd += item.speedBonus
			table.insert(equippedParts, string.format("%s: [%s] %s", slot, item.rarity, item.name))
		else
			table.insert(equippedParts, slot .. ": Empty")
		end
	end

	local summaryFrame = Instance.new("Frame")
	summaryFrame.LayoutOrder = 0
	summaryFrame.Size = UDim2.new(1, 0, 0, 74)
	summaryFrame.BackgroundColor3 = Color3.fromRGB(26, 34, 52)
	summaryFrame.BorderSizePixel = 0
	summaryFrame.Parent = contentScroll
	addCorner(summaryFrame, 10)
	addStroke(summaryFrame, Color3.fromRGB(95, 165, 255), 1.5, 0.3)

	local summaryStats = Instance.new("TextLabel")
	summaryStats.Position = UDim2.fromOffset(14, 8)
	summaryStats.Size = UDim2.new(1, -28, 0, 22)
	summaryStats.BackgroundTransparency = 1
	summaryStats.Font = Enum.Font.GothamBlack
	summaryStats.TextSize = 14
	summaryStats.TextXAlignment = Enum.TextXAlignment.Left
	summaryStats.TextColor3 = Color3.fromRGB(115, 235, 165)
	summaryStats.Text = string.format(
		"Equipped Bonuses:  +%d ATK   •   +%d Max HP   •   +%.0f%% Move Speed",
		math.floor(totalAtk),
		math.floor(totalHp),
		totalSpd * 100
	)
	summaryStats.Parent = summaryFrame

	local summarySlots = Instance.new("TextLabel")
	summarySlots.Position = UDim2.fromOffset(14, 34)
	summarySlots.Size = UDim2.new(1, -28, 0, 34)
	summarySlots.BackgroundTransparency = 1
	summarySlots.Font = Enum.Font.GothamMedium
	summarySlots.TextSize = 12
	summarySlots.TextXAlignment = Enum.TextXAlignment.Left
	summarySlots.TextWrapped = true
	summarySlots.TextColor3 = Color3.fromRGB(205, 215, 235)
	summarySlots.Text = table.concat(equippedParts, "   |   ")
	summarySlots.Parent = summaryFrame

	-- Count duplicates for 3-to-1 rarity merging
	local dupCounts: { [string]: { count: number, templateId: string, rarity: GearRarity, name: string } } = {}
	for _, item in profile.inventory do
		local key = item.templateId .. "::" .. item.rarity
		local entry = dupCounts[key]
		if entry then
			entry.count += 1
		else
			dupCounts[key] = {
				count = 1,
				templateId = item.templateId,
				rarity = item.rarity,
				name = item.name,
			}
		end
	end

	local order = 1
	for _, group in dupCounts do
		local nextRarity = ShopConfig.getNextRarity(group.rarity)
		if nextRarity and group.count >= ShopConfig.MERGE_REQUIRED_COUNT then
			order += 1
			local mergeBtn = Instance.new("TextButton")
			mergeBtn.LayoutOrder = order
			mergeBtn.Size = UDim2.new(1, 0, 0, 42)
			mergeBtn.BackgroundColor3 = Color3.fromRGB(195, 110, 30)
			mergeBtn.Font = Enum.Font.GothamBlack
			mergeBtn.TextSize = 14
			mergeBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
			mergeBtn.Text = string.format(
				"★ MERGE %dx [%s] %s  →  [%s] ★",
				ShopConfig.MERGE_REQUIRED_COUNT,
				group.rarity,
				group.name,
				nextRarity
			)
			mergeBtn.AutoButtonColor = true
			mergeBtn.Parent = contentScroll
			addCorner(mergeBtn, 10)

			mergeBtn.Activated:Connect(function()
				local ok, res = invokeServerAction("MergeGear", {
					templateId = group.templateId,
					rarity = group.rarity,
				})
				if ok and typeof(res) == "table" then
					if res.success or res.ok then
						setStatus("Merged into [" .. nextRarity .. "] " .. group.name .. "!")
					elseif typeof(res.message) == "string" then
						setStatus(res.message)
					end
					renderActiveTab()
				end
			end)
		end
	end

	-- Inventory items
	if #profile.inventory == 0 then
		local emptyLbl = Instance.new("TextLabel")
		emptyLbl.LayoutOrder = order + 1
		emptyLbl.Size = UDim2.new(1, 0, 0, 48)
		emptyLbl.BackgroundTransparency = 1
		emptyLbl.Font = Enum.Font.GothamBold
		emptyLbl.TextSize = 14
		emptyLbl.TextColor3 = Color3.fromRGB(160, 175, 200)
		emptyLbl.Text = "No gear yet! Open Equipment Crates to collect & merge gear."
		emptyLbl.Parent = contentScroll
		return
	end

	for _, item in profile.inventory do
		order += 1
		local isEquipped = profile.equipped[item.slot] == item.uid
		local rarityColor = ShopConfig.RARITY_COLORS[item.rarity] or Color3.fromRGB(180, 190, 200)

		local row = Instance.new("Frame")
		row.LayoutOrder = order
		row.Size = UDim2.new(1, 0, 0, 64)
		row.BackgroundColor3 = Color3.fromRGB(28, 34, 48)
		row.BorderSizePixel = 0
		row.Parent = contentScroll
		addCorner(row, 10)
		addStroke(row, rarityColor, if isEquipped then 2.4 else 1.4, 0.15)

		local title = Instance.new("TextLabel")
		title.Position = UDim2.fromOffset(14, 8)
		title.Size = UDim2.new(0.68, 0, 0, 22)
		title.BackgroundTransparency = 1
		title.Font = Enum.Font.GothamBlack
		title.TextSize = 14
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.TextColor3 = rarityColor
		title.Text = string.format("[%s] %s  (%s)", item.rarity, item.name, item.slot)
		title.Parent = row

		local statLine = Instance.new("TextLabel")
		statLine.Position = UDim2.fromOffset(14, 34)
		statLine.Size = UDim2.new(0.68, 0, 0, 20)
		statLine.BackgroundTransparency = 1
		statLine.Font = Enum.Font.GothamMedium
		statLine.TextSize = 12
		statLine.TextXAlignment = Enum.TextXAlignment.Left
		statLine.TextColor3 = Color3.fromRGB(200, 212, 232)
		statLine.Text = string.format(
			"+%d ATK   •   +%d HP   •   +%.0f%% SPD",
			math.floor(item.atkBonus),
			math.floor(item.hpBonus),
			item.speedBonus * 100
		)
		statLine.Parent = row

		local equipBtn = Instance.new("TextButton")
		equipBtn.AnchorPoint = Vector2.new(1, 0.5)
		equipBtn.Position = UDim2.new(1, -12, 0.5, 0)
		equipBtn.Size = UDim2.fromOffset(125, 36)
		equipBtn.BackgroundColor3 = if isEquipped then Color3.fromRGB(58, 72, 96) else Color3.fromRGB(48, 165, 235)
		equipBtn.Font = Enum.Font.GothamBlack
		equipBtn.TextSize = 13
		equipBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
		equipBtn.Text = if isEquipped then "EQUIPPED" else "Equip"
		equipBtn.AutoButtonColor = not isEquipped
		equipBtn.Parent = row
		addCorner(equipBtn, 8)

		equipBtn.Activated:Connect(function()
			if isEquipped then
				return
			end
			local ok, res = invokeServerAction("EquipGear", { uid = item.uid })
			if ok and typeof(res) == "table" then
				if res.success or res.ok then
					setStatus("Equipped " .. item.name .. "!")
				elseif typeof(res.message) == "string" then
					setStatus(res.message)
				end
				renderActiveTab()
			end
		end)
	end
end

-- TAB 4: ROBUX STORE (Gamepasses + Server Boost + Gem Packs)
local function renderStoreTab()
	local order = 0

	local function addSectionHeader(text: string)
		order += 1
		local lbl = Instance.new("TextLabel")
		lbl.LayoutOrder = order
		lbl.Size = UDim2.new(1, 0, 0, 26)
		lbl.BackgroundTransparency = 1
		lbl.Font = Enum.Font.GothamBlack
		lbl.TextSize = 14
		lbl.TextXAlignment = Enum.TextXAlignment.Left
		lbl.TextColor3 = Color3.fromRGB(255, 215, 85)
		lbl.Text = text
		lbl.Parent = contentScroll
	end

	-- Permanent Gamepasses
	addSectionHeader("PERMANENT GAMEPASSES")
	local passOrder: { GamepassKey } = {
		"VipExtraChoice",
		"DoubleSpeed",
		"AutoMagnet",
		"DoubleGoldXp",
		"StarterSGrade",
	}
	for _, key in passOrder do
		local pass = ShopConfig.Gamepasses[key]
		order += 1
		local row = Instance.new("Frame")
		row.LayoutOrder = order
		row.Size = UDim2.new(1, 0, 0, 70)
		row.BackgroundColor3 = Color3.fromRGB(28, 34, 52)
		row.BorderSizePixel = 0
		row.Parent = contentScroll
		addCorner(row, 10)
		addStroke(row, Color3.fromRGB(95, 165, 255), 1.4, 0.35)

		local title = Instance.new("TextLabel")
		title.Position = UDim2.fromOffset(14, 8)
		title.Size = UDim2.new(0.68, 0, 0, 22)
		title.BackgroundTransparency = 1
		title.Font = Enum.Font.GothamBlack
		title.TextSize = 15
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.TextColor3 = Color3.fromRGB(245, 250, 255)
		title.Text = pass.name
		title.Parent = row

		local desc = Instance.new("TextLabel")
		desc.Position = UDim2.fromOffset(14, 34)
		desc.Size = UDim2.new(0.68, 0, 0, 28)
		desc.BackgroundTransparency = 1
		desc.Font = Enum.Font.GothamMedium
		desc.TextSize = 12
		desc.TextXAlignment = Enum.TextXAlignment.Left
		desc.TextWrapped = true
		desc.TextColor3 = Color3.fromRGB(190, 205, 225)
		desc.Text = pass.description
		desc.Parent = row

		local buyBtn = Instance.new("TextButton")
		buyBtn.AnchorPoint = Vector2.new(1, 0.5)
		buyBtn.Position = UDim2.new(1, -12, 0.5, 0)
		buyBtn.Size = UDim2.fromOffset(135, 40)
		buyBtn.BackgroundColor3 = Color3.fromRGB(48, 185, 98)
		buyBtn.Font = Enum.Font.GothamBlack
		buyBtn.TextSize = 14
		buyBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
		buyBtn.Text = tostring(pass.robuxPrice) .. " R$"
		buyBtn.AutoButtonColor = true
		buyBtn.Parent = row
		addCorner(buyBtn, 8)

		buyBtn.Activated:Connect(function()
			if pass.gamepassId <= 0 then
				setStatus("Set " .. pass.key .. " gamepassId in ShopConfig to enable Robux prompt.")
				return
			end
			pcall(function()
				MarketplaceService:PromptGamePassPurchase(LocalPlayer, pass.gamepassId)
			end)
		end)
	end

	-- Server Boost & Gem Packs (Developer Products)
	addSectionHeader("SERVER BOOSTS & GEM PACKS")
	local prodOrder: { DevProductKey } = {
		"ServerDoubleLuckGold",
		"GemPackSmall",
		"GemPackMedium",
		"GemPackMega",
	}
	for _, key in prodOrder do
		local prod = ShopConfig.DevProducts[key]
		order += 1
		local row = Instance.new("Frame")
		row.LayoutOrder = order
		row.Size = UDim2.new(1, 0, 0, 70)
		row.BackgroundColor3 = Color3.fromRGB(34, 28, 52)
		row.BorderSizePixel = 0
		row.Parent = contentScroll
		addCorner(row, 10)
		addStroke(row, Color3.fromRGB(185, 115, 255), 1.4, 0.35)

		local title = Instance.new("TextLabel")
		title.Position = UDim2.fromOffset(14, 8)
		title.Size = UDim2.new(0.68, 0, 0, 22)
		title.BackgroundTransparency = 1
		title.Font = Enum.Font.GothamBlack
		title.TextSize = 15
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.TextColor3 = Color3.fromRGB(245, 240, 255)
		title.Text = prod.name
		title.Parent = row

		local desc = Instance.new("TextLabel")
		desc.Position = UDim2.fromOffset(14, 34)
		desc.Size = UDim2.new(0.68, 0, 0, 28)
		desc.BackgroundTransparency = 1
		desc.Font = Enum.Font.GothamMedium
		desc.TextSize = 12
		desc.TextXAlignment = Enum.TextXAlignment.Left
		desc.TextWrapped = true
		desc.TextColor3 = Color3.fromRGB(205, 195, 225)
		desc.Text = prod.description
		desc.Parent = row

		local buyBtn = Instance.new("TextButton")
		buyBtn.AnchorPoint = Vector2.new(1, 0.5)
		buyBtn.Position = UDim2.new(1, -12, 0.5, 0)
		buyBtn.Size = UDim2.fromOffset(135, 40)
		buyBtn.BackgroundColor3 = Color3.fromRGB(150, 80, 235)
		buyBtn.Font = Enum.Font.GothamBlack
		buyBtn.TextSize = 14
		buyBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
		buyBtn.Text = tostring(prod.robuxPrice) .. " R$"
		buyBtn.AutoButtonColor = true
		buyBtn.Parent = row
		addCorner(buyBtn, 8)

		buyBtn.Activated:Connect(function()
			if prod.productId <= 0 then
				setStatus("Set " .. prod.key .. " productId in ShopConfig to enable Robux prompt.")
				return
			end
			pcall(function()
				MarketplaceService:PromptProductPurchase(LocalPlayer, prod.productId)
			end)
		end)
	end
end

renderActiveTab = function()
	clearChildrenGui(contentScroll)
	for name, btn in tabButtons do
		local isSelected = name == activeTab
		btn.BackgroundColor3 = if isSelected then Color3.fromRGB(55, 145, 245) else Color3.fromRGB(32, 38, 54)
		btn.TextColor3 = if isSelected then Color3.fromRGB(255, 255, 255) else Color3.fromRGB(185, 200, 225)
	end

	if activeTab == "Talents" then
		renderTalentsTab()
	elseif activeTab == "Crates" then
		renderCratesTab()
	elseif activeTab == "Gear" then
		renderGearTab()
	elseif activeTab == "Store" then
		renderStoreTab()
	end
end

-- Build Tab Buttons
for i, name in TAB_NAMES do
	local btn = Instance.new("TextButton")
	btn.Name = "Tab_" .. name
	btn.LayoutOrder = i
	btn.Size = UDim2.new(0.25, -8, 1, 0)
	btn.BackgroundColor3 = Color3.fromRGB(32, 38, 54)
	btn.Font = Enum.Font.GothamBlack
	btn.TextSize = 14
	btn.TextColor3 = Color3.fromRGB(220, 230, 250)
	btn.Text = name
	btn.AutoButtonColor = true
	btn.Parent = tabBar
	addCorner(btn, 10)

	btn.Activated:Connect(function()
		activeTab = name
		renderActiveTab()
	end)
	tabButtons[name] = btn
end

-- Toggle Hub Panel button
toggleHubBtn.Activated:Connect(function()
	hubPanel.Visible = not hubPanel.Visible
	toggleHubBtn.Text = if hubPanel.Visible then "Hide Lobby Hub" else "Open Lobby Hub"
end)

-- AFK Patrol Claim button
patrolBtn.Activated:Connect(function()
	local ok, res = invokeServerAction("ClaimPatrol", nil)
	if ok and typeof(res) == "table" then
		if res.success or res.ok then
			local goldAwarded = res.goldAwarded or res.gold or 0
			setStatus("Claimed +" .. tostring(goldAwarded) .. " AFK Patrol Gold!")
		elseif typeof(res.message) == "string" then
			setStatus(res.message)
		else
			setStatus("No AFK Patrol Gold ready yet (accrues after 1 min offline).")
		end
		renderActiveTab()
	end
end)

-- Enter Arena Run button
playBtn.Activated:Connect(function()
	setStatus("Entering City Block Arena...")
	local ok, res = invokeServerAction("StartRun", nil)
	if ok and typeof(res) == "table" and not (res.success or res.ok) and typeof(res.message) == "string" then
		setStatus(res.message)
	end
end)

-- Initial render
updateCurrencyBar()
renderActiveTab()

-- Connect remotes & fetch profile
task.spawn(function()
	local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 20)
	if not remotesFolder then
		return
	end

	local rf = remotesFolder:WaitForChild("RequestAction", 20)
	if rf and rf:IsA("RemoteFunction") then
		requestActionRemote = rf
		refreshProfile()
	end

	local runStateRemote = remotesFolder:WaitForChild("RunStateChanged", 20)
	if runStateRemote and runStateRemote:IsA("RemoteEvent") then
		runStateRemote.OnClientEvent:Connect(function(payload: RunStateChangedPayload)
			if typeof(payload) ~= "table" then
				return
			end
			if payload.state == "Lobby" then
				screenGui.Enabled = true
				setStatus("")
				task.spawn(refreshProfile)
			else
				screenGui.Enabled = false
			end
		end)
	end
end)
