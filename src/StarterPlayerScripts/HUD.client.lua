--[[
	HUD (LocalScript -> StarterPlayerScripts)
	All the on-screen state:
	  - night banner + current objective (from Remotes/NightChanged)
	  - stamina bar (Player "Stamina"/"Exhausted" attributes, server-set)
	  - flashlight battery bar (LocalPlayer "Battery" attribute, client-set)
	  - POWER FAILURE warning (workspace "Blackout" attribute)
	  - win / fail screens, first-join controls hint
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local NightChanged = ReplicatedStorage:WaitForChild("Remotes"):WaitForChild("NightChanged")
local player = Players.LocalPlayer

local COLOR_RED = Color3.fromRGB(220, 60, 60)
local COLOR_GREEN = Color3.fromRGB(90, 230, 120)
local COLOR_STAMINA = Color3.fromRGB(110, 205, 120)
local COLOR_STAMINA_LOW = Color3.fromRGB(230, 180, 70)
local COLOR_EXHAUSTED = Color3.fromRGB(220, 70, 60)
local COLOR_BATTERY = Color3.fromRGB(240, 220, 120)

local function mk(className, props, parent)
	local inst = Instance.new(className)
	for k, v in props do
		inst[k] = v
	end
	inst.Parent = parent
	return inst
end

local gui = mk("ScreenGui", { Name = "NightShiftHUD", ResetOnSpawn = false, IgnoreGuiInset = true }, player:WaitForChild("PlayerGui"))

-- ------------------------------ top banner --------------------------------

local banner = mk("TextLabel", {
	Size = UDim2.fromScale(0.5, 0.065),
	Position = UDim2.fromScale(0.25, 0.03),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 0.45,
	Font = Enum.Font.Creepster,
	TextScaled = true,
	TextColor3 = COLOR_RED,
	Text = "NIGHT SHIFT",
}, gui)
mk("UICorner", { CornerRadius = UDim.new(0, 6) }, banner)

local objective = mk("TextLabel", {
	Size = UDim2.fromScale(0.5, 0.03),
	Position = UDim2.fromScale(0.25, 0.1),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	TextScaled = true,
	TextColor3 = Color3.fromRGB(200, 200, 205),
	TextStrokeTransparency = 0.6,
	Text = "",
}, gui)

local blackoutWarning = mk("TextLabel", {
	Size = UDim2.fromScale(0.5, 0.035),
	Position = UDim2.fromScale(0.25, 0.14),
	BackgroundTransparency = 1,
	Font = Enum.Font.GothamBold,
	TextScaled = true,
	TextColor3 = Color3.fromRGB(255, 60, 40),
	Text = "— POWER FAILURE —",
	Visible = false,
}, gui)

-- ----------------------------- stamina bar --------------------------------

local staminaBg = mk("Frame", {
	Size = UDim2.fromOffset(320, 14),
	Position = UDim2.new(0.5, -160, 1, -64),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 0.45,
	BorderSizePixel = 0,
}, gui)
mk("UICorner", { CornerRadius = UDim.new(0, 7) }, staminaBg)
local staminaFill = mk("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = COLOR_STAMINA,
	BorderSizePixel = 0,
}, staminaBg)
mk("UICorner", { CornerRadius = UDim.new(0, 7) }, staminaFill)

-- ----------------------------- battery bar --------------------------------

local batteryLabel = mk("TextLabel", {
	Size = UDim2.fromOffset(150, 14),
	Position = UDim2.new(1, -170, 1, -92),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	TextScaled = true,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = Color3.fromRGB(190, 190, 195),
	Text = "FLASHLIGHT [F]",
}, gui)
local batteryBg = mk("Frame", {
	Size = UDim2.fromOffset(150, 10),
	Position = UDim2.new(1, -170, 1, -74),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 0.45,
	BorderSizePixel = 0,
}, gui)
mk("UICorner", { CornerRadius = UDim.new(0, 5) }, batteryBg)
local batteryFill = mk("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = COLOR_BATTERY,
	BorderSizePixel = 0,
}, batteryBg)
mk("UICorner", { CornerRadius = UDim.new(0, 5) }, batteryFill)

-- ------------------------------ win overlay -------------------------------

