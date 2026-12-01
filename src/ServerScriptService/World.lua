local CollectionService = game:GetService("CollectionService")

local World = {}
local cachedWorld, setupError

function World.Get()
	if cachedWorld or setupError then
		return cachedWorld, setupError
	end

	local timeout = os.clock() + 10
	while not workspace:GetAttribute("WorldSource") and os.clock() < timeout do
		task.wait(0.1)
	end
	if cachedWorld or setupError then
		return cachedWorld, setupError
	end
	if not workspace:GetAttribute("WorldSource") then
		setupError = "MapBuilder did not initialize. Check the server Output."
		return nil, setupError
	end

	local missing = {}
	local function get(parent, name, class)
		local child = parent and parent:FindFirstChild(name)
		if child and (not class or child:IsA(class)) then
			return child
		end
		table.insert(missing, (parent and parent.Name .. "/" or "") .. name .. (class and " (" .. class .. ")" or ""))
	end

	local facility = get(workspace, "Facility")
	if facility and not (facility:IsA("Folder") or facility:IsA("Model")) then
		table.insert(missing, "Facility must be a Folder or Model")
	end
	local entity = get(workspace, "Entity", "Model")
	local humanoid = entity and get(entity, "Humanoid", "Humanoid")
	local root = entity and get(entity, "HumanoidRootPart", "BasePart")
	local head = entity and get(entity, "Head", "BasePart")
	local waypointFolder = get(workspace, "Waypoints", "Folder")
	local spawn = get(workspace, "NightShiftSpawn", "SpawnLocation")
	local entitySpawn = get(workspace, "EntitySpawn", "BasePart")
	local exit = get(workspace, "ExitZone", "BasePart")
	local waypoints = {}
	if waypointFolder then
		for _, part in waypointFolder:GetChildren() do
			if part:IsA("BasePart") and part.Name:match("^WP%d+$") then
				table.insert(waypoints, part)
			end
		end
		table.sort(waypoints, function(a, b)
			return tonumber(a.Name:sub(3)) < tonumber(b.Name:sub(3))
		end)
		if #waypoints == 0 then
			table.insert(missing, "Waypoints/WP1 (at least one patrol BasePart)")
		end
		for index = 2, #waypoints do
			if tonumber(waypoints[index].Name:sub(3)) == tonumber(waypoints[index - 1].Name:sub(3)) then
				table.insert(missing, "Waypoints requires unique numeric suffixes")
				break
			end
		end
	end
	if root and root.Anchored then
		table.insert(missing, "Entity/HumanoidRootPart must be unanchored")
	end
	if spawn and not (spawn.Enabled and spawn.Neutral) then
		table.insert(missing, "NightShiftSpawn must be enabled and neutral")
	end
	local hasStation = false
	for _, station in CollectionService:GetTagged("TaskStation") do
		if station:IsA("BasePart") and facility and station:IsDescendantOf(facility) then
			hasStation = true
			break
		end
	end
	if not hasStation then
		table.insert(missing, "Facility needs at least one BasePart tagged TaskStation")
	end
	if #missing > 0 then
		setupError = table.concat(missing, ", ")
		return nil, setupError
	end

	cachedWorld = {
		prototype = workspace:GetAttribute("WorldSource") == "Prototype",
		facility = facility, entity = entity, humanoid = humanoid, root = root, head = head,
		spawn = spawn, entitySpawn = entitySpawn, exit = exit, waypoints = waypoints,
	}
	return cachedWorld
end

return World
