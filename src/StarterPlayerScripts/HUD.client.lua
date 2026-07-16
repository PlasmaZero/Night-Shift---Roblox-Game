--[[
	HUD (LocalScript -> StarterPlayerScripts)
	Minimal night/task counter HUD.
	Requires ReplicatedStorage/Remotes/NightChanged (RemoteEvent).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local NightChanged = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("NightChanged")

local gui = Instance.new("ScreenGui")
gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")

local label = Instance.new("TextLabel")
label.Size = UDim2.fromScale(0.3, 0.06)
label.Position = UDim2.fromScale(0.35, 0.02)
label.BackgroundTransparency = 0.4
label.BackgroundColor3 = Color3.new(0, 0, 0)
label.TextColor3 = Color3.fromRGB(220, 60, 60)
label.TextScaled = true
label.Font = Enum.Font.Creepster -- horror font, built into Roblox
label.Text = "NIGHT SHIFT"
label.Parent = gui

NightChanged.OnClientEvent:Connect(function(night, tasksLeft)
	if night == -1 then
		label.Text = "YOU SURVIVED ALL 5 NIGHTS"
	else
		label.Text = ("NIGHT %d  —  TASKS LEFT: %d"):format(night, tasksLeft)
	end
end)
