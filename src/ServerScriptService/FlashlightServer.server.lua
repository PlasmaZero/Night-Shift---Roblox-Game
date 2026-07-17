--[[
	FlashlightServer (Script -> ServerScriptService)
	Makes flashlights visible to OTHER players: when a client toggles their
	light (ReplicatedStorage/Remotes/FlashlightToggle), the server attaches a
	SpotLight to that character's head so everyone sees the beam.
	The first-person beam the owner sees is client-side (Flashlight.client.lua)
	so it can pitch up/down with the camera; this head light is the shared,
	rate-limited representation.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local FlashlightToggle = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("FlashlightToggle")

local MIN_TOGGLE_INTERVAL = 0.1 -- rate limit (seconds)
local lastToggle = {} -- [player] = os.clock()

FlashlightToggle.OnServerEvent:Connect(function(player, on)
	if type(on) ~= "boolean" then
		return
	end
	local now = os.clock()
	if lastToggle[player] and now - lastToggle[player] < MIN_TOGGLE_INTERVAL then
		return
	end
	lastToggle[player] = now

	local char = player.Character
	local head = char and char:FindFirstChild("Head")
	if not head then
		return
	end

	local light = head:FindFirstChild("SharedFlashlight")
	if not light then
		light = Instance.new("SpotLight")
		light.Name = "SharedFlashlight"
		light.Face = Enum.NormalId.Front
		light.Angle = 38
		light.Range = 38
		light.Brightness = 1.2
		light.Shadows = false
		light.Parent = head
	end
	light.Enabled = on
end)

game:GetService("Players").PlayerRemoving:Connect(function(player)
	lastToggle[player] = nil
end)
