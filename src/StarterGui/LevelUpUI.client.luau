--!strict

-- 3-Card (or 4-Card VIP) Level-Up Draft Modal + Evolution Highlights + Reroll Button.
-- Supports mouse/touch click and keyboard shortcuts (1-4) + Co-op auto-pick countdown.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local PassivesConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("PassivesConfig"))
local ShopConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("ShopConfig"))
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))
local WeaponsConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("WeaponsConfig"))

type UpgradeChoice = Types.UpgradeChoice
type LevelUpOfferPayload = Types.LevelUpOfferPayload
type RunStateChangedPayload = Types.RunStateChangedPayload
type WeaponId = Types.WeaponId
type PassiveId = Types.PassiveId

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

local existingGui = PlayerGui:FindFirstChild("MetroLevelUpUI")
if existingGui then
	existingGui:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "MetroLevelUpUI"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 30
screenGui.Enabled = false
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
	return s
end

-- Backdrop dim
local backdrop = Instance.new("Frame")
backdrop.Name = "Backdrop"
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = Color3.fromRGB(8, 10, 16)
backdrop.BackgroundTransparency = 0.38
backdrop.BorderSizePixel = 0
backdrop.Parent = screenGui

-- Modal container
local modal = Instance.new("Frame")
modal.Name = "Modal"
modal.AnchorPoint = Vector2.new(0.5, 0.5)
modal.Position = UDim2.fromScale(0.5, 0.5)
modal.Size = UDim2.new(0.92, 0, 0, 440)
modal.BackgroundColor3 = Color3.fromRGB(18, 22, 34)
modal.BackgroundTransparency = 0.05
modal.BorderSizePixel = 0
modal.Parent = backdrop
addCorner(modal, 18)
addStroke(modal, Color3.fromRGB(80, 175, 255), 2, 0.25)

local maxConstraint = Instance.new("UISizeConstraint")
maxConstraint.MaxSize = Vector2.new(860, 460)
maxConstraint.Parent = modal

local headerTitle = Instance.new("TextLabel")
headerTitle.Position = UDim2.fromOffset(0, 14)
headerTitle.Size = UDim2.new(1, 0, 0, 36)
headerTitle.BackgroundTransparency = 1
headerTitle.Font = Enum.Font.GothamBlack
headerTitle.TextSize = 28
headerTitle.TextColor3 = Color3.fromRGB(255, 220, 75)
headerTitle.Text = "LEVEL UP! CHOOSE AN UPGRADE"
headerTitle.Parent = modal

local countdownLabel = Instance.new("TextLabel")
countdownLabel.Position = UDim2.fromOffset(0, 50)
countdownLabel.Size = UDim2.new(1, 0, 0, 20)
countdownLabel.BackgroundTransparency = 1
countdownLabel.Font = Enum.Font.GothamBold
countdownLabel.TextSize = 13
countdownLabel.TextColor3 = Color3.fromRGB(165, 205, 255)
countdownLabel.Text = "Select 1 card (or press 1-4)"
countdownLabel.Parent = modal

-- Cards horizontal row
local cardsRow = Instance.new("Frame")
cardsRow.Name = "CardsRow"
cardsRow.AnchorPoint = Vector2.new(0.5, 0)
cardsRow.Position = UDim2.new(0.5, 0, 0, 78)
cardsRow.Size = UDim2.new(1, -36, 0, 286)
cardsRow.BackgroundTransparency = 1
cardsRow.Parent = modal

local rowLayout = Instance.new("UIListLayout")
rowLayout.FillDirection = Enum.FillDirection.Horizontal
rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
rowLayout.Padding = UDim.new(0, 14)
rowLayout.Parent = cardsRow

