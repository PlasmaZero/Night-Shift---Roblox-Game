--[[
	MapBuilder (Script -> ServerScriptService)
	Builds the ENTIRE one-level facility in code at server start: floors, walls
	(with door cutouts), ceilings, lights, props, lockers, task stations,
	patrol waypoints, the exit elevator, the spawn pad, and the Entity rig.
	No manual Studio building or tagging required.

	FLOOR PLAN (top-down, +Z is "north", 1 unit = 1 stud)

	    X=-112 X=-100        X=-40 X=-10 X=10                X=100
	  Z=114                  ┌────────┐
	                         │BREAKER │        (task: breakers)
	  Z=90   ┌───────────────┴───D────┴──────────────────────┐
	         │                BACK CORRIDOR                   │
	  Z=78   ├──────D─────────────┬═══┬─────────D─────────────┤
	         │                    │ C │                        │
	  Z=60 ┌─┤                    │ O │                        │
	       │M│D   BOILER ROOM    D│ R │D       STORAGE         │
	  Z=48 └─┤  (valves/furnace)  │ R │   (crates/manifest)    │
	  Z=35   ├────D───────────────┤ I │──────────────────D────┤
	         │                    │ D │                        │
	         │    CAFETERIA      D│ O │D       OFFICES         │
	         │  (mop/counter)     │ R │   (server/reports)     │
	  Z=-10  ├───────D────────────┴═══┴────D──────────────────┤
	         │                 MAIN HALL     (task: fire panel)│
	  Z=-30  └───────────────┬────D────┬───────────────────────┘
	                         │  LOBBY  │      (spawn, safe-ish)
	  Z=-60                  └─────────┘

	  M = HIDDEN MAINTENANCE EXIT: the escape elevator. Its unmarked doorway
	  sits in the boiler room's west wall behind the furnace — no glowing sign
	  outside, just a dark "MAINTENANCE" plate and a hazard stripe underfoot.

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
]]

local Lighting = game:GetService("Lighting")
local CollectionService = game:GetService("CollectionService")

-- =============================== CONSTANTS =================================

local FLOOR_Y = 1 -- top surface of the floor (raised so a template Baseplate never z-fights)
local WALL_H = 12 -- walls run FLOOR_Y .. FLOOR_Y + WALL_H
local WALL_T = 1 -- wall thickness
local DOOR_H = 9 -- door opening height
local DOOR_W = 6 -- standard door width (corridor mouths use 10)

local COLOR_WALL = Color3.fromRGB(86, 92, 102)
local COLOR_WALL_TRIM = Color3.fromRGB(48, 52, 60)
local COLOR_FLOOR = Color3.fromRGB(62, 64, 70)
local COLOR_FLOOR_HALL = Color3.fromRGB(70, 72, 80)
local COLOR_CEILING = Color3.fromRGB(40, 42, 48)
local COLOR_METAL = Color3.fromRGB(95, 98, 105)
local COLOR_LOCKER = Color3.fromRGB(56, 74, 86)
local COLOR_PROP = Color3.fromRGB(84, 78, 68)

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
	p.Color = color or COLOR_WALL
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
	Every gap gets a header (wall above the opening) and dark trim jambs.
]]
local function wall(x0, z0, x1, z1, gaps, name)
	local dx, dz = x1 - x0, z1 - z0
	local length = math.abs(dx) + math.abs(dz) -- one of them is 0
	local ux, uz = dx / length, dz / length
	local alongX = math.abs(dx) > 0

	local function segment(a, b, yBottom, height)
		if b - a < 0.05 then
			return
		end
		local mid = (a + b) / 2
		local cx, cz = x0 + ux * mid, z0 + uz * mid
		local size = alongX and Vector3.new(b - a, height, WALL_T) or Vector3.new(WALL_T, height, b - a)
		part(folders.Structure, size, CFrame.new(cx, yBottom + height / 2, cz), COLOR_WALL, Enum.Material.Concrete, name or "Wall")
		if yBottom == FLOOR_Y and b - a > 1 then
			-- dark baseboard along floor-level segments so rooms read as finished
			local bbSize = alongX and Vector3.new(b - a, 0.5, WALL_T + 0.24) or Vector3.new(WALL_T + 0.24, 0.5, b - a)
			part(folders.Structure, bbSize, CFrame.new(cx, FLOOR_Y + 0.25, cz), COLOR_WALL_TRIM, Enum.Material.Metal, "Baseboard")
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
		-- trim jambs on both sides of the opening
		for _, edge in { a, b } do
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
	{ name = "MaintExit", -112, 48, -100, 60, color = Color3.fromRGB(48, 50, 54) },
	{ name = "MainHall", -100, -30, 100, -10, color = COLOR_FLOOR_HALL },
	{ name = "CentralCorridor", -10, -10, 10, 78, color = COLOR_FLOOR_HALL },
	{ name = "BackCorridor", -100, 78, 100, 90, color = COLOR_FLOOR },
	{ name = "Cafeteria", -100, -10, -10, 35, color = Color3.fromRGB(74, 70, 62) },
	{ name = "BoilerRoom", -100, 35, -10, 78, color = Color3.fromRGB(58, 54, 52) },
	{ name = "Offices", 10, -10, 100, 35, color = Color3.fromRGB(66, 68, 74) },
	{ name = "Storage", 10, 35, 100, 78, color = COLOR_FLOOR },
	{ name = "BreakerRoom", -40, 90, -10, 114, color = Color3.fromRGB(52, 50, 54) },
}

