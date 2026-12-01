local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Interaction = require(script.Parent.Interaction)
local FlashlightToggle = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("FlashlightToggle")

local batteries = {}

local function setLight(player, state, enabled)
	state.on = enabled
	if enabled and not state.light then
		local head = state.character:FindFirstChild("Head")
		if not head then
			state.on = false
			return
		end
		local light = Instance.new("SpotLight")
		light.Name = "SharedFlashlight"
		light.Face = Enum.NormalId.Front
		light.Angle = 38
		light.Range = 38
		light.Brightness = 1.2
		light.Enabled = false
		light.Parent = head
		state.light = light
	end
	if state.light then
		state.light.Enabled = state.on
	end
	player:SetAttribute("FlashlightOn", state.on)
end

local function stateFor(player, character)
	local state = batteries[player]
	if not state or state.character ~= character then
		if state then
			setLight(player, state, false)
		end
		state = { character = character, battery = 100, on = false, lastToggle = -math.huge }
		batteries[player] = state
		player:SetAttribute("Battery", 100)
		player:SetAttribute("FlashlightOn", false)
	end
	return state
end

FlashlightToggle.OnServerEvent:Connect(function(player, enabled)
	if type(enabled) ~= "boolean" then
		return
	end
	local character = Interaction.LivingCharacter(player)
	if not character then
		return
	end
	local state = stateFor(player, character)
	if enabled == state.on then
		return
	end
	if enabled then
		local now = os.clock()
		if now - state.lastToggle < 0.18 or state.battery < 6 or character:GetAttribute("Hidden") then
			return
		end
		state.lastToggle = now
	end
	setLight(player, state, enabled)
end)

Players.PlayerRemoving:Connect(function(player)
	batteries[player] = nil
end)

local lastTick = os.clock()
while true do
	local now = os.clock()
	local dt = now - lastTick
	lastTick = now
	for _, player in Players:GetPlayers() do
		local character = Interaction.LivingCharacter(player)
		local state = batteries[player]
		if character then
			state = stateFor(player, character)
			if state.on and character:GetAttribute("Hidden") then
				setLight(player, state, false)
			end
			local drain = if player:GetAttribute("BatteryX2") then 2 else 4
			state.battery = math.clamp(state.battery + (if state.on then -drain else 6) * dt, 0, 100)
			if state.on and state.battery <= 0 then
				setLight(player, state, false)
			end
			local visibleBattery = math.round(state.battery)
			if player:GetAttribute("Battery") ~= visibleBattery then
				player:SetAttribute("Battery", visibleBattery)
			end
		elseif state and state.on then
			setLight(player, state, false)
		end
	end
	task.wait(0.1)
end
