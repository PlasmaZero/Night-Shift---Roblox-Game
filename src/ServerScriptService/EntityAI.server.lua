--[[
	EntityAI (Script -> ServerScriptService)
	Freeze-when-observed hunter with vision, hearing, and pathfinding.
	States: Patrol -> Chase (on sight/sound) -> Search -> Investigate -> Frozen -> Attack.

	MOVEMENT: the rig is fully anchored and driven kinematically — a Heartbeat
	loop PivotTo's the model toward the current move target with smooth turning
	and a floating bob. (The old version relied on Humanoid:MoveTo physics,
	which silently does nothing on a legless custom rig — that is why the
	entity never moved.) PathfindingService still plans the routes.

	SENSES:
	  Sight   - raycast line of sight from its head, wide FOV in the direction
	            it's facing, ~55 studs (a little farther during blackouts).
	            SEES YOU -> CHASES YOU, and remembers where it last saw you.
	  Hearing - walking within ~10 studs or sprinting within ~22 gives you away
	            even behind it. Standing still (or hiding in a locker) is silent.
	  Noise   - _G.EntityNoise(position) lures it (task completions call this).

	SPEED TUNING (matches SprintService.server.lua):
	  Player walk 16, player sprint 24 (+50%).
	  Chase speed by night: 19,20,21,22,23 — ALWAYS faster than a walking
	  player and ALWAYS slower than a sprinting one, so escapes cost stamina.
	  Patrol is slower (x0.8). During ESCAPE it gains +1, capped at 23.5.

	Requires (all created by MapBuilder.server.lua):
	  workspace/Entity      - anchored rig with Head + HumanoidRootPart
	  workspace/Waypoints   - folder of patrol point Parts (ordered loop)
	  workspace/EntitySpawn - reset location
	  ReplicatedStorage/Remotes/Jumpscare (RemoteEvent)

	Observation is checked fully server-side from character head direction,
	so it is exploit-proof. Exposes for the other scripts:
	  _G.EntityNoise(position) - lure the entity to a point
	  _G.EntityReset()         - teleport back to spawn (GameManager, on night start)
]]

local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local JumpscareRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Jumpscare")

local entity = workspace:WaitForChild("Entity")
local root = entity:WaitForChild("HumanoidRootPart")
local head = entity:WaitForChild("Head")
local eyeGlow = head:WaitForChild("EyeGlow")
local entitySpawn = workspace:WaitForChild("EntitySpawn")
local waypoints = workspace:WaitForChild("Waypoints"):GetChildren()
table.sort(waypoints, function(a, b) -- WP1, WP2, ... form the patrol loop
	return (tonumber(a.Name:match("%d+")) or 0) < (tonumber(b.Name:match("%d+")) or 0)
end)

local WALK_SPEED = 16 -- player walk (reference)
local SPRINT_SPEED = 24 -- player sprint (reference)
local PATROL_FACTOR = 0.8 -- patrol speed as a fraction of chase speed
local SIGHT_RANGE = 55
local BLACKOUT_SIGHT_BONUS = 15 -- the dark is its element
local SIGHT_FOV_DOT = 0.1 -- ~84° half-angle: wide peripheral vision
local CLOSE_SENSE = 8 -- inside this it senses you all around, no FOV/hearing needed
local HEAR_WALK = 10 -- walking players are heard within this
local HEAR_SPRINT = 22 -- sprinting players are heard within this
local CHASE_MEMORY = 5 -- seconds it hunts your last seen position after losing you
local NOISE_MEMORY = 12 -- seconds it investigates a noise
local ATTACK_RANGE = 4.5
local OBSERVE_DISTANCE = 120
local FOV_DOT = 0.35 -- how directly a player must face the entity to freeze it
local TURN_SPEED = 7 -- radians/sec the rig can turn
local BOB = 0.25 -- floating bob amplitude (studs)
local BASE_Y = entitySpawn.Position.Y + 0.6 -- root rest height (MapBuilder spawns it here)

local frozen = false
local noisePos = nil
local noiseUntil = 0
local lastSeenPos = nil
local lastSeenUntil = 0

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

local function flatDistance(a, b)
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

-- ========================= KINEMATIC MOVEMENT DRIVER =======================
-- The brain only sets moveTarget/speedNow; this loop does all actual motion.

local moveTarget = nil -- Vector3 the rig glides toward (XZ; Y is ignored)
local speedNow = 0
local yaw = select(2, root.CFrame:ToOrientation())
local bobPhase = 0

