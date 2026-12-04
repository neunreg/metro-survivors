--!strict

-- 10-Second Death Countdown + Revive & Screen Nuke (49 R$) Modal.
-- Opens on RunStateChanged == "Defeat", closes immediately if player revives or returns to Lobby.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ShopConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("ShopConfig"))
local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))
local WavesConfig = require(ReplicatedStorage:WaitForChild("Config"):WaitForChild("WavesConfig"))

type RunStateChangedPayload = Types.RunStateChangedPayload

local LocalPlayer = Players.LocalPlayer
local PlayerGui = LocalPlayer:WaitForChild("PlayerGui")

local existingGui = PlayerGui:FindFirstChild("MetroReviveModal")
if existingGui then
	existingGui:Destroy()
end

local screenGui = Instance.new("ScreenGui")
screenGui.Name = "MetroReviveModal"
screenGui.ResetOnSpawn = false
screenGui.IgnoreGuiInset = true
screenGui.DisplayOrder = 40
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
end

local backdrop = Instance.new("Frame")
backdrop.Size = UDim2.fromScale(1, 1)
backdrop.BackgroundColor3 = Color3.fromRGB(20, 6, 8)
backdrop.BackgroundTransparency = 0.35
backdrop.BorderSizePixel = 0
backdrop.Parent = screenGui

local card = Instance.new("Frame")
card.AnchorPoint = Vector2.new(0.5, 0.5)
card.Position = UDim2.fromScale(0.5, 0.5)
card.Size = UDim2.fromOffset(420, 340)
card.BackgroundColor3 = Color3.fromRGB(22, 18, 26)
card.BorderSizePixel = 0
card.Parent = backdrop
addCorner(card, 18)
addStroke(card, Color3.fromRGB(235, 65, 75), 2.5, 0.1)

local titleLabel = Instance.new("TextLabel")
titleLabel.Position = UDim2.fromOffset(0, 18)
titleLabel.Size = UDim2.new(1, 0, 0, 38)
titleLabel.BackgroundTransparency = 1
titleLabel.Font = Enum.Font.GothamBlack
titleLabel.TextSize = 30
titleLabel.TextColor3 = Color3.fromRGB(255, 85, 90)
titleLabel.Text = "YOU FELL IN BATTLE!"
titleLabel.Parent = card

local countdownLabel = Instance.new("TextLabel")
countdownLabel.Position = UDim2.fromOffset(0, 62)
countdownLabel.Size = UDim2.new(1, 0, 0, 56)
countdownLabel.BackgroundTransparency = 1
countdownLabel.Font = Enum.Font.GothamBlack
countdownLabel.TextSize = 48
countdownLabel.TextColor3 = Color3.fromRGB(255, 220, 75)
countdownLabel.Text = "10"
countdownLabel.Parent = card

-- Countdown progress bar
local barBg = Instance.new("Frame")
barBg.AnchorPoint = Vector2.new(0.5, 0)
barBg.Position = UDim2.new(0.5, 0, 0, 124)
barBg.Size = UDim2.new(0.84, 0, 0, 10)
barBg.BackgroundColor3 = Color3.fromRGB(45, 32, 42)
barBg.BorderSizePixel = 0
barBg.Parent = card
addCorner(barBg, 5)

local barFill = Instance.new("Frame")
barFill.Size = UDim2.fromScale(1, 1)
barFill.BackgroundColor3 = Color3.fromRGB(255, 195, 55)
barFill.BorderSizePixel = 0
barFill.Parent = barBg
addCorner(barFill, 5)

local summaryLabel = Instance.new("TextLabel")
summaryLabel.Position = UDim2.fromOffset(24, 146)
summaryLabel.Size = UDim2.new(1, -48, 0, 48)
summaryLabel.BackgroundTransparency = 1
summaryLabel.Font = Enum.Font.GothamBold
summaryLabel.TextSize = 14
summaryLabel.TextColor3 = Color3.fromRGB(220, 225, 240)
summaryLabel.TextWrapped = true
summaryLabel.Text = "Respawn at 100% HP and NUKE all nearby zombies!"
summaryLabel.Parent = card

local reviveBtn = Instance.new("TextButton")
reviveBtn.Name = "ReviveBtn"
reviveBtn.AnchorPoint = Vector2.new(0.5, 0)
reviveBtn.Position = UDim2.new(0.5, 0, 0, 206)
reviveBtn.Size = UDim2.new(0.84, 0, 0, 50)
reviveBtn.BackgroundColor3 = Color3.fromRGB(46, 195, 98)
reviveBtn.Font = Enum.Font.GothamBlack
reviveBtn.TextSize = 16
reviveBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
reviveBtn.Text = "REVIVE + SCREEN NUKE (" .. tostring(ShopConfig.DevProducts.ReviveNuke.robuxPrice) .. " R$)"
reviveBtn.AutoButtonColor = true
reviveBtn.Parent = card
addCorner(reviveBtn, 12)
addStroke(reviveBtn, Color3.fromRGB(160, 255, 185), 1.8, 0.2)

