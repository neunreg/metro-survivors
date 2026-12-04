--!strict

-- Locked angled top-down / isometric tracking camera for Metro Survivors.
-- Standard Roblox WASD / mobile thumbstick movement stays aligned to world axes
-- because the camera maintains a fixed yaw looking down at the player.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Types = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Types"))

type CombatVFXPayload = Types.CombatVFXPayload

local LocalPlayer = Players.LocalPlayer

-- Camera tuning
local DEFAULT_HEIGHT = 54
local MIN_HEIGHT = 38
local MAX_HEIGHT = 76
local ZOOM_STEP = 4
local PITCH_BACK_RATIO = 0.52 -- Z offset relative to Y height (~62.5 deg downward angle)
local FOLLOW_STIFFNESS = 10.5
local LOOK_AHEAD_FACTOR = 0.22
local MAX_LOOK_AHEAD = 8

local targetHeight = DEFAULT_HEIGHT
local currentHeight = DEFAULT_HEIGHT
local currentFocus: Vector3? = nil
local currentRoot: BasePart? = nil

-- Subtle screen shake state (triggered by nukes, bombs, boss slams)
local shakeIntensity = 0
local shakeDecay = 6.5

local function bindCharacter(character: Model?)
	if not character then
		currentRoot = nil
		return
	end
	local hrp = character:WaitForChild("HumanoidRootPart", 10)
	if hrp and hrp:IsA("BasePart") then
		currentRoot = hrp
		if currentFocus == nil then
			currentFocus = hrp.Position
		end
	end
end

if LocalPlayer.Character then
	task.spawn(bindCharacter, LocalPlayer.Character)
end

LocalPlayer.CharacterAdded:Connect(function(character: Model)
	bindCharacter(character)
end)

LocalPlayer.CharacterRemoving:Connect(function()
	currentRoot = nil
end)

-- Mouse wheel zoom within safe top-down bounds
UserInputService.InputChanged:Connect(function(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseWheel then
		targetHeight = math.clamp(targetHeight - input.Position.Z * ZOOM_STEP, MIN_HEIGHT, MAX_HEIGHT)
	end
end)

-- Listen to CombatVFX for heavy impact camera shake
task.spawn(function()
	local remotesFolder = ReplicatedStorage:WaitForChild("Remotes", 15)
	if not remotesFolder then
		return
	end
	local combatVfx = remotesFolder:WaitForChild("CombatVFX", 15)
	if not combatVfx or not combatVfx:IsA("UnreliableRemoteEvent") then
		return
	end

	local function handleShakeForPayload(payload: CombatVFXPayload)
		local kind = payload.kind
		if kind == "Bomb" or kind == "Nuke" or kind == "ReviveNuke" then
			shakeIntensity = math.max(shakeIntensity, 2.2)
		elseif kind == "BossDash" or kind == "BossCleave" or kind == "Supercell" then
			shakeIntensity = math.max(shakeIntensity, 0.85)
		elseif kind == "Evolution" then
			shakeIntensity = math.max(shakeIntensity, 1.1)
		end
	end

	combatVfx.OnClientEvent:Connect(function(data: any)
		if typeof(data) ~= "table" then
			return
		end
		if data.kind ~= nil then
			handleShakeForPayload(data :: CombatVFXPayload)
		else
			for i = 1, #data do
				local item = data[i]
				if typeof(item) == "table" and item.kind ~= nil then
					handleShakeForPayload(item :: CombatVFXPayload)
				end
			end
		end
	end)
end)

-- Bind to RenderStep after character movement so camera tracking is rock-solid
RunService:BindToRenderStep("MetroSurvivorsCamera", Enum.RenderPriority.Camera.Value + 1, function(dt: number)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end

	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable
	end

	local root = currentRoot
	if not root or not root.Parent then
		return
	end

	local rootPos = root.Position
	local vel = root.AssemblyLinearVelocity
	local flatVel = Vector3.new(vel.X, 0, vel.Z)
	local lookAhead = flatVel * LOOK_AHEAD_FACTOR
	if lookAhead.Magnitude > MAX_LOOK_AHEAD then
		lookAhead = lookAhead.Unit * MAX_LOOK_AHEAD
	end

	local desiredFocus = Vector3.new(rootPos.X + lookAhead.X, rootPos.Y + 1.5, rootPos.Z + lookAhead.Z)
	local alpha = 1 - math.exp(-FOLLOW_STIFFNESS * math.min(dt, 0.1))

	if currentFocus == nil then
		currentFocus = desiredFocus
	else
		currentFocus = (currentFocus :: Vector3):Lerp(desiredFocus, alpha)
	end

	currentHeight += (targetHeight - currentHeight) * alpha

	local focus = currentFocus :: Vector3
	local shakeOffset = Vector3.zero
	if shakeIntensity > 0.01 then
		shakeOffset = Vector3.new(
			(math.random() * 2 - 1) * shakeIntensity,
			(math.random() * 2 - 1) * shakeIntensity * 0.4,
			(math.random() * 2 - 1) * shakeIntensity
		)
		shakeIntensity = math.max(0, shakeIntensity - shakeDecay * dt)
	end

	local camOffset = Vector3.new(0, currentHeight, currentHeight * PITCH_BACK_RATIO)
	local camPos = focus + camOffset + shakeOffset
	camera.CFrame = CFrame.lookAt(camPos, focus + shakeOffset * 0.35, Vector3.yAxis)
end)
