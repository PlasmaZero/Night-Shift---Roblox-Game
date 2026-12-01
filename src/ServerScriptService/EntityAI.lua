local Debris = game:GetService("Debris")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Interaction = require(script.Parent.Interaction)
local RoundState = require(script.Parent.RoundState)
local Rules = require(ReplicatedStorage:WaitForChild("GameRules"))
local remotes = ReplicatedStorage:WaitForChild("Remotes")
local LookDirection = remotes:WaitForChild("LookDirection")
local DecoyRequest = remotes:WaitForChild("DecoyRequest")
local EntityAlert = remotes:WaitForChild("EntityAlert")
local Jumpscare = remotes:WaitForChild("Jumpscare")

local EntityAI = {}
local world, rootToPivot, visor, core, glow, servo
local stateName
local lookSamples, lastDecoyRequest, lastAlert = {}, {}, {}
local rng = Random.new()
local ray = RaycastParams.new()
ray.FilterType = Enum.RaycastFilterType.Exclude

local COLORS = {
	idle = Color3.fromRGB(70, 105, 115),
	patrol = Color3.fromRGB(90, 220, 255),
	investigate = Color3.fromRGB(255, 170, 50),
	search = Color3.fromRGB(190, 60, 255),
	hunt = Color3.fromRGB(255, 40, 30),
	frozen = Color3.fromRGB(240, 245, 255),
}

local OBSERVATION_DOT = math.cos(math.rad(37))
local OBSERVATION_RANGE = 120
local ATTACK_RANGE = 4.5
local PATH_INTERVAL = 0.55

local noise, alarmUntil = nil, 0
local target, strikeAt, lastSeen, searchGoal, searchUntil = nil, nil, nil, nil, 0
local patrolIndex, patrolUntil = 1, 0
local observedUntil, lastSprintCue, nextServoAt = 0, 0, 0
local holdAfterKillUntil = 0

local path, pathBlocked, points, pointIndex
local navRevision, computing, replanAt = 0, false, 0
local requestedGoal, commandedPoint, lastProgressPosition, lastProgressAt

local function flat(vector)
	return Vector3.new(vector.X, 0, vector.Z)
end

local function pointIsNear(a, b, distance)
	return flat(a - b).Magnitude <= distance and math.abs(a.Y - b.Y) <= 5
end

local function setState(name)
	if stateName == name then
		return
	end
	stateName = name
	world.entity:SetAttribute("State", name)
	local color = COLORS[name]
	if visor and visor:IsA("BasePart") then
		visor.Color = color
	end
	if core and core:IsA("BasePart") then
		core.Color = color
	end
	if glow then
		glow.Color = color
	end
end

local function refreshRayFilter()
	local ignored = { world.entity }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignored, player.Character)
		end
	end
	ray.FilterDescendantsInstances = ignored
end

local function visible(origin, destination)
	return not workspace:Raycast(origin, destination - origin, ray)
end

local function plausibleLook(root, direction)
	local horizontal = flat(direction)
	return horizontal.Magnitude < 0.15 or flat(root.CFrame.LookVector):Dot(horizontal.Unit) > 0.10
end

local function getLook(player, root, head, now)
	local sample = lookSamples[player]
	if sample and now - sample.at < 0.5 and plausibleLook(root, sample.direction) then
		return sample.direction
	end
	return head.CFrame.LookVector
end

local function inView(origin, direction, point)
	local delta = point - origin
	local distance = delta.Magnitude
	return distance <= OBSERVATION_RANGE and distance > 0.05
		and direction:Dot(delta.Unit) >= OBSERVATION_DOT and visible(origin, point)
end

local function scan(now, night)
	local observed = false
	local nearestPlayer, nearestRoot, sprintPosition
	local nearestDistance = 40 + Rules.Difficulty(night) * 10
	local sprintDistance = 34 + Rules.Difficulty(night) * 2
	for _, player in Players:GetPlayers() do
		local character, root = Interaction.LivingCharacter(player)
		if not character or character:GetAttribute("Hidden") then
			continue
		end
		local head = character:FindFirstChild("Head") or root
		local distance = (world.head.Position - head.Position).Magnitude
		if not observed and distance <= OBSERVATION_RANGE then
			local direction = getLook(player, root, head, now)
			observed = inView(head.Position, direction, world.head.Position)
				or inView(head.Position, direction, world.root.Position)
		end
		if distance < nearestDistance and visible(world.head.Position, head.Position) then
			nearestPlayer, nearestRoot, nearestDistance = player, root, distance
		end
		if distance < sprintDistance and character:GetAttribute("Sprinting") then
			sprintPosition, sprintDistance = root.Position, distance
		end
	end
	return observed, nearestPlayer, nearestRoot, sprintPosition
end

local function clearPath()
	if pathBlocked then
		pathBlocked:Disconnect()
		pathBlocked = nil
	end
	if path then
		path:Destroy()
		path = nil
	end
	points, pointIndex = nil, nil
end