local giveUpBtn = Instance.new("TextButton")
giveUpBtn.Name = "GiveUpBtn"
giveUpBtn.AnchorPoint = Vector2.new(0.5, 0)
giveUpBtn.Position = UDim2.new(0.5, 0, 0, 268)
giveUpBtn.Size = UDim2.new(0.84, 0, 0, 38)
giveUpBtn.BackgroundColor3 = Color3.fromRGB(58, 44, 52)
giveUpBtn.Font = Enum.Font.GothamBold
giveUpBtn.TextSize = 14
giveUpBtn.TextColor3 = Color3.fromRGB(215, 200, 210)
giveUpBtn.Text = "Return to Safe-Zone Lobby"
giveUpBtn.AutoButtonColor = true
giveUpBtn.Parent = card
addCorner(giveUpBtn, 10)

local noticeLabel = Instance.new("TextLabel")
noticeLabel.AnchorPoint = Vector2.new(0.5, 1)
noticeLabel.Position = UDim2.new(0.5, 0, 1, -8)
noticeLabel.Size = UDim2.new(1, -24, 0, 18)
noticeLabel.BackgroundTransparency = 1
noticeLabel.Font = Enum.Font.GothamBold
noticeLabel.TextSize = 11
noticeLabel.TextColor3 = Color3.fromRGB(255, 200, 120)
noticeLabel.Text = ""
noticeLabel.Parent = card

-- State
local countdownEnd = 0
local countdownTotal = WavesConfig.REVIVE_COUNTDOWN_SECONDS

local function formatTime(seconds: number): string
	local clamped = math.max(0, math.floor(seconds))
	return string.format("%02d:%02d", math.floor(clamped / 60), clamped % 60)
end

local function openReviveModal(payload: RunStateChangedPayload)
	countdownTotal = WavesConfig.REVIVE_COUNTDOWN_SECONDS
	countdownEnd = os.clock() + countdownTotal
	noticeLabel.Text = ""
	reviveBtn.Visible = true

	if payload.stats then
		summaryLabel.Text = string.format(
			"Survived %s  •  Lv.%d  •  Kills: %d  •  Gold: +%d\nRevive at 100%% HP and wipe nearby zombies!",
			formatTime(payload.stats.elapsed),
			payload.stats.level,
			payload.stats.kills,
			payload.stats.goldEarned
		)
	else
		summaryLabel.Text = "Respawn at 100% HP and wipe all nearby zombies!"
	end

	screenGui.Enabled = true
end

local function closeReviveModal()
	screenGui.Enabled = false
	noticeLabel.Text = ""
end

reviveBtn.Activated:Connect(function()
	local prod = ShopConfig.DevProducts.ReviveNuke
	if prod.productId <= 0 then
		noticeLabel.Text = "Set ReviveNuke productId in ShopConfig to enable Robux revive."
		return
	end
	pcall(function()
		MarketplaceService:PromptProductPurchase(LocalPlayer, prod.productId)
	end)
end)

giveUpBtn.Activated:Connect(function()
	closeReviveModal()
end)

RunService.RenderStepped:Connect(function()
	if not screenGui.Enabled then
		return
	end
	local remaining = countdownEnd - os.clock()
	if remaining > 0 then
		countdownLabel.Text = tostring(math.ceil(remaining))
		barFill.Size = UDim2.fromScale(math.clamp(remaining / countdownTotal, 0, 1), 1)
	else
		countdownLabel.Text = "0"
		barFill.Size = UDim2.fromScale(0, 1)
		reviveBtn.Visible = false
		titleLabel.Text = "RUN ENDED"
	end
end)

-- Connect remote
task.spawn(function()
	local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 20)
	if not remotesFolder then
		return
	end
	local runStateRemote = remotesFolder:WaitForChild("RunStateChanged", 20)
	if runStateRemote and runStateRemote:IsA("RemoteEvent") then
		runStateRemote.OnClientEvent:Connect(function(payload: RunStateChangedPayload)
			if typeof(payload) ~= "table" then
				return
			end
			if payload.state == "Defeat" then
				titleLabel.Text = "YOU FELL IN BATTLE!"
				openReviveModal(payload)
			else
				closeReviveModal()
			end
		end)
	end
end)