for _, r in ROOMS do
	local x0, z0, x1, z1 = r[1], r[2], r[3], r[4]
	slab(x0, z0, x1, z1, FLOOR_Y - 1, 1, r.color, Enum.Material.Concrete, r.name .. "Floor")
	slab(x0, z0, x1, z1, FLOOR_Y + WALL_H, 1, COLOR_CEILING, Enum.Material.Concrete, r.name .. "Ceiling")
end

-- Walls (see the floor plan up top). gap.at = distance from the wall's start point.
wall(-20, -60, 20, -60, {}) -- lobby south
wall(-20, -60, -20, -30, {}) -- lobby west
wall(20, -60, 20, -30, {}) -- lobby east
wall(-100, -30, 100, -30, { { at = 100, width = 8 } }) -- hall south (lobby doorway at X=0)
wall(-100, -30, -100, 90, { { at = 84, width = 4 } }) -- facility west (hidden maintenance doorway at Z=54)
wall(-112, 48, -112, 60, {}) -- maintenance exit west
wall(-112, 60, -100, 60, {}) -- maintenance exit north
wall(-112, 48, -100, 48, {}) -- maintenance exit south
wall(100, -30, 100, 90, {}) -- facility east
wall(-100, 90, 100, 90, { { at = 75, width = DOOR_W } }) -- facility north (breaker door at X=-25)
wall(-100, -10, 100, -10, { -- hall north: cafeteria door, corridor mouth, offices door
	{ at = 45, width = DOOR_W }, -- X=-55
	{ at = 100, width = 10 }, -- X=0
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
	{ at = 100, width = 10 }, -- X=0
	{ at = 155, width = DOOR_W }, -- X=55
})
wall(-40, 90, -40, 114, {}) -- breaker room west
wall(-40, 114, -10, 114, {}) -- breaker room north
wall(-10, 90, -10, 114, {}) -- breaker room east

-- ============================= CEILING LIGHTS ==============================

local rng = Random.new(2026) -- deterministic build

