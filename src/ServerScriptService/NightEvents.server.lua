--[[
	NightEvents (Script -> ServerScriptService)
	Facility power events that keep nights unpredictable:

	  - Random blackouts (night 2+): the main lights cut out for a few
	    seconds and the red emergency lights kick in. Later nights black out
	    longer and more often.
	  - ESCAPE finale: the moment the last task completes, the power dies for
	    the whole run back to the elevator — red light only.

	Publishes workspace attribute "Blackout" (bool) — the HUD warns from it and
	LightFlicker pauses during it.

	Reads workspace/Facility/Lights + workspace/Facility/EmergencyLights
	(built by MapBuilder) and _G.GameState (GameManager).
]]

local FLICKER_SUPPRESS_ATTR = "Blackout"

local facility = workspace:WaitForChild("Facility")
local lightsFolder = facility:WaitForChild("Lights")
local emergencyFolder = facility:WaitForChild("EmergencyLights")

local function setBlackout(active)
	workspace:SetAttribute(FLICKER_SUPPRESS_ATTR, active)
	for _, fixture in lightsFolder:GetChildren() do
		local dead = fixture:GetAttribute("Dead") == true -- broken fixtures stay broken
		local light = fixture:FindFirstChildWhichIsA("Light")
		if light then
			light.Enabled = not active and not dead
		end
		if fixture.Name == "LightFixture" then
			fixture.Material = (active or dead) and Enum.Material.SmoothPlastic or Enum.Material.Neon
		end
	end
	for _, casing in emergencyFolder:GetChildren() do
		local light = casing:FindFirstChildWhichIsA("Light")
		if light then
			light.Enabled = active
		end
	end
end

local function gameState()
	return _G.GameState or { Night = 1, Phase = "PREP", Active = false }
end

local escapeBlackout = false

-- ESCAPE finale: sustained blackout while the phase lasts
task.spawn(function()
	while true do
		task.wait(0.25)
		local inEscape = gameState().Phase == "ESCAPE"
		if inEscape and not escapeBlackout then
			escapeBlackout = true
			setBlackout(true)
		elseif not inEscape and escapeBlackout then
			escapeBlackout = false
			setBlackout(false)
		end
	end
end)

-- random blackouts from night 2 on
task.spawn(function()
	while true do
		local night = gameState().Night or 1
		task.wait(math.random(45, 80) - night * 4)
		local state = gameState()
		if state.Active and (state.Night or 1) >= 2 and not escapeBlackout then
			setBlackout(true)
			task.wait(5 + (state.Night or 1) * 2)
			if not escapeBlackout then
				setBlackout(false)
			end
		end
	end
end)
