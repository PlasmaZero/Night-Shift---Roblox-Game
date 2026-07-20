--[[
	LightFlicker (Script -> ServerScriptService)
	Any Light instance tagged "FlickerLight" randomly flickers. MapBuilder tags
	~30% of the ceiling fixtures it builds. Pauses during blackouts
	(workspace attribute "Blackout", set by NightEvents).

	Also: the SENTINEL kills the lights around it. Ceiling fixtures within
	DARK_RANGE of the entity go dead until it moves on — the room dying
	around you IS the warning it's here. (Marked with the "EntityDark"
	attribute so the flicker loop doesn't relight them.)
]]

local CollectionService = game:GetService("CollectionService")

local DARK_RANGE = 22 -- studs around the SENTINEL where fixtures die

local watched = {}

local function watch(light)
	if watched[light] then
		return
	end
	watched[light] = true
	task.spawn(function()
		while light.Parent do
			task.wait(math.random(2, 9))
			local fixture = light.Parent
			if workspace:GetAttribute("Blackout") or (fixture and fixture:GetAttribute("EntityDark")) then
				continue -- stay dark, don't fight NightEvents / the entity aura
			end
			for _ = 1, math.random(2, 6) do
				light.Enabled = false
				task.wait(math.random(30, 120) / 1000)
				light.Enabled = true
				task.wait(math.random(30, 120) / 1000)
			end
		end
		watched[light] = nil
	end)
end

for _, light in CollectionService:GetTagged("FlickerLight") do
	watch(light)
end
CollectionService:GetInstanceAddedSignal("FlickerLight"):Connect(watch)

-- ----------------------- the SENTINEL's darkness aura -----------------------

task.spawn(function()
	local darkened = {} -- [fixture part] = true while the entity holds it dead
	while true do
		task.wait(0.25)
		if workspace:GetAttribute("Blackout") then
			continue -- during blackouts NightEvents owns every fixture
		end
		local entity = workspace:FindFirstChild("Entity")
		local entityRoot = entity and entity:FindFirstChild("HumanoidRootPart")
		local facility = workspace:FindFirstChild("Facility")
		local lightsFolder = facility and facility:FindFirstChild("Lights")
		if not entityRoot or not lightsFolder then
			continue
		end
		for _, fixture in lightsFolder:GetChildren() do
			local light = fixture:FindFirstChildWhichIsA("Light")
			if not light then
				continue
			end
			local near = (fixture.Position - entityRoot.Position).Magnitude < DARK_RANGE
			if near then
				if not darkened[fixture] then
					darkened[fixture] = true
					fixture:SetAttribute("EntityDark", true)
				end
				-- re-assert every tick: a blackout ending relights everything
				if light.Enabled then
					light.Enabled = false
					fixture.Material = Enum.Material.SmoothPlastic
				end
			elseif darkened[fixture] then
				darkened[fixture] = nil
				fixture:SetAttribute("EntityDark", nil)
				light.Enabled = true
				fixture.Material = Enum.Material.Neon
			end
		end
	end
end)