local function ceilingFixture(x, z)
	-- housing frame + neon panel, with warm/cool color variance per fixture
	local warmth = rng:NextNumber()
	local panelColor = Color3.fromRGB(210, 218, 232):Lerp(Color3.fromRGB(238, 228, 200), warmth)
	part(
		folders.Lights,
		Vector3.new(3.8, 0.25, 1.6),
		CFrame.new(x, FLOOR_Y + WALL_H - 0.2, z),
		COLOR_WALL_TRIM,
		Enum.Material.Metal,
		"LightHousing"
	)
	local fixture = part(
		folders.Lights,
		Vector3.new(3.4, 0.3, 1.2),
		CFrame.new(x, FLOOR_Y + WALL_H - 0.35, z),
		panelColor,
		Enum.Material.Neon,
		"LightFixture"
	)
	local light = Instance.new("SurfaceLight")
	light.Face = Enum.NormalId.Bottom
	light.Angle = 130
	light.Range = 18
	light.Brightness = 0.8
	light.Color = panelColor
	light.Shadows = false
	light.Parent = fixture
	local roll = rng:NextNumber()
	if roll < 0.08 then
		-- dead fixture: permanent dark patch (NightEvents leaves these alone)
		fixture:SetAttribute("Dead", true)
		fixture.Material = Enum.Material.SmoothPlastic
		fixture.Color = Color3.fromRGB(110, 112, 110)
		light.Enabled = false
	elseif roll < 0.36 then
		CollectionService:AddTag(light, "FlickerLight") -- ~28% of fixtures flicker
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
	{ 0, -45 }, { -25, 102 }, -- lobby, breaker room
	{ -103, 51 }, -- hidden maintenance exit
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
	light.Shadows = false
	light.Enabled = false
	light.Parent = casing
end

-- ============================= HIDING LOCKERS ==============================
-- Hollow metal lockers with an eye-level vent slit so hiding works in first
-- person: you can genuinely watch the entity walk past through the slit.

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
	piece(Vector3.new(W, 4.0, 0.25), Vector3.new(0, 2.0, -D / 2 + 0.125), doorColor, "DoorLower")
	piece(Vector3.new(W, 1.6, 0.25), Vector3.new(0, 6.2, -D / 2 + 0.125), doorColor, "DoorUpper")
	-- three thin vent bars across the slit
	for i = 1, 3 do
		piece(Vector3.new(W, 0.12, 0.2), Vector3.new(0, 3.95 + i * 0.35, -D / 2 + 0.1), COLOR_WALL_TRIM, "VentBar")
	end
	local handle = piece(Vector3.new(0.2, 0.8, 0.2), Vector3.new(W / 2 - 0.5, 3.4, -D / 2 - 0.05), Color3.fromRGB(160, 160, 160), "Handle")
	handle.Material = Enum.Material.Metal

	-- invisible interior volume = the tagged HidingSpot (players teleport to its CFrame)
	local interior = part(model, Vector3.new(W - 0.6, H - 0.5, D - 0.6), cf * CFrame.new(0, H / 2, 0), COLOR_LOCKER, Enum.Material.Metal, "HidingSpot")
	interior.Transparency = 1
	interior.CanCollide = false
	interior.CanQuery = false -- sightline checks should only hit the shell, not this volume
	CollectionService:AddTag(interior, "HidingSpot")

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
	local p = part(waypointFolder, Vector3.new(1, 1, 1), CFrame.new(wp[1], FLOOR_Y + 1, wp[2]), COLOR_WALL, Enum.Material.Plastic, "WP" .. i)
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
end

-- ======================= HIDDEN MAINTENANCE EXIT ===========================
-- The escape elevator hides in a small maintenance room OUTSIDE the boiler
-- room's west wall, behind the furnace. Nothing glows on the facility side:
-- just an unmarked 4-stud doorway, a dark "MAINTENANCE" plate you need a
-- flashlight to read, and a hazard stripe underfoot. The EXIT sign and the
-- red/green status light are only visible once you're inside.

-- exit trigger volume filling the hidden room (GameManager listens to it)
local exitZone = part(folders.Structure, Vector3.new(10, 9, 10), CFrame.new(-106, FLOOR_Y + 4.5, 54), COLOR_WALL, Enum.Material.Plastic, "ExitZone")
exitZone.Transparency = 1
exitZone.CanCollide = false
exitZone.CanQuery = false -- must never block the entity-observation raycasts

-- elevator doors on the room's far (west) wall
part(folders.Props, Vector3.new(0.4, 10, 6.6), CFrame.new(-111.3, FLOOR_Y + 5, 54), COLOR_WALL_TRIM, Enum.Material.Metal, "ElevatorFrame")
for _, doorZ in { 52.5, 55.5 } do
	part(folders.Props, Vector3.new(0.35, 9, 2.85), CFrame.new(-111.05, FLOOR_Y + 4.5, doorZ), Color3.fromRGB(125, 128, 135), Enum.Material.Metal, "ElevatorDoor")
