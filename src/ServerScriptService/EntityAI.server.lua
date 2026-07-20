--[[
	EntityAI (Script -> ServerScriptService)
	Freeze-when-observed hunter with pathfinding — drives the SENTINEL rig.
	States: Patrol -> Investigate -> Search -> Hunt -> Frozen -> Attack.

	The rig broadcasts its state visually: EntityAI recolors the Visor/Core
	parts and the head glow (and mirrors the state as an attribute on the
	Entity model for other scripts):
	  cyan   = patrolling       amber = investigating a noise
	  violet = SEARCHING where it lost you — it hasn't given up
	  red    = HUNTING you      white = frozen (someone is looking at it)

	When it first locks onto a player it fires Remotes/EntityAlert at them
	(EntitySense.client.lua plays the TARGET LOCK sting). When it loses its
	prey it prowls the last-known position for a while before resuming patrol.

	SPEED TUNING (matches SprintService.server.lua):
	  Player walk 16, player sprint 24 (+50%).
	  Entity speed by night: 19,20,21,22,23 — ALWAYS faster than a walking
	  player and ALWAYS slower than a sprinting one, so escapes cost stamina.
	  During the ESCAPE phase (all tasks done) it gains +1, capped at 23.5.
	  A tripped terminal alarm adds a +1.5 surge for a few seconds (capped).

	Requires (all created by MapBuilder.server.lua):
	  workspace/Entity      - humanoid rig with Head + HumanoidRootPart
	  workspace/Waypoints   - folder of patrol point Parts (ordered loop)
	  workspace/EntitySpawn - reset location
	  ReplicatedStorage/Remotes/Jumpscare + EntityAlert (RemoteEvents)

	Observation is checked fully server-side from character head direction,
	so it is exploit-proof. Exposes for the other scripts:
	  _G.EntityNoise(position) - lure the entity to a point (task completions call this)
	  _G.EntityAlarm(position) - loud alarm: longer memory + a speed surge (skill-check faults)
	  _G.EntityReset()         - teleport back to spawn (GameManager, on night start)
]]

local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local JumpscareRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("Jumpscare")
local AlertRemote = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("EntityAlert")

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
local ALARM_MEMORY = 20 -- a tripped terminal alarm is remembered longer
local ALARM_SURGE = 8 -- seconds of bonus speed after an alarm
local SEARCH_TIME = 9 -- seconds it prowls the spot where it lost its prey
local SEARCH_RADIUS = 14 -- how far the prowl wanders from that spot

local frozen = false
local noisePos = nil
local noiseUntil = 0
local alarmUntil = 0
local lastSeenPos = nil -- where it last had eyes on a player (search anchor)
local searchUntil = 0
local huntedPlayer = nil -- who currently has target lock (for the alert sting)
local patrolIndex = 1 -- shared with the stuck guard so recovery keeps the loop going

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

-- ------------------------- state light broadcast ---------------------------
-- Recolors the SENTINEL's Visor/Core/head glow so players can read it at a
-- glance. Also mirrored as the "State" attribute (works with any rig; parts
-- that don't exist are simply skipped).

local STATE_COLORS = {
	patrol = Color3.fromRGB(90, 220, 255),
	investigate = Color3.fromRGB(255, 170, 50),
	search = Color3.fromRGB(190, 60, 255), -- violet prowl: it knows you're near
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
			headGlow.Brightness = name == "hunt" and 1.8 or 0.8 -- the red glare floods the room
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
	if os.clock() < alarmUntil then
		speed = math.min(speed + 1.5, SPRINT_SPEED - 0.5) -- alarm surge, same hard cap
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
		AgentRadius = 2, -- 2.5 couldn't squeeze the navmesh through the door jambs
		AgentHeight = 6,
		AgentCanJump = false,
	})
	local ok = pcall(function()
		path:ComputeAsync(root.Position, targetPos)
	end)
	if not ok or path.Status ~= Enum.PathStatus.Success then
		-- navmesh failure must never root it in place: walk straight at the
		-- target instead (the stuck guard frees it if a wall stops this)
		return walkTo(targetPos, 3)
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
			lastSeenPos = nil -- don't search back toward the corpse after relocating
			searchUntil = 0
			huntedPlayer = nil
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

-- A blown skill check trips the terminal's fault klaxon: remembered longer
-- than a noise, and it closes in with an angry speed surge.
function _G.EntityAlarm(position)
	if typeof(position) == "Vector3" then
		noisePos = position
		noiseUntil = os.clock() + ALARM_MEMORY
		alarmUntil = os.clock() + ALARM_SURGE
	end
end

function _G.EntityReset()
	entity:PivotTo(entitySpawn.CFrame + Vector3.new(0, 2, 0))
	noisePos = nil
	lastSeenPos = nil
	searchUntil = 0
	alarmUntil = 0
	huntedPlayer = nil
	humanoid:MoveTo(root.Position)
end

-- Stuck guard: if it barely moves for a while (and isn't frozen), advance it
-- along the patrol loop. Snapping to the NEAREST waypoint would put it right
-- back in the room it is stuck in — moving to the NEXT one guarantees it
-- keeps circulating through the facility even if pathfinding breaks entirely.
task.spawn(function()
	local lastPos = root.Position
	while true do
		task.wait(4)
		if not frozen and (root.Position - lastPos).Magnitude < 1.5 and #waypoints > 0 then
			patrolIndex = (patrolIndex % #waypoints) + 1
			entity:PivotTo(waypoints[patrolIndex].CFrame + Vector3.new(0, 3, 0))
		end
		lastPos = root.Position
	end
end)

-- Main brain loop
task.spawn(function()
	patrolIndex = math.random(math.max(1, #waypoints))
	while true do
		task.wait(0.15)

		if frozen then
			continue -- watcher already zeroed the speed
		end

		local target = nearestTarget()
		if target and target.Character and target.Character:FindFirstChild("HumanoidRootPart") then
			-- HUNT: chase in short path bursts so it tracks a moving player
			if huntedPlayer ~= target then
				huntedPlayer = target
				AlertRemote:FireClient(target) -- target lock: the sting that says RUN
			end
			setEntityState("hunt")
			lastSeenPos = target.Character.HumanoidRootPart.Position
			searchUntil = os.clock() + SEARCH_TIME
			moveToward(lastSeenPos, 3)
			tryAttack()
		elseif noisePos and os.clock() < noiseUntil then
			-- INVESTIGATE: something made noise (a task terminal, a fault alarm)
			huntedPlayer = nil
			setEntityState("investigate")
			if moveToward(noisePos, 6) and (root.Position - noisePos).Magnitude < 6 then
				noisePos = nil -- arrived, found nothing
			end
		elseif lastSeenPos and os.clock() < searchUntil then
			-- SEARCH: it lost you, but it doesn't give up — it prowls the spot,
			-- so breaking line of sight is not the same as being safe
			huntedPlayer = nil
			setEntityState("search")
			local offset = Vector3.new(math.random(-SEARCH_RADIUS, SEARCH_RADIUS), 0, math.random(-SEARCH_RADIUS, SEARCH_RADIUS))
			moveToward(lastSeenPos + offset, 4)
		else
			-- PATROL: walk the waypoint loop
			huntedPlayer = nil
			lastSeenPos = nil
			setEntityState("patrol")
			if #waypoints > 0 then
				patrolIndex = (patrolIndex % #waypoints) + 1
				moveToward(waypoints[patrolIndex].Position)
			end
		end
	end
end)