RunService.Heartbeat:Connect(function(dt)
	if frozen then
		return -- observed: dead still, mid-stride
	end
	dt = math.min(dt, 1 / 20)

	local pos = root.Position
	local x, z = pos.X, pos.Z
	local goalYaw = yaw
	if moveTarget then
		local dx, dz = moveTarget.X - x, moveTarget.Z - z
		local dist = math.sqrt(dx * dx + dz * dz)
		if dist > 0.2 then
			goalYaw = math.atan2(-dx, -dz) -- heading whose LookVector points at the target
			local step = math.min(speedNow * dt, dist)
			x += dx / dist * step
			z += dz / dist * step
		end
	end
	-- shortest-arc turn toward the goal heading
	local diff = (goalYaw - yaw + math.pi) % (2 * math.pi) - math.pi
	yaw += math.clamp(diff, -TURN_SPEED * dt, TURN_SPEED * dt)
	bobPhase += dt * (1.6 + speedNow * 0.12)

	entity:PivotTo(CFrame.new(x, BASE_Y + math.sin(bobPhase) * BOB, z) * CFrame.Angles(0, yaw, 0))
end)

-- teleports keep the current heading so the rig never visibly snaps
local function teleportTo(position)
	moveTarget = nil
	entity:PivotTo(CFrame.new(position.X, BASE_Y, position.Z) * CFrame.Angles(0, yaw, 0))
end

-- ================================= SENSES ==================================

local function isObserved()
	for _, player in Players:GetPlayers() do
		local char = player.Character
		local playerHead = char and char:FindFirstChild("Head")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if playerHead and hum and hum.Health > 0 then
			local toEntity = root.Position - playerHead.Position
			local dist = toEntity.Magnitude
			if dist < OBSERVE_DISTANCE and dist > 0.1 then
				local facing = playerHead.CFrame.LookVector:Dot(toEntity.Unit)
				if facing > FOV_DOT then
					rayParams.FilterDescendantsInstances = { char, entity }
					local hit = workspace:Raycast(playerHead.Position, toEntity, rayParams)
					if not hit then
						return true
					end
				end
			end
		end
	end
	return false
end

