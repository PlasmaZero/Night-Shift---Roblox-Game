--[[
	Jumpscare (LocalScript -> StarterPlayerScripts)
	Full-screen jumpscare when the SENTINEL kills you — works with zero
	assets: its visor bar snaps open in your face, red pulse, violent shake,
	"TARGET ACQUIRED". Optionally set SOUND_ID to a scream/sting you own.
	Requires ReplicatedStorage/Remotes/Jumpscare (RemoteEvent).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local GuiService = game:GetService("GuiService")
local JumpscareEvent = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Jumpscare")

local SOUND_ID = 0 -- optional: rbx asset id of a scream/sting
local activeGui

-- the SENTINEL's full-width visor, drawn as a glowing bar
local function makeVisor(parent)
	local visor = Instance.new("Frame")
	visor.AnchorPoint = Vector2.new(0.5, 0.5)
	visor.Position = UDim2.fromScale(0.5, 0.45)
	visor.Size = UDim2.fromScale(0.02, 0.004)
	visor.BackgroundColor3 = Color3.fromRGB(255, 235, 235)
	visor.BorderSizePixel = 0
	visor.ZIndex = 102
	visor.Parent = parent
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = visor
	local glow = Instance.new("UIStroke")
	glow.Color = Color3.fromRGB(255, 30, 30)
	glow.Thickness = 8
	glow.Transparency = 0.2
	glow.Parent = visor
	return visor
end

JumpscareEvent.OnClientEvent:Connect(function()
	if activeGui then
		activeGui:Destroy()
	end
	local reduced = GuiService.ReducedMotionEnabled
	local gui = Instance.new("ScreenGui")
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 100
	gui.Parent = Players.LocalPlayer.PlayerGui
	activeGui = gui

	local black = Instance.new("Frame")
	black.Size = UDim2.fromScale(1, 1)
	black.BackgroundColor3 = Color3.new(0, 0, 0)
	black.BorderSizePixel = 0
	black.ZIndex = 100
	black.Parent = gui

	local redPulse = Instance.new("Frame")
	redPulse.Size = UDim2.fromScale(1, 1)
	redPulse.BackgroundColor3 = Color3.fromRGB(120, 0, 0)
	redPulse.BackgroundTransparency = if reduced then 0.85 else 0.65
	redPulse.BorderSizePixel = 0
	redPulse.ZIndex = 101
	redPulse.Parent = gui

	local face = Instance.new("Frame") -- container so the shake moves the visor
	face.Size = UDim2.fromScale(1, 1)
	face.BackgroundTransparency = 1
	face.ZIndex = 102
	face.Parent = gui
	local visor = makeVisor(face)

	if SOUND_ID ~= 0 then
		local sound = Instance.new("Sound")
		sound.SoundId = "rbxassetid://" .. SOUND_ID
		sound.Volume = 2
		sound.Parent = gui
		sound:Play()
	end

	if reduced then
		visor.Size = UDim2.fromScale(0.6, 0.064)
	else
		for i = 1, 10 do
			if activeGui ~= gui then
				return
			end
			local t = i / 10
			visor.Size = UDim2.fromScale(0.02 + t * 0.58, 0.004 + t * 0.06)
			face.Position = UDim2.fromScale(math.random(-14, 14) / 1000, math.random(-14, 14) / 1000)
			task.wait(0.035)
		end
		face.Position = UDim2.fromScale(0, 0)
	end

	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 0.08)
	text.Position = UDim2.fromScale(0, 0.62)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.Code
	text.TextScaled = true
	text.TextColor3 = Color3.fromRGB(255, 50, 40)
	text.Text = "[ TARGET ACQUIRED ]"
	text.ZIndex = 103
	text.Parent = gui

	task.wait(0.75)
	local initialWash = redPulse.BackgroundTransparency
	for i = 1, 10 do
		if activeGui ~= gui then
			return
		end
		local fade = i / 10
		visor.BackgroundTransparency = fade
		text.TextTransparency = fade
		redPulse.BackgroundTransparency = initialWash + (1 - initialWash) * fade
		black.BackgroundTransparency = fade
		task.wait(0.05)
	end
	if activeGui == gui then
		activeGui = nil
	end
	gui:Destroy()
end)
