--[[
	MapBuilder (Script -> ServerScriptService)
	Builds the ENTIRE one-level facility in code at server start: floors, walls
	(with door cutouts), ceilings, lights, props, lockers, task stations,
	patrol waypoints, the hidden exit elevator, the spawn pad, and the Entity
	rig. No manual Studio building or tagging required.

	FLOOR PLAN (top-down, +Z is "north", 1 unit = 1 stud)

	         X=-100          X=-40 X=-10 X=10      X=60  X=80  X=100
	  Z=114                  ┌────────┐              ┌────────┐
	                         │BREAKER │              │SERVICE │   <- hidden exit
	                         │ (task) │              │ELEVATOR│      (Z 90..104)
	  Z=90   ┌───────────────┴───D────┴──────────────┴───D────┴──┐
	         │                BACK CORRIDOR                       │
	  Z=78   ├──────D─────────────┬═══┬─────────D─────────────────┤
	         │                    │ C │                           │
	         │    BOILER ROOM    D│ O │D       STORAGE            │
	         │  (valves/furnace)  │ R │   (crates/manifest)       │
	  Z=35   ├────D───────────────┤ R ├──────────────────D────────┤
	         │                    │ I │                           │
	         │    CAFETERIA      D│ D │D       OFFICES            │
	         │  (mop/counter)     │ O │   (server/reports)        │
	  Z=-10  ├───────D────────────┴═══┴────D─────────────────────┤
	         │                 MAIN HALL     (task: fire panel)   │
	  Z=-30  └───────────────┬────D────┬──────────────────────────┘
	                         │  LOBBY  │      (spawn, safe-ish)
	  Z=-60                  └─────────┘

	The exit is deliberately tucked away: a service elevator behind the far
	end of the back corridor. Its status light leaks green under the door
	when the escape opens.

	Everything position-driven below: see STATIONS (tasks), LOCKERS (hiding
	spots), WAYPOINTS (entity patrol), EMERGENCY_LIGHTS, and the props section.
	Move/add entries there to reshape the game.

	Creates (contract used by the other scripts):
	  workspace/Facility       - all built geometry (Structure/Lights/Props/...)
	  workspace/Waypoints      - patrol points folder        (EntityAI)
	  workspace/Entity         - the hunter rig              (EntityAI)
	  workspace/EntitySpawn    - entity reset point          (GameManager)
	  workspace/ExitZone       - elevator trigger volume     (GameManager)
	  Tags: TaskStation, HidingSpot, FlickerLight
	  Locker doors carry a "HideCFrame" attribute (where hiders stand inside).
]]

local Lighting = game:GetService("Lighting")
local CollectionService = game:GetService("CollectionService")

-- =============================== CONSTANTS =================================