-- true when the entity has a clear, in-FOV line of sight to this character
local function canSee(char, hrp)
	local offset = hrp.Position - head.Position
	local dist = offset.Magnitude
	local range = SIGHT_RANGE + (workspace:GetAttribute("Blackout") and BLACKOUT_SIGHT_BONUS or 0)
	if dist > range then
		return false
	end
	local flat = Vector3.new(offset.X, 0, offset.Z)
	if flat.Magnitude > CLOSE_SENSE then
		if root.CFrame.LookVector:Dot(flat.Unit) < SIGHT_FOV_DOT then
			return false -- behind it (unless you're practically touching it)
		end
	end
	rayParams.FilterDescendantsInstances = { entity, char }
	return workspace:Raycast(head.Position, offset, rayParams) == nil
end

-- nearest player it can currently SEE or HEAR (locker-hidden players never count)
local function findTarget()
	local best, bestHrp, bestDist = nil, nil, math.huge
	for _, player in Players:GetPlayers() do
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hrp and hum and hum.Health > 0 and char:GetAttribute("Hidden") ~= true then
			local dist = (hrp.Position - root.Position).Magnitude
			if dist < bestDist then
				local hearRange = hum.WalkSpeed > 20 and HEAR_SPRINT or HEAR_WALK
				local heard = dist < CLOSE_SENSE
					or (hum.MoveDirection.Magnitude > 0.05 and dist < hearRange)
				if heard or canSee(char, hrp) then
					best, bestHrp, bestDist = player, hrp, dist
				end
			end
		end
	end
	return best, bestHrp
end

local function setHunting(hunting)
	eyeGlow.Brightness = hunting and 2.4 or 0.8
	eyeGlow.Range = hunting and 18 or 14
end

-- Observation watcher at 10 Hz, so the freeze reacts instantly even while
-- the brain loop is mid-path.
task.spawn(function()
	while true do
		task.wait(0.1)
		frozen = isObserved()
	end
end)

-- ================================ NAVIGATION ===============================

-- Glide toward one point; returns true if reached. Polls so freezes and
-- stuck states never stall the brain.
local function walkTo(pos, timeout)
	moveTarget = pos
	local t0 = os.clock()
	while os.clock() - t0 < (timeout or 4) do
		if frozen then
			return false
		end
		if flatDistance(root.Position, pos) < 1.8 then
			return true
		end
		task.wait(0.05)
	end
	return false
end

-- Pathfind toward a target position, following at most maxSteps waypoints so
-- the brain re-evaluates (moving targets, new noises) frequently.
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
		-- no route (rare): drift straight at it if nothing solid is in the way,
		-- so a navmesh hiccup never leaves it standing still
		local filter = { entity }
		for _, player in Players:GetPlayers() do
			if player.Character then
				table.insert(filter, player.Character)
			end
		end
		rayParams.FilterDescendantsInstances = filter
		local flat = Vector3.new(targetPos.X - head.Position.X, 0, targetPos.Z - head.Position.Z)
		if flat.Magnitude > 0.5 and workspace:Raycast(head.Position, flat, rayParams) == nil then
			return walkTo(targetPos, 2)
		end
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

-- slow look-around after losing a trail: pans the heading a few times
-- (zero speed + a nearby move target = pure turning in the driver)
local function searchScan()
	local pos = root.Position
	speedNow = 0
	for _ = 1, 3 do
		if frozen or findTarget() then
			break -- brain takes it from here
		end
		local a = math.random() * 2 * math.pi
		moveTarget = pos + Vector3.new(math.sin(a) * 4, 0, math.cos(a) * 4)
		task.wait(0.7)
	end
	moveTarget = nil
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
		teleportTo(bestWp.Position)
	end
end

local function tryAttack()
	for _, player in Players:GetPlayers() do
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hrp and hum and hum.Health > 0 and char:GetAttribute("Hidden") ~= true then
			if (hrp.Position - root.Position).Magnitude <= ATTACK_RANGE then
				JumpscareRemote:FireClient(player)
				task.wait(0.5) -- let the jumpscare land before the kill
				hum.Health = 0
				lastSeenPos = nil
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
	noisePos = nil
	lastSeenPos = nil
	teleportTo(entitySpawn.Position)
end

-- Stuck guard: if it barely moves for a while when it's actually trying to
-- (not frozen, not scanning), nudge it to the nearest waypoint so a pathing
-- failure never bricks the round.
task.spawn(function()
	local lastPos = root.Position
	while true do
		task.wait(4)
		if not frozen and speedNow > 0 and moveTarget and (root.Position - lastPos).Magnitude < 1.5 then
			local nearest, nearestDist = nil, math.huge
			for _, wp in waypoints do
				local d = (wp.Position - root.Position).Magnitude
				if d < nearestDist then
					nearest, nearestDist = wp, d
				end
			end
			if nearest and nearestDist > 3 then
				teleportTo(nearest.Position)
			end
		end
		lastPos = root.Position
	end
end)

-- ================================ MAIN BRAIN ===============================

task.spawn(function()
	local patrolIndex = math.random(math.max(1, #waypoints))
	while true do
		task.wait(0.1)

		if frozen then
			continue -- the driver already halted
		end

		local target, targetHrp = findTarget()
		if target and targetHrp then
			-- CHASE: it sees (or hears) you — run you down in short path bursts
			lastSeenPos = targetHrp.Position
			lastSeenUntil = os.clock() + CHASE_MEMORY
			speedNow = currentSpeed()
			setHunting(true)
			tryAttack()
			moveToward(lastSeenPos, 2)
			tryAttack()
		elseif lastSeenPos and os.clock() < lastSeenUntil then
			-- SEARCH: lost sight — press on to where you were last seen
			speedNow = currentSpeed()
			if moveToward(lastSeenPos, 4) and flatDistance(root.Position, lastSeenPos) < 4 then
				lastSeenPos = nil
				searchScan() -- arrived, found nothing: look around
			end
		elseif noisePos and os.clock() < noiseUntil then
			-- INVESTIGATE: something made noise (a finished task station)
			speedNow = currentSpeed() * 0.9
			setHunting(false)
			if moveToward(noisePos, 6) and flatDistance(root.Position, noisePos) < 6 then
				noisePos = nil -- arrived, found nothing
				searchScan()
			end
		else
			-- PATROL: drift along the waypoint loop, in short legs so the
			-- senses re-check every ~12 studs (it must spot you mid-walk)
			speedNow = currentSpeed() * PATROL_FACTOR
			setHunting(false)
			if #waypoints > 0 then
				local wp = waypoints[patrolIndex]
				moveToward(wp.Position, 3)
				if flatDistance(root.Position, wp.Position) < 3 then
					patrolIndex = (patrolIndex % #waypoints) + 1
				end
			end
		end
	end
end)
