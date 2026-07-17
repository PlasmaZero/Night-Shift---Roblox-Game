--[[
	StatsService (Script -> ServerScriptService)
	Persistent progression + the lobby leaderboard.

	Leaderstats (Roblox player list):
	  Best Night - highest night ever survived (6+ means an OVERTIME run)
	  Escapes    - total nights escaped, lifetime
	  Tasks      - total task stations completed, lifetime

	Persistence: DataStore "NightShiftStats_v1" (per player), plus an
	OrderedDataStore "NightShiftBestNight_v1" that feeds the ALL-TIME BEST
	NIGHT board this script mounts on the lobby wall. Saves on leave, on
	server close, and every AUTOSAVE_SECONDS. Everything is pcall-wrapped:
	with no API access (Studio default) the game plays fine, stats just
	don't persist. For Studio testing: Game Settings > Security >
	"Enable Studio Access to API Services".

	Called by the other scripts (both optional at their end):
	  _G.StatsTaskDone(player)              - TaskStation.server.lua
	  _G.StatsNightSurvived(night, players) - GameManager.server.lua
]]

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")

local AUTOSAVE_SECONDS = 120
local BOARD_REFRESH_SECONDS = 60
local BOARD_ROWS = 10

local storesOk, statsStore, bestNightStore = pcall(function()
	return DataStoreService:GetDataStore("NightShiftStats_v1"),
		DataStoreService:GetOrderedDataStore("NightShiftBestNight_v1")
end)
if not storesOk then
	warn("[StatsService] DataStores unavailable — stats will not persist this session")
end

local stats = {} -- [player] = { best, escapes, tasks, loaded, dirty }

local function leaderstat(player, name, value)
	local folder = player:FindFirstChild("leaderstats")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "leaderstats"
		folder.Parent = player
	end
	local stat = folder:FindFirstChild(name)
	if not stat then
		stat = Instance.new("IntValue")
		stat.Name = name
		stat.Parent = folder
	end
	stat.Value = value
	return stat
end

local function pushLeaderstats(player)
	local s = stats[player]
	if s then
		leaderstat(player, "Best Night", s.best)
		leaderstat(player, "Escapes", s.escapes)
		leaderstat(player, "Tasks", s.tasks)
	end
end

local function save(player)
	local s = stats[player]
	if not (storesOk and s and s.loaded and s.dirty) then
		return
	end
	s.dirty = false
	local ok, err = pcall(function()
		statsStore:SetAsync("u_" .. player.UserId, {
			best = s.best,
			escapes = s.escapes,
			tasks = s.tasks,
		})
		if s.best > 0 then
			bestNightStore:SetAsync(tostring(player.UserId), s.best)
		end
	end)
	if not ok then
		s.dirty = true -- retry on the next autosave/leave
		warn("[StatsService] Save failed for " .. player.Name .. ": " .. tostring(err))
	end
end

local function initPlayer(player)
	local s = { best = 0, escapes = 0, tasks = 0, loaded = not storesOk, dirty = false }
	stats[player] = s
	pushLeaderstats(player)

	if not storesOk then
		return
	end
	task.spawn(function()
		local ok, saved = pcall(function()
			return statsStore:GetAsync("u_" .. player.UserId)
		end)
		if not stats[player] then
			return -- left before the load finished
		end
		if ok then
			-- merge under anything earned while the load was in flight
			if type(saved) == "table" then
				s.best = math.max(s.best, tonumber(saved.best) or 0)
				s.escapes += tonumber(saved.escapes) or 0
				s.tasks += tonumber(saved.tasks) or 0
			end
			s.loaded = true -- a fresh player legitimately has no entry
			pushLeaderstats(player)
		else
			warn("[StatsService] Load failed for " .. player.Name .. " — not saving over their data")
		end
	end)
end

Players.PlayerAdded:Connect(initPlayer)
for _, player in Players:GetPlayers() do
	initPlayer(player)
end
Players.PlayerRemoving:Connect(function(player)
	save(player)
	stats[player] = nil
end)

game:BindToClose(function()
	for player in stats do
		save(player)
	end
end)

task.spawn(function()
	while true do
		task.wait(AUTOSAVE_SECONDS)
		for player in stats do
			save(player)
		end
	end
end)

-- ------------------------- hooks for the other scripts ---------------------

function _G.StatsTaskDone(player)
	local s = player and stats[player]
	if s then
		s.tasks += 1
		s.dirty = true
		pushLeaderstats(player)
	end
end

function _G.StatsNightSurvived(night, survivors)
	for _, player in survivors or {} do
		local s = stats[player]
		if s then
			s.escapes += 1
			s.best = math.max(s.best, night)
			s.dirty = true
			pushLeaderstats(player)
		end
	end
end

-- ------------------------- lobby leaderboard board -------------------------
-- Mounted on the lobby west wall (the wall at X=-20; see MapBuilder's floor
-- plan). Coordinates assume the code-built facility: floor top Y=1.

local function buildBoard()
	local facility = workspace:WaitForChild("Facility", 30)

	local board = Instance.new("Part")
	board.Anchored = true
	board.Size = Vector3.new(13, 8, 0.4)
	board.CFrame = CFrame.new(-19.29, 7, -45) * CFrame.Angles(0, math.rad(-90), 0) -- face +X, into the lobby
	board.Color = Color3.fromRGB(24, 26, 32)
	board.Material = Enum.Material.SmoothPlastic
	board.Name = "LeaderboardBoard"
	board.CanQuery = false -- never block the entity-observation raycasts
	board.Parent = facility and facility:FindFirstChild("Props") or workspace

	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(650, 420)
	gui.Parent = board

	local title = Instance.new("TextLabel")
	title.Size = UDim2.fromScale(1, 0.16)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.Creepster
	title.TextScaled = true
	title.TextColor3 = Color3.fromRGB(220, 60, 60)
	title.Text = "LONGEST SHIFTS"
	title.Parent = gui

	local rows = {}
	for i = 1, BOARD_ROWS do
		local row = Instance.new("TextLabel")
		row.Size = UDim2.fromScale(0.9, 0.075)
		row.Position = UDim2.fromScale(0.05, 0.18 + (i - 1) * 0.08)
		row.BackgroundTransparency = 1
		row.Font = Enum.Font.Gotham
		row.TextScaled = true
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.TextColor3 = Color3.fromRGB(185, 185, 190)
		row.Text = i .. "."
		row.Parent = gui
		rows[i] = row
	end

	if not storesOk then
		rows[1].Text = "— no shifts recorded —"
		return
	end

	local nameCache = {} -- [userId string] = display name
	while true do
		local ok, page = pcall(function()
			return bestNightStore:GetSortedAsync(false, BOARD_ROWS):GetCurrentPage()
		end)
		if ok then
			for i = 1, BOARD_ROWS do
				local entry = page[i]
				if entry then
					local name = nameCache[entry.key]
					if not name then
						local gotName, fetched = pcall(function()
							return Players:GetNameFromUserIdAsync(tonumber(entry.key))
						end)
						name = gotName and fetched or "???"
						nameCache[entry.key] = name
					end
					rows[i].Text = ("%d.  %s  —  NIGHT %d"):format(i, name, entry.value)
					rows[i].TextColor3 = entry.value > 5 and Color3.fromRGB(220, 60, 60) -- OVERTIME runs in red
						or Color3.fromRGB(185, 185, 190)
				else
					rows[i].Text = i .. "."
				end
			end
		elseif RunService:IsStudio() then
			rows[1].Text = "— enable Studio API access to see the board —"
		end
		task.wait(BOARD_REFRESH_SECONDS)
	end
end

task.spawn(buildBoard)
