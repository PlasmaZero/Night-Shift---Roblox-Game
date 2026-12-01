local Players = game:GetService("Players")
Players.CharacterAutoLoads = false

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Rules = require(ReplicatedStorage:WaitForChild("GameRules"))
local RoundState = require(script.Parent.RoundState)
local World = require(script.Parent.World)
local Interaction = require(script.Parent.Interaction)
local TaskStation = require(script.Parent.TaskStation)
local EntityAI = require(script.Parent.EntityAI)
local Stats = require(script.Parent.StatsService)
local Entitlements = require(script.Parent.Entitlements)

RoundState.Set("WAITING", 1)

local world, setupError = World.Get()
if not world then
	warn("[Night Shift] Facility setup: " .. setupError)
	RoundState.Set("SETUP", 1)
	return
end

local times = Rules.RoundTimes
local connected, roster = {}, {}
local spawnRequests, loading = {}, {}
local attempt = 0
local extracted = 0
local wipeAt
local elevatorIndicator = world.facility:FindFirstChild("ElevatorLight", true)

local function setElevator(open)
	if elevatorIndicator and elevatorIndicator:IsA("BasePart") then
		local color = if open then Color3.fromRGB(70, 255, 110) else Color3.fromRGB(255, 40, 40)
		elevatorIndicator.Color = color
		local light = elevatorIndicator:FindFirstChildWhichIsA("Light")
		if light then
			light.Color = color
		end
	end
end

local function removeCharacter(player, character)
	if character and player.Character == character then
		player.Character = nil
		character:Destroy()
	end
end

local function watchDeath(player, member, character, humanoid)
	local function down()
		if roster[player] ~= member or member.character ~= character or member.extracted or member.downedCharacter == character then
			return
		end
		member.downedCharacter = character
		local state = RoundState.Get()
		player:SetAttribute("RoundRole", "Down")
		local now = workspace:GetServerTimeNow()
		member.respawnAt = now + (if state.phase == "PREP" then 2 else times.Respawn)
		local root = character:FindFirstChild("HumanoidRootPart")
		if root and RoundState.IsActive() and Entitlements.CanRevive(player) and not member.reviveUsed then
			member.reviveAt = now + 3.5
			member.reviveCFrame = root.CFrame + Vector3.new(0, 2, 0)
		end
	end
	humanoid.Died:Once(down)
	if humanoid.Health <= 0 then
		down()
	end
end

local function requestSpawn(player, member, position)
	member.spawning = true
	member.respawnAt, member.reviveAt = nil, nil
	spawnRequests[player] = { member = member, position = position }
	if loading[player] then
		return
	end
	loading[player] = true
	task.spawn(function()
		while spawnRequests[player] do
			local request = spawnRequests[player]
			spawnRequests[player] = nil
			local requestedMember = request.member
			if connected[player] and roster[player] == requestedMember then
				player.RespawnLocation = world.spawn
				local ok, err = pcall(function()
					player:LoadCharacterAsync()
				end)
				local character = player.Character
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				local phase = RoundState.Get().phase
				local allowed = phase == "PREP" or phase == "TASKS" or (phase == "ESCAPE" and request.position)
				if connected[player] and roster[player] == requestedMember and allowed then
					requestedMember.spawning = false
					if ok and humanoid then
						requestedMember.character = character
						requestedMember.downedCharacter = nil
						requestedMember.started = true
						if request.position then
							character:PivotTo(request.position)
							requestedMember.reviveUsed = true
						end
						player:SetAttribute("RoundRole", "Crew")
						watchDeath(player, requestedMember, character, humanoid)
					else
						warn("[Night Shift] Couldn't spawn " .. player.Name .. ": " .. tostring(err))
						requestedMember.respawnAt = workspace:GetServerTimeNow() + 2
					end
				else
					requestedMember.spawning = false
					if ok then
						removeCharacter(player, character)
					end
				end
			end
		end
		loading[player] = nil
	end)
end

local function admit(player)
	local member = {}
	roster[player] = member
	player:SetAttribute("RoundRole", "Waiting")
	player:SetAttribute("DecoyReady", true)
	requestSpawn(player, member)
end

local function startNight(night, now)
	attempt += 1
	roster = {}
	extracted = 0
	wipeAt = nil
	TaskStation.Reset()
	setElevator(false)
	RoundState.Set("PREP", night, 0, attempt, now + times.Prep)
	EntityAI.Reset()
	for player in connected do
		admit(player)
	end
end

local function updateTaskCount(remaining)
	local state = RoundState.Get()
	if state.phase ~= "TASKS" then
		return
	end
	if remaining <= 0 then
		wipeAt = nil
		setElevator(true)
		RoundState.Set("ESCAPE", state.night, 0, attempt, workspace:GetServerTimeNow() + times.Escape, extracted)
	else
		RoundState.Set("TASKS", state.night, remaining, attempt)
	end