local function stop()
	navRevision += 1
	clearPath()
	requestedGoal, commandedPoint, lastProgressPosition = nil, nil, nil
	replanAt = 0
	world.humanoid:MoveTo(world.root.Position)
	world.humanoid.WalkSpeed = 0
end

local function plan(goal, now)
	computing = true
	requestedGoal = goal
	replanAt = now + PATH_INTERVAL
	local revision = navRevision
	local start = world.root.Position
	task.spawn(function()
		local candidate = PathfindingService:CreatePath({
			AgentRadius = 2, AgentHeight = 6, AgentCanJump = false, WaypointSpacing = 5,
		})
		local ok = pcall(function()
			candidate:ComputeAsync(start, goal)
		end)
		computing = false
		if revision ~= navRevision or not ok or candidate.Status ~= Enum.PathStatus.Success then
			candidate:Destroy()
			return
		end
		clearPath()
		path = candidate
		points, pointIndex = candidate:GetWaypoints(), 2
		pathBlocked = candidate.Blocked:Connect(function(blockedAt)
			if path == candidate and blockedAt >= pointIndex then
				clearPath()
				world.humanoid:MoveTo(world.root.Position)
				commandedPoint = nil
				replanAt = 0
			end
		end)
	end)
end

local function steer(goal, now)
	if not computing and now >= replanAt and (not points or not requestedGoal or not pointIsNear(requestedGoal, goal, 6)) then
		plan(goal, now)
	end

	local position = world.root.Position
	if points then
		while points[pointIndex] and pointIsNear(position, points[pointIndex].Position, 2.5) do
			pointIndex += 1
		end
	end
	local step = points and points[pointIndex]
	if not step then
		if points then
			clearPath()
		end
		if commandedPoint then
			world.humanoid:MoveTo(position)
			commandedPoint, lastProgressPosition = nil, nil
		end
		return
	end

	if not lastProgressPosition or (position - lastProgressPosition).Magnitude >= 1.2 then
		lastProgressPosition, lastProgressAt = position, now
	elseif now - lastProgressAt > 1.25 then
		stop()
		replanAt = now + 0.2
		return
	end
	if commandedPoint ~= step.Position then
		commandedPoint = step.Position
		world.humanoid:MoveTo(commandedPoint)
	end
end

local function hear(position, priority, seconds)
	local now = os.clock()
	if not noise or noise.expires <= now or priority >= noise.priority then
		noise = { position = position, expires = now + seconds, priority = priority }
	end
end

function EntityAI.Hear(position, alarm)
	if RoundState.IsActive() then
		hear(position, if alarm then 4 else 2, if alarm then 19 else 10)
		if alarm then
			alarmUntil = os.clock() + 7
		end
	end
end

function EntityAI.Reset()
	stop()
	servo:Stop()
	noise, alarmUntil = nil, 0
	target, strikeAt, lastSeen, searchGoal, searchUntil = nil, nil, nil, nil, 0
	observedUntil, lastSprintCue, nextServoAt, holdAfterKillUntil = 0, 0, 0, 0
	patrolIndex, patrolUntil = 1, 0
	local spawn = world.entitySpawn.CFrame
	if world.prototype then
		spawn += Vector3.new(0, 2, 0)
	end
	world.entity:PivotTo(spawn * rootToPivot)
	world.root.AssemblyLinearVelocity = Vector3.zero
	world.root.AssemblyAngularVelocity = Vector3.zero
	setState("idle")
end

local function onLook(player, direction)
	local now = os.clock()
	local previous = lookSamples[player]
	if not RoundState.IsActive() or (previous and now - previous.at < 0.055) or typeof(direction) ~= "Vector3" then
		return
	end
	local length = direction.Magnitude
	local _, root = Interaction.LivingCharacter(player)
	if root and length >= 0.98 and length <= 1.02 and plausibleLook(root, direction) then
		lookSamples[player] = { direction = direction / length, at = now }
	end
end

local function deployDecoy(player)
	local now = os.clock()
	if lastDecoyRequest[player] and now - lastDecoyRequest[player] < 0.45 then
		return
	end
	lastDecoyRequest[player] = now
	if not RoundState.IsActive() or not player:GetAttribute("DecoyReady") then
		return
	end
	local character, root = Interaction.LivingCharacter(player)
	if not character or character:GetAttribute("Hidden") then
		return
	end
	local head = character:FindFirstChild("Head") or root
	local look = getLook(player, root, head, now)
	refreshRayFilter()
	local hit = workspace:Raycast(head.Position, look * 34, ray)
	local landing = if hit then hit.Position - look else head.Position + look * 33
	local floor = workspace:Raycast(landing + Vector3.new(0, 1.5, 0), Vector3.new(0, -19, 0), ray)
	if not floor or flat(floor.Position - root.Position).Magnitude < 6 then
		DecoyRequest:FireClient(player)
		return
	end

	player:SetAttribute("DecoyReady", false)
	local source = Instance.new("Attachment")
	source.Name = "DecoySignal"
	source.Parent = workspace.Terrain
	source.WorldPosition = floor.Position + Vector3.new(0, 1, 0)
	local ping = Instance.new("Sound")
	ping.SoundId = "rbxasset://sounds/electronicpingshort.wav"
	ping.RollOffMaxDistance = 65
	ping.Volume = 0.8
	ping.Parent = source
	hear(source.WorldPosition, 3, 11)
	ping:Play()
	Debris:AddItem(source, 3)
	local attempt = RoundState.Get().id
	task.delay(0.45, function()
		if source.Parent and RoundState.IsActive() and RoundState.Get().id == attempt then
			ping.PlaybackSpeed = 0.75
			ping:Play()
		end
	end)
