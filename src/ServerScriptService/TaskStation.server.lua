--[[
	TaskStation (Script -> ServerScriptService)
	Any part tagged "TaskStation" becomes a multi-stage skill-check terminal.
	MapBuilder tags 10 of them around the facility; each night GameManager
	activates a random subset via _G.ActivateStations(count), so players must
	travel to different rooms every night.

	No more hold-E: pressing E starts a CALIBRATION SEQUENCE — a chain of
	timing checks where a needle sweeps the gauge and you must lock it inside
	the zone (SkillCheck.client.lua renders it; ALL timing is validated here
	on the server, so autoclickers and remote spam earn nothing). Checks get
	faster and the lock zones thinner on later nights.

	Miss a check (or let the needle run off the end) and the terminal FAULTS:
	a klaxon blares, one locked stage is LOST, and the SENTINEL is alarm-drawn
	to the terminal with a speed surge (_G.EntityAlarm). Sequence progress
	lives on the station, not the player — walk away (or die) and a teammate
	can pick up where you stopped. Completing the final check still makes
	noise the entity investigates: lock it in, then move.

	Station attributes (set by MapBuilder, editable):
	  TaskName (string) - shown on the ProximityPrompt
	  Checks (number)   - skill checks required to complete (default 3)

	Remote protocol (ReplicatedStorage/Remotes/TaskUpdate):
	  server -> client:
	    "begin"  {name, total, done}
	    "check"  {index, total, duration, zoneStart, zoneWidth}  needle sweeps 0->1
	    "hit"    {done, total}
	    "fault"  {done, total}
	    "done"
	    "cancel"
	  client -> server:
	    "press"  stop the needle (the server does the timing, ping-compensated)

	States: idle (dark, no prompt) -> ACTIVE (red, prompt on) -> WORKING
	     (amber, sequence running) -> done (green).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local TaskUpdate = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("TaskUpdate")

local COLOR_IDLE = Color3.fromRGB(20, 26, 36) -- unpowered terminal screen
local COLOR_ACTIVE = Color3.fromRGB(255, 70, 60)
local COLOR_WORKING = Color3.fromRGB(255, 170, 50)
local COLOR_DONE = Color3.fromRGB(60, 200, 90)

local SESSION_MAX_DIST = 10 -- drift further than this from the screen and the sequence drops
local CHECK_GRACE = 0.05 -- timing slack at the zone edges (on top of ping comp)
local FAULT_LOCKOUT = 1.1 -- seconds the terminal spits static before the next check

local stations = {} -- [part] = { prompt, light, active, checksDone, checksNeeded, session, sounds }

local function currentNight()
	local state = _G.GameState
	return math.min((state and state.Night) or 1, 8) -- OVERTIME keeps tightening for a while
end

-- One skill check, tuned by night: faster sweeps, thinner lock zones.
local function rollCheck()
	local n = currentNight()
	local duration = math.max(1.6 - n * 0.09, 0.95)
	local zoneWidth = math.max(0.26 - n * 0.016, 0.13)
	local zoneStart = 0.3 + math.random() * (0.92 - zoneWidth - 0.3) -- never instant, never at the end
	return { duration = duration, zoneStart = zoneStart, zoneWidth = zoneWidth }
end

local function makeSound(part, speed, volume)
	local s = Instance.new("Sound")
	s.SoundId = "rbxasset://sounds/electronicpingshort.wav" -- built-in, no asset needed
	s.PlaybackSpeed = speed
	s.Volume = volume
	s.RollOffMaxDistance = 90
	s.Parent = part
	return s
end

-- descending three-tone klaxon — audible rooms away, and the SENTINEL "hears" it too
local function playAlarm(entry)
	task.spawn(function()
		for _, speed in { 0.55, 0.42, 0.3 } do
			entry.alarm.PlaybackSpeed = speed
			entry.alarm:Play()
			task.wait(0.22)
		end
	end)
end

local function setStationState(part, entry, stateName)
	if stateName == "active" then
		entry.active = true
		part.Color = COLOR_ACTIVE
		part.Material = Enum.Material.Neon
		entry.light.Enabled = true
		entry.light.Color = COLOR_ACTIVE
		entry.prompt.Enabled = true
	elseif stateName == "working" then
		part.Color = COLOR_WORKING
		part.Material = Enum.Material.Neon
		entry.light.Enabled = true
		entry.light.Color = COLOR_WORKING
		entry.prompt.Enabled = false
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

local function endSession(part, entry, notifyClient)
	local session = entry.session
	if not session then
		return
	end
	entry.session = nil
	session.cancelled = true
	if notifyClient and session.player.Parent then
		TaskUpdate:FireClient(session.player, "cancel")
	end
	if entry.active then
		setStationState(part, entry, "active")
	end
end

local function sessionValid(part, entry, session)
	if session.cancelled or not entry.active or entry.session ~= session then
		return false
	end
	local char = session.player.Parent and session.player.Character
	local hrp = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not hrp or not hum or hum.Health <= 0 or char:GetAttribute("Hidden") then
		return false
	end
	return (hrp.Position - part.Position).Magnitude <= SESSION_MAX_DIST
end

local function runSession(part, entry, player)
	local session = { player = player, check = nil, checkStart = 0, result = nil, cancelled = false }
	entry.session = session
	setStationState(part, entry, "working")
	TaskUpdate:FireClient(player, "begin", {
		name = part:GetAttribute("TaskName") or "Maintenance",
		total = entry.checksNeeded,
		done = entry.checksDone,
	})

	while sessionValid(part, entry, session) and entry.checksDone < entry.checksNeeded do
		-- calibration pause: randomized so every check demands fresh attention
		local pauseEnds = os.clock() + 0.6 + math.random() * 0.9
		while os.clock() < pauseEnds do
			task.wait(0.1)
			if not sessionValid(part, entry, session) then
				endSession(part, entry, true)
				return
			end
		end

		local check = rollCheck()
		session.result = nil
		session.check = check
		session.checkStart = os.clock()
		TaskUpdate:FireClient(player, "check", {
			index = entry.checksDone + 1,
			total = entry.checksNeeded,
			duration = check.duration,
			zoneStart = check.zoneStart,
			zoneWidth = check.zoneWidth,
		})

		-- wait for the press, or for the needle to run off the end
		while session.result == nil and os.clock() - session.checkStart < check.duration + 0.3 do
			task.wait(0.03)
			if not sessionValid(part, entry, session) then
				endSession(part, entry, true)
				return
			end
		end
		session.check = nil

		if session.result == "hit" then
			entry.checksDone += 1
			entry.blip:Play()
			TaskUpdate:FireClient(player, "hit", { done = entry.checksDone, total = entry.checksNeeded })
		else
			-- FAULT: lose a locked stage, and the klaxon tells IT where you are
			entry.checksDone = math.max(0, entry.checksDone - 1)
			playAlarm(entry)
			if _G.EntityAlarm then
				_G.EntityAlarm(part.Position)
			end
			TaskUpdate:FireClient(player, "fault", { done = entry.checksDone, total = entry.checksNeeded })
			task.wait(FAULT_LOCKOUT)
		end
	end

	if entry.active and entry.checksDone >= entry.checksNeeded then
		session.cancelled = true
		entry.session = nil
		setStationState(part, entry, "done")
		entry.ding:Play()
		TaskUpdate:FireClient(player, "done")
		if _G.TaskCompleted then
			_G.TaskCompleted()
		end
		if _G.StatsTaskDone then
			_G.StatsTaskDone(player) -- lifetime task counter (StatsService)
		end
		if _G.EntityNoise then
			_G.EntityNoise(part.Position) -- the machinery makes noise; it heard that
		end
	else
		endSession(part, entry, true)
	end
end

-- The press: server-side timing from when the check was issued, with a
-- round-trip latency allowance so honest players aren't punished for ping.
TaskUpdate.OnServerEvent:Connect(function(player, action)
	if action ~= "press" then
		return
	end
	for _, entry in stations do
		local session = entry.session
		if session and session.player == player then
			local check = session.check
			if check and session.result == nil then
				local ping = 0
				pcall(function()
					ping = player:GetNetworkPing()
				end)
				local elapsed = os.clock() - session.checkStart - math.min(ping * 2, 0.35)
				local frac = elapsed / check.duration
				local hit = frac >= check.zoneStart - CHECK_GRACE
					and frac <= check.zoneStart + check.zoneWidth + CHECK_GRACE
				session.result = hit and "hit" or "miss"
			end
			break
		end
	end
end)

local function setupStation(part)
	if stations[part] then
		return
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Begin Calibration"
	prompt.ObjectText = part:GetAttribute("TaskName") or "Maintenance"
	prompt.HoldDuration = 0.4 -- just enough to not trigger by accident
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
	light.Parent = part

	local entry = {
		prompt = prompt,
		light = light,
		active = false,
		checksDone = 0,
		checksNeeded = math.max(1, part:GetAttribute("Checks") or 3),
		session = nil,
		ding = makeSound(part, 1, 0.8),
		blip = makeSound(part, 1.5, 0.7),
		alarm = makeSound(part, 0.5, 1.4),
	}
	stations[part] = entry
	setStationState(part, entry, "idle")

	prompt.Triggered:Connect(function(byPlayer)
		if not entry.active or entry.session then
			return
		end
		local char = byPlayer.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 or char:GetAttribute("Hidden") then
			return
		end
		task.spawn(runSession, part, entry, byPlayer)
	end)
end

--[[
	Called by GameManager at the start of each night.
	Resets every station (dropping any running sequence) and activates
	`count` random ones. Returns how many were actually activated.
]]
function _G.ActivateStations(count)
	local pool = {}
	for part, entry in stations do
		endSession(part, entry, true)
		entry.checksDone = 0
		entry.checksNeeded = math.max(1, part:GetAttribute("Checks") or 3)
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
