-- Publish room names for the current repair orders, including rooms outside a client's streaming radius.
local CollectionService = game:GetService("CollectionService")
local facility = workspace:WaitForChild("Facility")
local tracked = {}
local pending = false

local prototypeRooms = {
	AtriumFloor = "Atrium", ElevatorFloor = "Elevator", MainHallFloor = "Main Hall",
	CentralCorridorFloor = "Central Corridor", BackCorridorFloor = "Back Corridor",
	BioLabFloor = "Bio Lab", ReactorCoreFloor = "Reactor Core", ControlRoomFloor = "Control Room",
	ServerFarmFloor = "Server Farm", PowerNexusFloor = "Power Nexus",
}

local function roomFloors()
	local floors = {}
	local architecture = facility:FindFirstChild("Architecture")
	if architecture then
		for _, room in ipairs(architecture:GetChildren()) do
			local floor = room:FindFirstChild("Floor")
			if floor and floor:IsA("BasePart") then
				local label = room.Name:gsub("^%d+%s+", "")
				if label:match("%S") then floors[floor] = label end
			end
		end
	elseif workspace:GetAttribute("WorldSource") == "Prototype" then
		for name, label in pairs(prototypeRooms) do
			local floor = facility:FindFirstChild(name, true)
			if floor and floor:IsA("BasePart") then floors[floor] = label end
		end
	end
	return floors
end

local function location(panel, floors)
	local override = panel:GetAttribute("TaskRoom")
	if type(override) == "string" and override:match("%S") then return override end
	local best, nearest
	for floor, label in pairs(floors) do
		local p = floor.CFrame:PointToObjectSpace(panel.Position)
		local height = p.Y - floor.Size.Y / 2
		if math.abs(p.X) <= floor.Size.X / 2 + 0.1 and math.abs(p.Z) <= floor.Size.Z / 2 + 0.1
			and height >= -0.5 and height <= 24 then
			local distance = math.abs(height)
			if not nearest or distance < nearest or (distance == nearest and label < best) then
				best, nearest = label, distance
			end
		end
	end
	if best then return best end
	local name = panel:GetAttribute("TaskName")
	if type(name) == "string" and name:match("%S") then return name end
	return "Maintenance"
end

local function summarize(counts)
	local names = {}
	for name in pairs(counts) do table.insert(names, name) end
	table.sort(names)
	for i, name in ipairs(names) do
		if counts[name] > 1 then names[i] = ("%s (×%d)"):format(name, counts[name]) end
	end
	return table.concat(names, "  ·  ")
end

local function publish()
	local open, busy = {}, {}
	local floors = roomFloors()
	for panel in pairs(tracked) do
		local state = panel:GetAttribute("StationState")
		if panel:IsDescendantOf(facility) and (state == "ACTIVE" or state == "IN_USE") then
			local bucket = state == "ACTIVE" and open or busy
			local name = location(panel, floors)
			bucket[name] = (bucket[name] or 0) + 1
		end
	end
	local line = ""
	if next(open) then
		line = "Open repairs  ·  " .. summarize(open)
	elseif next(busy) then
		line = "Crew repairing  ·  " .. summarize(busy)
	end
	if workspace:GetAttribute("CrewRepairSites") ~= line then workspace:SetAttribute("CrewRepairSites", line) end
end

local function queue()
	if pending then return end
	pending = true
	task.defer(function()
		pending = false
		publish()
	end)
end

local function add(panel)
	if tracked[panel] or not panel:IsA("BasePart") then return end
	tracked[panel] = {
		panel:GetAttributeChangedSignal("StationState"):Connect(queue),
		panel:GetAttributeChangedSignal("TaskRoom"):Connect(queue),
		panel:GetAttributeChangedSignal("TaskName"):Connect(queue),
		panel.AncestryChanged:Connect(queue),
	}
	queue()
end

local function remove(panel)
	local connections = tracked[panel]
	if not connections then return end
	for _, connection in ipairs(connections) do connection:Disconnect() end
	tracked[panel] = nil
	queue()
end

CollectionService:GetInstanceAddedSignal("TaskStation"):Connect(add)
CollectionService:GetInstanceRemovedSignal("TaskStation"):Connect(remove)
workspace:GetAttributeChangedSignal("WorldSource"):Connect(queue)
for _, panel in ipairs(CollectionService:GetTagged("TaskStation")) do add(panel) end
queue()
