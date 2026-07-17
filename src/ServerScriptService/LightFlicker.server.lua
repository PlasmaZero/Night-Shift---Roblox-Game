--[[
	LightFlicker (Script -> ServerScriptService)
	Any Light instance tagged "FlickerLight" randomly flickers. MapBuilder tags
	~30% of the ceiling fixtures it builds. Pauses during blackouts
	(workspace attribute "Blackout", set by NightEvents).
]]

local CollectionService = game:GetService("CollectionService")

local watched = {}

local function watch(light)
	if watched[light] then
		return
	end
	watched[light] = true
	task.spawn(function()
		while light.Parent do
			task.wait(math.random(2, 9))
			if workspace:GetAttribute("Blackout") then
				continue -- stay dark, don't fight NightEvents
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
