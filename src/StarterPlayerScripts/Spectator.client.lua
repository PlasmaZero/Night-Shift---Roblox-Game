local ContextActionService = game:GetService("ContextActionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local gui = Instance.new("ScreenGui")
gui.Name = "CrewCamera"
gui.ResetOnSpawn = false
gui.DisplayOrder = 20
gui.Parent = player:WaitForChild("PlayerGui")

local switch = Instance.new("TextButton")
switch.Name = "SwitchCrew"
switch.AnchorPoint = Vector2.new(0.5, 0.5)
switch.Position = UDim2.fromScale(0.5, 0.83)
switch.Size = UDim2.new(0.84, 0, 0, 44)
switch.BackgroundColor3 = Color3.fromRGB(17, 23, 31)
switch.BackgroundTransparency = 0.14
switch.TextColor3 = Color3.fromRGB(226, 233, 240)
switch.Font = Enum.Font.GothamMedium
switch.TextScaled = true
switch.Selectable = false
switch.Visible = false
switch.Parent = gui
local rounded = Instance.new("UICorner")
rounded.CornerRadius = UDim.new(0, 7)
rounded.Parent = switch
local sizeLimit = Instance.new("UISizeConstraint")
sizeLimit.MaxSize = Vector2.new(340, 44)
sizeLimit.Parent = switch
local textLimit = Instance.new("UITextSizeConstraint")
textLimit.MaxTextSize = 16
textLimit.Parent = switch

local activePhase = false
local target, originalCameraSettings
local memberCount = 0

local function humanoidOf(member)
	local character = member.Character
	return character and character:FindFirstChildOfClass("Humanoid")
end

local function stopWatching()
	target, memberCount = nil, 0
	switch.Visible = false
	if not originalCameraSettings then
		return
	end
	local settings = originalCameraSettings
	originalCameraSettings = nil
	player.CameraMaxZoomDistance = math.max(settings.max, player.CameraMinZoomDistance)
	player.CameraMinZoomDistance = settings.min
	player.CameraMaxZoomDistance = settings.max
	player.CameraMode = settings.mode
	local camera = workspace.CurrentCamera
	local own = humanoidOf(player)
	if camera and own then
		camera.CameraSubject = own
	end
end

local function updateWatch(nextMember)
	local role = player:GetAttribute("RoundRole")
	local camera = workspace.CurrentCamera
	if not activePhase or not camera or (role ~= "Down" and role ~= "Extracted" and role ~= "Waiting") then
		stopWatching()
		return
	end

	local crew = {}
	for _, member in Players:GetPlayers() do
		if member ~= player and member:GetAttribute("RoundRole") == "Crew" then
			local humanoid = humanoidOf(member)
			if humanoid and humanoid.Health > 0 then
				table.insert(crew, { player = member, humanoid = humanoid })
			end
		end
	end
	if #crew == 0 then
		stopWatching()
		return
	end

	table.sort(crew, function(a, b)
		return a.player.UserId < b.player.UserId
	end)
	local chosen = crew[1]
	for index, member in crew do
		if member.player == target then
			chosen = if nextMember then crew[index % #crew + 1] else member
			break
		end
	end
	if not originalCameraSettings then
		originalCameraSettings = {
			mode = player.CameraMode, min = player.CameraMinZoomDistance, max = player.CameraMaxZoomDistance,
		}
		player.CameraMinZoomDistance = math.min(player.CameraMinZoomDistance, 7)
		player.CameraMaxZoomDistance = 12
		player.CameraMinZoomDistance = 7
		player.CameraMode = Enum.CameraMode.Classic
	end
	target, memberCount = chosen.player, #crew
	if camera.CameraSubject ~= chosen.humanoid then
		camera.CameraSubject = chosen.humanoid
	end
	switch.Visible = true
	switch.AutoButtonColor = memberCount > 1
	local input = UserInputService.PreferredInput
	local nextHint = if input == Enum.PreferredInput.Gamepad then "  |  RB Next"
		elseif input == Enum.PreferredInput.Touch then "  |  Tap for next" else "  |  V Next"
	switch.Text = "Watching " .. target.DisplayName .. (if memberCount > 1 then nextHint else "")
end

local function readPhase()
	local raw = workspace:GetAttribute("RoundState")
	if type(raw) == "string" then
		local round = HttpService:JSONDecode(raw)
		activePhase = round.phase == "TASKS" or round.phase == "ESCAPE"
	end
	updateWatch(false)
end

switch.Activated:Connect(function()
	if memberCount > 1 then
		updateWatch(true)
	end
end)
ContextActionService:BindAction("NightShiftNextCrew", function(_, input)
	if memberCount < 2 then
		return Enum.ContextActionResult.Pass
	end
	if input == Enum.UserInputState.Begin then
		updateWatch(true)
	end
	return Enum.ContextActionResult.Sink
end, false, Enum.KeyCode.V, Enum.KeyCode.ButtonR1)

workspace:GetAttributeChangedSignal("RoundState"):Connect(readPhase)
player:GetAttributeChangedSignal("RoundRole"):Connect(function()
	updateWatch(false)
end)
readPhase()

while true do
	task.wait(0.2)
	updateWatch(false)
end
