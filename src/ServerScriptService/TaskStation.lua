local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Interaction = require(script.Parent.Interaction)
local RoundState = require(script.Parent.RoundState)
local Rules = require(ReplicatedStorage:WaitForChild("GameRules"))
local TaskUpdate = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("TaskUpdate")

local TaskStation = {}
local stations, sessions = {}, {}
local world, onCountChanged, onComplete, onNoise
local remaining = 0
local activeNight = 1
local nextId = 0
local rng = Random.new()

local COLORS = {
	IDLE = Color3.fromRGB(20, 26, 36),
	ACTIVE = Color3.fromRGB(255, 70, 60),
	IN_USE = Color3.fromRGB(255, 170, 50),
	COMPLETE = Color3.fromRGB(60, 200, 90),
}

local function allocateId()
	nextId += 1
	return nextId
end

local function stationName(part)
	local name = part:GetAttribute("TaskName")
	return if type(name) == "string" and name ~= "" then name else "Maintenance"
end

local function checkCount(part)
	local count = part:GetAttribute("Checks")
	return if type(count) == "number" and count == count then math.clamp(math.floor(count), 1, 8) else 3
end

local function canBypass(entry)
	return Rules.CanBypass(activeNight, entry.total - entry.done, entry.bypassUsed)
end

local function setStatus(entry, status)
	entry.status = status
	entry.part:SetAttribute("StationState", status)
	entry.prompt.Enabled = status == "ACTIVE"
	local offerBypass = entry.prompt.Enabled and canBypass(entry)
	entry.prompt.UIOffset = if offerBypass then Vector2.new(0, -45) else Vector2.zero
	entry.bypassPrompt.Enabled = offerBypass

	if entry.light then
		entry.light.Enabled = status ~= "IDLE"
		entry.light.Color = COLORS[status]
	end
	if world.prototype then
		entry.part.Color = COLORS[status]
		entry.part.Material = if status == "IDLE" then Enum.Material.Glass else Enum.Material.Neon
	end
end

local function endSession(session, message)
	local entry, player = session.entry, session.player
	if entry.session ~= session then
		return
	end
	entry.session = nil
	sessions[player] = nil
	if message and player.Parent == Players then
		TaskUpdate:FireClient(player, message, { sessionId = session.id })
	end
	if entry.status == "IN_USE" then
		setStatus(entry, "ACTIVE")
	end
end

local function canContinue(session)
	local state = RoundState.Get()
	local entry = session.entry
	if entry.session ~= session or state.id ~= session.roundId or state.phase ~= "TASKS"
		or not entry.part:IsDescendantOf(world.facility) then
		return false
	end
	local character, root = Interaction.LivingCharacter(session.player)
	return character == session.character and not character:GetAttribute("Hidden")
		and Interaction.CanReach(character, root, entry.part, entry.part.Position, 10)
end

local function makeSound(part, speed, volume)
	local sound = Instance.new("Sound")
	sound.SoundId = "rbxasset://sounds/electronicpingshort.wav"
	sound.PlaybackSpeed = speed
	sound.Volume = volume
	sound.RollOffMaxDistance = 90
	sound.Parent = part
	return sound
end

local function runSession(session)
	local entry, player = session.entry, session.player
	while canContinue(session) do
		task.wait(rng:NextNumber(0.35, 0.75))
		if not canContinue(session) then
			break
		end

		local duration, width = Rules.Calibration(activeNight, session.bypass)
		local check = {
			id = allocateId(),
			startsAt = workspace:GetServerTimeNow() + 0.4,
			duration = duration,
			zoneStart = rng:NextNumber(0.30, 0.92 - width),
			zoneWidth = width,
		}
		session.check = check
		TaskUpdate:FireClient(player, "check", {
			sessionId = session.id, checkId = check.id, startsAt = check.startsAt,
			duration = duration, zoneStart = check.zoneStart, zoneWidth = width,
			index = if session.bypass then 1 else entry.done + 1,
			total = if session.bypass then 1 else entry.total,
		})

		local expiresAt = check.startsAt + duration + 0.20
		repeat
			task.wait(0.06)
		until check.hit ~= nil or workspace:GetServerTimeNow() >= expiresAt or not canContinue(session)

		if not canContinue(session) then
			break
		end
		session.check = nil
		if check.hit then
			entry.done = if session.bypass then entry.total else entry.done + 1
			entry.blip:Play()
			TaskUpdate:FireClient(player, "hit", { sessionId = session.id, done = entry.done, total = entry.total })
			if entry.done >= entry.total then
				setStatus(entry, "COMPLETE")
				endSession(session, "done")
				entry.ding:Play()
				onComplete(player)
				onNoise(entry.part.Position, false)
				remaining -= 1
				onCountChanged(remaining)
				return
			end
		else
			entry.done = math.max(0, entry.done - 1)
			entry.alarm:Play()
			onNoise(entry.part.Position, true)
			TaskUpdate:FireClient(player, "fault", { sessionId = session.id, done = entry.done, total = entry.total })
			task.wait(1.05)
			if session.bypass then
				break
			end
		end
	end
	endSession(session, "cancel")
end

local function makePrompt(part, name, action)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = name
	prompt.ActionText = action
	prompt.ObjectText = stationName(part)
	prompt.HoldDuration = 0.35
	prompt.MaxActivationDistance = 8
	prompt.RequiresLineOfSight = true
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
	prompt.Enabled = false
	prompt.Parent = part
	return prompt
end

