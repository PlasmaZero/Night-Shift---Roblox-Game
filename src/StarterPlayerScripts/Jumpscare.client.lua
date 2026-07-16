--[[
	Jumpscare (LocalScript -> StarterPlayerScripts)
	Full-screen jumpscare when the entity kills you.
	Replace SOUND_ID and IMAGE_ID with assets you own/find on the Creator Store.
	Requires ReplicatedStorage/Remotes/Jumpscare (RemoteEvent).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local JumpscareEvent = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Jumpscare")

local SOUND_ID = "rbxassetid://0" -- put a scream/sting sound id here
local IMAGE_ID = "rbxassetid://0" -- put your entity face image id here

JumpscareEvent.OnClientEvent:Connect(function()
	local gui = Instance.new("ScreenGui")
	gui.IgnoreGuiInset = true
	gui.Parent = Players.LocalPlayer.PlayerGui

	local img = Instance.new("ImageLabel")
	img.Size = UDim2.fromScale(1, 1)
	img.BackgroundColor3 = Color3.new(0, 0, 0)
	img.Image = IMAGE_ID
	img.Parent = gui

	local sound = Instance.new("Sound")
	sound.SoundId = SOUND_ID
	sound.Volume = 2
	sound.Parent = gui
	sound:Play()

	-- violent shake
	for _ = 1, 12 do
		img.Position = UDim2.fromScale(math.random(-30, 30) / 1000, math.random(-30, 30) / 1000)
		task.wait(0.04)
	end
	task.wait(1)
	gui:Destroy()
end)