-- Bottom bar (Reroll button + status)
local rerollBtn = Instance.new("TextButton")
rerollBtn.Name = "RerollBtn"
rerollBtn.AnchorPoint = Vector2.new(0.5, 1)
rerollBtn.Position = UDim2.new(0.5, 0, 1, -16)
rerollBtn.Size = UDim2.fromOffset(250, 44)
rerollBtn.BackgroundColor3 = Color3.fromRGB(230, 155, 35)
rerollBtn.Font = Enum.Font.GothamBlack
rerollBtn.TextSize = 15
rerollBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
rerollBtn.Text = "REROLL CARDS (" .. tostring(ShopConfig.DevProducts.RerollCards.robuxPrice) .. " R$)"
rerollBtn.AutoButtonColor = true
rerollBtn.Parent = modal
addCorner(rerollBtn, 10)
addStroke(rerollBtn, Color3.fromRGB(255, 230, 135), 1.5, 0.2)

local noticeLabel = Instance.new("TextLabel")
noticeLabel.AnchorPoint = Vector2.new(0.5, 1)
noticeLabel.Position = UDim2.new(0.5, 0, 1, -64)
noticeLabel.Size = UDim2.new(1, -40, 0, 18)
noticeLabel.BackgroundTransparency = 1
noticeLabel.Font = Enum.Font.GothamBold
noticeLabel.TextSize = 12
noticeLabel.TextColor3 = Color3.fromRGB(255, 185, 110)
noticeLabel.Text = ""
noticeLabel.Parent = modal

-- State
local pickUpgradeRemote: RemoteEvent? = nil
local currentChoices: { UpgradeChoice } = {}
local currentExpiresAt: number? = nil
local selectionLocked = false

local function resolveAccentColor(choice: UpgradeChoice): Color3
	if choice.isEvolution or choice.kind == "Evolution" then
		local w = WeaponsConfig.Weapons[choice.id :: WeaponId]
		if w then
			return w.evolvedColor
		end
		return Color3.fromRGB(255, 195, 50)
	end
	if choice.kind == "Weapon" then
		local w = WeaponsConfig.Weapons[choice.id :: WeaponId]
		if w then
			return w.color
		end
	elseif choice.kind == "Passive" then
		local p = PassivesConfig.Passives[choice.id :: PassiveId]
		if p then
			return p.color
		end
	end
	return Color3.fromRGB(120, 225, 155)
end

local function closeModal()
	screenGui.Enabled = false
	currentChoices = {}
	currentExpiresAt = nil
	selectionLocked = false
	noticeLabel.Text = ""
end

local function selectChoice(index: number)
	if selectionLocked or not screenGui.Enabled then
		return
	end
	if index < 1 or index > #currentChoices then
		return
	end
	selectionLocked = true
	if pickUpgradeRemote then
		pickUpgradeRemote:FireServer({ choiceIndex = index })
	end
	closeModal()
end

