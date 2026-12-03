local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local World = require(script.Parent.World)
local RoundState = require(script.Parent.RoundState)
local Interaction = require(script.Parent.Interaction)

local world = World.Get()
if not world then
	return
end

local lockers, occupiedBy = {}, {}
local MAX_REACH = 7
local DANGER_DISTANCE = 9

local function release(entry, exit)
	local occupant = entry.occupant
	if not occupant then
		return
	end
	entry.occupant = nil
	occupiedBy[occupant.player] = nil
	for _, connection in occupant.connections do
		connection:Disconnect()
	end
	entry.prompt.ActionText = "Hide"
	entry.part:SetAttribute("OccupantUserId", nil)
	entry.part:SetAttribute("Occupied", false)

	local character, root = occupant.character, occupant.root
	if character.Parent and root.Parent then
		character:SetAttribute("Hidden", false)
		root.Anchored = occupant.wasAnchored
		if exit and occupant.player.Character == character then
			root.CFrame = occupant.exitCFrame
		end
	end
end

local function setup(part)
	if lockers[part] or not part:IsA("BasePart") or not part:IsDescendantOf(world.facility) then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "PodPrompt"
	prompt.ActionText = "Hide"
	prompt.ObjectText = "Maintenance Pod"
	prompt.HoldDuration = 0.45
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = MAX_REACH
	prompt.Parent = part

	local entry = { part = part, prompt = prompt }
	lockers[part] = entry
	part:SetAttribute("OccupantUserId", nil)
	part:SetAttribute("Occupied", false)
	prompt.Triggered:Connect(function(player)
		local character, root, humanoid = Interaction.LivingCharacter(player)
		if not character or (root.Position - part.Position).Magnitude > MAX_REACH + 1 then
			return
		end
		if entry.occupant then
			if entry.occupant.character == character then
				release(entry, true)
			end
			return
		end
		local phase = RoundState.Get().phase
		if (phase ~= "PREP" and not RoundState.IsActive()) or occupiedBy[player] or root.Anchored then
			return
		end
		local door = part:FindFirstChild("Entry")
		local exitCFrame = if door and door:IsA("Attachment") then door.WorldCFrame else part.CFrame + part.CFrame.LookVector * 4
		if not Interaction.CanReach(character, root, part, exitCFrame.Position, 6) then
			return
		end
		if RoundState.IsActive() and (root.Position - world.root.Position).Magnitude < DANGER_DISTANCE
			and Interaction.CanReach(character, root, world.entity, world.head.Position, DANGER_DISTANCE + 5) then
			return
		end
		local occupant = {
			player = player, character = character, root = root, wasAnchored = root.Anchored,
			exitCFrame = exitCFrame, connections = {},
		}
		entry.occupant = occupant
		occupiedBy[player] = entry
		part:SetAttribute("OccupantUserId", player.UserId)
		part:SetAttribute("Occupied", true)
		character:SetAttribute("Hidden", true)
		root.CFrame = part.CFrame
		root.Anchored = true
		prompt.ActionText = "Exit"

		table.insert(occupant.connections, humanoid.Died:Connect(function()
			release(entry, false)
		end))
		table.insert(occupant.connections, player.CharacterRemoving:Connect(function(leaving)
			if leaving == character then
				release(entry, false)
			end
		end))
		table.insert(occupant.connections, player:GetAttributeChangedSignal("RoundRole"):Connect(function()
			if player:GetAttribute("RoundRole") ~= "Crew" then
				release(entry, false)
			end
		end))
	end)
end

Players.PlayerRemoving:Connect(function(player)
	if occupiedBy[player] then
		release(occupiedBy[player], false)
	end
end)
CollectionService:GetInstanceAddedSignal("HidingSpot"):Connect(setup)
CollectionService:GetInstanceRemovedSignal("HidingSpot"):Connect(function(part)
	local entry = lockers[part]
	if entry then
		release(entry, true)
		entry.prompt:Destroy()
		lockers[part] = nil
	end
end)
for _, part in CollectionService:GetTagged("HidingSpot") do
	setup(part)
end
