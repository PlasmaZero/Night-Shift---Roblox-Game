local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local StatsRecord = require(script.Parent.StatsRecord)
local Rules = require(ReplicatedStorage:WaitForChild("GameRules"))

local Stats = {}
local records = {}
local statsStore, bestNightStore
local closing = false
local AUTOSAVE_SECONDS = 120
local BOARD_REFRESH_SECONDS = 60
local BOARD_ROWS = 10
local ROW_COLOR = Color3.fromRGB(185, 185, 190)
local OVERTIME_COLOR = Color3.fromRGB(220, 60, 60)

local function setStat(folder, name, value)
	local stat = folder:FindFirstChild(name)
	if not stat then
		stat = Instance.new("IntValue")
		stat.Name = name
		stat.Parent = folder
	end
	stat.Value = value
end

local function show(record)
	if record.player.Parent ~= Players then
		return
	end
	local folder = record.player:FindFirstChild("leaderstats")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "leaderstats"
		folder.Parent = record.player
	end
	local pending = record.pending
	local unsaved = pending and not record.saved.batches[pending.id]
	setStat(folder, "Best Night", math.max(record.saved.best, record.best, if unsaved then pending.best else 0))
	setStat(folder, "Escapes", record.saved.escapes + record.escapes + (if unsaved then pending.escapes else 0))
	setStat(folder, "Tasks", record.saved.tasks + record.tasks + (if unsaved then pending.tasks else 0))
end

local function needsSave(record)
	return record.pending or record.tasks > 0 or record.escapes > 0 or record.saved.best > record.boardBest
end

local function save(record)
	if record.saving or not statsStore then
		return
	end
	record.saving = true
	-- Keep the same batch across ambiguous failures. More rewards can be earned
	-- while UpdateAsync yields, so the current deltas remain separate.
	for _ = 1, (if closing or record.leaving then 2 else 1) do
		if not record.pending and (record.tasks > 0 or record.escapes > 0) then
			record.pending = {
				id = HttpService:GenerateGUID(false), at = os.time(),
				best = record.best, tasks = record.tasks, escapes = record.escapes,
			}
			record.best, record.tasks, record.escapes = 0, 0, 0
		end
		local batch = record.pending
		if not batch then
			break
		end
		local now = os.time()
		local ok, updated = pcall(function()
			return statsStore:UpdateAsync(record.key, function(previous)
				return StatsRecord.Apply(previous, batch, now)
			end)
		end)
		if not ok or type(updated) ~= "table" then
			warn("[Night Shift] Stats save will retry for " .. record.player.Name .. ": " .. tostring(updated))
			break
		end
		record.wrote = true
		record.saved = StatsRecord.Read(updated)
		record.pending = nil
		show(record)
	end

	local goal = record.saved.best
	if goal > record.boardBest then
		local ok, value = pcall(function()
			return bestNightStore:UpdateAsync(tostring(record.player.UserId), function(previous)
				return math.max(StatsRecord.Count(previous), goal)
			end)
		end)
		if ok then
			record.boardBest = math.max(goal, StatsRecord.Count(value))
		else
			warn("[Night Shift] Leaderboard update will retry for " .. record.player.Name .. ": " .. tostring(value))
		end
	end
	record.saving = false
	if record.leaving and not needsSave(record) then
		records[record.player] = nil
	end
end

local function addPlayer(player)
	if records[player] then
		return
	end
	local record = {
		player = player, key = "u_" .. player.UserId, saved = StatsRecord.Read(nil),
		best = 0, tasks = 0, escapes = 0, boardBest = 0,
	}
	records[player] = record
	show(record)
	if statsStore then
		task.spawn(function()
			local ok, saved = pcall(function()
				return statsStore:GetAsync(record.key)
			end)
			if ok and records[player] == record and not record.wrote then
				record.saved = StatsRecord.Read(saved)
				show(record)
			elseif not ok then
				warn("[Night Shift] Stats unavailable for " .. player.Name .. ": " .. tostring(saved))
			end
		end)
	end
end

function Stats.RecordTask(player)
	local record = records[player]
	if record then
		record.tasks += 1
		show(record)
	end
end

function Stats.RecordEscape(player, night)
	local record = records[player]
	if record then
		record.escapes += 1
		record.best = math.max(record.best, night)
		show(record)
	end
end

