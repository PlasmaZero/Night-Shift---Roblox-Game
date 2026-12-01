--[[
	SkillCheck (LocalScript -> StarterPlayerScripts)
	Renders the terminal calibration sequence (TaskStation.server.lua): a
	needle sweeps the gauge and you press E / click / tap the instant it
	crosses the cyan lock zone. This script is presentation + input only —
	the SERVER owns all the timing, so spoofing the UI earns nothing.

	The server sends the start time on Roblox's shared server clock.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local TaskUpdate = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("TaskUpdate")
local player = Players.LocalPlayer

local COLOR_CYAN = Color3.fromRGB(90, 220, 255)
local COLOR_AMBER = Color3.fromRGB(255, 187, 80)
local COLOR_RED = Color3.fromRGB(255, 60, 45)
local COLOR_GREEN = Color3.fromRGB(90, 230, 120)
local COLOR_TEXT = Color3.fromRGB(200, 205, 215)

local function mk(className, props, parent)
	local inst = Instance.new(className)
	for k, v in props do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local gui = mk("ScreenGui", { Name = "SkillCheck", ResetOnSpawn = false, IgnoreGuiInset = true, DisplayOrder = 60 }, player:WaitForChild("PlayerGui"))

-- full-screen red wash for faults (transparency animated in RenderStepped)
local faultWash = mk("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.fromRGB(120, 0, 0),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	ZIndex = 5,
}, gui)

local container = mk("Frame", {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.fromScale(0.5, 0.82),
	Size = UDim2.new(0.86, 0, 0, 142),
	BackgroundTransparency = 1,
	Visible = false,
	ZIndex = 10,
}, gui)
mk("UISizeConstraint", { MaxSize = Vector2.new(460, 142) }, container)

local title = mk("TextLabel", {
	Size = UDim2.new(1, 0, 0, 22),
	BackgroundTransparency = 1,
	Font = Enum.Font.Code,
	TextScaled = true,
	TextColor3 = COLOR_CYAN,
	TextStrokeTransparency = 0.5,
	Text = "",
	ZIndex = 11,
}, container)

local bar = mk("Frame", {
	Position = UDim2.fromOffset(0, 34),
	Size = UDim2.new(1, 0, 0, 26),
	BackgroundColor3 = Color3.fromRGB(10, 14, 20),
	BackgroundTransparency = 0.15,
	BorderSizePixel = 0,
	ZIndex = 11,
}, container)
mk("UICorner", { CornerRadius = UDim.new(0, 6) }, bar)
local barStroke = mk("UIStroke", { Color = COLOR_CYAN, Thickness = 1, Transparency = 0.5 }, bar)

local zone = mk("Frame", {
	Size = UDim2.fromScale(0.2, 1),
	BackgroundColor3 = COLOR_CYAN,
	BackgroundTransparency = 0.35,
	BorderSizePixel = 0,
	Visible = false,
	ZIndex = 12,
}, bar)
mk("UICorner", { CornerRadius = UDim.new(0, 6) }, zone)

local needle = mk("Frame", {
	AnchorPoint = Vector2.new(0.5, 0),
	Size = UDim2.new(0, 3, 1, 6),
	Position = UDim2.new(0, 0, 0, -3),
	BackgroundColor3 = Color3.fromRGB(255, 255, 255),
	BorderSizePixel = 0,
	Visible = false,
	ZIndex = 13,
}, bar)

local status = mk("TextLabel", {
	Position = UDim2.fromOffset(0, 66),
	Size = UDim2.new(1, 0, 0, 18),
	BackgroundTransparency = 1,
	Font = Enum.Font.Code,
	TextScaled = true,
	TextColor3 = COLOR_TEXT,
	TextStrokeTransparency = 0.5,
	Text = "",
	ZIndex = 11,
}, container)

local pipRow = mk("Frame", {
	Position = UDim2.fromOffset(0, 92),
	Size = UDim2.new(1, 0, 0, 14),
	BackgroundTransparency = 1,
	ZIndex = 11,
}, container)
mk("UIListLayout", {
	FillDirection = Enum.FillDirection.Horizontal,
	HorizontalAlignment = Enum.HorizontalAlignment.Center,
	Padding = UDim.new(0, 8),
}, pipRow)

local pips = {}
local function setPips(done, total)
	for _, pip in pips do
		pip:Destroy()
	end
	table.clear(pips)
	for i = 1, total do
		local pip = mk("Frame", {
			Size = UDim2.fromOffset(14, 14),
			BackgroundColor3 = i <= done and COLOR_CYAN or Color3.fromRGB(30, 38, 50),
			BorderSizePixel = 0,
			ZIndex = 12,
		}, pipRow)
		mk("UICorner", { CornerRadius = UDim.new(0.5, 0) }, pip)
		table.insert(pips, pip)
	end
end

local faultSound = mk("Sound", { SoundId = "rbxasset://sounds/electronicpingshort.wav", PlaybackSpeed = 0.3, Volume = 1 }, gui)

-- ------------------------------ input & state ------------------------------

local leaveButton = mk("TextButton", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 112),
	Size = UDim2.fromOffset(112, 30),
	BackgroundColor3 = Color3.fromRGB(22, 29, 38),
	Font = Enum.Font.Gotham,
	TextSize = 15,
	TextColor3 = COLOR_TEXT,
	Text = "Leave",
	Visible = false,
	ZIndex = 15,
}, container)
mk("UICorner", { CornerRadius = UDim.new(0, 5) }, leaveButton)