local FLOOR_Y = 1 -- top surface of the floor (raised so a template Baseplate never z-fights)
local WALL_H = 12 -- walls run FLOOR_Y .. FLOOR_Y + WALL_H
local WALL_T = 1 -- wall thickness
local DOOR_H = 9 -- door opening height
local DOOR_W = 8 -- door width (roomy: the entity's pathfinding needs clearance)
local MOUTH_W = 12 -- corridor mouth width
local BAND_H = 3.5 -- height of the darker painted band at the bottom of walls

local COLOR_WALL_UPPER = Color3.fromRGB(96, 100, 108)
local COLOR_WALL_LOWER = Color3.fromRGB(52, 58, 66)
local COLOR_WALL_TRIM = Color3.fromRGB(40, 44, 52)
local COLOR_FLOOR = Color3.fromRGB(62, 64, 70)
local COLOR_FLOOR_HALL = Color3.fromRGB(70, 72, 80)
local COLOR_CEILING = Color3.fromRGB(30, 32, 36)
local COLOR_METAL = Color3.fromRGB(95, 98, 105)
local COLOR_LOCKER = Color3.fromRGB(56, 74, 86)
local COLOR_PROP = Color3.fromRGB(84, 78, 68)
local COLOR_HAZARD = Color3.fromRGB(150, 125, 35) -- worn safety yellow

-- Optional audio (0 = skipped). Paste your own asset ids to enable.
local AMBIENT_LOOP_ID = 0 -- low facility drone, played in SoundService

-- ================================ HELPERS ==================================

local facility = Instance.new("Folder")
facility.Name = "Facility"

local folders = {}
for _, name in { "Structure", "Lights", "EmergencyLights", "Props", "Lockers", "TaskStations" } do
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = facility
	folders[name] = f
end

-- generic anchored part factory
local function part(parent, size, cframe, color, material, name)
	local p = Instance.new("Part")
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = color or COLOR_WALL_UPPER
	p.Material = material or Enum.Material.Concrete
	p.Name = name or "Part"
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- yaw (degrees) that makes a part's LookVector point along a world direction
local FACING = { posX = -90, negX = 90, posZ = 180, negZ = 0 }
local function cfAt(x, y, z, facing)
	return CFrame.new(x, y, z) * CFrame.Angles(0, math.rad(FACING[facing] or 0), 0)
end

-- floor / ceiling slabs from a top-down rectangle
local function slab(x0, z0, x1, z1, yBottom, thickness, color, material, name)
	return part(
		folders.Structure,
		Vector3.new(x1 - x0, thickness, z1 - z0),
		CFrame.new((x0 + x1) / 2, yBottom + thickness / 2, (z0 + z1) / 2),
		color,
		material,
		name
	)
end

--[[
	Axis-aligned wall from (x0,z0) to (x1,z1) with door gaps.
	gaps = { {at = distance along the wall from its start, width = studs}, ... }
	Full-height stretches are built two-tone (dark band + lighter upper) and
	every gap gets a header plus flush trim jambs that do NOT narrow the
	opening (the entity's navmesh needs the full width).
]]
local function wall(x0, z0, x1, z1, gaps, name)
	local dx, dz = x1 - x0, z1 - z0
	local length = math.abs(dx) + math.abs(dz) -- one of them is 0
	local ux, uz = dx / length, dz / length
	local alongX = math.abs(dx) > 0

	local function piece(a, b, yBottom, height, color, material)
		if b - a < 0.05 then
			return
		end
		local mid = (a + b) / 2
		local cx, cz = x0 + ux * mid, z0 + uz * mid
		local size = alongX and Vector3.new(b - a, height, WALL_T) or Vector3.new(WALL_T, height, b - a)
		part(folders.Structure, size, CFrame.new(cx, yBottom + height / 2, cz), color, material or Enum.Material.Concrete, name or "Wall")
	end

	local function segment(a, b, yBottom, height)
		if yBottom == FLOOR_Y and height == WALL_H then
			piece(a, b, FLOOR_Y, BAND_H, COLOR_WALL_LOWER, Enum.Material.Metal) -- painted lower band
			piece(a, b, FLOOR_Y + BAND_H, WALL_H - BAND_H, COLOR_WALL_UPPER)
		else
			piece(a, b, yBottom, height, COLOR_WALL_UPPER)
		end
	end

	table.sort(gaps or {}, function(g1, g2)
		return g1.at < g2.at
	end)

	local cursor = 0
	for _, gap in gaps or {} do
		local a, b = gap.at - gap.width / 2, gap.at + gap.width / 2
		segment(cursor, a, FLOOR_Y, WALL_H) -- solid piece before the gap
		segment(a, b, FLOOR_Y + DOOR_H, WALL_H - DOOR_H) -- header above the doorway
		-- flush trim jambs, fully inside the solid wall so the opening stays clear
		for _, edge in { a - 0.31, b + 0.31 } do
			local jx, jz = x0 + ux * edge, z0 + uz * edge
			local size = alongX and Vector3.new(0.6, DOOR_H, WALL_T + 0.25) or Vector3.new(WALL_T + 0.25, DOOR_H, 0.6)
			part(folders.Structure, size, CFrame.new(jx, FLOOR_Y + DOOR_H / 2, jz), COLOR_WALL_TRIM, Enum.Material.Metal, "DoorTrim")
		end
		cursor = b
	end
	segment(cursor, length, FLOOR_Y, WALL_H)
end

-- ============================ ROOMS & STRUCTURE ============================

-- name, x0, z0, x1, z1, floor color (rooms also get auto ceiling lights)
local ROOMS = {
	{ name = "Lobby", -20, -60, 20, -30, color = COLOR_FLOOR_HALL },
	{ name = "MainHall", -100, -30, 100, -10, color = COLOR_FLOOR_HALL },
	{ name = "CentralCorridor", -10, -10, 10, 78, color = COLOR_FLOOR_HALL },
	{ name = "BackCorridor", -100, 78, 100, 90, color = COLOR_FLOOR },
	{ name = "Cafeteria", -100, -10, -10, 35, color = Color3.fromRGB(74, 70, 62) },
	{ name = "BoilerRoom", -100, 35, -10, 78, color = Color3.fromRGB(58, 54, 52) },
	{ name = "Offices", 10, -10, 100, 35, color = Color3.fromRGB(66, 68, 74) },
	{ name = "Storage", 10, 35, 100, 78, color = COLOR_FLOOR },
	{ name = "BreakerRoom", -40, 90, -10, 114, color = Color3.fromRGB(52, 50, 54) },
	{ name = "ServiceElevator", 60, 90, 80, 104, color = Color3.fromRGB(48, 50, 56) }, -- the hidden exit
}

for _, r in ROOMS do
	local x0, z0, x1, z1 = r[1], r[2], r[3], r[4]
	slab(x0, z0, x1, z1, FLOOR_Y - 1, 1, r.color, Enum.Material.Concrete, r.name .. "Floor")
	slab(x0, z0, x1, z1, FLOOR_Y + WALL_H, 1, COLOR_CEILING, Enum.Material.Concrete, r.name .. "Ceiling")
end

-- Walls (see the floor plan up top). gap.at = distance from the wall's start point.
wall(-20, -60, 20, -60, {}) -- lobby south (solid — the exit is elsewhere now)
wall(-20, -60, -20, -30, {}) -- lobby west
wall(20, -60, 20, -30, {}) -- lobby east
wall(-100, -30, 100, -30, { { at = 100, width = DOOR_W } }) -- hall south (lobby doorway at X=0)
wall(-100, -30, -100, 90, {}) -- facility west
wall(100, -30, 100, 90, {}) -- facility east
wall(-100, 90, 100, 90, { -- facility north: breaker door (X=-25) + service elevator door (X=70)
	{ at = 75, width = DOOR_W },
	{ at = 170, width = DOOR_W },
})
wall(-100, -10, 100, -10, { -- hall north: cafeteria door, corridor mouth, offices door
	{ at = 45, width = DOOR_W }, -- X=-55
	{ at = 100, width = MOUTH_W }, -- X=0
	{ at = 155, width = DOOR_W }, -- X=55
})
wall(-10, -10, -10, 78, { -- corridor west: cafeteria + boiler doors
	{ at = 22, width = DOOR_W }, -- Z=12
	{ at = 66, width = DOOR_W }, -- Z=56
})
wall(10, -10, 10, 78, { -- corridor east: offices + storage doors
	{ at = 22, width = DOOR_W }, -- Z=12
	{ at = 66, width = DOOR_W }, -- Z=56
})
wall(-100, 35, -10, 35, { { at = 15, width = DOOR_W } }) -- cafeteria/boiler divider (door at X=-85)
wall(10, 35, 100, 35, { { at = 75, width = DOOR_W } }) -- offices/storage divider (door at X=85)
wall(-100, 78, 100, 78, { -- back corridor south: boiler door, corridor mouth, storage door
	{ at = 45, width = DOOR_W }, -- X=-55
	{ at = 100, width = MOUTH_W }, -- X=0
	{ at = 155, width = DOOR_W }, -- X=55
})
wall(-40, 90, -40, 114, {}) -- breaker room west
wall(-40, 114, -10, 114, {}) -- breaker room north
wall(-10, 90, -10, 114, {}) -- breaker room east
wall(60, 90, 60, 104, {}) -- service elevator west
wall(60, 104, 80, 104, {}) -- service elevator north
wall(80, 90, 80, 104, {}) -- service elevator east

-- ============================= CEILING LIGHTS ==============================

local rng = Random.new(2026) -- deterministic build

local function ceilingFixture(x, z)
	local fixture = part(
		folders.Lights,
		Vector3.new(3.4, 0.3, 1.2),
		CFrame.new(x, FLOOR_Y + WALL_H - 0.35, z),
		Color3.fromRGB(210, 214, 208),
		Enum.Material.Neon,
		"LightFixture"
	)
	local light = Instance.new("SurfaceLight")
	light.Face = Enum.NormalId.Bottom
	light.Angle = 130
	light.Range = 15
	light.Brightness = 0.55
	light.Color = Color3.fromRGB(225, 230, 238) -- cold institutional white
	light.Shadows = false
	light.Parent = fixture
	if rng:NextNumber() < 0.3 then
		CollectionService:AddTag(light, "FlickerLight") -- ~30% of fixtures flicker
	end
	return fixture
end

for _, r in ROOMS do
	local x0, z0, x1, z1 = r[1], r[2], r[3], r[4]
	local w, d = x1 - x0, z1 - z0
	local nx = math.max(1, math.floor(w / 24 + 0.5))
	local nz = math.max(1, math.floor(d / 24 + 0.5))
	for ix = 1, nx do
		for iz = 1, nz do
			ceilingFixture(x0 + w * (ix - 0.5) / nx, z0 + d * (iz - 0.5) / nz)
		end
	end
end

-- Red emergency lights (enabled by NightEvents during blackouts)
local EMERGENCY_LIGHTS = { -- {x, z}
	{ -60, -20 }, { 0, -20 }, { 60, -20 }, -- main hall
	{ 0, 10 }, { 0, 44 }, { 0, 74 }, -- central corridor
	{ -55, 12 }, { -55, 60 }, { 55, 12 }, { 55, 60 }, -- rooms
	{ -50, 84 }, { 50, 84 }, -- back corridor
	{ 0, -45 }, { -25, 102 }, { 70, 97 }, -- lobby, breaker room, service elevator
}
for _, pos in EMERGENCY_LIGHTS do
	local casing = part(
		folders.EmergencyLights,
		Vector3.new(0.8, 0.8, 0.8),
		CFrame.new(pos[1], FLOOR_Y + WALL_H - 0.9, pos[2]),
		Color3.fromRGB(120, 20, 20),
		Enum.Material.Metal,
		"EmergencyLight"
	)
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 40, 30)
	light.Range = 22
	light.Brightness = 1.4
	light.Shadows = true -- red pools that respect walls sell the blackout
	light.Enabled = false
	light.Parent = casing
end

-- ============================= HIDING LOCKERS ==============================
-- Hollow metal lockers with an eye-level vent slit so hiding works in first
-- person. The tagged HidingSpot is the DOOR (so its prompt can require line
-- of sight and never leak through walls); the door's "HideCFrame" attribute
-- is where the hider actually stands inside the shell.

local function buildLocker(x, z, facing)
	local cf = cfAt(x, FLOOR_Y, z, facing) -- LookVector points OUT of the door
	local W, H, D = 3, 7, 2.2
	local model = Instance.new("Model")
	model.Name = "Locker"

	local function piece(size, offset, color, name)
		return part(model, size, cf * CFrame.new(offset), color or COLOR_LOCKER, Enum.Material.DiamondPlate, name or "LockerPart")
	end

	piece(Vector3.new(W, H, 0.25), Vector3.new(0, H / 2, D / 2 - 0.125), nil, "Back")
	piece(Vector3.new(0.25, H, D), Vector3.new(-W / 2 + 0.125, H / 2, 0), nil, "SideL")
	piece(Vector3.new(0.25, H, D), Vector3.new(W / 2 - 0.125, H / 2, 0), nil, "SideR")
	piece(Vector3.new(W, 0.25, D), Vector3.new(0, H - 0.125, 0), nil, "Top")
	-- door front (local -Z), split so a vent slit remains at camera height (~4..5.4)
	local doorColor = Color3.fromRGB(48, 64, 75)
	local doorLower = piece(Vector3.new(W, 4.0, 0.25), Vector3.new(0, 2.0, -D / 2 + 0.125), doorColor, "HidingSpot")
	piece(Vector3.new(W, 1.6, 0.25), Vector3.new(0, 6.2, -D / 2 + 0.125), doorColor, "DoorUpper")
	-- three thin vent bars across the slit
	for i = 1, 3 do
		piece(Vector3.new(W, 0.12, 0.2), Vector3.new(0, 3.95 + i * 0.35, -D / 2 + 0.1), COLOR_WALL_TRIM, "VentBar")
	end
	local handle = piece(Vector3.new(0.2, 0.8, 0.2), Vector3.new(W / 2 - 0.5, 3.4, -D / 2 - 0.05), Color3.fromRGB(160, 160, 160), "Handle")
	handle.Material = Enum.Material.Metal

	-- where the hider stands: centered inside the shell, eyes at the vent slit
	doorLower:SetAttribute("HideCFrame", cf * CFrame.new(0, H / 2, 0))
	CollectionService:AddTag(doorLower, "HidingSpot")

	model.Parent = folders.Lockers
end

local LOCKERS = { -- {x, z, facing (direction the door opens toward)}
	{ -11.6, 20, "negX" }, -- Cafeteria, on the corridor-side wall
	{ -70, -8.4, "posZ" }, -- Cafeteria, on the hall-side wall
	{ -11.6, 64, "negX" }, -- Boiler Room, corridor-side wall
	{ -98.4, 70, "posX" }, -- Boiler Room, west wall
	{ 11.6, 64, "posX" }, -- Storage, corridor-side wall
	{ 64, 76.4, "negZ" }, -- Storage, north wall
	{ 11.6, 20, "posX" }, -- Offices, corridor-side wall
	{ 90, -8.4, "posZ" }, -- Offices, south wall
	{ -70, -28.4, "posZ" }, -- Main Hall, south wall
	{ 30, -11.6, "negZ" }, -- Main Hall, north wall
	{ -8.4, 34, "posX" }, -- Central Corridor, west wall
	{ 30, 88.4, "negZ" }, -- Back Corridor, north wall
	{ -38.4, 100, "posX" }, -- Breaker Room, west wall
}
for _, l in LOCKERS do
	buildLocker(l[1], l[2], l[3])
end

-- ============================= TASK STATIONS ===============================
-- style "console" = floor pedestal, style "panel" = box mounted on a wall/prop.
-- TaskStation.server.lua turns every tagged part into a hold-to-complete task.

local function buildStation(def)
	local p
	if def.style == "panel" then
		p = part(
			folders.TaskStations,
			Vector3.new(2.4, 3, 0.5),
			cfAt(def.x, FLOOR_Y + 4.7, def.z, def.facing),
			Color3.fromRGB(200, 60, 60),
			Enum.Material.Metal,
			"TaskStation"
		)
	else
		p = part(
			folders.TaskStations,
			Vector3.new(2.2, 3.4, 1.2),
			cfAt(def.x, FLOOR_Y + 1.7, def.z, def.facing),
			Color3.fromRGB(200, 60, 60),
			Enum.Material.Metal,
			"TaskStation"
		)
	end
	p:SetAttribute("TaskName", def.name)
	p:SetAttribute("HoldTime", def.hold or 4)
	CollectionService:AddTag(p, "TaskStation")
end

local STATIONS = {
	{ name = "Restore the Breakers", x = -25, z = 113.2, facing = "negZ", style = "panel", hold = 6 }, -- Breaker Room, north wall
	{ name = "Mop the Spill", x = -54, z = 16, facing = "negZ", style = "console", hold = 4 }, -- Cafeteria, mid floor
	{ name = "Clean the Counter", x = -94, z = 18, facing = "posX", style = "console", hold = 4 }, -- Cafeteria, by the counter
	{ name = "Bleed the Valves", x = -44, z = 60, facing = "negZ", style = "console", hold = 5 }, -- Boiler Room, front of tank
	{ name = "Restart the Furnace", x = -93.6, z = 45, facing = "posX", style = "panel", hold = 5 }, -- Boiler Room, west wall furnace
	{ name = "Sort the Crates", x = 66, z = 56, facing = "negZ", style = "console", hold = 4 }, -- Storage, crate cluster
	{ name = "Find the Manifest", x = 57.1, z = 45, facing = "posX", style = "panel", hold = 4 }, -- Storage, aisle shelf east face
	{ name = "Reboot the Server", x = 55, z = 31.5, facing = "negZ", style = "panel", hold = 5 }, -- Offices, server rack
	{ name = "File the Reports", x = 95.6, z = 10, facing = "negX", style = "panel", hold = 4 }, -- Offices, filing cabinets
	{ name = "Reset the Fire Panel", x = -40, z = -29.2, facing = "posZ", style = "panel", hold = 4 }, -- Main Hall, south wall
}
for _, def in STATIONS do
	buildStation(def)
end

-- ============================ ENTITY WAYPOINTS =============================
-- Ordered as a patrol loop through every area (EntityAI walks them in order).

local WAYPOINTS = { -- {x, z}
	{ 0, -20 }, -- main hall center
	{ -80, -20 }, -- main hall west
	{ -55, 15 }, -- cafeteria south
	{ -85, 28 }, -- cafeteria west
	{ -90, 70 }, -- boiler west
	{ -50, 60 }, -- boiler center
	{ -60, 84 }, -- back corridor west
	{ -25, 102 }, -- breaker room
	{ 60, 84 }, -- back corridor east
	{ 45, 65 }, -- storage center
	{ 85, 45 }, -- storage southeast
	{ 85, 25 }, -- offices east
	{ 55, 15 }, -- offices south
	{ 80, -20 }, -- main hall east
	{ 0, 5 }, -- corridor south
	{ 0, 40 }, -- corridor mid
	{ 0, 70 }, -- corridor north
}

local waypointFolder = Instance.new("Folder")
waypointFolder.Name = "Waypoints"
for i, wp in WAYPOINTS do
	local p = part(waypointFolder, Vector3.new(1, 1, 1), CFrame.new(wp[1], FLOOR_Y + 1, wp[2]), COLOR_WALL_UPPER, Enum.Material.Plastic, "WP" .. i)
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
end

-- ==================== SERVICE ELEVATOR (the hidden exit) ===================

-- exit trigger volume filling most of the room (GameManager listens to it)
local exitZone = part(folders.Structure, Vector3.new(16, 9, 11), CFrame.new(70, FLOOR_Y + 4.5, 97.5), COLOR_WALL_UPPER, Enum.Material.Plastic, "ExitZone")
exitZone.Transparency = 1
exitZone.CanCollide = false
exitZone.CanQuery = false -- must never block the entity-observation raycasts

-- freight-elevator dressing: diamond-plate floor + hazard threshold
part(folders.Props, Vector3.new(18, 0.16, 12.6), CFrame.new(70, FLOOR_Y + 0.08, 97.2), Color3.fromRGB(70, 74, 80), Enum.Material.DiamondPlate, "ElevatorPlate")
part(folders.Props, Vector3.new(DOOR_W, 0.18, 1), CFrame.new(70, FLOOR_Y + 0.09, 91.2), COLOR_HAZARD, Enum.Material.SmoothPlastic, "Threshold")

-- small EXIT sign above the door on the corridor side (visible only up close in the dark)
local sign = part(folders.Props, Vector3.new(4.4, 1.4, 0.3), CFrame.new(70, FLOOR_Y + 10.4, 89.2), Color3.fromRGB(10, 30, 12), Enum.Material.SmoothPlastic, "ExitSign")
local signGui = Instance.new("SurfaceGui")
signGui.Face = Enum.NormalId.Front -- part is unrotated: Front (-Z) faces the corridor
signGui.CanvasSize = Vector2.new(220, 70)
signGui.Parent = sign
local signText = Instance.new("TextLabel")
signText.Size = UDim2.fromScale(1, 1)
signText.BackgroundTransparency = 1
signText.Font = Enum.Font.GothamBold
signText.TextScaled = true
signText.Text = "EXIT"
signText.TextColor3 = Color3.fromRGB(70, 255, 110)
signText.Parent = signGui

-- status light beside the door: red during tasks, green when the exit opens.
-- Shadows stay OFF on purpose — the green glow leaking into the dark corridor
-- is the breadcrumb that leads players to the hidden exit.
local elevatorLight = part(folders.Props, Vector3.new(0.6, 0.6, 0.6), CFrame.new(75.4, FLOOR_Y + 8.5, 89.2), Color3.fromRGB(255, 40, 40), Enum.Material.Neon, "ElevatorLight")
local elevatorPoint = Instance.new("PointLight")
elevatorPoint.Color = Color3.fromRGB(255, 40, 40)
elevatorPoint.Range = 12
elevatorPoint.Brightness = 1.2
elevatorPoint.Parent = elevatorLight

-- ============================== SPAWN & ENTITY =============================

local spawnPad = Instance.new("SpawnLocation")
spawnPad.Size = Vector3.new(8, 0.2, 8)
spawnPad.CFrame = CFrame.new(0, FLOOR_Y + 0.1, -44)
spawnPad.Anchored = true
spawnPad.CanCollide = false
spawnPad.Transparency = 0.8
spawnPad.Color = Color3.fromRGB(40, 46, 56)
spawnPad.Material = Enum.Material.SmoothPlastic
spawnPad.Neutral = true
spawnPad.Duration = 0

local entitySpawn = part(folders.Structure, Vector3.new(1, 1, 1), CFrame.new(-25, FLOOR_Y + 3, 102), COLOR_WALL_UPPER, Enum.Material.Plastic, "EntitySpawn")
entitySpawn.Transparency = 1
entitySpawn.CanCollide = false
entitySpawn.CanQuery = false

-- Tall, gaunt, near-black hunter rig with glowing red eyes and a faint dark
-- haze. It glides (Humanoid HipHeight) so it needs no animations; EntityAI
-- drives it.
local function buildEntity()
	local model = Instance.new("Model")
	model.Name = "Entity"

	local hrp = Instance.new("Part")
	hrp.Name = "HumanoidRootPart"
	hrp.Size = Vector3.new(2, 2, 1)
	hrp.Transparency = 1
	hrp.CanCollide = true
	hrp.CFrame = entitySpawn.CFrame + Vector3.new(0, 2, 0)
	hrp.Parent = model

	local bodyColor = Color3.fromRGB(12, 12, 14)
	local function limb(size, offset, tilt, color, material, name)
		local p = Instance.new("Part")
		p.Size = size
		p.Color = color or bodyColor
		p.Material = material or Enum.Material.Slate
		p.CanCollide = false
		p.Massless = true
		p.CFrame = hrp.CFrame * CFrame.new(offset) * CFrame.Angles(math.rad(tilt or 0), 0, 0)
		p.Name = name or "Limb"
		p.Parent = model
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = hrp
		weld.Part1 = p
		weld.Parent = p
		return p
	end

	local body = limb(Vector3.new(2.6, 6.8, 1.4), Vector3.new(0, 0, -0.1), -7, nil, nil, "Body") -- hunched forward
	local head = limb(Vector3.new(1.5, 1.5, 1.5), Vector3.new(0, 4.05, -0.5), -4, nil, nil, "Head")
	limb(Vector3.new(0.8, 5.4, 0.8), Vector3.new(-1.7, 0.1, -0.15), -5, nil, nil, "ArmL")
	limb(Vector3.new(0.8, 5.4, 0.8), Vector3.new(1.7, 0.1, -0.15), -5, nil, nil, "ArmR")
	limb(Vector3.new(0.3, 0.15, 0.1), Vector3.new(-0.34, 4.15, -1.28), 0, Color3.fromRGB(255, 30, 30), Enum.Material.Neon, "EyeL")
	limb(Vector3.new(0.3, 0.15, 0.1), Vector3.new(0.34, 4.15, -1.28), 0, Color3.fromRGB(255, 30, 30), Enum.Material.Neon, "EyeR")

	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(255, 30, 30)
	glow.Range = 14
	glow.Brightness = 0.8
	glow.Shadows = false
	glow.Parent = head

	local wisps = Instance.new("ParticleEmitter") -- slow dark haze bleeding off it
	wisps.Color = ColorSequence.new(Color3.fromRGB(10, 10, 12))
	wisps.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 3.5) })
	wisps.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.6), NumberSequenceKeypoint.new(1, 1) })
	wisps.Lifetime = NumberRange.new(1, 1.8)
	wisps.Rate = 7
	wisps.Speed = NumberRange.new(0.2, 0.6)
	wisps.LightEmission = 0
	wisps.Parent = body

	local humanoid = Instance.new("Humanoid")
	humanoid.MaxHealth = 500
	humanoid.Health = 500
	humanoid.WalkSpeed = 0
	humanoid.JumpPower = 0
	humanoid.HipHeight = 2.6
	humanoid.RequiresNeck = false
	humanoid.BreakJointsOnDeath = false
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.Parent = model

	-- never let physics states glitch it onto the floor
	humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Seated, false)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)

	model.PrimaryPart = hrp
	return model
