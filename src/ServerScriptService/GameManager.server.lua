--[[
	GameManager (Script -> ServerScriptService)
	Round/night manager and phase state machine:

	  PREP   - short breather in the lobby, tasks not yet live
	  TASKS  - N random task stations are active (N = 2 + night)
	  ESCAPE - all tasks done; power dies, elevator light turns green,
	           get back to the elevator to end the night
	  FAILED - everyone died at once; the same night restarts
	  WON    - survived all 5 nights; loops back to night 1 after the credits

	Broadcasts state via ReplicatedStorage/Remotes/NightChanged:
	  FireAllClients(night, tasksRemaining, phase)

	Also enforces first-person for every player (backs up the StarterPlayer
	setting for manually-assembled places).

	Uses (created elsewhere):
	  workspace/ExitZone            - elevator trigger (MapBuilder)
	  workspace/Facility            - for the ElevatorLight (MapBuilder)
	  _G.ActivateStations(count)    - TaskStation.server.lua
	  _G.EntityReset()              - EntityAI.server.lua
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local NightChanged = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("NightChanged")

local PREP_SECONDS = 8
local FAIL_RESTART_SECONDS = 6
local WIN_RESTART_SECONDS = 15

local GameState = {
	Night = 1,
	MaxNights = 5,
	TasksRemaining = 0,
	Phase = "PREP",
	Active = false, -- true during TASKS/ESCAPE (used by EntityAI/NightEvents)
}
_G.GameState = GameState -- simple shared state, starter-kit style

local transitioning = false

local function broadcast()
	NightChanged:FireAllClients(GameState.Night, GameState.TasksRemaining, GameState.Phase)
end

local function setPhase(phase)
	GameState.Phase = phase
	GameState.Active = phase == "TASKS" or phase == "ESCAPE"
	broadcast()
end

local function setElevatorLight(open)
	local facility = workspace:FindFirstChild("Facility")
	local light = facility and facility:FindFirstChild("ElevatorLight", true)
	if light then
		local color = open and Color3.fromRGB(70, 255, 110) or Color3.fromRGB(255, 40, 40)
		light.Color = color
		local point = light:FindFirstChildOfClass("PointLight")
		if point then
			point.Color = color
		end
	end
end

local function tasksForNight(night)
	return 2 + night -- night 1 = 3 tasks ... night 5 = 7
end

local function startNight(night)
	transitioning = true
	GameState.Night = night
	GameState.TasksRemaining = 0
	setElevatorLight(false)
	setPhase("PREP")

	if _G.EntityReset then
		_G.EntityReset()
	end
	for _, player in Players:GetPlayers() do
		player:LoadCharacter() -- everyone fresh in the lobby, lockers released
	end

	task.wait(PREP_SECONDS)
	local wanted = tasksForNight(night)
	GameState.TasksRemaining = _G.ActivateStations and _G.ActivateStations(wanted) or wanted
	setPhase("TASKS")
	if GameState.TasksRemaining <= 0 then
		-- no stations registered (map stripped?) — never softlock the round
		warn("[GameManager] No task stations found — opening the exit")
		setPhase("ESCAPE")
		setElevatorLight(true)
	end
	transitioning = false
	print(("[GameManager] Night %d started: %d tasks"):format(night, GameState.TasksRemaining))
end

-- called by TaskStation.server.lua when a station completes
function _G.TaskCompleted()
	if GameState.Phase ~= "TASKS" then
		return
	end
	GameState.TasksRemaining = math.max(0, GameState.TasksRemaining - 1)
	if GameState.TasksRemaining <= 0 then
		setPhase("ESCAPE")
		setElevatorLight(true)
	else
		broadcast()
	end
end

-- night ends when a living player reaches the elevator during ESCAPE
local function onExitTouched(hit)
	if transitioning or GameState.Phase ~= "ESCAPE" then
		return
	end
	local char = hit and hit.Parent
	local player = char and Players:GetPlayerFromCharacter(char)
	local humanoid = char and char:FindFirstChildOfClass("Humanoid")
	if not player or not humanoid or humanoid.Health <= 0 then
		return
	end

	if GameState.Night >= GameState.MaxNights then
		transitioning = true
		setPhase("WON")
		print("[GameManager] GAME WON")
		task.wait(WIN_RESTART_SECONDS)
		startNight(1)
	else
		startNight(GameState.Night + 1)
	end
end

task.spawn(function()
	local exitZone = workspace:WaitForChild("ExitZone", 30)
	if exitZone then
		exitZone.Touched:Connect(onExitTouched)
	else
		warn("[GameManager] ExitZone not found — is MapBuilder running?")
	end
end)

-- if every player is dead at the same time, the night restarts
local function checkAllDead()
	if transitioning or not GameState.Active then
		return
	end
	for _, player in Players:GetPlayers() do
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 then
			return
		end
	end
	transitioning = true
	setPhase("FAILED")
	if _G.EntityReset then
		_G.EntityReset()
	end
	task.wait(FAIL_RESTART_SECONDS)
	startNight(GameState.Night)
end

local function watchPlayer(player)
	player.CameraMode = Enum.CameraMode.LockFirstPerson -- forced first person
	local function hookCharacter(char)
		local humanoid = char:WaitForChild("Humanoid")
		humanoid.Died:Connect(function()
			task.delay(0.7, checkAllDead) -- after the kill lands
		end)
	end
	player.CharacterAdded:Connect(hookCharacter)
	if player.Character then -- character can beat this script at server start
		task.spawn(hookCharacter, player.Character)
	end
	-- late joiners need the current state
	task.delay(2, function()
		if player.Parent then
			NightChanged:FireClient(player, GameState.Night, GameState.TasksRemaining, GameState.Phase)
		end
	end)
end

Players.RespawnTime = 8
Players.PlayerAdded:Connect(watchPlayer)
for _, player in Players:GetPlayers() do
	watchPlayer(player)
end

-- boot: wait for the map and the first player, then night 1
task.spawn(function()
	workspace:WaitForChild("ExitZone", 60)
	while #Players:GetPlayers() == 0 do
		task.wait(1)
	end
	task.wait(3)
	startNight(1)
end)
