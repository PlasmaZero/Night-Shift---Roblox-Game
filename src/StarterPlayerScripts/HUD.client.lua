local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local Rules = require(ReplicatedStorage:WaitForChild("GameRules"))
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
	Size = UDim2.fromScale(0.75, 0.065),
	Position = UDim2.fromScale(0.125, 0.03),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 0.45,
	Font = Enum.Font.Creepster,
	TextScaled = true,
	TextColor3 = COLOR_RED,
	Text = "NIGHT SHIFT",
}, gui)
mk("UICorner", { CornerRadius = UDim.new(0, 6) }, banner)

local objective = mk("TextLabel", {
	Size = UDim2.fromScale(0.88, 0.056),
	Position = UDim2.fromScale(0.06, 0.1),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	TextScaled = true,
	TextWrapped = true,
	TextColor3 = Color3.fromRGB(200, 200, 205),
	TextStrokeTransparency = 0.6,
	Text = "",
}, gui)
mk("UITextSizeConstraint", { MinTextSize = 12, MaxTextSize = 20 }, objective)

local blackoutWarning = mk("TextLabel", {
	Size = UDim2.fromScale(0.5, 0.035),
	Position = UDim2.fromScale(0.25, 0.165),
	BackgroundTransparency = 1,
	Font = Enum.Font.GothamBold,
	TextScaled = true,
	TextColor3 = Color3.fromRGB(255, 60, 40),
	Text = "— POWER FAILURE —",
	Visible = false,
}, gui)

-- ----------------------------- stamina bar --------------------------------

local staminaBg = mk("Frame", {
	AnchorPoint = Vector2.new(0.5, 1),
	Size = UDim2.new(0.44, 0, 0, 12),
	Position = UDim2.new(0.5, 0, 1, -42),
	BackgroundColor3 = Color3.new(0, 0, 0),
	BackgroundTransparency = 0.45,
	BorderSizePixel = 0,
}, gui)
mk("UISizeConstraint", { MaxSize = Vector2.new(320, 12) }, staminaBg)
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
	Position = UDim2.new(0, 22, 1, -99),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	TextScaled = true,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = Color3.fromRGB(190, 190, 195),
	Text = "FLASHLIGHT",
}, gui)
local batteryBg = mk("Frame", {
	Size = UDim2.fromOffset(150, 10),
	Position = UDim2.new(0, 22, 1, -80),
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

local decoyLabel = mk("TextLabel", {
	Size = UDim2.fromOffset(190, 15),
	Position = UDim2.new(0, 22, 1, -64),
	BackgroundTransparency = 1,
	Font = Enum.Font.GothamBold,
	TextSize = 12,
	TextXAlignment = Enum.TextXAlignment.Left,
	TextColor3 = COLOR_BATTERY,
	Text = "",
}, gui)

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
	Text = "THE CREW SURVIVED THE SHIFT",
	ZIndex = 51,
}, winOverlay)
mk("TextLabel", {
	Size = UDim2.fromScale(0.86, 0.06),
	Position = UDim2.fromScale(0.07, 0.52),
	BackgroundTransparency = 1,
	Font = Enum.Font.Gotham,
	TextScaled = true,
	TextWrapped = true,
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
	TextWrapped = true,
	Text = "",
}, gui)

-- ------------------------------ state wiring ------------------------------

