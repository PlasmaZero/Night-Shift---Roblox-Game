--[[
	EntityAI (Script -> ServerScriptService)
	Freeze-when-observed hunter with pathfinding — drives the SENTINEL rig.
	States: Patrol -> Investigate -> Hunt -> Frozen -> Attack.

	The rig broadcasts its state visually: EntityAI recolors the Visor/Core
	parts and the head glow (and mirrors the state as an attribute on the
	Entity model for other scripts):
	  cyan  = patrolling      amber = investigating a noise
	  red   = HUNTING you     white = frozen (someone is looking at it)

	SPEED TUNING (matches SprintService.server.lua):
	  Player walk 16, player sprint 24 (+50%).
	  Entity speed by night: 19,20,21,22,23 — ALWAYS faster than a walking
	  player and ALWAYS slower than a sprinting one, so escapes cost stamina.
	  During the ESCAPE phase (all tasks done) it gains +1, capped at 23.5.

	Requires (all created by MapBuilder.server.lua):
	  workspace/Entity      - humanoid rig with Head + HumanoidRootPart
	  workspace/Waypoints   - folder of patrol point Parts (ordered loop)
	  workspace/EntitySpawn - reset location
	  ReplicatedStorage/Remotes/Jumpscare (RemoteEvent)

	Observation is checked fully server-side from character head direction,
	so it is exploit-proof. Exposes for the other scripts:
	  _G.EntityNoise(position) - lure the entity to a point (task completions call this)
	  _G.EntityReset()         - teleport back to spawn (GameManager, on night start)
]]

local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local JumpscareRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Jumpscare")

local entity = workspace:WaitForChild("Entity")
local humanoid = entity:WaitForChild("Humanoid")
local root = entity:WaitForChild("HumanoidRootPart")
local entitySpawn = workspace:WaitForChild("EntitySpawn")
local waypoints = workspace:WaitForChild("Waypoints"):GetChildren()
table.sort(waypoints, function(a, b) -- WP1, WP2, ... form the patrol loop
	return (tonumber(a.Name:match("%d+")) or 0) < (tonumber(b.Name:match("%d+")) or 0)
end)

local WALK_SPEED = 16 -- player walk (reference)
local SPRINT_SPEED = 24 -- player sprint (reference)
local BASE_DETECTION = 40
local DETECTION_PER_NIGHT = 10
local ATTACK_RANGE = 4.5
local OBSERVE_DISTANCE = 120
local FOV_DOT = 0.35 -- how directly a player must face the entity to freeze it
local NOISE_MEMORY = 12 -- seconds it investigates a noise

local frozen = false
local noisePos = nil
local noiseUntil = 0

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

