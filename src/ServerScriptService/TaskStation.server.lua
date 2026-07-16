--[[
	TaskStation (Script -> ServerScriptService)
	Any part tagged "TaskStation" becomes a hold-to-complete task.
	Tag parts with the built-in Tag Editor.
]]

local CollectionService = game:GetService("CollectionService")

local HOLD_TIME = 4

local function setupStation(part)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Complete Task"
	prompt.ObjectText = "Maintenance"
	prompt.HoldDuration = HOLD_TIME
	prompt.RequiresLineOfSight = false
	prompt.Parent = part

	prompt.Triggered:Connect(function(player)
		prompt.Enabled = false
		part.Color = Color3.fromRGB(60, 200, 90) -- visual "done"
		if _G.TaskCompleted then _G.TaskCompleted() end
		-- re-enable next night
		task.delay(8, function()
			part.Color = Color3.fromRGB(200, 60, 60)
			prompt.Enabled = true
		end)
	end)
end

for _, part in CollectionService:GetTagged("TaskStation") do
	setupStation(part)
end
CollectionService:GetInstanceAddedSignal("TaskStation"):Connect(setupStation)