end
local seam = part(folders.Props, Vector3.new(0.3, 8.6, 0.18), CFrame.new(-110.95, FLOOR_Y + 4.3, 54), Color3.fromRGB(60, 220, 120), Enum.Material.Neon, "ElevatorSeam")
seam.Transparency = 0.35

-- glowing EXIT sign above the doors, readable only from inside the room
local sign = part(folders.Props, Vector3.new(4.4, 1.4, 0.3), cfAt(-111.2, FLOOR_Y + 10.4, 54, "posX"), Color3.fromRGB(10, 30, 12), Enum.Material.SmoothPlastic, "ExitSign")
local signGui = Instance.new("SurfaceGui")
signGui.Face = Enum.NormalId.Front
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

-- status light beside the doors: red during tasks, green when the exit opens
local elevatorLight = part(folders.Props, Vector3.new(0.6, 0.6, 0.6), CFrame.new(-111, FLOOR_Y + 8.3, 58.2), Color3.fromRGB(255, 40, 40), Enum.Material.Neon, "ElevatorLight")
local elevatorPoint = Instance.new("PointLight")
elevatorPoint.Color = Color3.fromRGB(255, 40, 40)
elevatorPoint.Range = 12
elevatorPoint.Brightness = 1.2
elevatorPoint.Parent = elevatorLight

-- boiler-room side of the doorway: subtle, findable, never glowing.
-- dark plate beside the opening (flashlight reveals it)
local maintPlate = part(folders.Props, Vector3.new(3.2, 1, 0.2), cfAt(-99.35, FLOOR_Y + 7.4, 58.6, "posX"), Color3.fromRGB(34, 36, 40), Enum.Material.SmoothPlastic, "MaintPlate")
local plateGui = Instance.new("SurfaceGui")
plateGui.Face = Enum.NormalId.Front
plateGui.CanvasSize = Vector2.new(320, 100)
plateGui.Parent = maintPlate
local plateText = Instance.new("TextLabel")
plateText.Size = UDim2.fromScale(1, 1)
plateText.BackgroundTransparency = 1
plateText.Font = Enum.Font.Code
plateText.TextScaled = true
plateText.Text = "MAINTENANCE"
plateText.TextColor3 = Color3.fromRGB(125, 128, 120)
plateText.Parent = plateGui
-- hazard stripe across the threshold
part(folders.Props, Vector3.new(1.6, 0.09, 4.2), CFrame.new(-100, FLOOR_Y + 0.045, 54), Color3.fromRGB(190, 160, 40), Enum.Material.SmoothPlastic, "HazardStripe")
-- crates flanking the gap so it hides in the room's clutter
part(folders.Props, Vector3.new(2.6, 2.6, 2.6), CFrame.new(-96.6, FLOOR_Y + 1.3, 50.4), Color3.fromRGB(105, 85, 60), Enum.Material.WoodPlanks, "Crate")
part(folders.Props, Vector3.new(2.6, 2.6, 2.6), CFrame.new(-96.6, FLOOR_Y + 1.3, 57.8), Color3.fromRGB(105, 85, 60), Enum.Material.WoodPlanks, "Crate")
part(folders.Props, Vector3.new(2.6, 2.6, 2.6), CFrame.new(-96.6, FLOOR_Y + 3.9, 57.8), Color3.fromRGB(105, 85, 60), Enum.Material.WoodPlanks, "Crate")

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

local entitySpawn = part(folders.Structure, Vector3.new(1, 1, 1), CFrame.new(-25, FLOOR_Y + 3, 102), COLOR_WALL, Enum.Material.Plastic, "EntitySpawn")
entitySpawn.Transparency = 1
entitySpawn.CanCollide = false
entitySpawn.CanQuery = false