local function clearCards()
	for _, child in cardsRow:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function buildCard(choice: UpgradeChoice, index: number, totalCards: number)
	local accent = resolveAccentColor(choice)
	local isEvo = choice.isEvolution or choice.kind == "Evolution"

	local card = Instance.new("TextButton")
	card.Name = "Card_" .. tostring(index)
	card.Size = UDim2.new(1 / math.max(totalCards, 1), -12, 1, 0)
	card.BackgroundColor3 = if isEvo then Color3.fromRGB(48, 32, 16) else Color3.fromRGB(26, 32, 48)
	card.BorderSizePixel = 0
	card.Text = ""
	card.AutoButtonColor = true
	card.Parent = cardsRow
	addCorner(card, 14)
	addStroke(card, if isEvo then Color3.fromRGB(255, 205, 55) else accent, if isEvo then 2.8 else 1.8, 0.1)

	-- Top ribbon badge
	local ribbon = Instance.new("TextLabel")
	ribbon.AnchorPoint = Vector2.new(0.5, 0)
	ribbon.Position = UDim2.new(0.5, 0, 0, 10)
	ribbon.Size = UDim2.new(0.84, 0, 0, 24)
	ribbon.BackgroundColor3 = if isEvo
		then Color3.fromRGB(235, 155, 25)
		elseif choice.isNew then Color3.fromRGB(45, 185, 95)
		else Color3.fromRGB(50, 120, 220)
	ribbon.Font = Enum.Font.GothamBlack
	ribbon.TextSize = 12
	ribbon.TextColor3 = Color3.fromRGB(255, 255, 255)
	ribbon.Text = if isEvo
		then "★ EVOLUTION ★"
		elseif choice.isNew then ("NEW " .. string.upper(choice.kind))
		else (string.upper(choice.kind) .. " UPGRADE")
	ribbon.Parent = card
	addCorner(ribbon, 6)

	-- Colored emblem square
	local emblem = Instance.new("Frame")
	emblem.AnchorPoint = Vector2.new(0.5, 0)
	emblem.Position = UDim2.new(0.5, 0, 0, 44)
	emblem.Size = UDim2.fromOffset(62, 62)
	emblem.BackgroundColor3 = accent
	emblem.BorderSizePixel = 0
	emblem.Parent = card
	addCorner(emblem, 14)

	local emblemText = Instance.new("TextLabel")
	emblemText.Size = UDim2.fromScale(1, 1)
	emblemText.BackgroundTransparency = 1
	emblemText.Font = Enum.Font.GothamBlack
	emblemText.TextSize = 20
	emblemText.TextColor3 = Color3.fromRGB(16, 20, 28)
	emblemText.Text = string.upper(string.sub(choice.title, 1, 3))
	emblemText.Parent = emblem

	-- Title
	local titleLabel = Instance.new("TextLabel")
	titleLabel.Position = UDim2.fromOffset(10, 114)
	titleLabel.Size = UDim2.new(1, -20, 0, 28)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = Enum.Font.GothamBlack
	titleLabel.TextSize = 16
	titleLabel.TextColor3 = if isEvo then Color3.fromRGB(255, 230, 110) else Color3.fromRGB(245, 248, 255)
	titleLabel.TextScaled = true
	titleLabel.Text = choice.title
	titleLabel.Parent = card

	-- Level badge
	local lvlLabel = Instance.new("TextLabel")
	lvlLabel.Position = UDim2.fromOffset(10, 144)
	lvlLabel.Size = UDim2.new(1, -20, 0, 20)
	lvlLabel.BackgroundTransparency = 1
	lvlLabel.Font = Enum.Font.GothamBold
	lvlLabel.TextSize = 13
	lvlLabel.TextColor3 = Color3.fromRGB(120, 220, 255)
	if isEvo then
		lvlLabel.Text = "Lv.5  →  EVOLVED"
		lvlLabel.TextColor3 = Color3.fromRGB(255, 215, 70)
	elseif choice.isNew then
		lvlLabel.Text = "Unlock Lv.1"
	else
		lvlLabel.Text = string.format("Lv.%d  →  Lv.%d", choice.currentLevel, choice.nextLevel)
	end
	lvlLabel.Parent = card

	-- Description
	local descLabel = Instance.new("TextLabel")
	descLabel.Position = UDim2.fromOffset(12, 168)
	descLabel.Size = UDim2.new(1, -24, 0, 72)
	descLabel.BackgroundTransparency = 1
	descLabel.Font = Enum.Font.GothamMedium
	descLabel.TextSize = 12
	descLabel.TextColor3 = Color3.fromRGB(205, 215, 235)
	descLabel.TextWrapped = true
	descLabel.TextYAlignment = Enum.TextYAlignment.Top
	descLabel.Text = choice.description
	descLabel.Parent = card

	-- Paired evolution hint + hotkey footer
	local footerLabel = Instance.new("TextLabel")
	footerLabel.AnchorPoint = Vector2.new(0.5, 1)
	footerLabel.Position = UDim2.new(0.5, 0, 1, -10)
	footerLabel.Size = UDim2.new(1, -20, 0, 24)
	footerLabel.BackgroundTransparency = 1
	footerLabel.Font = Enum.Font.GothamBold
	footerLabel.TextSize = 11
	footerLabel.TextColor3 = Color3.fromRGB(160, 185, 215)
	if choice.pairedWith and choice.pairedWith ~= "" then
		footerLabel.Text = "Evo Pair: " .. choice.pairedWith .. "  [" .. tostring(index) .. "]"
	else
		footerLabel.Text = "Click or Press [" .. tostring(index) .. "]"
	end
	footerLabel.Parent = card

	card.Activated:Connect(function()
		selectChoice(index)
	end)