end

-- ================================= PROPS ===================================

local Props = folders.Props

local function box(size, x, y, z, color, material, facing, name)
	return part(Props, size, cfAt(x, y, z, facing or "negZ"), color or COLOR_PROP, material or Enum.Material.WoodPlanks, name or "Prop")
end

-- worn guide stripes down the halls (classic facility wayfinding)
part(Props, Vector3.new(196, 0.12, 1.2), CFrame.new(0, FLOOR_Y + 0.06, -20), COLOR_HAZARD, Enum.Material.SmoothPlastic, "GuideStripe")
part(Props, Vector3.new(1.2, 0.12, 86), CFrame.new(0, FLOOR_Y + 0.06, 34), COLOR_HAZARD, Enum.Material.SmoothPlastic, "GuideStripe")
part(Props, Vector3.new(196, 0.12, 1.2), CFrame.new(0, FLOOR_Y + 0.06, 84), COLOR_HAZARD, Enum.Material.SmoothPlastic, "GuideStripe")

-- Lobby: reception desk, rug, planters, company sign
box(Vector3.new(10, 3.2, 3), 10, FLOOR_Y + 1.6, -50, Color3.fromRGB(70, 60, 50), Enum.Material.Wood, "negZ", "ReceptionDesk")
part(Props, Vector3.new(12, 0.12, 8), CFrame.new(0, FLOOR_Y + 0.06, -44), Color3.fromRGB(45, 28, 30), Enum.Material.Fabric, "Rug")
for _, pz in { { -14, -52 }, { -15, -33 } } do
	local pot = part(Props, Vector3.new(1.6, 2.2, 2.2), CFrame.new(pz[1], FLOOR_Y + 0.8, pz[2]) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(90, 70, 60), Enum.Material.Concrete, "PlantPot")
	pot.Shape = Enum.PartType.Cylinder
	local leaves = part(Props, Vector3.new(2.6, 2.6, 2.6), CFrame.new(pz[1], FLOOR_Y + 3, pz[2]), Color3.fromRGB(30, 60, 35), Enum.Material.Grass, "PlantLeaves")
	leaves.Shape = Enum.PartType.Ball
