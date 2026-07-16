--[[
	Flashlight (LocalScript -> StarterPlayerScripts)
	F toggles a flashlight attached to the camera. Battery drains while on
	and recharges while off; a dying battery flickers.
]]

local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local camera = workspace.CurrentCamera

local MAX_BATTERY = 100
local DRAIN_PER_SEC = 3
local RECHARGE_PER_SEC = 6

local battery = MAX_BATTERY
local on = false

local lightPart = Instance.new("Part")
lightPart.Anchored = true
lightPart.CanCollide = false
lightPart.Transparency = 1
lightPart.Parent = workspace

local spot = Instance.new("SpotLight")
spot.Angle = 40
spot.Range = 45
spot.Brightness = 2.5
spot.Enabled = false
spot.Parent = lightPart

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then return end
	if input.KeyCode == Enum.KeyCode.F then
		if battery > 5 then
			on = not on
		end
	end
end)

RunService.RenderStepped:Connect(function(dt)
	lightPart.CFrame = camera.CFrame
	if on then
		battery = math.max(0, battery - DRAIN_PER_SEC * dt)
		if battery <= 0 then on = false end
	else
		battery = math.min(MAX_BATTERY, battery + RECHARGE_PER_SEC * dt)
	end
	spot.Enabled = on
	-- dying battery flicker
	if on and battery < 20 then
		spot.Enabled = math.random() > 0.15
	end
end)