end

local function showOffer(payload: LevelUpOfferPayload)
	if not payload.choices or #payload.choices == 0 then
		closeModal()
		return
	end

	clearCards()
	currentChoices = payload.choices
	currentExpiresAt = payload.expiresAt
	selectionLocked = false
	noticeLabel.Text = ""

	local total = #currentChoices
	for i = 1, total do
		buildCard(currentChoices[i], i, total)
	end

	rerollBtn.Visible = payload.canReroll == true
	headerTitle.Text = if total >= 4
		then "VIP LEVEL UP! PICK 1 OF " .. tostring(total)
		else "LEVEL UP! PICK 1 OF " .. tostring(total)
	countdownLabel.Text = "Click a card or press keys 1-" .. tostring(total)
	screenGui.Enabled = true
end

-- Reroll button
rerollBtn.Activated:Connect(function()
	local prod = ShopConfig.DevProducts.RerollCards
	if prod.productId <= 0 then
		noticeLabel.Text = "Set RerollCards productId in ShopConfig to enable Robux rerolls."
		return
	end
	pcall(function()
		MarketplaceService:PromptProductPurchase(LocalPlayer, prod.productId)
	end)
end)

-- Keyboard shortcuts 1-4
local KEY_INDEX: { [Enum.KeyCode]: number } = {
	[Enum.KeyCode.One] = 1,
	[Enum.KeyCode.Two] = 2,
	[Enum.KeyCode.Three] = 3,
	[Enum.KeyCode.Four] = 4,
}

UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed or not screenGui.Enabled then
		return
	end
	local idx = KEY_INDEX[input.KeyCode]
	if idx then
		selectChoice(idx)
	end
end)

-- Co-op auto-pick countdown updater
RunService.RenderStepped:Connect(function()
	if not screenGui.Enabled or currentExpiresAt == nil then
		return
	end
	local remaining = currentExpiresAt - workspace:GetServerTimeNow()
	if remaining > 0 then
		countdownLabel.Text = string.format("Co-op Shield Active — Auto-pick in %.1fs", remaining)
	else
		countdownLabel.Text = "Auto-picking upgrade..."
	end
end)

-- Connect remotes
task.spawn(function()
	local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 20)
	if not remotesFolder then
		return
	end

	local pickRemote = remotesFolder:WaitForChild("PickUpgrade", 20)
	if pickRemote and pickRemote:IsA("RemoteEvent") then
		pickUpgradeRemote = pickRemote
	end

	local offerRemote = remotesFolder:WaitForChild("LevelUpOffer", 20)
	if offerRemote and offerRemote:IsA("RemoteEvent") then
		offerRemote.OnClientEvent:Connect(function(payload: LevelUpOfferPayload)
			if typeof(payload) == "table" then
				showOffer(payload)
			end
		end)
	end

	local runStateRemote = remotesFolder:WaitForChild("RunStateChanged", 20)
	if runStateRemote and runStateRemote:IsA("RemoteEvent") then
		runStateRemote.OnClientEvent:Connect(function(payload: RunStateChangedPayload)
			if typeof(payload) == "table" and (payload.state == "Lobby" or payload.state == "Defeat" or payload.state == "Victory") then
				closeModal()
			end
		end)
	end
end)
