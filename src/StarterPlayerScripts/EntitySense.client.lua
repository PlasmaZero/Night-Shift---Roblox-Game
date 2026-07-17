--[[
	EntitySense (LocalScript -> StarterPlayerScripts)
	Proximity dread, no assets required: the closer the entity gets, the more
	the screen desaturates, tints red, and "heartbeats" (a pulsing vignette
	built from gradient frames). You feel it before you see it.

	Optionally set HEARTBEAT_SOUND_ID to a looping heartbeat you own and the
	pulse gains audio that speeds up as it closes in.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Lighting = game:GetService("Lighting")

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
local entityRoot = nil
task.spawn(function()
	while true do
		local entity = workspace:WaitForChild("Entity")
		entityRoot = entity:WaitForChild("HumanoidRootPart")
		entity.AncestryChanged:Wait() -- rebuilt? loop and re-grab
		entityRoot = nil
	end
end)

local t = 0
RunService.RenderStepped:Connect(function(dt)
	local char = player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")

	local closeness = 0
	if entityRoot and hrp then
		local dist = (entityRoot.Position - hrp.Position).Magnitude
		closeness = math.clamp(1 - dist / SENSE_RANGE, 0, 1)
	end

	-- heartbeat rate ramps from a slow throb to hammering
	local rate = 0.9 + closeness * 2.4
	t += dt * rate * math.pi * 2
	local pulse = (math.sin(t) * 0.5 + 0.5) * closeness

	local vignetteAlpha = closeness * 0.45 + pulse * 0.3
	for _, frame in edges do
		frame.BackgroundTransparency = 1 - vignetteAlpha
	end

	cc.Saturation = -closeness * 0.4
	cc.Contrast = closeness * 0.12
	cc.TintColor = Color3.new(1, 1, 1):Lerp(Color3.fromRGB(255, 200, 200), closeness * 0.5 + pulse * 0.2)

	if heartbeat then
		heartbeat.Volume = closeness * 0.9
		heartbeat.PlaybackSpeed = 0.9 + closeness * 0.5
	end
end)