-- Tall, gaunt, near-black hunter rig with glowing red eyes and a smoke
-- shroud. Every part is ANCHORED: EntityAI moves the whole model with
-- PivotTo each frame (kinematic — no Humanoid physics, which a legless
-- custom rig can't be trusted with), so it needs no animations and can
-- never fall over, sink, or get shoved.
local function buildEntity()
	local model = Instance.new("Model")
	model.Name = "Entity"

	local hrp = Instance.new("Part")
	hrp.Name = "HumanoidRootPart"
	hrp.Size = Vector3.new(2, 2, 1)
	hrp.Transparency = 1
	hrp.Anchored = true
	hrp.CanCollide = false
	hrp.CanTouch = false
	hrp.CanQuery = false
	hrp.CFrame = entitySpawn.CFrame + Vector3.new(0, 0.6, 0) -- root rest height (EntityAI keeps it here)
	hrp.Parent = model

	local bodyColor = Color3.fromRGB(12, 12, 14)
	local function limb(size, offset, color, material, name)
		local p = Instance.new("Part")
		p.Size = size
		p.Color = color or bodyColor
		p.Material = material or Enum.Material.Slate
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.CFrame = hrp.CFrame * offset
		p.Name = name or "Limb"
		p.Parent = model
		return p
	end

	-- torso tapers out into a wide, ragged shroud instead of legs
	limb(Vector3.new(2.4, 4.8, 1.4), CFrame.new(0, 1.4, 0), nil, nil, "Body")
	limb(Vector3.new(3.0, 3.0, 1.8), CFrame.new(0, -1.8, 0), nil, nil, "Shroud")
	local head = limb(Vector3.new(1.5, 1.5, 1.5), CFrame.new(0, 4.5, 0), nil, nil, "Head")
	limb(Vector3.new(0.7, 5.6, 0.7), CFrame.new(-1.55, 0.4, 0) * CFrame.Angles(0, 0, math.rad(4)), nil, nil, "ArmL")
	limb(Vector3.new(0.7, 5.6, 0.7), CFrame.new(1.55, 0.4, 0) * CFrame.Angles(0, 0, math.rad(-4)), nil, nil, "ArmR")
	limb(Vector3.new(0.34, 0.16, 0.1), CFrame.new(-0.34, 4.65, -0.76), Color3.fromRGB(255, 30, 30), Enum.Material.Neon, "EyeL")
	limb(Vector3.new(0.34, 0.16, 0.1), CFrame.new(0.34, 4.65, -0.76), Color3.fromRGB(255, 30, 30), Enum.Material.Neon, "EyeR")

	-- EntityAI brightens this glow while it's chasing
	local glow = Instance.new("PointLight")
	glow.Name = "EyeGlow"
	glow.Color = Color3.fromRGB(255, 30, 30)
	glow.Range = 14
	glow.Brightness = 0.8
	glow.Shadows = false
	glow.Parent = head

	-- dark wisps curling off the shroud (built-in texture, no assets)
	local wisp = Instance.new("ParticleEmitter")
	wisp.Name = "Wisp"
	wisp.Texture = "rbxasset://textures/particles/smoke_main.dds"
	wisp.Color = ColorSequence.new(Color3.fromRGB(30, 8, 8), Color3.fromRGB(5, 5, 7))
	wisp.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.6),
		NumberSequenceKeypoint.new(1, 3.2),
	})
	wisp.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(1, 1),
	})
	wisp.Lifetime = NumberRange.new(0.8, 1.5)
	wisp.Rate = 7
	wisp.Speed = NumberRange.new(0.4, 1)
	wisp.Acceleration = Vector3.new(0, 1.4, 0)
	wisp.LockedToPart = false
	wisp.Parent = model:FindFirstChild("Shroud")

	model.PrimaryPart = hrp
	return model
end

-- ================================= PROPS ===================================

local Props = folders.Props

local function box(size, x, y, z, color, material, facing, name)
	return part(Props, size, cfAt(x, y, z, facing or "negZ"), color or COLOR_PROP, material or Enum.Material.WoodPlanks, name or "Prop")
end

-- Lobby: reception desk + planters
box(Vector3.new(10, 3.2, 3), 10, FLOOR_Y + 1.6, -50, Color3.fromRGB(70, 60, 50), Enum.Material.Wood, "negZ", "ReceptionDesk") -- clear of the spawn pad footprint
for _, pz in { { -14, -52 }, { -15, -33 } } do
	local pot = part(Props, Vector3.new(1.6, 2.2, 2.2), CFrame.new(pz[1], FLOOR_Y + 0.8, pz[2]) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(90, 70, 60), Enum.Material.Concrete, "PlantPot")
	pot.Shape = Enum.PartType.Cylinder
	local leaves = part(Props, Vector3.new(2.6, 2.6, 2.6), CFrame.new(pz[1], FLOOR_Y + 3, pz[2]), Color3.fromRGB(30, 60, 35), Enum.Material.Grass, "PlantLeaves")
	leaves.Shape = Enum.PartType.Ball
