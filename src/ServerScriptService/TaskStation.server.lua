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

local COLOR_IDLE = Color3.fromRGB(70, 74, 80)
local COLOR_ACTIVE = Color3.fromRGB(255, 70, 60)
local COLOR_DONE = Color3.fromRGB(60, 200, 90)

local stations = {} -- [part] = { prompt, light, marker, title, sub, active }

local function setStationState(part, entry, stateName)
	if stateName == "active" then
		entry.active = true
		part.Color = COLOR_ACTIVE
		part.Material = Enum.Material.Neon
		entry.light.Enabled = true
		entry.prompt.Enabled = true
		entry.title.TextColor3 = COLOR_ACTIVE
		entry.title.Text = part:GetAttribute("TaskName") or "Maintenance"
		entry.sub.Text = "HOLD  [E]"
		entry.marker.Enabled = true
	elseif stateName == "done" then
		entry.active = false
		part.Color = COLOR_DONE
		part.Material = Enum.Material.Neon
		entry.light.Color = COLOR_DONE
		entry.prompt.Enabled = false
		entry.title.TextColor3 = COLOR_DONE
		entry.title.Text = "TASK COMPLETE"
		entry.sub.Text = ""
		task.delay(4, function()
			if not entry.active then
				entry.light.Enabled = false
				part.Material = Enum.Material.Metal
				entry.marker.Enabled = false
			end
		end)
	else -- idle
		entry.active = false
		part.Color = COLOR_IDLE
		part.Material = Enum.Material.Metal
		entry.light.Enabled = false
		entry.light.Color = COLOR_ACTIVE
		entry.prompt.Enabled = false
		entry.marker.Enabled = false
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
	prompt.RequiresLineOfSight = true -- never draw the prompt through a wall
	prompt.MaxActivationDistance = 8
	prompt.Enabled = false
	prompt.Parent = part

	-- glow so active tasks are findable in the dark (shadowed so the light
	-- doesn't bleed through walls and give the station away from other rooms)
	local light = Instance.new("PointLight")
	light.Color = COLOR_ACTIVE
	light.Range = 12
	light.Brightness = 1.2
	light.Shadows = true
	light.Enabled = false
	light.Parent = part

	-- floating name tag above active stations. AlwaysOnTop stays FALSE so
	-- walls occlude it — you only see it once the station itself is in view.
	local marker = Instance.new("BillboardGui")
	marker.Name = "TaskMarker"
	marker.Size = UDim2.fromScale(6.5, 1.7)
	marker.StudsOffsetWorldSpace = Vector3.new(0, 3, 0)
	marker.MaxDistance = 55
	marker.AlwaysOnTop = false
	marker.LightInfluence = 0
	marker.Enabled = false
	marker.Parent = part
	local title = Instance.new("TextLabel")
	title.Size = UDim2.fromScale(1, 0.6)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.TextScaled = true
	title.TextColor3 = COLOR_ACTIVE
	title.TextStrokeTransparency = 0.4
	title.Text = part:GetAttribute("TaskName") or "Maintenance"
	title.Parent = marker
	local sub = Instance.new("TextLabel")
	sub.Position = UDim2.fromScale(0, 0.62)
	sub.Size = UDim2.fromScale(1, 0.38)
	sub.BackgroundTransparency = 1
	sub.Font = Enum.Font.Gotham
	sub.TextScaled = true
	sub.TextColor3 = Color3.fromRGB(210, 210, 215)
	sub.TextStrokeTransparency = 0.5
	sub.Text = "HOLD  [E]"
	sub.Parent = marker

	local ding = Instance.new("Sound")
	ding.SoundId = "rbxasset://sounds/electronicpingshort.wav" -- built-in, no asset needed
	ding.Volume = 0.8
	ding.Parent = part

	local entry = { prompt = prompt, light = light, marker = marker, title = title, sub = sub, active = false }
	stations[part] = entry
	setStationState(part, entry, "idle")

	prompt.Triggered:Connect(function()
		if not entry.active then
			return
		end
		setStationState(part, entry, "done")
		ding:Play()
		if _G.TaskCompleted then
			_G.TaskCompleted()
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
