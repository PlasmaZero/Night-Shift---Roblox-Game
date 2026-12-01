local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local World = require(script.Parent.World)
local RoundState = require(script.Parent.RoundState)
local Rules = require(ReplicatedStorage:WaitForChild("GameRules"))

local world = World.Get()
if not world then
	return
end

local rng = Random.new()
local fixtures, emergencyLights = {}, {}
local function register(folder, results, ordinary)
	if not folder then
		return
	end
	local function add(light)
		if light:IsA("Light") then
			results[light] = if ordinary then {
				part = light:FindFirstAncestorWhichIsA("BasePart"),
				initiallyOn = light.Enabled, brightness = light.Brightness, dipAt = 0, restoreAt = 0,
			} else true
		end
	end
	folder.DescendantAdded:Connect(add)
	folder.DescendantRemoving:Connect(function(light)
		results[light] = nil
	end)
	for _, descendant in folder:GetDescendants() do
		add(descendant)
	end
end

register(world.facility:FindFirstChild("Lights"), fixtures, true)
register(world.facility:FindFirstChild("EmergencyLights"), emergencyLights, false)

local DARK_RANGE = 22
local nextBlackout, blackoutUntil = math.huge, 0
local previousPhase, previousAttempt
workspace:SetAttribute("Blackout", false)

while true do
	local now = os.clock()
	local state = RoundState.Get()
	local difficulty = Rules.Difficulty(state.night)
	if state.phase ~= previousPhase or state.id ~= previousAttempt then
		previousPhase, previousAttempt = state.phase, state.id
		blackoutUntil = 0
		nextBlackout = if state.phase == "TASKS" and difficulty >= 2 then now + rng:NextNumber(38, 68) - difficulty * 3 else math.huge
	end
	if now >= nextBlackout then
		blackoutUntil = now + 5 + difficulty * 2
		nextBlackout = blackoutUntil + rng:NextNumber(36, 68) - difficulty * 3
	end
	local blackedOut = state.phase == "ESCAPE" or now < blackoutUntil
	if workspace:GetAttribute("Blackout") ~= blackedOut then
		workspace:SetAttribute("Blackout", blackedOut)
	end

	local active = RoundState.IsActive()
	for light, fixture in fixtures do
		local nearEntity = active and fixture.part and (fixture.part.Position - world.root.Position).Magnitude < DARK_RANGE
		local enabled = fixture.initiallyOn and not blackedOut and not nearEntity
		if light.Enabled ~= enabled then
			light.Enabled = enabled
		end
		if world.prototype and fixture.part then
			local material = if enabled then Enum.Material.Neon else Enum.Material.SmoothPlastic
			if fixture.part.Material ~= material then
				fixture.part.Material = material
			end
		end

		if CollectionService:HasTag(light, "FlickerLight") and active then
			-- An occasional dim pulse avoids strobing and cannot relight a blackout.
			if now >= fixture.dipAt then
				fixture.dipAt = now + rng:NextNumber(10, 26)
				fixture.restoreAt = now + 0.65
			end
			local brightness = if now < fixture.restoreAt then fixture.brightness * 0.42 else fixture.brightness
			if light.Brightness ~= brightness then
				light.Brightness = brightness
			end
		elseif light.Brightness ~= fixture.brightness then
			light.Brightness = fixture.brightness
		end
	end
	for light in emergencyLights do
		if light.Enabled ~= blackedOut then
			light.Enabled = blackedOut
		end
	end
	task.wait(0.23)
end
