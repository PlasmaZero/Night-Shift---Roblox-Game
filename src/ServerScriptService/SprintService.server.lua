--[[
	SprintService (Script -> ServerScriptService)
	Server-authoritative sprint + stamina. The client only *requests* sprinting
	(ReplicatedStorage/Remotes/SprintRequest); the server owns WalkSpeed and the
	stamina value, so speed exploits don't work through this path.

	SPEED TUNING (the core chase balance — see EntityAI.server.lua):
	  Walk   16          (Roblox default)
	  Sprint 24          (exactly +50%)
	  Entity 19..23      (always faster than a walking player,
	                      always slower than a sprinting one)
	So: walking players get caught, sprinting players escape — until the
	stamina bar runs dry.

	Stamina is replicated to the owning client via the "Stamina" / "Exhausted"
	attributes on the Player (HUD.client.lua renders the bar from them).
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SprintRequest = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("SprintRequest")

local WALK_SPEED = 16
local SPRINT_SPEED = 24 -- +50% of walk speed
local STAMINA_MAX = 100
local DRAIN_PER_SEC = 20 -- full bar = ~5s of sprinting
local REGEN_PER_SEC = 14 -- ~7s to refill (after the delay)
local REGEN_DELAY = 1.2 -- seconds after sprinting before regen starts
local EXHAUST_RECOVERY = 25 -- hit 0 and you must recover to 25 before sprinting again

local state = {} -- [player] = { stamina, wants, exhausted, lastDrain }

local function initPlayer(player)
	state[player] = { stamina = STAMINA_MAX, wants = false, exhausted = false, lastDrain = 0 }
	player:SetAttribute("Stamina", STAMINA_MAX)
	player:SetAttribute("Exhausted", false)
	player.CharacterAdded:Connect(function(char)
		local humanoid = char:WaitForChild("Humanoid")
		humanoid.WalkSpeed = WALK_SPEED
		local s = state[player]
		if s then
			s.stamina = STAMINA_MAX
			s.exhausted = false
		end
	end)
end

Players.PlayerAdded:Connect(initPlayer)
for _, player in Players:GetPlayers() do
	initPlayer(player)
end
Players.PlayerRemoving:Connect(function(player)
	state[player] = nil
end)

SprintRequest.OnServerEvent:Connect(function(player, wants)
	local s = state[player]
	if s and type(wants) == "boolean" then
		s.wants = wants
	end
end)

RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	for player, s in state do
		local char = player.Character
		local humanoid = char and char:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 then
			continue
		end

		local moving = humanoid.MoveDirection.Magnitude > 0.05
		local hidden = char:GetAttribute("Hidden") == true
		local sprinting = s.wants and moving and not hidden and not s.exhausted and s.stamina > 0

		if sprinting then
			humanoid.WalkSpeed = SPRINT_SPEED
			s.stamina = math.max(0, s.stamina - DRAIN_PER_SEC * dt)
			s.lastDrain = now
			if s.stamina <= 0 then
				s.exhausted = true
			end
		else
			humanoid.WalkSpeed = WALK_SPEED
			if now - s.lastDrain >= REGEN_DELAY then
				s.stamina = math.min(STAMINA_MAX, s.stamina + REGEN_PER_SEC * dt)
			end
			if s.exhausted and s.stamina >= EXHAUST_RECOVERY then
				s.exhausted = false
			end
		end

		-- replicate to the HUD only when the visible value actually changes
		local shown = math.floor(s.stamina + 0.5)
		if player:GetAttribute("Stamina") ~= shown then
			player:SetAttribute("Stamina", shown)
		end
		if player:GetAttribute("Exhausted") ~= s.exhausted then
			player:SetAttribute("Exhausted", s.exhausted)
		end
	end
end)