local check, sessionId
local bypass = false
local completion = 0
local faultAlpha = 0 -- drives the red wash + container shake
local boundInput = false

local function onPress(_, inputState)
	if inputState ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end
	local now = workspace:GetServerTimeNow()
	if check and not check.pressedAt and now >= check.startsAt and now <= check.startsAt + check.duration then
		check.pressedAt = now
		TaskUpdate:FireServer("press", sessionId, check.id)
		status.Text = "CHECKING…"
	end
	return Enum.ContextActionResult.Sink
end

local function leave()
	if sessionId then
		TaskUpdate:FireServer("leave", sessionId)
	end
end

local function onLeave(_, inputState)
	if inputState == Enum.UserInputState.Begin then
		leave()
	end
	return Enum.ContextActionResult.Sink
end

leaveButton.Activated:Connect(leave)

local function bindInput()
	if boundInput then
		return
	end
	boundInput = true
	ContextActionService:BindActionAtPriority(
		"SkillCheckPress",
		onPress,
		true, -- touch button on mobile
		3000,
		Enum.KeyCode.E,
		Enum.KeyCode.ButtonX,
		Enum.UserInputType.MouseButton1
	)
	ContextActionService:SetTitle("SkillCheckPress", "HIT")
	ContextActionService:SetPosition("SkillCheckPress", UDim2.fromScale(0.72, 0.35))
	ContextActionService:BindActionAtPriority("SkillCheckLeave", onLeave, false, 3000, Enum.KeyCode.Q, Enum.KeyCode.ButtonB)
end

local function unbindInput()
	if boundInput then
		boundInput = false
		ContextActionService:UnbindAction("SkillCheckPress")
		ContextActionService:UnbindAction("SkillCheckLeave")
	end
end

local function hide()
	check = nil
	sessionId = nil
	container.Visible = false
	leaveButton.Visible = false
	faultAlpha = 0
	unbindInput()
end

-- ------------------------------ remote wiring ------------------------------

