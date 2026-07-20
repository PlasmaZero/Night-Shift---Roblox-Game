--[[
	MapBuilder (Script -> ServerScriptService)
	Builds the ENTIRE one-level HELIOS-7 research facility in code at server
	start: floors, walls (with door cutouts), ceilings, light panels, props,
	hiding pods, task terminals, patrol waypoints, the exit elevator, the
	spawn pad, and the SENTINEL rig. No manual Studio building or tagging.

	FLOOR PLAN (top-down, +Z is "north", 1 unit = 1 stud)

	         X=-100          X=-40 X=-10 X=10                X=100
	  Z=114                  ┌────────┐
	                         │ POWER  │        (task: reroute power)
	  Z=90   ┌───────────────┴───D────┴──────────────────────┐
	         │                BACK CORRIDOR                   │
	  Z=78   ├──────D─────────────┬═══┬─────────D─────────────┤
	         │                    │ C │                        │
	         │   REACTOR CORE    D│ O │D     SERVER FARM       │
	         │  (coolant/reactor) │ R │   (drives/data fault)  │
	  Z=35   ├────D───────────────┤ R ├──────────────────D────┤
	         │                    │ I │                        │
	         │     BIO LAB       D│ D │D     CONTROL ROOM      │
	         │   (leak/vault)     │ O │  (mainframe/archives)  │
	  Z=-10  ├───────D────────────┴═══┴────D──────────────────┤
	         │                MAIN HALL    (task: security grid)│
	  Z=-30  └───────────────┬────D────┬───────────────────────┘
	                         │ ATRIUM  │      (spawn, safe-ish)
	  Z=-60                  └───╥───╥─┘
	                             │ELEV│      (exit zone -> next night)
	  Z=-70                      └────┘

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
-- Standard door width (corridor mouths use 10). Keep this >= 8: the trim jambs
-- eat ~0.6 studs and the SENTINEL pathfinds with AgentRadius 2 — at 6 the
-- navmesh can't fit a path through and it gets trapped in whatever room it's in.
local DOOR_W = 8

local COLOR_WALL = Color3.fromRGB(78, 84, 96)
local COLOR_WALL_TRIM = Color3.fromRGB(38, 44, 56)
local COLOR_FLOOR = Color3.fromRGB(52, 56, 64)
local COLOR_FLOOR_HALL = Color3.fromRGB(60, 64, 74)
local COLOR_CEILING = Color3.fromRGB(34, 38, 46)
local COLOR_METAL = Color3.fromRGB(100, 106, 116)
local COLOR_POD = Color3.fromRGB(108, 116, 128) -- hiding pod shells
local COLOR_PROP = Color3.fromRGB(46, 52, 62)
local COLOR_CONSOLE = Color3.fromRGB(30, 34, 42) -- dark tech housings
local COLOR_SCREEN = Color3.fromRGB(16, 22, 30) -- unlit display glass
local COLOR_ACCENT = Color3.fromRGB(70, 200, 255) -- facility cyan (signage/trim)
local COLOR_ACCENT_DIM = Color3.fromRGB(36, 96, 128)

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
	{ name = "Atrium", -20, -60, 20, -30, color = COLOR_FLOOR_HALL },
	{ name = "Elevator", -6, -70, 6, -60, color = COLOR_FLOOR_HALL },
	{ name = "MainHall", -100, -30, 100, -10, color = COLOR_FLOOR_HALL },
	{ name = "CentralCorridor", -10, -10, 10, 78, color = COLOR_FLOOR_HALL },
	{ name = "BackCorridor", -100, 78, 100, 90, color = COLOR_FLOOR },
	{ name = "BioLab", -100, -10, -10, 35, color = Color3.fromRGB(62, 70, 74) },
	{ name = "ReactorCore", -100, 35, -10, 78, color = Color3.fromRGB(58, 52, 54) },
	{ name = "ControlRoom", 10, -10, 100, 35, color = Color3.fromRGB(54, 58, 70) },
	{ name = "ServerFarm", 10, 35, 100, 78, color = COLOR_FLOOR },
	{ name = "PowerNexus", -40, 90, -10, 114, color = Color3.fromRGB(46, 48, 60) },
}

for _, r in ROOMS do
	local x0, z0, x1, z1 = r[1], r[2], r[3], r[4]
	slab(x0, z0, x1, z1, FLOOR_Y - 1, 1, r.color, Enum.Material.Concrete, r.name .. "Floor")
	slab(x0, z0, x1, z1, FLOOR_Y + WALL_H, 1, COLOR_CEILING, Enum.Material.Concrete, r.name .. "Ceiling")
end

-- Walls (see the floor plan up top). gap.at = distance from the wall's start point.
wall(-20, -60, 20, -60, { { at = 20, width = 8 } }) -- lobby south (elevator opening)
wall(-6, -70, -6, -60, {}) -- elevator alcove west
wall(6, -70, 6, -60, {}) -- elevator alcove east
wall(-6, -70, 6, -70, {}) -- elevator alcove back
wall(-20, -60, -20, -30, {}) -- lobby west
wall(20, -60, 20, -30, {}) -- lobby east
wall(-100, -30, 100, -30, { { at = 100, width = 8 } }) -- hall south (lobby doorway at X=0)
wall(-100, -30, -100, 90, {}) -- facility west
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
	-- recessed cool-white panel with a dark bezel: sterile lab light
	local fixture = part(
		folders.Lights,
		Vector3.new(4.2, 0.25, 1.6),
		CFrame.new(x, FLOOR_Y + WALL_H - 0.3, z),
		Color3.fromRGB(198, 214, 235),
		Enum.Material.Neon,
		"LightPanel"
	)
	-- bezel lives in Structure: NightEvents/LightFlicker only touch the Lights folder
	part(
		folders.Structure,
		Vector3.new(4.6, 0.2, 2.0),
		CFrame.new(x, FLOOR_Y + WALL_H - 0.12, z),
		COLOR_WALL_TRIM,
		Enum.Material.Metal,
		"LightBezel"
	)
	local light = Instance.new("SurfaceLight")
	light.Face = Enum.NormalId.Bottom
	light.Angle = 130
	light.Range = 17
	light.Brightness = 0.65
	light.Color = Color3.fromRGB(205, 222, 250)
	light.Shadows = false
	light.Parent = fixture
	if rng:NextNumber() < 0.3 then
		CollectionService:AddTag(light, "FlickerLight") -- ~30% of panels flicker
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

-- ============================ MAINTENANCE PODS =============================
-- Hollow high-tech maintenance pods with an eye-level vent slit so hiding
-- works in first person: you genuinely watch the SENTINEL glide past through
-- the slit. A cyan status strip on the door edge makes pods findable in the
-- dark without giving the room away.

local function buildLocker(x, z, facing)
	local cf = cfAt(x, FLOOR_Y, z, facing) -- LookVector points OUT of the door
	local W, H, D = 3, 7, 2.2
	local model = Instance.new("Model")
	model.Name = "MaintenancePod"

	local function piece(size, offset, color, name)
		return part(model, size, cf * CFrame.new(offset), color or COLOR_POD, Enum.Material.Metal, name or "PodPart")
	end

	piece(Vector3.new(W, H, 0.25), Vector3.new(0, H / 2, D / 2 - 0.125), nil, "Back")
	piece(Vector3.new(0.25, H, D), Vector3.new(-W / 2 + 0.125, H / 2, 0), nil, "SideL")
	piece(Vector3.new(0.25, H, D), Vector3.new(W / 2 - 0.125, H / 2, 0), nil, "SideR")
	piece(Vector3.new(W, 0.25, D), Vector3.new(0, H - 0.125, 0), nil, "Top")
	-- rounded-cap look: a slightly proud crown with a dark seam
	piece(Vector3.new(W + 0.2, 0.35, D + 0.2), Vector3.new(0, H + 0.05, 0), COLOR_WALL_TRIM, "Crown")
	-- door front (local -Z), split so a vent slit remains at camera height (~4..5.4)
	local doorColor = Color3.fromRGB(84, 92, 106)
	piece(Vector3.new(W, 4.0, 0.25), Vector3.new(0, 2.0, -D / 2 + 0.125), doorColor, "DoorLower")
	piece(Vector3.new(W, 1.6, 0.25), Vector3.new(0, 6.2, -D / 2 + 0.125), doorColor, "DoorUpper")
	-- three thin vent bars across the slit
	for i = 1, 3 do
		piece(Vector3.new(W, 0.12, 0.2), Vector3.new(0, 3.95 + i * 0.35, -D / 2 + 0.1), COLOR_WALL_TRIM, "VentBar")
	end
	-- door-edge status strip: dim cyan glow, the "this pod is operational" tell
	local strip = piece(Vector3.new(0.15, 5.2, 0.1), Vector3.new(-W / 2 + 0.35, 3.2, -D / 2 - 0.05), COLOR_ACCENT_DIM, "StatusStrip")
	strip.Material = Enum.Material.Neon
	local handle = piece(Vector3.new(0.2, 0.8, 0.2), Vector3.new(W / 2 - 0.5, 3.4, -D / 2 - 0.05), Color3.fromRGB(170, 176, 186), "Handle")
	handle.Material = Enum.Material.Metal

	-- invisible interior volume = the tagged HidingSpot (players teleport to its CFrame)
	local interior = part(model, Vector3.new(W - 0.6, H - 0.5, D - 0.6), cf * CFrame.new(0, H / 2, 0), COLOR_POD, Enum.Material.Metal, "HidingSpot")
	interior.Transparency = 1
	interior.CanCollide = false
	interior.CanQuery = false -- sightline checks should only hit the shell, not this volume
	CollectionService:AddTag(interior, "HidingSpot")

	model.Parent = folders.Lockers
end

local LOCKERS = { -- {x, z, facing (direction the door opens toward)}
	{ -11.6, 20, "negX" }, -- Bio Lab, on the corridor-side wall
	{ -70, -8.4, "posZ" }, -- Bio Lab, on the hall-side wall
	{ -11.6, 64, "negX" }, -- Reactor Core, corridor-side wall
	{ -98.4, 70, "posX" }, -- Reactor Core, west wall
	{ 11.6, 64, "posX" }, -- Server Farm, corridor-side wall
	{ 64, 76.4, "negZ" }, -- Server Farm, north wall
	{ 11.6, 20, "posX" }, -- Control Room, corridor-side wall
	{ 90, -8.4, "posZ" }, -- Control Room, south wall
	{ -70, -28.4, "posZ" }, -- Main Hall, south wall
	{ 30, -11.6, "negZ" }, -- Main Hall, north wall
	{ -8.4, 34, "posX" }, -- Central Corridor, west wall
	{ 30, 88.4, "negZ" }, -- Back Corridor, north wall
	{ -38.4, 100, "posX" }, -- Power Nexus, west wall
}
for _, l in LOCKERS do
	buildLocker(l[1], l[2], l[3])
end

-- ============================ TASK TERMINALS ===============================
-- style "console" = angled floor kiosk, style "panel" = wall-mounted display.
-- The SCREEN is the tagged part: TaskStation.server.lua turns it into a
-- multi-stage skill-check terminal (checks = how many) and drives its
-- idle/active/working/done glow.

local function screenLabel(screen, text)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(240, 200)
	gui.Parent = screen
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 0.22)
	label.Position = UDim2.fromScale(0, 0.72)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.Code
	label.TextScaled = true
	label.Text = text
	label.TextColor3 = COLOR_ACCENT
	label.TextTransparency = 0.1
	label.Parent = gui