end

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
box(Vector3.new(6, 1.6, 2), 60, FLOOR_Y + 0.8, -11.6, COLOR_METAL, Enum.Material.Metal, "negZ", "Bench")

-- Cafeteria: tables + serving counter
for _, tx in { -80, -60, -40 } do
	for _, tz in { 8, 24 } do
		box(Vector3.new(6, 0.4, 3.5), tx, FLOOR_Y + 2.3, tz, Color3.fromRGB(120, 110, 95), Enum.Material.Wood, "negZ", "TableTop")
		box(Vector3.new(0.7, 2.1, 0.7), tx, FLOOR_Y + 1.05, tz, COLOR_METAL, Enum.Material.Metal, "negZ", "TableLeg")
	end
end
box(Vector3.new(4.4, 2.8, 18), -97.3, FLOOR_Y + 1.4, 12, Color3.fromRGB(150, 150, 155), Enum.Material.Metal, "negZ", "ServingCounter")
-- the spill the mop task refers to
local puddle = part(Props, Vector3.new(0.12, 5, 5), CFrame.new(-54, FLOOR_Y + 0.06, 19) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(20, 22, 26), Enum.Material.SmoothPlastic, "Spill")
puddle.Shape = Enum.PartType.Cylinder
puddle.CanCollide = false

-- Boiler Room: tanks, furnace, pipes
for _, bx in { -30, -44, -69 } do
	local tank = part(Props, Vector3.new(10, 8, 8), CFrame.new(bx, FLOOR_Y + 5, 66) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(96, 60, 48), Enum.Material.CorrodedMetal, "BoilerTank")
	tank.Shape = Enum.PartType.Cylinder
end
box(Vector3.new(5, 7, 10), -96.5, FLOOR_Y + 3.5, 45, Color3.fromRGB(60, 50, 46), Enum.Material.CorrodedMetal, "posX", "Furnace")
local pipe = part(Props, Vector3.new(84, 1.4, 1.4), CFrame.new(-55, FLOOR_Y + 10, 76.6), Color3.fromRGB(110, 100, 90), Enum.Material.Metal, "Pipe")
pipe.Shape = Enum.PartType.Cylinder
local pipeDrop = part(Props, Vector3.new(11, 1.2, 1.2), CFrame.new(-14, FLOOR_Y + 5.5, 76.6) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(110, 100, 90), Enum.Material.Metal, "PipeDrop")
pipeDrop.Shape = Enum.PartType.Cylinder

-- Storage: wall shelving, a freestanding aisle, crate clusters
box(Vector3.new(3.5, 8, 20), 97.7, FLOOR_Y + 4, 48, COLOR_METAL, Enum.Material.Metal, "negZ", "WallShelf")
box(Vector3.new(3.5, 8, 12), 97.7, FLOOR_Y + 4, 70, COLOR_METAL, Enum.Material.Metal, "negZ", "WallShelf")
box(Vector3.new(3.5, 8, 20), 55, FLOOR_Y + 4, 47, COLOR_METAL, Enum.Material.Metal, "negZ", "AisleShelf")
local CRATES = { { 62, 64 }, { 67, 61 }, { 64, 69 }, { 72, 66 }, { 70, 71 }, { 62, 64, 2 } } -- third value = stacked layer
for _, c in CRATES do
	local y = FLOOR_Y + 1.3 + (c[3] and 2.6 or 0)
	box(Vector3.new(2.6, 2.6, 2.6), c[1], y, c[2], Color3.fromRGB(105, 85, 60), Enum.Material.WoodPlanks, "negZ", "Crate")
end

