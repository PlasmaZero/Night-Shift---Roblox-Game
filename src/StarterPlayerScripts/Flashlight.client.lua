--[[
	Flashlight (LocalScript -> StarterPlayerScripts)
	F (or the on-screen LIGHT button) toggles a handheld flashlight. The beam
	follows the first-person camera with a little lag/sway so it feels held,
	not bolted on. Battery drains while on, recharges while off, and a dying
	battery flickers.

	The beam you see is client-side (it can pitch with your camera); the
	toggle is mirrored to the server (Remotes/FlashlightToggle) so OTHER
	players see a light on your character too (FlashlightServer.server.lua).

	Battery is exposed on the LocalPlayer "Battery" attribute for the HUD.
]]

local ContextActionService = game:GetService("ContextActionService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FlashlightToggle = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("FlashlightToggle")
local player = Players.LocalPlayer
local camera = workspace.CurrentCamera

local MAX_BATTERY = 100
local DRAIN_PER_SEC = 4 -- ~25s of continuous light (halved by the 2x battery pass)
local RECHARGE_PER_SEC = 6
local LOW_BATTERY = 22 -- flicker threshold
local MIN_TO_TURN_ON = 6

local battery = MAX_BATTERY
local on = false

-- parts under the Camera are local-only: nobody else sees this rig
local lightPart = Instance.new("Part")
lightPart.Name = "FlashlightBeamOrigin"
lightPart.Size = Vector3.new(0.2, 0.2, 0.2)
lightPart.Anchored = true
lightPart.CanCollide = false
lightPart.CanQuery = false
lightPart.CanTouch = false
lightPart.Transparency = 1
lightPart.Parent = camera

local spot = Instance.new("SpotLight")
spot.Face = Enum.NormalId.Front
spot.Angle = 42
spot.Range = 48
spot.Brightness = 2.6
spot.Shadows = true
spot.Enabled = false
spot.Parent = lightPart

local click = Instance.new("Sound")
click.SoundId = "rbxasset://sounds/snap.mp3" -- built-in, no asset needed
click.Volume = 0.5
click.Parent = lightPart

local function setOn(value)
	if on == value then
		return
	end
	on = value
	click:Play()
	FlashlightToggle:FireServer(on)
end

local function onToggleAction(_, inputState)
	if inputState == Enum.UserInputState.Begin then
		if not on and battery > MIN_TO_TURN_ON then
			setOn(true)
		else
			setOn(false)
		end
	end
	return Enum.ContextActionResult.Pass
end

ContextActionService:BindAction("NightShiftFlashlight", onToggleAction, true, Enum.KeyCode.F)
ContextActionService:SetTitle("NightShiftFlashlight", "LIGHT")
ContextActionService:SetPosition("NightShiftFlashlight", UDim2.new(1, -170, 1, -210))

-- a respawn replaces the character (and its head light) — re-sync the server
player.CharacterAdded:Connect(function()
	task.wait(0.5)
	FlashlightToggle:FireServer(on)
end)

RunService.RenderStepped:Connect(function(dt)
	-- handheld sway: chase the camera instead of welding to it
	local target = camera.CFrame * CFrame.new(0.7, -0.6, 0) -- held low and to the right
	local alpha = 1 - 0.5 ^ (dt * 14)
	lightPart.CFrame = lightPart.CFrame:Lerp(target, alpha)

	if on then
		-- BatteryX2 is set by Monetization.server.lua for 2x-battery pass owners
		local drain = player:GetAttribute("BatteryX2") and DRAIN_PER_SEC / 2 or DRAIN_PER_SEC
		battery = math.max(0, battery - drain * dt)
		if battery <= 0 then
			setOn(false)
		end
	else
		battery = math.min(MAX_BATTERY, battery + RECHARGE_PER_SEC * dt)
	end

	local lit = on
	if on and battery < LOW_BATTERY then
		lit = math.random() > 0.18 -- dying-cell flicker
	end
	spot.Enabled = lit

	player:SetAttribute("Battery", math.floor(battery + 0.5))
end)