end
local lobbySign = part(Props, Vector3.new(9, 1.6, 0.3), CFrame.new(10, FLOOR_Y + 6.5, -59.2), Color3.fromRGB(25, 28, 34), Enum.Material.SmoothPlastic, "LobbySign")
local lobbyGui = Instance.new("SurfaceGui")
lobbyGui.Face = Enum.NormalId.Back -- unrotated: Back (+Z) faces into the lobby
lobbyGui.CanvasSize = Vector2.new(450, 80)
lobbyGui.Parent = lobbySign
local lobbyText = Instance.new("TextLabel")
lobbyText.Size = UDim2.fromScale(1, 1)
lobbyText.BackgroundTransparency = 1
lobbyText.Font = Enum.Font.GothamBold
lobbyText.TextScaled = true
lobbyText.Text = "NIGHT SHIFT FACILITIES"
lobbyText.TextColor3 = Color3.fromRGB(150, 158, 170)
lobbyText.Parent = lobbyGui

-- Main Hall: vending machines + benches (cover to break sightlines)
for _, vx in { -60, 45 } do
	local vend = box(Vector3.new(3.5, 6, 2.2), vx, FLOOR_Y + 3, -28.4, Color3.fromRGB(30, 40, 70), Enum.Material.SmoothPlastic, "posZ", "VendingMachine")
	local vGui = Instance.new("SurfaceGui")
	vGui.Face = Enum.NormalId.Front -- the part is yawed 180°, so Front faces the hall
	vGui.CanvasSize = Vector2.new(100, 160)
	vGui.Parent = vend
	local vText = Instance.new("TextLabel")
	vText.Size = UDim2.fromScale(1, 0.25)
	vText.BackgroundTransparency = 1
	vText.Font = Enum.Font.GothamBold
	vText.TextScaled = true
	vText.Text = "VEND"
	vText.TextColor3 = Color3.fromRGB(120, 160, 255)
	vText.Parent = vGui