local function prepareBoard(world)
	local board = world.facility:FindFirstChild("LeaderboardBoard", true)
	if not board and world.prototype then
		board = Instance.new("Part")
		board.Name = "LeaderboardBoard"
		board.Anchored = true
		board.Size = Vector3.new(13, 8, 0.4)
		board.CFrame = CFrame.new(-19.29, 7, -45) * CFrame.Angles(0, math.rad(-90), 0)
		board.Color = Color3.fromRGB(24, 26, 32)
		board.CanCollide = false
		board.CanQuery = false
		board.Parent = world.facility:FindFirstChild("Props") or world.facility
	end
	if not board or not board:IsA("BasePart") then
		return
	end

	local gui = Instance.new("SurfaceGui")
	gui.Name = "LongestShifts"
	gui.Face = Enum.NormalId.Front
	gui.CanvasSize = Vector2.new(650, 420)
	gui.Parent = board

	local title = Instance.new("TextLabel")
	title.Size = UDim2.fromScale(1, 0.16)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.Creepster
	title.TextScaled = true
	title.TextColor3 = OVERTIME_COLOR
	title.Text = "LONGEST SHIFTS"
	title.Parent = gui

	local rows = {}
	for index = 1, BOARD_ROWS do
		local row = Instance.new("TextLabel")
		row.Size = UDim2.fromScale(0.9, 0.075)
		row.Position = UDim2.fromScale(0.05, 0.18 + (index - 1) * 0.08)
		row.BackgroundTransparency = 1
		row.Font = Enum.Font.Gotham
		row.TextScaled = true
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.TextColor3 = ROW_COLOR
		row.Text = ""
		row.Parent = gui
		rows[index] = row
	end
	if not bestNightStore then
		rows[1].Text = "Session stats only"
		return
	end

	local names = {}
	while board.Parent and not closing do
		local ok, page = pcall(function()
			return bestNightStore:GetSortedAsync(false, BOARD_ROWS):GetCurrentPage()
		end)
		if ok then
			for index, row in rows do
				local entry = page[index]
				local userId = entry and tonumber(entry.key)
				if userId and not names[userId] then
					local found, name = pcall(function()
						return Players:GetNameFromUserIdAsync(userId)
					end)
					if found then
						names[userId] = name
					end
				end
				row.Text = if entry then ("%d. %s  •  NIGHT %d"):format(index, names[userId] or "Crew Member", entry.value) else ""
				row.TextColor3 = if entry and entry.value > Rules.StandardNights then OVERTIME_COLOR else ROW_COLOR
			end
			if #page == 0 then
				rows[1].Text = "No shifts recorded yet"
			end
		elseif rows[1].Text == "" then
			rows[1].Text = "Leaderboard unavailable"
		end
		task.wait(BOARD_REFRESH_SECONDS)
	end
end

function Stats.Start(world)
	local studio = RunService:IsStudio()
	if not studio or workspace:GetAttribute("EnableStudioStats") == true then
		local suffix = if studio then "_Studio" else ""
		local ok, main, ordered = pcall(function()
			return DataStoreService:GetDataStore("NightShiftStats_v1" .. suffix),
				DataStoreService:GetOrderedDataStore("NightShiftBestNight_v1" .. suffix)
		end)
		if ok then
			statsStore, bestNightStore = main, ordered
		else
			warn("[Night Shift] DataStores unavailable: " .. tostring(main))
		end
	end

	Players.PlayerAdded:Connect(addPlayer)
	Players.PlayerRemoving:Connect(function(player)
		local record = records[player]
		if record then
			if statsStore then
				record.leaving = true
				task.spawn(save, record)
			else
				records[player] = nil
			end
		end
	end)
	for _, player in Players:GetPlayers() do
		addPlayer(player)
	end

	if statsStore then
		task.spawn(function()
			while not closing do
				task.wait(AUTOSAVE_SECONDS)
				for _, record in records do
					if not closing and needsSave(record) then
						task.spawn(save, record)
					end
				end
			end
		end)
		game:BindToClose(function()
			closing = true
			local deadline = os.clock() + 25
			local pending = 0
			for _, record in records do
				if needsSave(record) or record.saving then
					pending += 1
					task.spawn(function()
						while record.saving and os.clock() < deadline do
							task.wait(0.1)
						end
						if not record.saving and needsSave(record) and os.clock() < deadline then
							save(record)
						end
						pending -= 1
					end)
				end
			end
			while pending > 0 and os.clock() < deadline do
				task.wait(0.1)
			end
		end)
	end
	task.spawn(prepareBoard, world)
end

return Stats