local winOverlay = mk("Frame", {
	Size = UDim2.fromScale(1, 1),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 0.2,
	Visible = false,
	ZIndex = 50,
}, gui)
mk("TextLabel", {
	Size = UDim2.fromScale(1, 0.12),
	Position = UDim2.fromScale(0, 0.38),
	BackgroundTransparency = 1,
	Font = Enum.Font.Creepster,
	TextScaled = true,
	TextColor3 = COLOR_GREEN,
	Text = "YOU SURVIVED ALL 5 NIGHTS",
	ZIndex = 51,
}, winOverlay)
mk("TextLabel", {
	Size = UDim2.fromScale(1, 0.04),
	Position = UDim2.fromScale(0, 0.52),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	TextScaled = true,
	TextColor3 = Color3.fromRGB(200, 200, 205),
	Text = "The shift is over... but the doors won't open. OVERTIME begins.",
	ZIndex = 51,
}, winOverlay)

-- --------------------------- controls hint --------------------------------

local hint = mk("TextLabel", {
	Size = UDim2.fromScale(1, 0.03),
	Position = UDim2.fromScale(0, 0.9),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	TextScaled = true,
	TextColor3 = Color3.fromRGB(170, 170, 175),
	TextStrokeTransparency = 0.6,
	Text = "SHIFT — sprint      F — flashlight      E — terminals & pods      E / CLICK — lock skill checks",
}, gui)
task.delay(14, function()
	for i = 1, 20 do
		hint.TextTransparency = i / 20
		hint.TextStrokeTransparency = 0.6 + (i / 20) * 0.4
		task.wait(0.05)
	end
	hint.Visible = false
end)

-- ------------------------------ state wiring ------------------------------

NightChanged.OnClientEvent:Connect(function(night, tasksLeft, phase)
	winOverlay.Visible = phase == "WON"
	local overtime = night > 5 -- endless nights after the shift is "won"
	local nightLabel = overtime and ("OVERTIME — NIGHT %d"):format(night) or ("NIGHT %d"):format(night)
	if phase == "PREP" then
		banner.TextColor3 = COLOR_RED
		banner.Text = nightLabel
		objective.Text = overtime and "The doors never opened. It knows you stayed."
			or "The shift starts soon. Learn the rooms."
	elseif phase == "TASKS" then
		banner.TextColor3 = COLOR_RED
		banner.Text = ("%s  —  TASKS LEFT: %d"):format(nightLabel, tasksLeft)
		objective.Text = "Calibrate the red terminals — a missed check calls IT. Eyes on the SENTINEL freeze it."
	elseif phase == "ESCAPE" then
		banner.TextColor3 = COLOR_GREEN
		banner.Text = "GET TO THE ELEVATOR"
		objective.Text = "The power is dead. It knows. Run."
	elseif phase == "FAILED" then
		banner.TextColor3 = COLOR_RED
		if overtime then
			banner.Text = "THE SHIFT IS FINALLY OVER"
			objective.Text = ("You lasted until night %d. A new shift begins..."):format(night)
		else
			banner.Text = "THE NIGHT CLAIMED EVERYONE"
			objective.Text = ("Night %d restarts..."):format(night)
		end
	elseif phase == "WON" then
		banner.TextColor3 = COLOR_GREEN
		banner.Text = "NIGHT SHIFT"
		objective.Text = ""
	end
end)

workspace:GetAttributeChangedSignal("Blackout"):Connect(function()
	blackoutWarning.Visible = workspace:GetAttribute("Blackout") == true
end)

-- smooth bars
local shownStamina, shownBattery = 1, 1
RunService.RenderStepped:Connect(function(dt)
	local alpha = 1 - 0.5 ^ (dt * 12)

	local stamina = (player:GetAttribute("Stamina") or 100) / 100
	shownStamina += (stamina - shownStamina) * alpha
	staminaFill.Size = UDim2.fromScale(math.clamp(shownStamina, 0, 1), 1)
	if player:GetAttribute("Exhausted") then
		staminaFill.BackgroundColor3 = COLOR_EXHAUSTED
	elseif shownStamina < 0.35 then
		staminaFill.BackgroundColor3 = COLOR_STAMINA_LOW
	else
		staminaFill.BackgroundColor3 = COLOR_STAMINA
	end
	-- hide the bar when it's full — less clutter, more dread
	local fullFade = shownStamina > 0.995 and 1 or 0
	staminaBg.BackgroundTransparency = 0.45 + 0.55 * fullFade
	staminaFill.BackgroundTransparency = fullFade

	local battery = (player:GetAttribute("Battery") or 100) / 100
	shownBattery += (battery - shownBattery) * alpha
	batteryFill.Size = UDim2.fromScale(math.clamp(shownBattery, 0, 1), 1)
	batteryFill.BackgroundColor3 = shownBattery < 0.25 and COLOR_EXHAUSTED or COLOR_BATTERY
end)