end
box(Vector3.new(6, 1.6, 2), -20, FLOOR_Y + 0.8, -11.6, COLOR_METAL, Enum.Material.Metal, "negZ", "Bench")
box(Vector3.new(6, 1.6, 2), 66, FLOOR_Y + 0.8, -11.6, COLOR_METAL, Enum.Material.Metal, "negZ", "Bench")

-- Cafeteria: tables with stools + serving counter
for _, tx in { -80, -60, -40 } do
	for _, tz in { 8, 24 } do
		box(Vector3.new(6, 0.4, 3.5), tx, FLOOR_Y + 2.3, tz, Color3.fromRGB(120, 110, 95), Enum.Material.Wood, "negZ", "TableTop")
		box(Vector3.new(0.7, 2.1, 0.7), tx, FLOOR_Y + 1.05, tz, COLOR_METAL, Enum.Material.Metal, "negZ", "TableLeg")
		for _, sx in { -4.2, 4.2 } do
			local stool = part(Props, Vector3.new(1.3, 1.6, 1.6), CFrame.new(tx + sx, FLOOR_Y + 0.65, tz) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(120, 60, 50), Enum.Material.SmoothPlastic, "Stool")
			stool.Shape = Enum.PartType.Cylinder
		end
	end
end
box(Vector3.new(4.4, 2.8, 18), -97.3, FLOOR_Y + 1.4, 12, Color3.fromRGB(150, 150, 155), Enum.Material.Metal, "negZ", "ServingCounter")
-- the spill the mop task refers to
local puddle = part(Props, Vector3.new(0.12, 5, 5), CFrame.new(-54, FLOOR_Y + 0.06, 19) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(20, 22, 26), Enum.Material.SmoothPlastic, "Spill")
puddle.Shape = Enum.PartType.Cylinder
puddle.CanCollide = false