TaskUpdate.OnClientEvent:Connect(function(action, data)
	if action == "begin" then
		completion += 1
		sessionId = data.sessionId
		bypass = data.bypass == true
		check = nil
		container.Visible = true
		leaveButton.Visible = UserInputService.PreferredInput == Enum.PreferredInput.Touch
		title.Text = string.upper(data.name)
		local accent = if bypass then COLOR_AMBER else COLOR_CYAN
		title.TextColor3 = accent
		zone.BackgroundColor3 = accent
		status.TextColor3 = if bypass then COLOR_AMBER else COLOR_TEXT
		status.Text = if bypass then "BYPASS ARMED. SENTINEL ALERTED." else "CALIBRATING..."
		pipRow.Visible = not bypass
		setPips(data.done, data.total)
		zone.Visible = false
		needle.Visible = false
		barStroke.Color = accent
		bindInput()
		return
	end
	if not sessionId or data.sessionId ~= sessionId then
		return
	end
	if action == "check" then
		check = { id = data.checkId, startsAt = data.startsAt, duration = data.duration, index = data.index, total = data.total }
		zone.Position = UDim2.fromScale(data.zoneStart, 0)
		zone.Size = UDim2.fromScale(data.zoneWidth, 1)
		needle.Position = UDim2.new(0, 0, 0, -3)
		zone.Visible = true
		needle.Visible = true
		barStroke.Color = if bypass then COLOR_AMBER else COLOR_CYAN
		status.TextColor3 = if bypass then COLOR_AMBER else COLOR_TEXT
		status.Text = if bypass then "ALARM ACTIVE. GET READY." else "GET READY…"
	elseif action == "hit" then
		check = nil
		zone.Visible = false
		needle.Visible = false
		setPips(data.done, data.total)
		status.TextColor3 = COLOR_GREEN
		status.Text = "LOCKED"
	elseif action == "fault" then
		check = nil
		zone.Visible = false
		needle.Visible = false
		setPips(data.done, data.total)
		barStroke.Color = COLOR_RED
		status.TextColor3 = COLOR_RED
		status.Text = if bypass then "BYPASS FAILED. CALIBRATE MANUALLY." else "CALIBRATION FAULT • SENTINEL ALERTED"
		faultAlpha = 1
		faultSound:Play()
	elseif action == "done" then
		check = nil
		sessionId = nil
		leaveButton.Visible = false
		zone.Visible = false
		needle.Visible = false
		status.TextColor3 = COLOR_GREEN
		status.Text = "SYSTEM RESTORED"
		unbindInput()
		local finished = completion
		task.delay(1.4, function()
			if finished == completion and not sessionId then
				container.Visible = false
			end
		end)
	elseif action == "cancel" then
		hide()
	end
end)

player.CharacterRemoving:Connect(hide)
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(function()
	leaveButton.Visible = sessionId ~= nil and UserInputService.PreferredInput == Enum.PreferredInput.Touch
end)

-- ------------------------------ animation ---------------------------------

local basePos = container.Position
RunService.RenderStepped:Connect(function(dt)
	if check then
		local now = check.pressedAt or workspace:GetServerTimeNow()
		local frac = math.clamp((now - check.startsAt) / check.duration, 0, 1)
		needle.Position = UDim2.new(frac, 0, 0, -3)
		if not check.started and now >= check.startsAt then
			check.started = true
			local input = UserInputService.PreferredInput
			local label = if input == Enum.PreferredInput.Touch then "HIT"
				elseif input == Enum.PreferredInput.Gamepad then "X" else "E / CLICK"
			status.Text = if bypass then ("BYPASS  •  LOCK [%s]"):format(label)
				else ("%d/%d  •  LOCK [%s]"):format(check.index, check.total, label)
		end
	end

	if faultAlpha > 0 then
		faultAlpha = math.max(0, faultAlpha - dt / 0.9)
		local reduced = GuiService.ReducedMotionEnabled
		faultWash.BackgroundTransparency = 1 - faultAlpha * (if reduced then 0.1 else 0.28)
		container.Position = if reduced then basePos
			else basePos + UDim2.fromOffset(math.random(-3, 3) * faultAlpha, math.random(-2, 2) * faultAlpha)
	else
		faultWash.BackgroundTransparency = 1
		container.Position = basePos
	end
end)
