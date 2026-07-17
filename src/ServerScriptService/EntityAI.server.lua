--[[
	EntityAI (Script -> ServerScriptService)
	Freeze-when-observed hunter with pathfinding.
	States: Patrol -> Investigate -> Chase -> Frozen -> Attack.

	DETECTION (it chases what it SEES, not what merely exists nearby):
	  - Sight: player within range, inside its ~190° field of view, with a
	    clear line of sight from its head — then it chases.
	  - Hearing: a SPRINTING player within earshot counts as detected even
	    unseen. Walking stays quiet. Sprint carefully.
	  - Memory: while chasing it remembers your last seen position for a few
	    seconds and searches there after losing you.
	  - Hidden players (lockers) are never sight/hearing targets.

	SPEED TUNING (matches SprintService.server.lua):
	  Player walk 16, player sprint 24 (+50%).
	  Entity speed by night: 19,20,21,22,23 — ALWAYS faster than a walking
	  player and ALWAYS slower than a sprinting one, so escapes cost stamina.
	  During the ESCAPE phase (all tasks done) it gains +1, capped at 23.5.

	PATROL RELIABILITY: pathfinding uses a slim agent (the doors are 8 studs
	wide), falls back to a direct walk when a path can't be computed, and
	teleport-recovers after repeated failures — it never stands still.

	Requires (all created by MapBuilder.server.lua):
	  workspace/Entity      - humanoid rig with Head + HumanoidRootPart
	  workspace/Waypoints   - folder of patrol point Parts (ordered loop)
	  workspace/EntitySpawn - reset location
	  ReplicatedStorage/Remotes/Jumpscare (RemoteEvent)

	Observation (players freezing IT) is checked fully server-side from
	character head direction, so it is exploit-proof. Exposes:
	  _G.EntityNoise(position) - lure it to a point (task completions call this)
	  _G.EntityReset()         - teleport back to spawn (GameManager, night start)
]]

local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local JumpscareRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Jumpscare")

local entity = workspace:WaitForChild("Entity")
local humanoid = entity:WaitForChild("Humanoid")
local root = entity:WaitForChild("HumanoidRootPart")
local entityHead = entity:WaitForChild("Head")
local entitySpawn = workspace:WaitForChild("EntitySpawn")
local waypoints = workspace:WaitForChild("Waypoints"):GetChildren()
table.sort(waypoints, function(a, b) -- WP1, WP2, ... form the patrol loop
	return (tonumber(a.Name:match("%d+")) or 0) < (tonumber(b.Name:match("%d+")) or 0)
end)

local WALK_SPEED = 16 -- player walk (reference)
local SPRINT_SPEED = 24 -- player sprint (reference)
local BASE_SIGHT = 40
local SIGHT_PER_NIGHT = 10
local SIGHT_FOV_DOT = -0.15 -- ~190° vision cone (it has to roughly face you)
local HEARING_RANGE = 26 -- sprinting players are heard through walls this close
local CHASE_MEMORY = 6 -- seconds it searches your last seen position
local ATTACK_RANGE = 4.5
local OBSERVE_DISTANCE = 120
local FOV_DOT = 0.35 -- how directly a player must face the entity to freeze it
local NOISE_MEMORY = 12 -- seconds it investigates a noise
local MAX_PATH_FAILURES = 3 -- then it phases (teleports) to its goal's waypoint

local frozen = false
local noisePos = nil
local noiseUntil = 0
local lastKnownPos = nil
local chaseUntil = 0

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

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

-- can any player see the entity? (that freezes it)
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

-- can the ENTITY see (or hear) this character?
local function canDetect(char)
	local hrp = char:FindFirstChild("HumanoidRootPart")
	local hum = char:FindFirstChildOfClass("Humanoid")
	if not hrp or not hum or hum.Health <= 0 or char:GetAttribute("Hidden") then
		return false
	end
	local offset = hrp.Position - entityHead.Position
	local dist = offset.Magnitude

	-- hearing: sprinting feet echo through the facility
	if dist < HEARING_RANGE and hum.WalkSpeed > WALK_SPEED + 2 and hum.MoveDirection.Magnitude > 0.1 then
		return true
	end

	-- sight: range + field of view + unbroken line of sight
	local state = gameState()
	local sightRange = BASE_SIGHT + SIGHT_PER_NIGHT * (state.Night or 1)
	if dist > sightRange or dist < 0.1 then
		return false
	end
	if entityHead.CFrame.LookVector:Dot(offset.Unit) < SIGHT_FOV_DOT then
		return false -- directly behind it
	end
	rayParams.FilterDescendantsInstances = { char, entity }
	return workspace:Raycast(entityHead.Position, offset, rayParams) == nil
