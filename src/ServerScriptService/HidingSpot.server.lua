--[[
	HidingSpot (Script -> ServerScriptService)
	Any part tagged "HidingSpot" becomes an enter/exit locker. MapBuilder tags
	each locker's DOOR, so the prompt can require line of sight and never
	bleeds through walls; the door's "HideCFrame" attribute (optional) is
	where the hider actually stands — inside the hollow shell, eyes at the
	vent slit.

	Hidden players get a "Hidden" attribute on their character:
	  - EntityAI stops seeing/hearing them
	  - SprintService blocks sprinting (and stamina regens meanwhile)

	Anti-cheese: you can't dive into a locker while the entity is right on top
	of you — it already saw you.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local ENTITY_TOO_CLOSE = 9 -- studs; can't start hiding with it this near

local function entityDistanceTo(position)
	local entity = workspace:FindFirstChild("Entity")
	local root = entity and entity:FindFirstChild("HumanoidRootPart")
	if root then
		return (root.Position - position).Magnitude
	end
	return math.huge
end

local function setupLocker(part)
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = "Hide"
	prompt.ObjectText = "Locker"
	prompt.HoldDuration = 0.5
	prompt.RequiresLineOfSight = true -- the tag is on the door, so this never shows through walls
	prompt.MaxActivationDistance = 6
	prompt.Parent = part

	local occupant = nil -- Player currently inside
	local occupantConns = {}

	local function release(exitThroughDoor)
		local player = occupant
		occupant = nil
		for _, conn in occupantConns do
			conn:Disconnect()
		end
		table.clear(occupantConns)
		prompt.ActionText = "Hide"
		prompt.RequiresLineOfSight = true

		local char = player and player.Character
		if char then
			char:SetAttribute("Hidden", false)
			local hrp = char:FindFirstChild("HumanoidRootPart")
			if hrp then
				hrp.Anchored = false
				if exitThroughDoor then
					hrp.CFrame = part.CFrame + part.CFrame.LookVector * 3
				end
			end
		end
	end

	prompt.Triggered:Connect(function(player)
		local char = player.Character
		local hrp = char and char:FindFirstChild("HumanoidRootPart")
		local humanoid = char and char:FindFirstChildOfClass("Humanoid")
		if not hrp or not humanoid or humanoid.Health <= 0 then
			return
		end

		if occupant == nil then
			if entityDistanceTo(part.Position) < ENTITY_TOO_CLOSE then
				return -- it's right there — no free escapes
			end
			occupant = player
			char:SetAttribute("Hidden", true)
			hrp.CFrame = part:GetAttribute("HideCFrame") or part.CFrame -- inside the shell
			hrp.Anchored = true
			prompt.ActionText = "Exit"
			prompt.RequiresLineOfSight = false -- the occupant is behind the door; keep Exit visible

			-- never leave a locker latched to a dead/gone occupant
			table.insert(occupantConns, humanoid.Died:Connect(function()
				release(false)
			end))
			table.insert(occupantConns, char.AncestryChanged:Connect(function(_, parent)
				if parent == nil then
					release(false)
				end
			end))
			table.insert(occupantConns, Players.PlayerRemoving:Connect(function(leaving)
				if leaving == occupant then
					release(false)
				end
			end))
		elseif occupant == player then
			release(true)
		end
	end)
end

for _, part in CollectionService:GetTagged("HidingSpot") do
	setupLocker(part)
end
CollectionService:GetInstanceAddedSignal("HidingSpot"):Connect(setupLocker)