-- ------------------------- state light broadcast ---------------------------
-- Recolors the SENTINEL's Visor/Core/head glow so players can read it at a
-- glance. Also mirrored as the "State" attribute (works with any rig; parts
-- that don't exist are simply skipped).

local STATE_COLORS = {
	patrol = Color3.fromRGB(90, 220, 255),
	investigate = Color3.fromRGB(255, 170, 50),
	hunt = Color3.fromRGB(255, 40, 30),
	frozen = Color3.fromRGB(240, 245, 255),
}

local visor = entity:FindFirstChild("Visor")
local core = entity:FindFirstChild("Core")
local head = entity:FindFirstChild("Head")
local headGlow = head and head:FindFirstChildOfClass("PointLight")
local currentState = nil

local function setEntityState(name)
	if currentState == name then
		return
	end
	currentState = name
	entity:SetAttribute("State", name)
	local color = STATE_COLORS[name]
	if color then
		if visor then
			visor.Color = color
		end
		if core then
			core.Color = color
		end
		if headGlow then
			headGlow.Color = color
		end
	end
end

local function gameState()
	return _G.GameState or { Night = 1, Phase = "TASKS" }
end

local function currentSpeed()
	local night = gameState().Night or 1
	local speed = math.clamp(18 + night, WALK_SPEED + 3, SPRINT_SPEED - 1) -- 19..23
	if gameState().Phase == "ESCAPE" then
		speed = math.min(speed + 1, SPRINT_SPEED - 0.5) -- finale pressure, still outrunnable
	end
	return speed
end

local function isObserved()
	for _, player in Players:GetPlayers() do
		local char = player.Character
		local head = char and char:FindFirstChild("Head")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if head and hum and hum.Health > 0 then
			local toEntity = root.Position - head.Position
			local dist = toEntity.Magnitude
			if dist < OBSERVE_DISTANCE and dist > 0.1 then
				local facing = head.CFrame.LookVector:Dot(toEntity.Unit)
				if facing > FOV_DOT then
					rayParams.FilterDescendantsInstances = { char, entity }
					local hit = workspace:Raycast(head.Position, toEntity, rayParams)
					if not hit then
						return true
					end
				end
			end
		end
	end
	return false
end

local function nearestTarget()
	local state = gameState()
	-- night scaling caps at 5 so OVERTIME (night 6+) keeps night-5 senses
	local best, bestDist = nil, BASE_DETECTION + DETECTION_PER_NIGHT * math.min(state.Night or 1, 5)
	for _, player in Players:GetPlayers() do
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		-- players inside lockers carry a Hidden attribute (HidingSpot script)
		if hrp and hum and hum.Health > 0 and not char:GetAttribute("Hidden") then
			local d = (hrp.Position - root.Position).Magnitude
			if d < bestDist then
				best, bestDist = player, d
			end
		end
	end
	return best, bestDist
end

-- Observation watcher: authoritative over WalkSpeed at 10 Hz, so the freeze
-- reacts instantly even while the brain loop is mid-path.
task.spawn(function()
	while true do
		task.wait(0.1)
		local wasFrozen = frozen
		frozen = isObserved()
		if frozen then
			humanoid.WalkSpeed = 0
			if not wasFrozen then
				humanoid:MoveTo(root.Position) -- cancel momentum the moment it's seen
				setEntityState("frozen") -- visor snaps white: your look IS holding it
			end
		else
			humanoid.WalkSpeed = currentSpeed()
		end
	end
end)

-- Walk toward one point; returns true if reached. Polls instead of blocking on
-- MoveToFinished so freezes/stuck states never stall the brain.
local function walkTo(pos, timeout)
	humanoid:MoveTo(pos)
	local t0 = os.clock()
	while os.clock() - t0 < (timeout or 4) do
		if frozen then
			return false
		end
		local flat = (root.Position - pos) * Vector3.new(1, 0, 1)
		if flat.Magnitude < 2.5 then
			return true
		end
		task.wait(0.1)
	end
	return false
end

-- Pathfind toward a target position, following at most maxSteps waypoints so
-- the brain re-evaluates (moving targets, new noises) frequently.
local function moveToward(targetPos, maxSteps)
	local path = PathfindingService:CreatePath({
		AgentRadius = 2.5,
		AgentHeight = 6,
		AgentCanJump = false,
	})
	local ok = pcall(function()
		path:ComputeAsync(root.Position, targetPos)
	end)
	if not ok or path.Status ~= Enum.PathStatus.Success then
		return false
	end
	local steps = 0
	for i, wp in path:GetWaypoints() do
		if i > 1 then -- waypoint 1 is the start position
			if frozen then
				return false
			end
			if not walkTo(wp.Position) then
				return false
			end
			steps += 1
			if maxSteps and steps >= maxSteps then
				return true
			end
		end
	end
	return true
end

local function relocateFarFromPlayers()
	local bestWp, bestScore = nil, -1
	for _, wp in waypoints do
		local minDist = math.huge
		for _, player in Players:GetPlayers() do
			local hrp = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if hrp then
				minDist = math.min(minDist, (hrp.Position - wp.Position).Magnitude)
			end
		end
		if minDist > bestScore and minDist ~= math.huge then
			bestScore, bestWp = minDist, wp
		end
	end
	if bestWp then
		entity:PivotTo(bestWp.CFrame + Vector3.new(0, 3, 0))
	end
end

local function tryAttack()
	local target, dist = nearestTarget()
	if target and dist <= ATTACK_RANGE then
		local char = target.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum and hum.Health > 0 then
			JumpscareRemote:FireClient(target)
			task.wait(0.5) -- let the jumpscare land before the kill
			hum.Health = 0
			task.wait(1)
			relocateFarFromPlayers() -- give the others breathing room, don't camp the corpse
			return true
		end
	end
	return false
end

-- Shared hooks for the other scripts
function _G.EntityNoise(position)
	if typeof(position) == "Vector3" then
		noisePos = position
		noiseUntil = os.clock() + NOISE_MEMORY
	end
end

function _G.EntityReset()
	entity:PivotTo(entitySpawn.CFrame + Vector3.new(0, 2, 0))
	noisePos = nil
	humanoid:MoveTo(root.Position)
end

-- Stuck guard: if it barely moves for a while (and isn't frozen), nudge it to
-- the nearest waypoint so a pathing failure never bricks the round.
task.spawn(function()
	local lastPos = root.Position
	while true do
		task.wait(4)
		if not frozen and (root.Position - lastPos).Magnitude < 1.5 then
			local nearest, nearestDist = nil, math.huge
			for _, wp in waypoints do
				local d = (wp.Position - root.Position).Magnitude
				if d < nearestDist then
					nearest, nearestDist = wp, d
				end
			end
			if nearest and nearestDist > 3 then
				entity:PivotTo(nearest.CFrame + Vector3.new(0, 3, 0))
			end
		end
		lastPos = root.Position
	end
end)

-- Main brain loop
task.spawn(function()
	local patrolIndex = math.random(math.max(1, #waypoints))
	while true do
		task.wait(0.15)

		if frozen then
			continue -- watcher already zeroed the speed
		end

		local target = nearestTarget()
		if target and target.Character and target.Character:FindFirstChild("HumanoidRootPart") then
			-- HUNT: chase in short path bursts so it tracks a moving player
			setEntityState("hunt")
			moveToward(target.Character.HumanoidRootPart.Position, 3)
			tryAttack()
		elseif noisePos and os.clock() < noiseUntil then
			-- INVESTIGATE: something made noise (a finished task terminal)
			setEntityState("investigate")
			if moveToward(noisePos, 6) and (root.Position - noisePos).Magnitude < 6 then
				noisePos = nil -- arrived, found nothing
			end
		else
			-- PATROL: walk the waypoint loop
			setEntityState("patrol")
			if #waypoints > 0 then
				patrolIndex = (patrolIndex % #waypoints) + 1
				moveToward(waypoints[patrolIndex].Position)
			end
		end
	end
end)