end

local function update()
	if not RoundState.IsActive() then
		if stateName ~= "idle" then
			stop()
			servo:Stop()
			setState("idle")
		end
		return
	end

	local now = os.clock()
	local round = RoundState.Get()
	refreshRayFilter()
	local observed, seenPlayer, seenRoot, sprintPosition = scan(now, round.night)
	if sprintPosition and now - lastSprintCue > 1.2 then
		lastSprintCue = now
		hear(sprintPosition, 1, 4)
	end
	if observed then
		observedUntil = now + 0.18
	end
	if now < observedUntil then
		if stateName ~= "frozen" then
			stop()
			servo:Stop()
			world.root.AssemblyLinearVelocity = Vector3.new(0, world.root.AssemblyLinearVelocity.Y, 0)
			setState("frozen")
		end
		strikeAt = nil
		return
	end

	if now < holdAfterKillUntil then
		return
	end
	world.humanoid.WalkSpeed = Rules.SentinelSpeed(round.night, round.phase == "ESCAPE", now < alarmUntil)
	if now >= nextServoAt and flat(world.root.AssemblyLinearVelocity).Magnitude > 3 then
		nextServoAt = now + rng:NextNumber(1.1, 2.5)
		servo.PlaybackSpeed = rng:NextNumber(0.27, 0.42)
		servo:Play()
	end

	if seenPlayer then
		if seenPlayer ~= target then
			target, strikeAt = seenPlayer, nil
			if not lastAlert[target] or now - lastAlert[target] >= 2.5 then
				lastAlert[target] = now
				EntityAlert:FireClient(target)
			end
		end
		setState("hunt")
		lastSeen, searchGoal, searchUntil = seenRoot.Position, nil, now + 8
		local _, root, humanoid = Interaction.LivingCharacter(seenPlayer)
		if root and (root.Position - world.root.Position).Magnitude <= ATTACK_RANGE
			and visible(world.root.Position, root.Position) then
			if not strikeAt then
				strikeAt = now + 0.24
			elseif now >= strikeAt then
				Jumpscare:FireClient(seenPlayer)
				humanoid.Health = 0
				holdAfterKillUntil = now + 0.9
				target, strikeAt, lastSeen = nil, nil, nil
				stop()
				return
			end
		else
			strikeAt = nil
		end
		steer(lastSeen, now)
		return
	end

	target, strikeAt = nil, nil
	local position = world.root.Position
	if noise and noise.expires > now and not pointIsNear(position, noise.position, 4) then
		setState("investigate")
		steer(noise.position, now)
	elseif lastSeen and now < searchUntil then
		setState("search")
		if not searchGoal then
			searchGoal = lastSeen
		elseif pointIsNear(position, searchGoal, 4) then
			searchGoal = lastSeen + Vector3.new(rng:NextInteger(-11, 11), 0, rng:NextInteger(-11, 11))
		end
		steer(searchGoal, now)
	else
		if stateName ~= "patrol" then
			patrolUntil = now + 11
		end
		setState("patrol")
		local waypoint = world.waypoints[patrolIndex]
		if pointIsNear(position, waypoint.Position, 3.5) or now >= patrolUntil then
			patrolIndex = (patrolIndex % #world.waypoints) + 1
			patrolUntil = now + 11
			waypoint = world.waypoints[patrolIndex]
		end
		steer(waypoint.Position, now)
	end
end

function EntityAI.Start(level)
	world = level
	rootToPivot = world.root.CFrame:ToObjectSpace(world.entity:GetPivot())
	visor = world.entity:FindFirstChild("Visor", true)
	core = world.entity:FindFirstChild("Core", true)
	glow = world.head:FindFirstChildOfClass("PointLight")
	if world.root:CanSetNetworkOwnership() then
		world.root:SetNetworkOwner(nil)
	end
	servo = Instance.new("Sound")
	servo.Name = "SentinelMovement"
	servo.SoundId = "rbxasset://sounds/electronicpingshort.wav"
	servo.RollOffMinDistance = 5
	servo.RollOffMaxDistance = 42
	servo.Volume = 0.37
	servo.Parent = world.head
	EntityAI.Reset()
	LookDirection.OnServerEvent:Connect(onLook)
	DecoyRequest.OnServerEvent:Connect(deployDecoy)
	Players.PlayerRemoving:Connect(function(player)
		lookSamples[player], lastDecoyRequest[player], lastAlert[player] = nil, nil, nil
	end)
	task.spawn(function()
		while true do
			update()
			task.wait(0.08)
		end
	end)
end

return EntityAI
