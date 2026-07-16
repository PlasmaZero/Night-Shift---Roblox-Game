--[[
	LightFlicker (Script -> ServerScriptService)
	Any light tagged "FlickerLight" randomly flickers.
]]

local CollectionService = game:GetService("CollectionService")

for _, light in CollectionService:GetTagged("FlickerLight") do
	task.spawn(function()
		while light.Parent do
			task.wait(math.random(2, 9))
			for _ = 1, math.random(2, 6) do
				light.Enabled = false
				task.wait(math.random(30, 120) / 1000)
				light.Enabled = true
				task.wait(math.random(30, 120) / 1000)
			end
		end
	end)
end