local state = { phase = "WAITING", night = 1, remaining = 0, endsAt = 0, extracted = 0 }
local displayedSecond
local function renderRound()
	local phase, night = state.phase, state.night
	local role = player:GetAttribute("RoundRole")
	local seconds = math.max(0, math.ceil(state.endsAt - workspace:GetServerTimeNow()))
	displayedSecond = seconds
	winOverlay.Visible = phase == "WON"
	hint.Visible = phase == "PREP" and night == 1
	staminaBg.Visible = role == "Crew"
	batteryLabel.Visible = role == "Crew"
	batteryBg.Visible = role == "Crew"
	local overtime = night > Rules.StandardNights
	local nightLabel = if overtime then ("OVERTIME • NIGHT %d"):format(night) else ("NIGHT %d"):format(night)
	banner.TextColor3 = COLOR_RED
	decoyLabel.Visible = (phase == "TASKS" or phase == "ESCAPE") and role == "Crew"
	local input = UserInputService.PreferredInput
	local decoyKey = if input == Enum.PreferredInput.Touch then "" elseif input == Enum.PreferredInput.Gamepad then " [D-PAD ↑]" else " [G]"
	decoyLabel.Text = if player:GetAttribute("DecoyAimHint") then "AIM AT A CLEAR ROUTE"
		elseif player:GetAttribute("DecoyReady") then "DECOY READY" .. decoyKey else "DECOY SPENT"
	decoyLabel.TextColor3 = if player:GetAttribute("DecoyReady") then COLOR_BATTERY else Color3.fromRGB(165, 165, 170)
	batteryLabel.Text = if input == Enum.PreferredInput.Touch then "FLASHLIGHT"
		elseif input == Enum.PreferredInput.Gamepad then "FLASHLIGHT [Y]" else "FLASHLIGHT [F]"
	hint.Text = if input == Enum.PreferredInput.Touch then "RUN to sprint  •  LIGHT to see  •  Tap prompts to interact"
		elseif input == Enum.PreferredInput.Gamepad then "L3 Sprint  •  Y Light  •  X Interact  •  D-pad ↑ Decoy"
		else "SHIFT Sprint  •  F Light  •  E Interact  •  G Decoy"
	if phase == "PREP" then
		banner.Text = ("%s  •  %02d"):format(nightLabel, seconds)
		objective.Text = if seconds == 0 then "Waiting for the crew to spawn."
			elseif overtime then "The doors never opened. It knows you stayed."
			elseif night == 2 then "Emergency bypasses are online. Using one sounds an alarm."
			else "Learn the route back to the elevator. Sprinting gives away your position."
	elseif phase == "TASKS" then
		banner.Text = ("%s  •  %d TERMINALS LEFT"):format(nightLabel, state.remaining)
		objective.Text = if role == "Down" then "You're down. Hold on while the crew keeps the shift alive."
			elseif role ~= "Crew" then "Getting you to the checkpoint…"
			else "Calibrate the red terminals. Keep eyes on the SENTINEL to hold it in place."
	elseif phase == "ESCAPE" then
		banner.TextColor3 = COLOR_GREEN
		banner.Text = ("ELEVATOR  •  %02d"):format(seconds)
		objective.Text = if role == "Extracted" then ("You're clear. %d crew extracted."):format(state.extracted)
			elseif role == "Down" then "You're down. The rest of the crew can still make it."
			elseif role ~= "Crew" then "Extraction in progress. You join on the next night."
			else ("Get inside the elevator before it closes. %d crew extracted."):format(state.extracted)
	elseif phase == "FAILED" then
		banner.Text = "NO ONE MADE IT OUT"
		objective.Text = if overtime then ("Overtime ended on Night %d. New shift in %ds."):format(night, seconds)
			else ("Night %d restarts in %ds."):format(night, seconds)
	elseif phase == "CLEARED" then
		banner.TextColor3 = COLOR_GREEN
		banner.Text = "ELEVATOR SEALED"
		objective.Text = if role == "Extracted" then ("You made it out. %d crew extracted."):format(state.extracted)
			else ("%d crew extracted. Next night starts in %ds."):format(state.extracted, seconds)
	elseif phase == "WON" then
		banner.TextColor3 = COLOR_GREEN
		banner.Text = "NIGHT SHIFT"
		objective.Text = ""
	elseif phase == "SETUP" then
		banner.Text = "FACILITY OFFLINE"
		objective.Text = "The place is missing required setup. See the Studio server Output."
	else
		banner.Text = "NIGHT SHIFT"
		objective.Text = "Waiting for the crew."
	end
end

local function readRound()
	local snapshot = workspace:GetAttribute("RoundState")
	if snapshot then
		local ok, decoded = pcall(HttpService.JSONDecode, HttpService, snapshot)
		if ok then
			state = decoded
		end
	end
	renderRound()
end

local function showBlackout()
	blackoutWarning.Visible = workspace:GetAttribute("Blackout") == true
end

workspace:GetAttributeChangedSignal("RoundState"):Connect(readRound)
workspace:GetAttributeChangedSignal("Blackout"):Connect(showBlackout)
player:GetAttributeChangedSignal("RoundRole"):Connect(renderRound)
player:GetAttributeChangedSignal("DecoyReady"):Connect(renderRound)
player:GetAttributeChangedSignal("DecoyAimHint"):Connect(renderRound)
UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(renderRound)
readRound()
showBlackout()

-- smooth bars
local shownStamina, shownBattery = 1, 1
RunService.RenderStepped:Connect(function(dt)
	if state.endsAt > 0 and math.max(0, math.ceil(state.endsAt - workspace:GetServerTimeNow())) ~= displayedSecond then
		renderRound()
	end
	local alpha = if GuiService.ReducedMotionEnabled then 1 else 1 - 0.5 ^ (dt * 12)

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