end

local function buildStation(def)
	local screen
	if def.style == "panel" then
		-- wall unit: dark frame with a proud display and an accent underline
		local cf = cfAt(def.x, FLOOR_Y + 4.7, def.z, def.facing)
		part(folders.TaskStations, Vector3.new(3.0, 3.6, 0.3), cf * CFrame.new(0, 0, 0.15), COLOR_CONSOLE, Enum.Material.Metal, "TerminalFrame")
		screen = part(folders.TaskStations, Vector3.new(2.4, 3, 0.25), cf, COLOR_SCREEN, Enum.Material.Glass, "TaskStation")
		local underline = part(folders.TaskStations, Vector3.new(2.4, 0.12, 0.1), cf * CFrame.new(0, -1.75, -0.1), COLOR_ACCENT_DIM, Enum.Material.Neon, "TerminalTrim")
		underline.CanQuery = false
	else
		-- floor kiosk: skirted pedestal, keyboard shelf, screen tilted up at 35°
		local cf = cfAt(def.x, FLOOR_Y, def.z, def.facing)
		part(folders.TaskStations, Vector3.new(2.4, 0.3, 1.5), cf * CFrame.new(0, 0.15, 0), COLOR_WALL_TRIM, Enum.Material.Metal, "TerminalBase")
		part(folders.TaskStations, Vector3.new(2.0, 2.6, 1.1), cf * CFrame.new(0, 1.6, 0.1), COLOR_CONSOLE, Enum.Material.Metal, "TerminalBody")
		part(folders.TaskStations, Vector3.new(1.8, 0.15, 0.8), cf * CFrame.new(0, 2.5, -0.55), COLOR_WALL_TRIM, Enum.Material.Metal, "TerminalShelf")
		for _, sx in { -1.02, 1.02 } do
			local edge = part(folders.TaskStations, Vector3.new(0.08, 2.2, 0.08), cf * CFrame.new(sx, 1.7, -0.42), COLOR_ACCENT_DIM, Enum.Material.Neon, "TerminalTrim")
			edge.CanQuery = false
		end
		screen = part(
			folders.TaskStations,
			Vector3.new(2.4, 1.8, 0.22),
			cf * CFrame.new(0, 3.35, -0.15) * CFrame.Angles(math.rad(35), 0, 0),
			COLOR_SCREEN,
			Enum.Material.Glass,
			"TaskStation"
		)
	end
	screenLabel(screen, def.name)
	screen:SetAttribute("TaskName", def.name)
	screen:SetAttribute("Checks", def.checks or 3)
	CollectionService:AddTag(screen, "TaskStation")