end

-- nearest character the entity can currently see/hear
local function findDetectedTarget()
	local best, bestDist = nil, math.huge
	for _, player in Players:GetPlayers() do
		local char = player.Character
		if char and canDetect(char) then
			local d = (char.HumanoidRootPart.Position - root.Position).Magnitude
			if d < bestDist then
				best, bestDist = char, d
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

--[[
	Pathfind toward a target position, following at most maxSteps waypoints so
	the brain re-evaluates (moving targets, new noises) frequently.
	If no path can be computed (navmesh hiccup, target in a tight spot), it
	falls back to walking straight at the goal — combined with the failure
	teleport below, it can never end up permanently parked.
]]
local function moveToward(targetPos, maxSteps)
	local path = PathfindingService:CreatePath({
		AgentRadius = 2,
		AgentHeight = 6,
		AgentCanJump = false,
	})
	local ok = pcall(function()
		path:ComputeAsync(root.Position, targetPos)
	end)
	if not ok or path.Status ~= Enum.PathStatus.Success then
		return walkTo(targetPos, 2) -- blind fallback: better to lurch than to stand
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
	for _, player in Players:GetPlayers() do
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hrp and hum and hum.Health > 0 and not char:GetAttribute("Hidden") then
			if (hrp.Position - root.Position).Magnitude <= ATTACK_RANGE then
				JumpscareRemote:FireClient(player)
				task.wait(0.5) -- let the jumpscare land before the kill
				hum.Health = 0
				lastKnownPos = nil
				chaseUntil = 0
				task.wait(1)
				relocateFarFromPlayers() -- give the others breathing room, don't camp the corpse
				return true
			end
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
	lastKnownPos = nil
	chaseUntil = 0
	humanoid:MoveTo(root.Position)
end

-- Main brain loop
task.spawn(function()
	local patrolIndex = math.random(math.max(1, #waypoints))
	local pathFailures = 0

	local function travel(pos, maxSteps)
		local before = root.Position
		local reached = moveToward(pos, maxSteps)
		-- count "didn't reach AND barely moved" as a failure; teleport-recover
		-- after a few so a navmesh dead spot can never park it permanently
		if not reached and not frozen and (root.Position - before).Magnitude < 2 then
			pathFailures += 1
			if pathFailures >= MAX_PATH_FAILURES then
				pathFailures = 0
				local nearest, nearestDist = nil, math.huge
				for _, wp in waypoints do
					local d = (wp.Position - pos).Magnitude
					if d < nearestDist then
						nearest, nearestDist = wp, d
					end
				end
				if nearest then
					entity:PivotTo(nearest.CFrame + Vector3.new(0, 3, 0)) -- it phases through
				end
			end
		else
			pathFailures = 0
		end
		return reached
	end

	while true do
		task.wait(0.15)

		if frozen then
			continue -- watcher already zeroed the speed
		end

		local seen = findDetectedTarget()
		if seen then
			-- CHASE: it sees (or hears) someone — run them down
			local hrp = seen:FindFirstChild("HumanoidRootPart")
			if hrp then
				lastKnownPos = hrp.Position
				chaseUntil = os.clock() + CHASE_MEMORY
				travel(hrp.Position, 3) -- short bursts so it tracks your movement
				tryAttack()
			end
		elseif lastKnownPos and os.clock() < chaseUntil then
			-- SEARCH: lost sight — check where you were last seen
			if travel(lastKnownPos, 4) and (root.Position - lastKnownPos).Magnitude < 5 then
				lastKnownPos = nil -- got there, you're gone
			end
		elseif noisePos and os.clock() < noiseUntil then
			-- INVESTIGATE: something made noise (a finished task station)
			if travel(noisePos, 6) and (root.Position - noisePos).Magnitude < 6 then
				noisePos = nil -- arrived, found nothing
			end
		else
			-- PATROL: walk the waypoint loop
			if #waypoints > 0 then
				patrolIndex = (patrolIndex % #waypoints) + 1
				travel(waypoints[patrolIndex].Position)
			end
		end
	end
end)