-- Boiler Room: tanks with valve wheels, furnace with a glowing grate, pipes
for _, bx in { -30, -44, -69 } do
	local tank = part(Props, Vector3.new(10, 8, 8), CFrame.new(bx, FLOOR_Y + 5, 66) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(96, 60, 48), Enum.Material.CorrodedMetal, "BoilerTank")
	tank.Shape = Enum.PartType.Cylinder
	local wheel = part(Props, Vector3.new(0.5, 1.6, 1.6), CFrame.new(bx, FLOOR_Y + 4.5, 61.7) * CFrame.Angles(0, math.rad(90), 0), Color3.fromRGB(140, 35, 30), Enum.Material.Metal, "ValveWheel")
	wheel.Shape = Enum.PartType.Cylinder
end
box(Vector3.new(5, 7, 10), -96.5, FLOOR_Y + 3.5, 45, Color3.fromRGB(60, 50, 46), Enum.Material.CorrodedMetal, "posX", "Furnace")
local grate = part(Props, Vector3.new(0.15, 2.2, 3), CFrame.new(-93.9, FLOOR_Y + 1.9, 45), Color3.fromRGB(255, 120, 30), Enum.Material.Neon, "FurnaceGrate")
local grateLight = Instance.new("PointLight")
grateLight.Color = Color3.fromRGB(255, 110, 20)
grateLight.Range = 10
grateLight.Brightness = 0.7
grateLight.Shadows = true
grateLight.Parent = grate
local pipe = part(Props, Vector3.new(84, 1.4, 1.4), CFrame.new(-55, FLOOR_Y + 10, 76.6), Color3.fromRGB(110, 100, 90), Enum.Material.Metal, "Pipe")
pipe.Shape = Enum.PartType.Cylinder
local pipeDrop = part(Props, Vector3.new(11, 1.2, 1.2), CFrame.new(-14, FLOOR_Y + 5.5, 76.6) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(110, 100, 90), Enum.Material.Metal, "PipeDrop")
pipeDrop.Shape = Enum.PartType.Cylinder