end

local STATIONS = {
	{ name = "Reroute Main Power", x = -25, z = 113.2, facing = "negZ", style = "panel", checks = 5 }, -- Power Nexus, north wall
	{ name = "Contain the Leak", x = -54, z = 16, facing = "negZ", style = "console", checks = 3 }, -- Bio Lab, mid floor by the leak
	{ name = "Seal the Specimen Vault", x = -94, z = 18, facing = "posX", style = "console", checks = 3 }, -- Bio Lab, by cold storage
	{ name = "Purge the Coolant Loop", x = -44, z = 60, facing = "negZ", style = "console", checks = 4 }, -- Reactor Core, front of tank
	{ name = "Restart the Reactor", x = -93.6, z = 45, facing = "posX", style = "panel", checks = 4 }, -- Reactor Core, west wall housing
	{ name = "Swap the Drive Arrays", x = 66, z = 56, facing = "negZ", style = "console", checks = 3 }, -- Server Farm, rack cluster
	{ name = "Trace the Data Fault", x = 57.1, z = 45, facing = "posX", style = "panel", checks = 3 }, -- Server Farm, aisle rack east face
	{ name = "Reboot the Mainframe", x = 55, z = 31.5, facing = "negZ", style = "panel", checks = 4 }, -- Control Room, mainframe rack
	{ name = "Sync the Archives", x = 95.6, z = 10, facing = "negX", style = "panel", checks = 3 }, -- Control Room, archive wall
	{ name = "Reset the Security Grid", x = -40, z = -29.2, facing = "posZ", style = "panel", checks = 3 }, -- Main Hall, south wall
}
for _, def in STATIONS do
	buildStation(def)
end

-- ============================ ENTITY WAYPOINTS =============================
-- Ordered as a patrol loop through every area (EntityAI walks them in order).