end

local function finishNight(state, now)
	setElevator(false)
	TaskStation.Reset()
	if extracted == 0 then
		RoundState.Set("FAILED", state.night, 0, attempt, now + times.Failed)
	elseif state.night == Rules.StandardNights then
		RoundState.Set("WON", state.night, 0, attempt, now + times.Won, extracted)
	else
		RoundState.Set("CLEARED", state.night, 0, attempt, now + times.Cleared, extracted)
	end
end

local function addPlayer(player)
	if connected[player] then
		return
	end
	connected[player] = true
	player.CameraMode = Enum.CameraMode.LockFirstPerson
	player:SetAttribute("RoundRole", "Waiting")
	player:SetAttribute("DecoyReady", false)
	local phase = RoundState.Get().phase
	if phase == "PREP" or phase == "TASKS" then
		admit(player)
	end
end

local function insideExit(point)
	local position = world.exit.CFrame:PointToObjectSpace(point)
	local halfSize = world.exit.Size / 2
	return math.abs(position.X) <= halfSize.X and math.abs(position.Y) <= halfSize.Y and math.abs(position.Z) <= halfSize.Z
end

local function updateActive(state, now)
	if state.phase == "ESCAPE" and now >= state.endsAt then
		finishNight(state, now)
		return
	end

	local standing, incoming, reviving = 0, 0, 0
	for player, member in roster do
		local character, root = Interaction.LivingCharacter(player)
		if character and character == member.character then
			if state.phase == "ESCAPE" and not character:GetAttribute("Hidden") and insideExit(root.Position) then
				member.extracted = true
				player:SetAttribute("RoundRole", "Extracted")
				player:SetAttribute("DecoyReady", false)
				extracted += 1
				Stats.RecordEscape(player, state.night)
				removeCharacter(player, character)
			else
				standing += 1
			end
		elseif not member.extracted then
			if state.phase == "TASKS" and not member.started and (member.spawning or member.respawnAt) then
				incoming += 1
			end
			if member.reviveAt or (member.spawning and state.phase == "ESCAPE") then
				reviving += 1
			end
		end
	end

	if extracted ~= state.extracted and state.phase == "ESCAPE" then
		RoundState.Set("ESCAPE", state.night, 0, attempt, state.endsAt, extracted)
	end
	if standing == 0 and incoming == 0 and (extracted == 0 or reviving == 0) then
		if extracted > 0 or (wipeAt and now >= wipeAt) then
			finishNight(state, now)
			return
		end
		wipeAt = wipeAt or (now + 0.65)
	else
		wipeAt = nil
	end

	for player, member in roster do
		if not member.extracted and not member.spawning then
			if member.reviveAt then
				if now >= member.reviveAt and (standing > 0 or extracted > 0) then
					requestSpawn(player, member, member.reviveCFrame)
				end
			elseif member.respawnAt and now >= member.respawnAt and state.phase == "TASKS"
				and (standing > 0 or not member.started) then
				requestSpawn(player, member)
			end
		end
	end
end

Stats.Start(world)
Entitlements.Start()
EntityAI.Start(world)
TaskStation.Start(world, updateTaskCount, Stats.RecordTask, EntityAI.Hear)

Players.PlayerAdded:Connect(addPlayer)
Players.PlayerRemoving:Connect(function(player)
	connected[player], roster[player], spawnRequests[player] = nil, nil, nil
end)
for _, player in Players:GetPlayers() do
	addPlayer(player)
end

while true do
	local state, now = RoundState.Get(), workspace:GetServerTimeNow()
	if not next(connected) then
		if state.phase ~= "WAITING" then
			roster = {}
			TaskStation.Reset()
			setElevator(false)
			RoundState.Set("WAITING", 1)
			EntityAI.Reset()
		end
	elseif state.phase == "WAITING" then
		startNight(1, now)
	elseif state.phase == "PREP" then
		local crewSize = 0
		for player, member in roster do
			if Interaction.LivingCharacter(player) then
				crewSize += 1
			elseif member.respawnAt and now >= member.respawnAt and not member.spawning then
				requestSpawn(player, member)
			end
		end
		if now >= state.endsAt and crewSize > 0 then
			local remaining = TaskStation.Activate(state.night, crewSize)
			RoundState.Set("TASKS", state.night, remaining, attempt)
			updateTaskCount(remaining)
		end
	elseif state.phase == "TASKS" or state.phase == "ESCAPE" then
		updateActive(state, now)
	elseif now >= state.endsAt then
		startNight(Rules.NextNight(state.night, state.phase == "WON" or state.phase == "CLEARED"), now)
	end
	task.wait(0.1)
end
