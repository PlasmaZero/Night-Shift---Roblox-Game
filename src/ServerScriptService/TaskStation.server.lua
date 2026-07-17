--[[
	TaskStation (Script -> ServerScriptService)
	Any part tagged "TaskStation" becomes a hold-to-complete task station.
	MapBuilder tags 10 of them around the facility; each night GameManager
	activates a random subset via _G.ActivateStations(count), so players must
	travel to different rooms every night.

	Station attributes (set by MapBuilder, editable):
	  TaskName (string) - shown on the ProximityPrompt
	  HoldTime (number) - seconds the E-hold takes

	States: idle (dark, no prompt) -> ACTIVE (red, glowing, prompt on)
	     -> done (green). Completing a task makes noise the entity investigates
	     (_G.EntityNoise) — finish the hold, then move or hide.
]]

local CollectionService = game:GetService("CollectionService")

local COLOR_IDLE = Color3.fromRGB(20, 26, 36) -- unpowered terminal screen
local COLOR_ACTIVE = Color3.fromRGB(255, 70, 60)
local COLOR_DONE = Color3.fromRGB(60, 200, 90)

local stations = {} -- [part] = { prompt, light, active }

local function setStationState(part, entry, stateName)
	if stateName == "active" then
		entry.active = true
		part.Color = COLOR_ACTIVE
		part.Material = Enum.Material.Neon
		entry.light.Enabled = true
		entry.prompt.Enabled = true
	elseif stateName == "done" then
		entry.active = false
		part.Color = COLOR_DONE
		part.Material = Enum.Material.Neon
		entry.light.Color = COLOR_DONE
		entry.prompt.Enabled = false
		task.delay(4, function()
			if not entry.active then
				entry.light.Enabled = false
				part.Material = Enum.Material.Glass -- screen powers back down
			end
		end)
	else -- idle: a dark, unpowered screen
		entry.active = false
		part.Color = COLOR_IDLE
		part.Material = Enum.Material.Glass
		entry.light.Enabled = false
		entry.light.Color = COLOR_ACTIVE
		entry.prompt.Enabled = false
	end
end

local function setupStation(part)
	if stations[part] then
		return
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Complete Task"
	prompt.ObjectText = part:GetAttribute("TaskName") or "Maintenance"
	prompt.HoldDuration = part:GetAttribute("HoldTime") or 4
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = 8
	prompt.Enabled = false
	prompt.Parent = part

	-- glow so active tasks are findable in the dark
	local light = Instance.new("PointLight")
	light.Color = COLOR_ACTIVE
	light.Range = 12
	light.Brightness = 1.2
	light.Shadows = false
	light.Enabled = false
	light.Parent = part

	local ding = Instance.new("Sound")
	ding.SoundId = "rbxasset://sounds/electronicpingshort.wav" -- built-in, no asset needed
	ding.Volume = 0.8
	ding.Parent = part

	local entry = { prompt = prompt, light = light, active = false }
	stations[part] = entry
	setStationState(part, entry, "idle")

	prompt.Triggered:Connect(function(byPlayer)
		if not entry.active then
			return
		end
		setStationState(part, entry, "done")
		ding:Play()
		if _G.TaskCompleted then
			_G.TaskCompleted()
		end
		if _G.StatsTaskDone then
			_G.StatsTaskDone(byPlayer) -- lifetime task counter (StatsService)
		end
		if _G.EntityNoise then
			_G.EntityNoise(part.Position) -- the machinery makes noise; it heard that
		end
	end)
end

--[[
	Called by GameManager at the start of each night.
	Resets every station and activates `count` random ones.
	Returns how many were actually activated.
]]
function _G.ActivateStations(count)
	local pool = {}
	for part, entry in stations do
		setStationState(part, entry, "idle")
		table.insert(pool, part)
	end
	-- shuffle
	for i = #pool, 2, -1 do
		local j = math.random(i)
		pool[i], pool[j] = pool[j], pool[i]
	end
	local activated = math.min(count, #pool)
	for i = 1, activated do
		setStationState(pool[i], stations[pool[i]], "active")
	end
	return activated
end

for _, part in CollectionService:GetTagged("TaskStation") do
	setupStation(part)
end
CollectionService:GetInstanceAddedSignal("TaskStation"):Connect(setupStation)
