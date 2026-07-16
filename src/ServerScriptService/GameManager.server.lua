--[[
	GameManager (Script -> ServerScriptService)
	Round/night manager: tracks the current night, remaining tasks, and win state.
	Requires ReplicatedStorage/Remotes/NightChanged (RemoteEvent).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Remotes = ReplicatedStorage:WaitForChild("Remotes")
local NightChanged = Remotes:WaitForChild("NightChanged")

local GameState = {
	Night = 1,
	MaxNights = 5,
	TasksRemaining = 0,
	Active = false,
}
_G.GameState = GameState -- simple shared state for starter kit

local function tasksForNight(night)
	return 2 + night -- night 1 = 3 tasks, night 5 = 7 tasks
end

local function startNight(night)
	GameState.Night = night
	GameState.TasksRemaining = tasksForNight(night)
	GameState.Active = true
	NightChanged:FireAllClients(night, GameState.TasksRemaining)
	print(("Night %d started: %d tasks"):format(night, GameState.TasksRemaining))
end

-- called by TaskStation script when a task completes
function _G.TaskCompleted()
	if not GameState.Active then return end
	GameState.TasksRemaining -= 1
	NightChanged:FireAllClients(GameState.Night, GameState.TasksRemaining)
	if GameState.TasksRemaining <= 0 then
		GameState.Active = false
		task.wait(3)
		if GameState.Night >= GameState.MaxNights then
			print("GAME WON")
			NightChanged:FireAllClients(-1, 0) -- -1 signals win screen
		else
			startNight(GameState.Night + 1)
		end
	end
end

-- start when the first player's character loads
Players.PlayerAdded:Connect(function(player)
	player.CharacterAdded:Connect(function()
		if not GameState.Active and GameState.Night == 1 then
			task.wait(5)
			startNight(1)
		end
	end)
end)