local function beginSession(entry, player, bypass)
	local state = RoundState.Get()
	if state.phase ~= "TASKS" or entry.status ~= "ACTIVE" or sessions[player]
		or (bypass and not canBypass(entry)) or not entry.part:IsDescendantOf(world.facility) then
		return
	end
	local part = entry.part
	local character, root = Interaction.LivingCharacter(player)
	if not character or character:GetAttribute("Hidden")
		or not Interaction.CanReach(character, root, part, part.Position, entry.prompt.MaxActivationDistance + 1) then
		return
	end
	local session = { id = allocateId(), entry = entry, player = player, character = character, roundId = state.id, bypass = bypass }
	entry.session = session
	sessions[player] = session
	if bypass then
		entry.bypassUsed = true
		entry.alarm:Play()
		onNoise(part.Position, true)
	end
	setStatus(entry, "IN_USE")
	TaskUpdate:FireClient(player, "begin", {
		sessionId = session.id, name = stationName(part), done = entry.done, total = entry.total, bypass = bypass,
	})
	task.spawn(runSession, session)
end

local function setupStation(part)
	if stations[part] or not part:IsA("BasePart") or not part:IsDescendantOf(world.facility) then
		return
	end
	local prompt = makePrompt(part, "CalibrationPrompt", "Begin Calibration")
	local bypassPrompt = makePrompt(part, "BypassPrompt", "Bypass (Loud)")
	bypassPrompt.UIOffset = Vector2.new(0, 45)
	bypassPrompt.KeyboardKeyCode = Enum.KeyCode.R
	bypassPrompt.GamepadKeyCode = Enum.KeyCode.ButtonL1
	bypassPrompt.HoldDuration = 0.65

	local light = part:FindFirstChild("StatusLight")
	if world.prototype then
		light = Instance.new("PointLight")
		light.Name = "CalibrationGlow"
		light.Range = 12
		light.Brightness = 1.2
		light.Parent = part
	end

	local entry = {
		part = part, prompt = prompt, bypassPrompt = bypassPrompt, light = light and light:IsA("Light") and light or nil,
		done = 0, total = checkCount(part),
		blip = makeSound(part, 1.5, 0.7), ding = makeSound(part, 1, 0.8), alarm = makeSound(part, 0.42, 1.4),
	}
	stations[part] = entry
	setStatus(entry, "IDLE")
	prompt.Triggered:Connect(function(player)
		beginSession(entry, player, false)
	end)
	bypassPrompt.Triggered:Connect(function(player)
		beginSession(entry, player, true)
	end)
end

local function removeStation(part)
	local entry = stations[part]
	if not entry then
		return
	end
	local wasActive = entry.status == "ACTIVE" or entry.status == "IN_USE"
	if entry.session then
		endSession(entry.session, "cancel")
	end
	setStatus(entry, "IDLE")
	stations[part] = nil
	entry.prompt:Destroy()
	entry.bypassPrompt:Destroy()
	entry.blip:Destroy()
	entry.ding:Destroy()
	entry.alarm:Destroy()
	if world.prototype and entry.light then
		entry.light:Destroy()
	end

	if wasActive and RoundState.Get().phase == "TASKS" then
		for _, replacement in stations do
			if replacement.status == "IDLE" and replacement.part:IsDescendantOf(world.facility) then
				setStatus(replacement, "ACTIVE")
				return
			end
		end
		remaining -= 1
		onCountChanged(remaining)
	end
end

function TaskStation.Start(level, countChanged, completed, heard)
	world, onCountChanged, onComplete, onNoise = level, countChanged, completed, heard
	for _, part in CollectionService:GetTagged("TaskStation") do
		setupStation(part)
	end
	CollectionService:GetInstanceAddedSignal("TaskStation"):Connect(setupStation)
	CollectionService:GetInstanceRemovedSignal("TaskStation"):Connect(removeStation)
	Players.PlayerRemoving:Connect(function(player)
		if sessions[player] then
			endSession(sessions[player])
		end
	end)

	TaskUpdate.OnServerEvent:Connect(function(player, action, sessionId, checkId)
		local session = sessions[player]
		if not session or session.id ~= sessionId then
			return
		end
		if action == "leave" then
			endSession(session, "cancel")
			return
		end

		local check = session.check
		if action ~= "press" or not check or check.id ~= checkId or check.hit ~= nil then
			return
		end
		if not canContinue(session) then
			endSession(session, "cancel")
			return
		end

		local pingAllowance = math.clamp(player:GetNetworkPing() / 2, 0, 0.18)
		local elapsed = workspace:GetServerTimeNow() - check.startsAt
		if elapsed < 0 then
			return
		end
		check.hit = Rules.CalibrationHit(math.max(0, elapsed - pingAllowance), check.duration, check.zoneStart, check.zoneWidth)
	end)
end

function TaskStation.Reset()
	remaining = 0
	for _, entry in stations do
		if entry.session then
			endSession(entry.session, "cancel")
		end
		setStatus(entry, "IDLE")
	end
end

function TaskStation.Activate(night, crewSize)
	activeNight = night
	TaskStation.Reset()
	local pool = {}
	for _, entry in stations do
		if entry.part:IsDescendantOf(world.facility) then
			entry.done = 0
			entry.total = checkCount(entry.part)
			entry.bypassUsed = false
			entry.prompt.ObjectText = stationName(entry.part)
			entry.bypassPrompt.ObjectText = entry.prompt.ObjectText
			table.insert(pool, entry)
		end
	end
	for index = #pool, 2, -1 do
		local other = rng:NextInteger(1, index)
		pool[index], pool[other] = pool[other], pool[index]
	end
	remaining = Rules.TaskCount(night, crewSize, #pool)
	for index = 1, remaining do
		setStatus(pool[index], "ACTIVE")
	end
	return remaining
end

return TaskStation