local WAYPOINTS = { -- {x, z}
	{ 0, -20 }, -- main hall center
	{ -80, -20 }, -- main hall west
	{ -55, 15 }, -- bio lab south
	{ -85, 28 }, -- bio lab west
	{ -90, 70 }, -- reactor west
	{ -50, 60 }, -- reactor center
	{ -60, 84 }, -- back corridor west
	{ -25, 102 }, -- power nexus
	{ 60, 84 }, -- back corridor east
	{ 45, 65 }, -- server farm center
	{ 85, 45 }, -- server farm southeast
	{ 85, 25 }, -- control room east
	{ 55, 15 }, -- control room south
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

-- ============================ EXIT ELEVATOR ================================

-- exit trigger volume filling the alcove (GameManager listens to it)
local exitZone = part(folders.Structure, Vector3.new(10, 9, 9), CFrame.new(0, FLOOR_Y + 4.5, -65), COLOR_WALL, Enum.Material.Plastic, "ExitZone")
exitZone.Transparency = 1
exitZone.CanCollide = false
exitZone.CanQuery = false -- must never block the entity-observation raycasts

-- glowing EXIT sign above the elevator door, readable from inside the lobby
local sign = part(folders.Props, Vector3.new(4.4, 1.4, 0.3), CFrame.new(0, FLOOR_Y + 10.4, -59.2), Color3.fromRGB(10, 30, 12), Enum.Material.SmoothPlastic, "ExitSign")
local signGui = Instance.new("SurfaceGui")
signGui.Face = Enum.NormalId.Back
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

-- status light beside the door: red during tasks, green when the exit opens
local elevatorLight = part(folders.Props, Vector3.new(0.6, 0.6, 0.6), CFrame.new(5.2, FLOOR_Y + 8.5, -59.2), Color3.fromRGB(255, 40, 40), Enum.Material.Neon, "ElevatorLight")
local elevatorPoint = Instance.new("PointLight")
elevatorPoint.Color = Color3.fromRGB(255, 40, 40)
elevatorPoint.Range = 10
elevatorPoint.Brightness = 1.2
elevatorPoint.Parent = elevatorLight

-- ============================== SPAWN & ENTITY =============================

local spawnPad = Instance.new("SpawnLocation")
spawnPad.Size = Vector3.new(8, 0.2, 8)
spawnPad.CFrame = CFrame.new(0, FLOOR_Y + 0.1, -44)
spawnPad.Anchored = true
spawnPad.CanCollide = false
spawnPad.Transparency = 0.8
spawnPad.Color = Color3.fromRGB(36, 58, 74) -- faint cyan landing pad
spawnPad.Material = Enum.Material.SmoothPlastic
spawnPad.Neutral = true
spawnPad.Duration = 0

local entitySpawn = part(folders.Structure, Vector3.new(1, 1, 1), CFrame.new(-25, FLOOR_Y + 3, 102), COLOR_WALL, Enum.Material.Plastic, "EntitySpawn")
entitySpawn.Transparency = 1
entitySpawn.CanCollide = false
entitySpawn.CanQuery = false

--[[
	SENTINEL: the facility's rogue security automaton. A tall hovering
	chassis with a full-width visor and an exposed reactor core — it glides
	(Humanoid HipHeight), so it needs no animations; EntityAI drives it and
	recolors the Visor/Core/head glow to broadcast its state:
	  cyan = patrolling, amber = investigating, red = HUNTING, white = frozen.
]]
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

	local chassisColor = Color3.fromRGB(28, 31, 38)
	local trimColor = Color3.fromRGB(18, 20, 26)
	local stateCyan = Color3.fromRGB(90, 220, 255) -- EntityAI recolors these parts
	local function limb(size, offset, color, material, name)
		local p = Instance.new("Part")
		p.Size = size
		p.Color = color or chassisColor
		p.Material = material or Enum.Material.Metal
		p.CanCollide = false
		p.Massless = true
		p.CFrame = hrp.CFrame * CFrame.new(offset)
		p.Name = name or "Limb"
		p.Parent = model
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = hrp
		weld.Part1 = p
		weld.Parent = p
		return p
	end

	-- torso chassis, tapered waist, hover skirt (no legs — it floats)
	limb(Vector3.new(2.6, 4.4, 1.6), Vector3.new(0, 0.6, 0), nil, nil, "Chassis")
	limb(Vector3.new(1.8, 1.0, 1.2), Vector3.new(0, -1.9, 0), trimColor, nil, "Waist")
	limb(Vector3.new(2.2, 0.8, 1.4), Vector3.new(0, -2.6, 0), trimColor, nil, "Skirt")
	local hover = limb(Vector3.new(1.6, 0.15, 1.0), Vector3.new(0, -3.05, 0), stateCyan, Enum.Material.Neon, "HoverGlow")
	local hoverLight = Instance.new("PointLight")
	hoverLight.Color = stateCyan
	hoverLight.Range = 8
	hoverLight.Brightness = 0.6
	hoverLight.Shadows = false
	hoverLight.Parent = hover

	-- exposed reactor core on the chest, with a dark housing ring
	limb(Vector3.new(1.3, 1.3, 0.1), Vector3.new(0, 1.1, -0.82), trimColor, nil, "CoreHousing")
	limb(Vector3.new(0.95, 0.95, 0.14), Vector3.new(0, 1.1, -0.88), stateCyan, Enum.Material.Neon, "Core")
	-- conduit lines down the chassis front
	limb(Vector3.new(0.08, 2.6, 0.06), Vector3.new(-0.7, 0.4, -0.84), COLOR_ACCENT_DIM, Enum.Material.Neon, "Conduit")
	limb(Vector3.new(0.08, 2.6, 0.06), Vector3.new(0.7, 0.4, -0.84), COLOR_ACCENT_DIM, Enum.Material.Neon, "Conduit")

	-- head block with a full-width visor band
	limb(Vector3.new(0.6, 0.5, 0.6), Vector3.new(0, 2.55, 0), trimColor, nil, "Neck")
	local head = limb(Vector3.new(1.7, 1.1, 1.3), Vector3.new(0, 3.35, 0), nil, nil, "Head")
	limb(Vector3.new(1.5, 0.3, 0.12), Vector3.new(0, 3.45, -0.68), stateCyan, Enum.Material.Neon, "Visor")
	limb(Vector3.new(0.08, 1.6, 0.08), Vector3.new(0.6, 4.6, 0), Color3.fromRGB(120, 126, 138), nil, "Antenna")
	local beacon = limb(Vector3.new(0.18, 0.18, 0.18), Vector3.new(0.6, 5.45, 0), Color3.fromRGB(255, 40, 30), Enum.Material.Neon, "Beacon")

	-- shoulder pods and long segmented arms ending in claw blades
	limb(Vector3.new(1.0, 0.7, 1.2), Vector3.new(-1.8, 2.2, 0), trimColor, nil, "ShoulderL")
	limb(Vector3.new(1.0, 0.7, 1.2), Vector3.new(1.8, 2.2, 0), trimColor, nil, "ShoulderR")
	limb(Vector3.new(0.55, 2.4, 0.55), Vector3.new(-1.8, 0.7, 0), nil, nil, "ArmUpperL")
	limb(Vector3.new(0.55, 2.4, 0.55), Vector3.new(1.8, 0.7, 0), nil, nil, "ArmUpperR")
	limb(Vector3.new(0.45, 2.2, 0.45), Vector3.new(-1.8, -1.5, -0.15), nil, nil, "ArmLowerL")
	limb(Vector3.new(0.45, 2.2, 0.45), Vector3.new(1.8, -1.5, -0.15), nil, nil, "ArmLowerR")
	limb(Vector3.new(0.35, 1.0, 0.2), Vector3.new(-1.8, -2.95, -0.3), trimColor, nil, "ClawL")
	limb(Vector3.new(0.35, 1.0, 0.2), Vector3.new(1.8, -2.95, -0.3), trimColor, nil, "ClawR")

	local glow = Instance.new("PointLight")
	glow.Color = stateCyan
	glow.Range = 14
	glow.Brightness = 0.8
	glow.Shadows = false
	glow.Parent = head

	-- slow red beacon blink: the machine heartbeat you spot across a dark room
	task.spawn(function()
		while beacon.Parent do
			beacon.Transparency = 0
			task.wait(1.1)
			beacon.Transparency = 0.65
			task.wait(0.35)
		end
	end)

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

	model.PrimaryPart = hrp
	return model
end

-- ================================= PROPS ===================================
-- High-tech dressing for every area. All static geometry: glow parts that
-- must survive blackouts live here in Props, NOT in the Lights folder.

local Props = folders.Props

local function box(size, x, y, z, color, material, facing, name)
	return part(Props, size, cfAt(x, y, z, facing or "negZ"), color or COLOR_PROP, material or Enum.Material.SmoothPlastic, name or "Prop")
end

-- glowing accent that must never block movement or the observation raycasts
local function glowPart(size, cframe, color, name)
	local p = part(Props, size, cframe, color or COLOR_ACCENT_DIM, Enum.Material.Neon, name or "GlowTrim")
	p.CanCollide = false
	p.CanQuery = false
	return p
end

-- illuminated room sign mounted over a doorway, facing the approach
local function doorSign(x, z, facing, text)
	local sign = part(Props, Vector3.new(3.4, 0.9, 0.15), cfAt(x, FLOOR_Y + DOOR_H + 1.6, z, facing), COLOR_CONSOLE, Enum.Material.SmoothPlastic, "DoorSign")
	sign.CanQuery = false
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(340, 90)
	gui.Parent = sign
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.Code
	label.TextScaled = true
	label.Text = text
	label.TextColor3 = COLOR_ACCENT
	label.Parent = gui
end

-- embedded floor guide strip (axis-aligned): stays lit through blackouts,
-- so the routes to the elevator stay readable during the escape
local function guideStrip(x0, z0, x1, z1)
	local strip = part(
		Props,
		Vector3.new(math.abs(x1 - x0), 0.1, math.abs(z1 - z0)),
		CFrame.new((x0 + x1) / 2, FLOOR_Y + 0.05, (z0 + z1) / 2),
		COLOR_ACCENT_DIM,
		Enum.Material.Neon,
		"GuideStrip"
	)
	strip.Transparency = 0.3
	strip.CanCollide = false
	strip.CanQuery = false
	return strip
end

-- server rack bank: dark cabinet with blinking-LED door strips every ~3 studs
local function rackBank(x, z, length, height, facing, name)
	local cf = cfAt(x, FLOOR_Y + height / 2, z, facing)
	box(Vector3.new(length, height, 3.2), x, FLOOR_Y + height / 2, z, Color3.fromRGB(24, 28, 36), Enum.Material.SmoothPlastic, facing, name or "RackBank")
	local count = math.max(1, math.floor(length / 3))
	for i = 1, count do
		local along = -length / 2 + (i - 0.5) * (length / count)
		local ledColor = i % 3 == 0 and Color3.fromRGB(200, 150, 60) or COLOR_ACCENT_DIM -- every third runs hot
		glowPart(Vector3.new(0.12, height - 2, 0.06), cf * CFrame.new(along, 0, -1.63), ledColor, "RackLEDs")
	end
end

-- sealed supply pod (replaces wooden crates): dark shell + status chip
local function supplyPod(x, z, stacked)
	local y = FLOOR_Y + 1.3 + (stacked and 2.6 or 0)
	box(Vector3.new(2.6, 2.6, 2.6), x, y, z, Color3.fromRGB(40, 46, 58), Enum.Material.SmoothPlastic, "negZ", "SupplyPod")
	glowPart(Vector3.new(0.6, 0.12, 0.06), CFrame.new(x, y + 0.6, z - 1.33), COLOR_ACCENT_DIM, "PodStatus")
end

-- upright specimen tank: glass shell, glowing culture column, dark caps
local function specimenTank(x, z)
	local shell = part(Props, Vector3.new(6, 3.4, 3.4), CFrame.new(x, FLOOR_Y + 3.4, z) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(150, 200, 215), Enum.Material.Glass, "TankShell")
	shell.Shape = Enum.PartType.Cylinder
	shell.Transparency = 0.55
	local culture = glowPart(Vector3.new(1.1, 5, 1.1), CFrame.new(x, FLOOR_Y + 3.3, z), Color3.fromRGB(70, 170, 110), "TankCulture")
	culture.Transparency = 0.15
	for _, y in { 0.35, 6.6 } do
		local capCf = CFrame.new(x, FLOOR_Y + y, z) * CFrame.Angles(0, 0, math.rad(90))
		local cap = part(Props, Vector3.new(0.7, 3.8, 3.8), capCf, COLOR_CONSOLE, Enum.Material.Metal, "TankCap")
		cap.Shape = Enum.PartType.Cylinder
	end
end

-- ------------------------------- Atrium ------------------------------------
-- Security checkpoint: desk with a holo screen, display columns, a scanner
-- gate into the hall, and the HELIOS-7 marque over the doorway wall.

box(Vector3.new(10, 3.2, 3), 10, FLOOR_Y + 1.6, -50, COLOR_CONSOLE, Enum.Material.SmoothPlastic, "negZ", "SecurityDesk")
glowPart(Vector3.new(10, 0.12, 0.08), CFrame.new(10, FLOOR_Y + 3.05, -51.55), COLOR_ACCENT_DIM, "DeskEdge")
local holo = glowPart(Vector3.new(2.6, 1.5, 0.1), CFrame.new(10, FLOOR_Y + 4.6, -50), Color3.fromRGB(50, 140, 180), "DeskHolo")
holo.Transparency = 0.45

for _, pz in { { -14, -52 }, { -15, -33 } } do
	local column = part(Props, Vector3.new(7, 2.6, 2.6), CFrame.new(pz[1], FLOOR_Y + 3.5, pz[2]) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(150, 200, 215), Enum.Material.Glass, "DisplayColumn")
	column.Shape = Enum.PartType.Cylinder
	column.Transparency = 0.5
	glowPart(Vector3.new(0.6, 6.2, 0.6), CFrame.new(pz[1], FLOOR_Y + 3.4, pz[2]), COLOR_ACCENT_DIM, "ColumnCore")
end

-- scanner gate framing the hall doorway (opening stays ~7.6 studs wide)
for _, gx in { -4.2, 4.2 } do
	box(Vector3.new(0.8, DOOR_H, 0.8), gx, FLOOR_Y + DOOR_H / 2, -30, COLOR_CONSOLE, Enum.Material.Metal, "negZ", "ScannerPillar")
	glowPart(Vector3.new(0.12, DOOR_H - 1, 0.1), CFrame.new(gx + (gx < 0 and 0.47 or -0.47), FLOOR_Y + DOOR_H / 2, -30), COLOR_ACCENT_DIM, "ScannerEdge")
end
glowPart(Vector3.new(8.2, 0.25, 0.5), CFrame.new(0, FLOOR_Y + DOOR_H - 0.4, -30), COLOR_ACCENT_DIM, "ScannerBar")

-- facility marque on the atrium-facing wall, west of the hall doorway
local marque = box(Vector3.new(7, 1.6, 0.2), -12, FLOOR_Y + 8.5, -30.6, COLOR_CONSOLE, Enum.Material.SmoothPlastic, "negZ", "Marque")
marque.CanQuery = false
local marqueGui = Instance.new("SurfaceGui")
marqueGui.Face = Enum.NormalId.Front
marqueGui.CanvasSize = Vector2.new(520, 120)
marqueGui.Parent = marque
local marqueText = Instance.new("TextLabel")
marqueText.Size = UDim2.fromScale(1, 1)
marqueText.BackgroundTransparency = 1
marqueText.Font = Enum.Font.Code
marqueText.TextScaled = true
marqueText.Text = "HELIOS-7 RESEARCH"
marqueText.TextColor3 = COLOR_ACCENT
marqueText.Parent = marqueGui

-- neon frame strips flanking the elevator opening
for _, ex in { -4.4, 4.4 } do
	glowPart(Vector3.new(0.25, DOOR_H, 0.25), CFrame.new(ex, FLOOR_Y + DOOR_H / 2, -59.6), COLOR_ACCENT_DIM, "ElevatorFrame")
end

-- ------------------------------ Main Hall ----------------------------------
-- Concourse: supply dispensers + benches for cover, guide strip east-west.

for _, vx in { -60, 45 } do
	local vend = box(Vector3.new(3.5, 6, 2.2), vx, FLOOR_Y + 3, -28.4, COLOR_CONSOLE, Enum.Material.SmoothPlastic, "posZ", "Dispenser")
	glowPart(Vector3.new(2.6, 3.2, 0.08), cfAt(vx, FLOOR_Y + 3.4, -27.25, "posZ"), Color3.fromRGB(34, 80, 105), "DispenserPanel")
	local vGui = Instance.new("SurfaceGui")
	vGui.Face = Enum.NormalId.Front -- the part is yawed 180°, so Front faces the hall
	vGui.CanvasSize = Vector2.new(100, 160)
	vGui.Parent = vend
	local vText = Instance.new("TextLabel")
	vText.Size = UDim2.fromScale(1, 0.25)
	vText.BackgroundTransparency = 1
	vText.Font = Enum.Font.Code
	vText.TextScaled = true
	vText.Text = "REFUEL"
	vText.TextColor3 = COLOR_ACCENT
	vText.Parent = vGui
end
box(Vector3.new(6, 1.6, 2), -20, FLOOR_Y + 0.8, -11.6, COLOR_METAL, Enum.Material.Metal, "negZ", "Bench")
box(Vector3.new(6, 1.6, 2), 66, FLOOR_Y + 0.8, -11.6, COLOR_METAL, Enum.Material.Metal, "negZ", "Bench") -- clear of the Control Room doorway

-- ------------------------------- Bio Lab -----------------------------------
-- Lab benches with analyzers, specimen tanks, the cold vault, and the leak.

for _, tx in { -80, -60, -40 } do
	for _, tz in { 8, 24 } do
		box(Vector3.new(6, 0.4, 3.5), tx, FLOOR_Y + 2.3, tz, Color3.fromRGB(196, 202, 208), Enum.Material.SmoothPlastic, "negZ", "LabBench")
		box(Vector3.new(0.7, 2.1, 0.7), tx, FLOOR_Y + 1.05, tz, COLOR_METAL, Enum.Material.Metal, "negZ", "BenchLeg")
	end
end
-- analyzers on a few benches, each with a pinprick indicator
for _, a in { { -80, 24 }, { -60, 8 }, { -40, 24 } } do
	box(Vector3.new(1.6, 1.1, 1.2), a[1], FLOOR_Y + 3.05, a[2], COLOR_CONSOLE, Enum.Material.SmoothPlastic, "negZ", "Analyzer")
	glowPart(Vector3.new(0.18, 0.1, 0.06), CFrame.new(a[1] + 0.5, FLOOR_Y + 3.3, a[2] - 0.64), Color3.fromRGB(90, 200, 130), "AnalyzerLED")
end
specimenTank(-30, 28)
specimenTank(-70, 30)
specimenTank(-22, 6)
-- specimen cold vault (the "seal the vault" task backs onto it)
box(Vector3.new(4.4, 5.4, 18), -97.3, FLOOR_Y + 2.7, 12, Color3.fromRGB(60, 68, 80), Enum.Material.Metal, "negZ", "ColdVault")
local vaultGlass = box(Vector3.new(0.25, 3, 14), -94.95, FLOOR_Y + 3.4, 12, Color3.fromRGB(150, 200, 215), Enum.Material.Glass, "negZ", "VaultGlass")
vaultGlass.Transparency = 0.45
glowPart(Vector3.new(0.1, 2.4, 13), CFrame.new(-95.6, FLOOR_Y + 3.4, 12), Color3.fromRGB(40, 90, 120), "VaultGlow")
-- the containment leak the task refers to: a faintly glowing spill
local puddle = part(Props, Vector3.new(0.12, 5, 5), CFrame.new(-54, FLOOR_Y + 0.06, 19) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(52, 120, 82), Enum.Material.Neon, "ContainmentLeak")
puddle.Shape = Enum.PartType.Cylinder
puddle.Transparency = 0.35
puddle.CanCollide = false

-- ----------------------------- Reactor Core --------------------------------
-- Coolant tanks with glow bands, the reactor housing with hot core slits.

for _, bx in { -30, -44, -69 } do
	local tank = part(Props, Vector3.new(10, 8, 8), CFrame.new(bx, FLOOR_Y + 5, 66) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(72, 84, 100), Enum.Material.Metal, "CoolantTank")
	tank.Shape = Enum.PartType.Cylinder
	local band = glowPart(Vector3.new(0.5, 8.3, 8.3), CFrame.new(bx, FLOOR_Y + 5, 66) * CFrame.Angles(0, 0, math.rad(90)), COLOR_ACCENT_DIM, "TankBand")
	band.Shape = Enum.PartType.Cylinder
	band.Transparency = 0.35
end
-- reactor housing: the "restart the reactor" terminal mounts on its east face
box(Vector3.new(5, 8, 10), -96.5, FLOOR_Y + 4, 45, Color3.fromRGB(44, 40, 46), Enum.Material.Metal, "posX", "ReactorHousing")
for _, sz in { 41.2, 48.8 } do
	glowPart(Vector3.new(0.15, 5.5, 0.35), CFrame.new(-93.9, FLOOR_Y + 4, sz), Color3.fromRGB(255, 120, 40), "CoreSlit")
end
local reactorHeat = Instance.new("PointLight")
reactorHeat.Color = Color3.fromRGB(255, 120, 40)
reactorHeat.Range = 14
reactorHeat.Brightness = 0.6
reactorHeat.Shadows = false
reactorHeat.Parent = glowPart(Vector3.new(0.3, 0.3, 0.3), CFrame.new(-93.85, FLOOR_Y + 5, 41.2), Color3.fromRGB(255, 120, 40), "HeatGlow")
local pipe = part(Props, Vector3.new(84, 1.4, 1.4), CFrame.new(-55, FLOOR_Y + 10, 76.6), Color3.fromRGB(96, 104, 116), Enum.Material.Metal, "CoolantPipe")
pipe.Shape = Enum.PartType.Cylinder
local pipeDrop = part(Props, Vector3.new(11, 1.2, 1.2), CFrame.new(-14, FLOOR_Y + 5.5, 76.6) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(96, 104, 116), Enum.Material.Metal, "PipeDrop")
pipeDrop.Shape = Enum.PartType.Cylinder

-- ----------------------------- Server Farm ---------------------------------
-- Rack banks along the walls, a freestanding rack aisle, supply pods.

rackBank(97.7, 48, 20, 8, "negX", "RackBankEast")
rackBank(97.7, 70, 12, 8, "negX", "RackBankEast")
rackBank(55, 47, 20, 8, "posX", "RackAisle") -- "trace the data fault" terminal on its east face
local PODS = { { 62, 64 }, { 67, 61 }, { 64, 69 }, { 72, 66 }, { 70, 71 }, { 62, 64, 2 } } -- third value = stacked layer
for _, c in PODS do
	supplyPod(c[1], c[2], c[3] ~= nil)
end

-- ----------------------------- Control Room --------------------------------
-- Operator desk pods with live screens, glass dividers, the mainframe, the
-- archive wall, and a systems wall monitor.

local DESKS = { { 30, 8 }, { 55, 8 }, { 80, 8 }, { 30, 22 }, { 80, 22 } }
for _, d in DESKS do
	box(Vector3.new(5, 0.35, 2.2), d[1], FLOOR_Y + 2.3, d[2], Color3.fromRGB(36, 40, 48), Enum.Material.SmoothPlastic, "negZ", "ConsoleDesk")
	box(Vector3.new(0.6, 2.1, 0.6), d[1], FLOOR_Y + 1.05, d[2], COLOR_METAL, Enum.Material.Metal, "negZ", "DeskLeg")
	local monitor = box(Vector3.new(1.8, 1.2, 0.5), d[1], FLOOR_Y + 3.2, d[2], Color3.fromRGB(30, 70, 95), Enum.Material.Neon, "negZ", "Monitor")
	monitor.Transparency = 0.2 -- dim CRT glow; stays on through blackouts (emergency consoles)
end
for _, dx in { 42.5, 67.5 } do
	local divider = box(Vector3.new(0.4, 4.5, 7), dx, FLOOR_Y + 2.25, 8, Color3.fromRGB(150, 190, 210), Enum.Material.Glass, "negZ", "GlassDivider")
	divider.Transparency = 0.45
end
-- mainframe stack: the "reboot the mainframe" terminal mounts on its south face
box(Vector3.new(4, 8, 2.5), 55, FLOOR_Y + 4, 33, Color3.fromRGB(24, 28, 36), Enum.Material.SmoothPlastic, "negZ", "Mainframe")
glowPart(Vector3.new(0.12, 6, 0.06), CFrame.new(53.6, FLOOR_Y + 4, 31.72), COLOR_ACCENT_DIM, "MainframeLEDs")
glowPart(Vector3.new(0.12, 6, 0.06), CFrame.new(56.4, FLOOR_Y + 4, 31.72), Color3.fromRGB(200, 150, 60), "MainframeLEDs")
-- archive wall: the "sync the archives" terminal mounts on its west face
box(Vector3.new(3.5, 5, 10), 97.7, FLOOR_Y + 2.5, 10, Color3.fromRGB(60, 68, 80), Enum.Material.Metal, "negZ", "ArchiveWall")
-- systems wall monitor on the east wall
local monitorFrame = box(Vector3.new(0.4, 5, 14), 99.3, FLOOR_Y + 6.5, 20, COLOR_CONSOLE, Enum.Material.SmoothPlastic, "negZ", "WallMonitorFrame")
monitorFrame.CanQuery = false
local wallScreen = glowPart(Vector3.new(0.15, 4.2, 12.8), CFrame.new(99.0, FLOOR_Y + 6.5, 20), Color3.fromRGB(30, 70, 95), "WallMonitor")
wallScreen.Transparency = 0.2
local wmGui = Instance.new("SurfaceGui")
wmGui.Face = Enum.NormalId.Left -- -X face, toward the room
wmGui.CanvasSize = Vector2.new(640, 210)
wmGui.Parent = wallScreen
local wmText = Instance.new("TextLabel")
wmText.Size = UDim2.fromScale(1, 0.3)
wmText.Position = UDim2.fromScale(0, 0.35)
wmText.BackgroundTransparency = 1
wmText.Font = Enum.Font.Code
wmText.TextScaled = true
wmText.Text = "HELIOS-7 // NIGHT CYCLE // SENTINEL ACTIVE"
wmText.TextColor3 = COLOR_ACCENT
wmText.Parent = wmGui

-- ---------------------------- Back Corridor --------------------------------

local backPipe = part(Props, Vector3.new(190, 1.4, 1.4), CFrame.new(0, FLOOR_Y + 10.3, 88.6), Color3.fromRGB(96, 104, 116), Enum.Material.Metal, "ServicePipe")
backPipe.Shape = Enum.PartType.Cylinder
supplyPod(85, 86.5)
supplyPod(88, 83)

-- ----------------------------- Power Nexus ---------------------------------
-- Switchgear cabinets flanking the "reroute main power" terminal, with
-- breaker indicator rows.

for _, bx in { -34, -16 } do
	box(Vector3.new(4, 5, 0.6), bx, FLOOR_Y + 4.7, 113.2, Color3.fromRGB(40, 44, 54), Enum.Material.Metal, "negZ", "Switchgear")
	for row = 1, 3 do
		for col = 1, 4 do
			local color = (row + col) % 4 == 0 and Color3.fromRGB(200, 150, 60) or COLOR_ACCENT_DIM
			glowPart(Vector3.new(0.3, 0.18, 0.06), CFrame.new(bx - 1.5 + col * 0.6, FLOOR_Y + 3.5 + row * 0.7, 112.85), color, "BreakerLED")
		end
	end
end

-- ----------------------------- Guide Strips --------------------------------
-- Embedded floor lighting that routes every room back toward the elevator.

guideStrip(-0.35, -58, 0.35, -32) -- atrium: spawn to the hall door
guideStrip(-95, -20.35, 95, -19.65) -- main hall, east-west
guideStrip(-0.35, -8, 0.35, 76) -- central corridor, south-north
guideStrip(-95, 83.65, 95, 84.35) -- back corridor, east-west

-- ------------------------------ Door Signs ---------------------------------

doorSign(-55, -10.58, "negZ", "BIO LAB")
doorSign(55, -10.58, "negZ", "CONTROL ROOM")
doorSign(-9.42, 12, "posX", "BIO LAB")
doorSign(-9.42, 56, "posX", "REACTOR CORE")
doorSign(9.42, 12, "negX", "CONTROL ROOM")
doorSign(9.42, 56, "negX", "SERVER FARM")
doorSign(-55, 78.58, "posZ", "REACTOR CORE")
doorSign(55, 78.58, "posZ", "SERVER FARM")
doorSign(-25, 89.42, "negZ", "POWER NEXUS")
doorSign(0, -29.42, "posZ", "ATRIUM // EXIT")
doorSign(0, -30.58, "negZ", "MAIN HALL")

-- ========================= LIGHTING & ATMOSPHERE ===========================
-- (Lighting.Technology can't be set at runtime — the Rojo project/BuildGuide
-- sets it to Future; everything scriptable is handled here.)

local function setupLighting()
	pcall(function()
		Lighting.ClockTime = 0
		Lighting.Brightness = 1
		Lighting.Ambient = Color3.fromRGB(14, 16, 24)
		Lighting.OutdoorAmbient = Color3.fromRGB(4, 4, 8)
		Lighting.GlobalShadows = true
		Lighting.FogColor = Color3.fromRGB(5, 7, 12)
		Lighting.FogEnd = 160
		Lighting.ExposureCompensation = 0.15
	end)
	if not Lighting:FindFirstChildOfClass("Atmosphere") then
		local atmosphere = Instance.new("Atmosphere")
		atmosphere.Density = 0.35
		atmosphere.Offset = 0
		atmosphere.Color = Color3.fromRGB(24, 30, 42)
		atmosphere.Decay = Color3.fromRGB(10, 12, 18)
		atmosphere.Glare = 0
		atmosphere.Haze = 1.8
		atmosphere.Parent = Lighting
	end
	if not Lighting:FindFirstChild("BaseColorCorrection") then
		local cc = Instance.new("ColorCorrectionEffect")
		cc.Name = "BaseColorCorrection"
		cc.Saturation = -0.08 -- keep some color so the neon accents read
		cc.Contrast = 0.06
		cc.TintColor = Color3.fromRGB(230, 238, 255)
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

print(("[MapBuilder] HELIOS-7 built: %d areas, %d hiding pods, %d task terminals, %d waypoints"):format(#ROOMS, #LOCKERS, #STATIONS, #WAYPOINTS))