-- Offices: desk pods with dividers + server rack + filing cabinets
local DESKS = { { 30, 8 }, { 55, 8 }, { 80, 8 }, { 30, 22 }, { 80, 22 } }
for _, d in DESKS do
	box(Vector3.new(5, 0.35, 2.2), d[1], FLOOR_Y + 2.3, d[2], Color3.fromRGB(110, 105, 95), Enum.Material.Wood, "negZ", "Desk")
	box(Vector3.new(0.6, 2.1, 0.6), d[1], FLOOR_Y + 1.05, d[2], COLOR_METAL, Enum.Material.Metal, "negZ", "DeskLeg")
	box(Vector3.new(1.8, 1.2, 0.5), d[1], FLOOR_Y + 3.2, d[2], Color3.fromRGB(25, 28, 32), Enum.Material.Glass, "negZ", "Monitor")
end
box(Vector3.new(0.4, 4.5, 7), 42.5, FLOOR_Y + 2.25, 8, Color3.fromRGB(75, 80, 88), Enum.Material.Fabric, "negZ", "Divider")
box(Vector3.new(0.4, 4.5, 7), 67.5, FLOOR_Y + 2.25, 8, Color3.fromRGB(75, 80, 88), Enum.Material.Fabric, "negZ", "Divider")
box(Vector3.new(4, 8, 2.5), 55, FLOOR_Y + 4, 33, Color3.fromRGB(30, 34, 40), Enum.Material.Metal, "negZ", "ServerRack")
box(Vector3.new(3.5, 5, 10), 97.7, FLOOR_Y + 2.5, 10, COLOR_METAL, Enum.Material.Metal, "negZ", "FilingCabinets")

-- Back Corridor: overhead pipe + clutter
local backPipe = part(Props, Vector3.new(190, 1.4, 1.4), CFrame.new(0, FLOOR_Y + 10.3, 88.6), Color3.fromRGB(110, 100, 90), Enum.Material.Metal, "Pipe")
backPipe.Shape = Enum.PartType.Cylinder
box(Vector3.new(2.6, 2.6, 2.6), 85, FLOOR_Y + 1.3, 86.5, Color3.fromRGB(105, 85, 60), Enum.Material.WoodPlanks, "negZ", "Crate")
box(Vector3.new(2.6, 2.6, 2.6), 88, FLOOR_Y + 1.3, 83, Color3.fromRGB(105, 85, 60), Enum.Material.WoodPlanks, "negZ", "Crate")

-- Breaker Room: the two non-task breaker boxes flanking the task panel
box(Vector3.new(4, 5, 0.6), -34, FLOOR_Y + 4.7, 113.2, Color3.fromRGB(70, 74, 80), Enum.Material.Metal, "negZ", "BreakerBox")
box(Vector3.new(4, 5, 0.6), -16, FLOOR_Y + 4.7, 113.2, Color3.fromRGB(70, 74, 80), Enum.Material.Metal, "negZ", "BreakerBox")

-- ========================= LIGHTING & ATMOSPHERE ===========================
-- (Lighting.Technology can't be set at runtime — the Rojo project/BuildGuide
-- sets it to Future; everything scriptable is handled here.)

local function setupLighting()
	pcall(function()
		Lighting.ClockTime = 0
		Lighting.Brightness = 1
		Lighting.Ambient = Color3.fromRGB(16, 16, 22)
		Lighting.OutdoorAmbient = Color3.fromRGB(4, 4, 8)
		Lighting.GlobalShadows = true
		Lighting.FogColor = Color3.fromRGB(6, 6, 10)
		Lighting.FogEnd = 160
		Lighting.ExposureCompensation = 0.15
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
	if not Lighting:FindFirstChild("BaseBloom") then
		-- soft halo on neon (fixtures, station glow, the entity's eyes)
		local bloom = Instance.new("BloomEffect")
		bloom.Name = "BaseBloom"
		bloom.Intensity = 0.35
		bloom.Size = 24
		bloom.Threshold = 1.05
		bloom.Parent = Lighting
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
entity.Parent = workspace -- fully anchored; EntityAI PivotTo's it server-side

setupLighting()

print(("[MapBuilder] Facility built: %d rooms, %d lockers, %d task stations, %d waypoints"):format(#ROOMS, #LOCKERS, #STATIONS, #WAYPOINTS))