-- Storage: wall shelving, a freestanding aisle, crate clusters on pallets
box(Vector3.new(3.5, 8, 20), 97.7, FLOOR_Y + 4, 48, COLOR_METAL, Enum.Material.Metal, "negZ", "WallShelf")
box(Vector3.new(3.5, 8, 12), 97.7, FLOOR_Y + 4, 70, COLOR_METAL, Enum.Material.Metal, "negZ", "WallShelf")
box(Vector3.new(3.5, 8, 20), 55, FLOOR_Y + 4, 47, COLOR_METAL, Enum.Material.Metal, "negZ", "AisleShelf")
box(Vector3.new(3.4, 0.3, 3.4), 62, FLOOR_Y + 0.15, 64, Color3.fromRGB(80, 62, 45), Enum.Material.WoodPlanks, "negZ", "Pallet")
box(Vector3.new(3.4, 0.3, 3.4), 70, FLOOR_Y + 0.15, 71, Color3.fromRGB(80, 62, 45), Enum.Material.WoodPlanks, "negZ", "Pallet")
local CRATES = { { 62, 64 }, { 67, 61 }, { 64, 69 }, { 72, 66 }, { 70, 71 }, { 62, 64, 2 } } -- third value = stacked layer
for _, c in CRATES do
	local y = FLOOR_Y + 1.6 + (c[3] and 2.6 or 0)
	box(Vector3.new(2.6, 2.6, 2.6), c[1], y, c[2], Color3.fromRGB(105, 85, 60), Enum.Material.WoodPlanks, "negZ", "Crate")
end

-- Offices: desk pods with dividers + glowing monitors + server rack + cabinets
local DESKS = { { 30, 8 }, { 55, 8 }, { 80, 8 }, { 30, 22 }, { 80, 22 } }
for _, d in DESKS do
	box(Vector3.new(5, 0.35, 2.2), d[1], FLOOR_Y + 2.3, d[2], Color3.fromRGB(110, 105, 95), Enum.Material.Wood, "negZ", "Desk")
	box(Vector3.new(0.6, 2.1, 0.6), d[1], FLOOR_Y + 1.05, d[2], COLOR_METAL, Enum.Material.Metal, "negZ", "DeskLeg")
	box(Vector3.new(1.8, 1.2, 0.5), d[1], FLOOR_Y + 3.2, d[2], Color3.fromRGB(38, 48, 72), Enum.Material.Neon, "negZ", "Monitor") -- dim standby glow
