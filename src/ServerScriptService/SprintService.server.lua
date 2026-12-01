local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Interaction = require(script.Parent.Interaction)
local Rules = require(ReplicatedStorage:WaitForChild("GameRules"))
local SprintRequest = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("SprintRequest")

local runners = {}
local DRAIN_PER_SECOND = 20
local RECHARGE_PER_SECOND = 14
local RECOVERY_DELAY = 1.2
local WINDED_THRESHOLD = 25

local function stateFor(player, character)
	local state = runners[player]
	if not state or state.character ~= character then
		state = { character = character, stamina = 100, lastDrain = -math.huge, lastRequest = -math.huge, wants = false, winded = false }
		runners[player] = state
		player:SetAttribute("Stamina", 100)
		player:SetAttribute("Exhausted", false)
	end
	return state
end

SprintRequest.OnServerEvent:Connect(function(player, wants)
	if type(wants) ~= "boolean" then
		return
	end
	local character = Interaction.LivingCharacter(player)
	if not character then
		return
	end
	local state = stateFor(player, character)
	if wants == state.wants then
		return
	end
	if wants then
		local now = os.clock()
		if now - state.lastRequest < 0.12 then
			return
		end
		state.lastRequest = now
	end
	state.wants = wants
end)

Players.PlayerRemoving:Connect(function(player)
	runners[player] = nil
end)

local lastTick = os.clock()
while true do
	local now = os.clock()
	local dt = now - lastTick
	lastTick = now
	for _, player in Players:GetPlayers() do
		local character, root, humanoid = Interaction.LivingCharacter(player)
		if not character then
			continue
		end
		local state = stateFor(player, character)
		local canSprint = state.wants and not character:GetAttribute("Hidden") and not state.winded
		local velocity = root.AssemblyLinearVelocity
		local moving = Vector3.new(velocity.X, 0, velocity.Z).Magnitude > 2.5
		if canSprint and moving then
			state.stamina = math.max(0, state.stamina - DRAIN_PER_SECOND * dt)
			state.lastDrain = now
			state.winded = state.stamina == 0
		elseif now - state.lastDrain >= RECOVERY_DELAY then
			state.stamina = math.min(100, state.stamina + RECHARGE_PER_SECOND * dt)
			if state.stamina >= WINDED_THRESHOLD then
				state.winded = false
			end
		end

		local speed = if canSprint and not state.winded then Rules.SprintSpeed else Rules.WalkSpeed
		if humanoid.WalkSpeed ~= speed then
			humanoid.WalkSpeed = speed
		end
		local sprinting = speed == Rules.SprintSpeed and moving
		if (character:GetAttribute("Sprinting") == true) ~= sprinting then
			character:SetAttribute("Sprinting", sprinting)
		end
		local visibleStamina = math.round(state.stamina)
		if player:GetAttribute("Stamina") ~= visibleStamina then
			player:SetAttribute("Stamina", visibleStamina)
		end
		if player:GetAttribute("Exhausted") ~= state.winded then
			player:SetAttribute("Exhausted", state.winded)
		end
	end
	task.wait(0.1)
end
