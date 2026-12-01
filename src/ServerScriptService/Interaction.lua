local Interaction = {}

function Interaction.LivingCharacter(player)
	if player:GetAttribute("RoundRole") ~= "Crew" then
		return nil
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if humanoid and humanoid.Health > 0 and root then
		return character, root, humanoid
	end
	return nil
end

function Interaction.CanReach(character, root, part, position, distance)
	if (root.Position - position).Magnitude > distance then
		return false
	end
	local head = character:FindFirstChild("Head") or root
	local filter = RaycastParams.new()
	filter.FilterType = Enum.RaycastFilterType.Exclude
	filter.FilterDescendantsInstances = { character, part }
	filter.RespectCanCollide = true
	return workspace:Raycast(head.Position, position - head.Position, filter) == nil
end

return Interaction
