--[[
	Jumpscare (LocalScript -> StarterPlayerScripts)
	Full-screen jumpscare when the entity kills you — works with zero assets
	(glowing eyes drawn in UI, red pulse, violent shake, "IT FOUND YOU").
	Optionally set SOUND_ID to a scream/sting you own to complete it.
	Requires ReplicatedStorage/Remotes/Jumpscare (RemoteEvent).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local JumpscareEvent = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Jumpscare")

local SOUND_ID = 0 -- optional: rbx asset id of a scream/sting

local function makeEye(parent, xScale)
	local eye = Instance.new("Frame")
	eye.AnchorPoint = Vector2.new(0.5, 0.5)
	eye.Position = UDim2.fromScale(xScale, 0.45)
	eye.Size = UDim2.fromScale(0.01, 0.01)
	eye.BackgroundColor3 = Color3.fromRGB(255, 235, 235)
	eye.BorderSizePixel = 0
	eye.ZIndex = 102
	eye.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = eye
	local ratio = Instance.new("UIAspectRatioConstraint")
	ratio.AspectRatio = 1.6 -- wide, unblinking
	ratio.Parent = eye
	local glow = Instance.new("UIStroke")
	glow.Color = Color3.fromRGB(255, 30, 30)
	glow.Thickness = 6
	glow.Transparency = 0.25
	glow.Parent = eye
	return eye
end

JumpscareEvent.OnClientEvent:Connect(function()
	local gui = Instance.new("ScreenGui")
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 100
	gui.Parent = Players.LocalPlayer.PlayerGui

	local black = Instance.new("Frame")
	black.Size = UDim2.fromScale(1, 1)
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BorderSizePixel = 0
	black.ZIndex = 100
	black.Parent = gui

	local redPulse = Instance.new("Frame")
	redPulse.Size = UDim2.fromScale(1, 1)
	redPulse.BackgroundColor3 = Color3.fromRGB(120, 0, 0)
	redPulse.BackgroundTransparency = 1
	redPulse.BorderSizePixel = 0
	redPulse.ZIndex = 101
	redPulse.Parent = gui

	local face = Instance.new("Frame") -- container so the shake moves both eyes
	face.Size = UDim2.fromScale(1, 1)
	face.BackgroundTransparency = 1
	face.ZIndex = 102
	face.Parent = gui
	local eyeL = makeEye(face, 0.42)
	local eyeR = makeEye(face, 0.58)

	if SOUND_ID ~= 0 then
		local sound = Instance.new("Sound")
		sound.SoundId = "rbxassetid://" .. SOUND_ID
		sound.Volume = 2
		sound.Parent = gui
		sound:Play()
	end

	-- lunge: eyes snap open and grow while everything shakes
	for i = 1, 14 do
		local grow = 0.01 + (i / 14) * 0.11
		eyeL.Size = UDim2.fromScale(grow, grow)
		eyeR.Size = UDim2.fromScale(grow, grow)
		face.Position = UDim2.fromScale(math.random(-35, 35) / 1000, math.random(-35, 35) / 1000)
		redPulse.BackgroundTransparency = 0.55 + 0.35 * math.sin(i * 1.7)
		task.wait(0.035)
	end

	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 0.1)
	text.Position = UDim2.fromScale(0, 0.62)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.Creepster
	text.TextScaled = true
	text.TextColor3 = Color3.fromRGB(220, 40, 40)
	text.Text = "IT FOUND YOU"
	text.ZIndex = 103
	text.Parent = gui

	for _ = 1, 10 do -- keep trembling while it sinks in
		face.Position = UDim2.fromScale(math.random(-15, 15) / 1000, math.random(-15, 15) / 1000)
		task.wait(0.06)
	end
	task.wait(0.6)
	for i = 1, 10 do -- fade to black, then out
		local fade = i / 10
		eyeL.BackgroundTransparency = fade
		eyeR.BackgroundTransparency = fade
		text.TextTransparency = fade
		redPulse.BackgroundTransparency = 0.55 + 0.45 * fade
		task.wait(0.05)
	end
	gui:Destroy()
end)
