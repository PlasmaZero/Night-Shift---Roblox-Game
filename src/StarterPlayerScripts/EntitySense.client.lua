--[[
	EntitySense (LocalScript -> StarterPlayerScripts)
	Proximity dread, no assets required: the closer the entity gets, the more
	the screen desaturates, tints red, and "heartbeats" (a pulsing vignette
	built from gradient frames). You feel it before you see it.

	Escalations on top of the base pulse:
	  - the vignette bleeds RED and hammers faster while the SENTINEL is in
	    HUNT state (read from the Entity model's "State" attribute)
	  - your suit HUD "drops out" in static blinks when it is very close
	  - the camera FOV compresses as it closes in — the walls lean on you
	  - Remotes/EntityAlert (fired by EntityAI at the moment of target lock)
	    plays a TARGET LOCK sting: red flash, FOV punch, deep tone

	Optionally set HEARTBEAT_SOUND_ID to a looping heartbeat you own and the
	pulse gains audio that speeds up as it closes in.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local GuiService = game:GetService("GuiService")

local AlertRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("EntityAlert")

local HEARTBEAT_SOUND_ID = 0 -- optional: rbx asset id of a looped heartbeat
local SENSE_RANGE = 70 -- studs at which the dread starts

local player = Players.LocalPlayer

-- vignette: four edge frames whose gradients fade toward screen center
local gui = Instance.new("ScreenGui")
gui.Name = "EntitySense"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 40
gui.Parent = player:WaitForChild("PlayerGui")

local edges = {}
local EDGE_DEFS = {
	{ Size = UDim2.fromScale(1, 0.3), Position = UDim2.fromScale(0, 0), Rotation = 90 }, -- top
	{ Size = UDim2.fromScale(1, 0.3), Position = UDim2.fromScale(0, 0.7), Rotation = -90 }, -- bottom
	{ Size = UDim2.fromScale(0.3, 1), Position = UDim2.fromScale(0, 0), Rotation = 0 }, -- left
	{ Size = UDim2.fromScale(0.3, 1), Position = UDim2.fromScale(0.7, 0), Rotation = 180 }, -- right
}
for _, def in EDGE_DEFS do
	local frame = Instance.new("Frame")
	frame.Size = def.Size
	frame.Position = def.Position
	frame.BackgroundColor3 = Color3.new(0, 0, 0)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Parent = gui
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = def.Rotation
	gradient.Transparency = NumberSequence.new({ -- solid at the edge, gone at center
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 1),
	})
	gradient.Parent = frame
	table.insert(edges, frame)
end

-- static dropout: one full-screen black blink when it's breathing down your neck
local static = Instance.new("Frame")
static.Size = UDim2.fromScale(1, 1)
static.BackgroundColor3 = Color3.new(0, 0, 0)
static.BackgroundTransparency = 1
static.BorderSizePixel = 0
static.ZIndex = 45
static.Parent = gui

-- TARGET LOCK banner (EntityAlert sting)
local lockLabel = Instance.new("TextLabel")
lockLabel.Size = UDim2.fromScale(1, 0.06)
lockLabel.Position = UDim2.fromScale(0, 0.3)
lockLabel.BackgroundTransparency = 1
lockLabel.Font = Enum.Font.Code
lockLabel.TextScaled = true
lockLabel.TextColor3 = Color3.fromRGB(255, 50, 40)
lockLabel.TextTransparency = 1
lockLabel.TextStrokeTransparency = 1
lockLabel.Text = "[ TARGET LOCK ]"
lockLabel.ZIndex = 46
lockLabel.Parent = gui

local alertSound = Instance.new("Sound")
alertSound.SoundId = "rbxasset://sounds/electronicpingshort.wav"
alertSound.PlaybackSpeed = 0.22 -- pitched way down: a deep machine tone
alertSound.Volume = 1.2
alertSound.Parent = gui

local cc = Instance.new("ColorCorrectionEffect")
cc.Name = "EntitySenseCC"
cc.Parent = Lighting

local heartbeat = nil
if HEARTBEAT_SOUND_ID ~= 0 then
	heartbeat = Instance.new("Sound")
	heartbeat.SoundId = "rbxassetid://" .. HEARTBEAT_SOUND_ID
	heartbeat.Looped = true
	heartbeat.Volume = 0
	heartbeat.Parent = gui
	heartbeat:Play()
end

-- grab the entity whenever it exists (it persists across nights)
local entityModel, entityRoot
local refreshAt = 0

local alertFlash = 0
AlertRemote.OnClientEvent:Connect(function()
	alertFlash = 1.45
	alertSound:Play()
end)

local t = 0
local dropoutUntil, nextDropout = 0, 0
local trackedCamera, baseFov, appliedOffset
RunService.RenderStepped:Connect(function(dt)
	local now = os.clock()
	if now >= refreshAt then
		entityModel = workspace:FindFirstChild("Entity")
		entityRoot = entityModel and entityModel:FindFirstChild("HumanoidRootPart")
		refreshAt = now + 0.2
	end
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local reduced = GuiService.ReducedMotionEnabled
	local state = entityModel and entityModel:GetAttribute("State")
	local inPlay = player:GetAttribute("RoundRole") == "Crew" and state and state ~= "idle"

	local closeness = 0
	if inPlay and entityRoot and entityRoot.Parent and hrp then
		local dist = (entityRoot.Position - hrp.Position).Magnitude
		closeness = math.clamp(1 - dist / SENSE_RANGE, 0, 1)
	end

	local hunting = state == "hunt" and closeness > 0

	-- heartbeat rate ramps from a slow throb to hammering; a hunt hammers harder
	local rate = 0.75 + closeness * 1.35 + (if hunting then 0.65 else 0)
	t += dt * rate * math.pi * 2
	local pulse = if reduced then 0 else (math.sin(t) * 0.5 + 0.5) * closeness

	alertFlash = if inPlay then math.max(0, alertFlash - dt) else 0
	local alertAlpha = math.min(alertFlash, 1)

	local vignetteAlpha = math.min(0.8, closeness * 0.35 + pulse * 0.19 + alertAlpha * (if reduced then 0.14 else 0.25))
	local edgeColor = hunting and Color3.fromRGB(70, 0, 0) or Color3.new(0, 0, 0)
	for _, frame in edges do
		frame.BackgroundTransparency = 1 - vignetteAlpha
		frame.BackgroundColor3 = edgeColor
	end

	-- suit HUD dropouts: random static blinks when it's nearly on top of you
	if not reduced and closeness > 0.72 and now >= nextDropout and math.random() < dt * 0.55 then
		dropoutUntil = now + 0.12
		nextDropout = now + 2.5
	end
	static.BackgroundTransparency = if not reduced and closeness > 0.72 and now < dropoutUntil then 0.68 else 1

	lockLabel.TextTransparency = 1 - alertAlpha
	lockLabel.TextStrokeTransparency = 1 - alertAlpha * 0.4

	cc.Saturation = -closeness * 0.4
	cc.Contrast = closeness * 0.12
	local tint = hunting and Color3.fromRGB(255, 170, 170) or Color3.fromRGB(255, 200, 200)
	cc.TintColor = Color3.new(1, 1, 1):Lerp(tint, closeness * 0.4 + pulse * 0.15 + alertAlpha * 0.22)

	-- the walls lean in: FOV compresses with proximity, punches on target lock
	local camera = workspace.CurrentCamera
	if camera then
		if trackedCamera ~= camera then
			if trackedCamera and appliedOffset then
				trackedCamera.FieldOfView = baseFov
			end
			trackedCamera, baseFov, appliedOffset = camera, camera.FieldOfView, nil
		end
		local offset = if reduced then 0 else closeness * 5 + alertAlpha * 3
		if offset > 0 then
			if not appliedOffset then
				baseFov = camera.FieldOfView
			end
			camera.FieldOfView = math.max(1, baseFov - offset)
			appliedOffset = offset
		elseif appliedOffset then
			camera.FieldOfView, appliedOffset = baseFov, nil
		end
	end

	if heartbeat then
		heartbeat.Volume = math.min(1, closeness * 0.9 + (hunting and 0.2 or 0))
		heartbeat.PlaybackSpeed = 0.9 + closeness * 0.5 + (hunting and 0.25 or 0)
	end
end)
