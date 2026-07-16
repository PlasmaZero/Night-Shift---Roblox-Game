--[[
	EntityAI (Script -> ServerScriptService)
	Freeze-when-observed hunter with pathfinding.
	States: Patrol -> Hunt -> Frozen -> Attack.
	Requires:
	  Workspace/Entity    - humanoid rig with a Head and HumanoidRootPart
	  Workspace/Waypoints - folder of Parts the entity patrols between
	  ReplicatedStorage/Remotes/Jumpscare (RemoteEvent)
	Observation is checked fully server-side from character head direction,
	so it is exploit-proof.
]]

local Players = game:GetService("Players")
local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local JumpscareRemote = ReplicatedStorage.Remotes:WaitForChild("Jumpscare")

local entity = workspace:WaitForChild("Entity")
local humanoid = entity:WaitForChild("Humanoid")
local root = entity:WaitForChild("HumanoidRootPart")
local waypoints = workspace:WaitForChild("Waypoints"):GetChildren()

local BASE_SPEED = 14
local SPEED_PER_NIGHT = 3
local BASE_DETECTION = 40
local DETECTION_PER_NIGHT = 10
local ATTACK_RANGE = 4
local FOV_DOT = 0.35 -- how directly a player must face the entity to freeze it

local rayParams = RaycastParams.new()
rayParams.FilterType = Enum.RaycastFilterType.Exclude

local function night()
	return (_G.GameState and _G.GameState.Night) or 1
end

local function isObserved()
	for _, player in Players:GetPlayers() do
		local char = player.Character
		local head = char and char:FindFirstChild("Head")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if head and hum and hum.Health > 0 then
			local toEntity = (root.Position - head.Position)
			local dist = toEntity.Magnitude
			if dist < 120 then
				-- facing check
				local facing = head.CFrame.LookVector:Dot(toEntity.Unit)
				if facing > FOV_DOT then
					-- line of sight check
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
	local best, bestDist = nil, BASE_DETECTION + DETECTION_PER_NIGHT * night()
	for _, player in Players:GetPlayers() do
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		-- players inside lockers get a Hidden attribute (see HidingSpot script)
		if hrp and hum and hum.Health > 0 and not char:GetAttribute("Hidden") then
			local d = (hrp.Position - root.Position).Magnitude
			if d < bestDist then
				best, bestDist = player, d
			end
		end
	end
	return best, bestDist
end

local function moveTo(targetPos)
	local path = PathfindingService:CreatePath({
		AgentRadius = 2.5,
		AgentHeight = 5,
		AgentCanJump = false,
	})
	local ok = pcall(function()
		path:ComputeAsync(root.Position, targetPos)
	end)
	if ok and path.Status == Enum.PathStatus.Success then
		for _, wp in path:GetWaypoints() do
			if isObserved() then return end -- abort movement instantly if seen
			humanoid:MoveTo(wp.Position)
			local reached = humanoid.MoveToFinished:Wait()
			if not reached then break end
		end
	end
end

local function tryAttack()
	local target, dist = nearestTarget()
	if target and dist <= ATTACK_RANGE then
		local char = target.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if hum then
			JumpscareRemote:FireClient(target)
			task.wait(0.6) -- let the jumpscare land before the kill
			hum.Health = 0
		end
	end
end

-- Main brain loop
task.spawn(function()
	local patrolIndex = 1
	while true do
		task.wait(0.1)
		humanoid.WalkSpeed = BASE_SPEED + SPEED_PER_NIGHT * night()

		if isObserved() then
			-- FROZEN: stop dead
			humanoid.WalkSpeed = 0
			humanoid:MoveTo(root.Position)
		else
			local target = nearestTarget()
			if target and target.Character then
				-- HUNT
				moveTo(target.Character.HumanoidRootPart.Position)
				tryAttack()
			else
				-- PATROL
				if #waypoints > 0 then
					patrolIndex = (patrolIndex % #waypoints) + 1
					moveTo(waypoints[patrolIndex].Position)
				end
			end
		end
	end
end)
