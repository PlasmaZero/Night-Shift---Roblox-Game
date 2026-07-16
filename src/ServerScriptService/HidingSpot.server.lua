--[[
	HidingSpot (Script -> ServerScriptService)
	Any part tagged "HidingSpot" becomes an enter/exit locker.
	Hidden players get a "Hidden" attribute on their character,
	which the EntityAI targeting check respects.
]]

local CollectionService = game:GetService("CollectionService")

local function setupLocker(part)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Hide"
	prompt.ObjectText = "Locker"
	prompt.HoldDuration = 0.5
	prompt.Parent = part

	local occupant = nil

	prompt.Triggered:Connect(function(player)
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		if not hrp then return end

		if occupant == nil then
			occupant = player
			char:SetAttribute("Hidden", true)
			char:SetAttribute("PreHidePos", hrp.Position)
			hrp.CFrame = part.CFrame -- teleport inside
			hrp.Anchored = true
			prompt.ActionText = "Exit"
		elseif occupant == player then
			occupant = nil
			char:SetAttribute("Hidden", false)
			hrp.Anchored = false
			hrp.CFrame = part.CFrame + part.CFrame.LookVector * 4
			prompt.ActionText = "Hide"
		end
	end)
end

for _, part in CollectionService:GetTagged("HidingSpot") do
	setupLocker(part)
end
CollectionService:GetInstanceAddedSignal("HidingSpot"):Connect(setupLocker)