end
box(Vector3.new(0.4, 4.5, 7), 42.5, FLOOR_Y + 2.25, 8, Color3.fromRGB(75, 80, 88), Enum.Material.Fabric, "negZ", "Divider")
box(Vector3.new(0.4, 4.5, 7), 67.5, FLOOR_Y + 2.25, 8, Color3.fromRGB(75, 80, 88), Enum.Material.Fabric, "negZ", "Divider")
box(Vector3.new(4, 8, 2.5), 55, FLOOR_Y + 4, 33, Color3.fromRGB(30, 34, 40), Enum.Material.Metal, "negZ", "ServerRack")
box(Vector3.new(3.5, 5, 10), 97.7, FLOOR_Y + 2.5, 10, COLOR_METAL, Enum.Material.Metal, "negZ", "FilingCabinets")

-- Back Corridor: overhead pipe + clutter
local backPipe = part(Props, Vector3.new(190, 1.4, 1.4), CFrame.new(0, FLOOR_Y + 10.3, 88.6), Color3.fromRGB(110, 100, 90), Enum.Material.Metal, "Pipe")
backPipe.Shape = Enum.PartType.Cylinder
box(Vector3.new(2.6, 2.6, 2.6), 88, FLOOR_Y + 1.3, 86.5, Color3.fromRGB(105, 85, 60), Enum.Material.WoodPlanks, "negZ", "Crate")
box(Vector3.new(2.6, 2.6, 2.6), 91, FLOOR_Y + 1.3, 83, Color3.fromRGB(105, 85, 60), Enum.Material.WoodPlanks, "negZ", "Crate")

-- Breaker Room: flanking breaker boxes + hazard pad in front of the panel
box(Vector3.new(4, 5, 0.6), -34, FLOOR_Y + 4.7, 113.2, Color3.fromRGB(70, 74, 80), Enum.Material.Metal, "negZ", "BreakerBox")
box(Vector3.new(4, 5, 0.6), -16, FLOOR_Y + 4.7, 113.2, Color3.fromRGB(70, 74, 80), Enum.Material.Metal, "negZ", "BreakerBox")
part(Props, Vector3.new(8, 0.12, 3), CFrame.new(-25, FLOOR_Y + 0.06, 110.8), COLOR_HAZARD, Enum.Material.SmoothPlastic, "HazardPad")

-- ========================= LIGHTING & ATMOSPHERE ===========================
-- (Lighting.Technology can't be set at runtime — the Rojo project/BuildGuide
-- sets it to Future; everything scriptable is handled here.)

local function setupLighting()
	pcall(function()
		Lighting.ClockTime = 0
		Lighting.Brightness = 1
		Lighting.Ambient = Color3.fromRGB(14, 14, 20)
		Lighting.OutdoorAmbient = Color3.fromRGB(4, 4, 8)
		Lighting.GlobalShadows = true
		Lighting.FogColor = Color3.fromRGB(6, 6, 10)
		Lighting.FogEnd = 160
		Lighting.ExposureCompensation = 0.05
	end)
	if not Lighting:FindFirstChildOfClass("Atmosphere") then
		local atmosphere = Instance.new("Atmosphere")
		atmosphere.Density = 0.35
		atmosphere.Offset = 0
		atmosphere.Color = Color3.fromRGB(28, 30, 38)
		atmosphere.Decay = Color3.fromRGB(12, 12, 16)
		atmosphere.Glare = 0
		atmosphere.Haze = 1.8
		atmosphere.Parent = Lighting
	end
	if not Lighting:FindFirstChild("BaseColorCorrection") then
		local cc = Instance.new("ColorCorrectionEffect")
		cc.Name = "BaseColorCorrection"
		cc.Saturation = -0.12
		cc.Contrast = 0.06
		cc.TintColor = Color3.fromRGB(235, 240, 255)
		cc.Parent = Lighting
	end
	if AMBIENT_LOOP_ID ~= 0 then
		local ambient = Instance.new("Sound")
		ambient.Name = "AmbientLoop"
		ambient.SoundId = "rbxassetid://" .. AMBIENT_LOOP_ID
		ambient.Looped = true
		ambient.Volume = 0.4
		ambient.Parent = game:GetService("SoundService")
		ambient:Play()
	end
end

-- ================================ ASSEMBLE =================================

-- clear any previous build (Rojo re-syncs / Studio re-runs)
for _, name in { "Facility", "Waypoints", "Entity", "NightShiftSpawn", "ExitZone", "EntitySpawn" } do
	local old = workspace:FindFirstChild(name)
	if old then
		old:Destroy()
	end
end
-- stray spawns (e.g. the template baseplate's) would drop players outside the map
for _, inst in workspace:GetDescendants() do
	if inst:IsA("SpawnLocation") then
		inst:Destroy()
	end
end

spawnPad.Name = "NightShiftSpawn"
spawnPad.Parent = workspace
facility.Parent = workspace
waypointFolder.Parent = workspace
exitZone.Parent = workspace -- root-level: GameManager does workspace:WaitForChild("ExitZone")
entitySpawn.Parent = workspace

local entity = buildEntity()
entity.Parent = workspace
pcall(function()
	entity.PrimaryPart:SetNetworkOwner(nil) -- server drives the entity, no client stutter
end)

setupLighting()

print(("[MapBuilder] Facility built: %d rooms, %d lockers, %d task stations, %d waypoints"):format(#ROOMS, #LOCKERS, #STATIONS, #WAYPOINTS))
